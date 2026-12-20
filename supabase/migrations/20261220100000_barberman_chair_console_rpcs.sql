-- Migration 28: Tahap 3.6 — BarbermanChairConsoleScreen RLS, Triggers & RPCs
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- Enforces strict chair-only isolation (ZERO payments, revenue, commission, phone, or QR token exposure).

-- ---------------------------------------------------------------------------
-- 1. Tighten queues_select & queue_logs_select RLS with live profiles check
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS queues_select ON public.queue_reservations;
CREATE POLICY queues_select ON public.queue_reservations
  FOR SELECT TO authenticated
  USING (
    customer_id = (SELECT auth.uid())
    OR (SELECT private.is_tenant_cashier_or_admin(tenant_id))
    OR (
      (SELECT private.is_not_suspended())
      AND (SELECT private.jwt_role()) = 'barberman'
      AND (SELECT private.jwt_tenant_id()) = tenant_id
      AND EXISTS (
        SELECT 1
        FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = queue_reservations.tenant_id
      )
      AND EXISTS (
        SELECT 1
        FROM public.barbers b
        WHERE b.id = queue_reservations.barber_id
          AND b.tenant_id = queue_reservations.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

DROP POLICY IF EXISTS queue_logs_select ON public.queue_logs;
CREATE POLICY queue_logs_select ON public.queue_logs
  FOR SELECT TO authenticated
  USING (
    (SELECT private.is_tenant_cashier_or_admin(tenant_id))
    OR EXISTS (
      SELECT 1
      FROM public.queue_reservations q
      WHERE q.id = queue_logs.reservation_id
        AND q.tenant_id = queue_logs.tenant_id
        AND (
          q.customer_id = (SELECT auth.uid())
          OR (
            (SELECT private.is_not_suspended())
            AND (SELECT private.jwt_role()) = 'barberman'
            AND (SELECT private.jwt_tenant_id()) = q.tenant_id
            AND EXISTS (
              SELECT 1
              FROM public.profiles pr
              WHERE pr.id = (SELECT auth.uid())
                AND pr.is_suspended = false
                AND pr.role = 'barberman'
                AND pr.tenant_id = q.tenant_id
            )
            AND EXISTS (
              SELECT 1
              FROM public.barbers b
              WHERE b.id = q.barber_id
                AND b.tenant_id = q.tenant_id
                AND b.user_id = (SELECT auth.uid())
            )
          )
        )
    )
  );

-- ---------------------------------------------------------------------------
-- 2. Harden private.guard_barber_self_update() trigger
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_barber_self_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_jwt_role text;
  v_profile record;
  v_tenant_active boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', '');

  SELECT pr.role, pr.tenant_id, pr.is_suspended
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF current_user = 'authenticated'
     AND (v_jwt_role = 'barberman' OR COALESCE(v_profile.role, '') = 'barberman') THEN
    IF v_uid IS NULL OR v_profile.role IS NULL THEN
      RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
    END IF;

    IF NOT (SELECT private.is_not_suspended()) OR COALESCE(v_profile.is_suspended, true) THEN
      RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;

    IF v_profile.role <> 'barberman' OR v_profile.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
      RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
    END IF;

    IF NOT OLD.is_active THEN
      RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
    END IF;

    SELECT t.is_active
    INTO v_tenant_active
    FROM public.tenants t
    WHERE t.id = OLD.tenant_id;

    IF NOT COALESCE(v_tenant_active, false) THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;

    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.name IS DISTINCT FROM OLD.name
       OR NEW.age IS DISTINCT FROM OLD.age
       OR NEW.chair_number IS DISTINCT FROM OLD.chair_number
       OR NEW.speed_val IS DISTINCT FROM OLD.speed_val
       OR NEW.is_reserve_chair IS DISTINCT FROM OLD.is_reserve_chair
       OR NEW.is_active IS DISTINCT FROM OLD.is_active
       OR NEW.weekly_off_days IS DISTINCT FROM OLD.weekly_off_days
       OR NEW.annual_leave_quota IS DISTINCT FROM OLD.annual_leave_quota
       OR NEW.commission_rate IS DISTINCT FROM OLD.commission_rate THEN
      RAISE EXCEPTION 'Barberman may only update is_on_duty and avatar_url on their own record'
        USING ERRCODE = '42501';
    END IF;

    IF NEW.avatar_url IS DISTINCT FROM OLD.avatar_url
       AND NEW.avatar_url IS NOT NULL
       AND NOT private.is_safe_self_avatar_url(NEW.avatar_url, v_uid) THEN
      RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
    END IF;

    IF OLD.is_on_duty = true AND NEW.is_on_duty = false THEN
      PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || OLD.id::text, 0));
      IF EXISTS (
        SELECT 1
        FROM public.queue_reservations q
        WHERE q.tenant_id = OLD.tenant_id
          AND q.barber_id = OLD.id
          AND q.status = 'in_service'
      ) THEN
        RAISE EXCEPTION 'barber_has_in_service_queue' USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_barber_self_update() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Update public.transition_queue_status for barberman chair actions
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.transition_queue_status(
  p_reservation_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_jwt_role text;
  v_profile record;
  v_clean_note text := private.sanitize_note(p_note);
  v_lookup_tenant_id uuid;
  v_lookup_barber_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_barber_is_active boolean;
  v_barber_is_on_duty boolean;
  v_allowed boolean := false;
  v_paid_amount numeric(12, 2);
  v_admin_fee numeric(12, 2);
  v_refund_amount numeric(12, 2);
  v_actual_secs integer;
  v_actual_mins numeric(6, 2);
  v_actor_name text := 'system';
  v_notif_category text := 'queue';
  v_notif_title text;
  v_notif_body text;
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) ->> 'role', '');

  IF v_jwt_role <> 'service_role' THEN
    IF v_caller_uid IS NULL THEN
      RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
    END IF;

    IF NOT (SELECT private.is_not_suspended()) THEN
      RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;

    SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.full_name
    INTO v_profile
    FROM public.profiles pr
    WHERE pr.id = v_caller_uid;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
    END IF;

    IF v_profile.is_suspended THEN
      RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;

    IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier', 'barberman') THEN
      RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
    END IF;

    IF v_profile.role <> 'super_admin'
       AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_staff(v_profile.tenant_id))) THEN
      RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
    END IF;

    v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Staf');
  END IF;

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  IF p_new_status NOT IN ('waiting', 'checked_in', 'in_service', 'completed', 'cancelled', 'on_hold', 'cancellation_requested') THEN
    RAISE EXCEPTION 'Invalid target status: %', p_new_status USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_note' USING ERRCODE = '22023';
  END IF;

  IF p_new_status IN ('cancelled', 'cancellation_requested')
     AND v_jwt_role <> 'service_role'
     AND (v_clean_note IS NULL OR char_length(v_clean_note) < 3) THEN
    RAISE EXCEPTION 'cancellation_reason_required' USING ERRCODE = '22023';
  END IF;

  SELECT q.tenant_id, q.barber_id
  INTO v_lookup_tenant_id, v_lookup_barber_id
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND (
      v_jwt_role = 'service_role'
      OR v_profile.role = 'super_admin'
      OR q.tenant_id = v_profile.tenant_id
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_jwt_role <> 'service_role' THEN
    SELECT t.is_active INTO v_tenant_active
    FROM public.tenants t
    WHERE t.id = v_lookup_tenant_id;

    IF NOT COALESCE(v_tenant_active, false) THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF p_new_status = 'in_service'
     OR (v_jwt_role <> 'service_role' AND v_profile.role = 'barberman') THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || v_lookup_barber_id::text, 0));
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_jwt_role <> 'service_role' AND v_profile.role = 'barberman' THEN
    SELECT b.is_active, b.is_on_duty
    INTO v_barber_is_active, v_barber_is_on_duty
    FROM public.barbers b
    WHERE b.id = v_res.barber_id
      AND b.tenant_id = v_res.tenant_id
      AND b.user_id = v_caller_uid;

    IF NOT FOUND
       OR NOT (
         p_new_status IN ('in_service', 'completed', 'on_hold')
         OR (v_res.status = 'on_hold' AND p_new_status = 'checked_in')
       ) THEN
      RAISE EXCEPTION 'Barberman may only start, hold, restore, or finish their own chair queue'
        USING ERRCODE = '42501';
    END IF;

    IF p_new_status = 'in_service' THEN
      IF NOT COALESCE(v_barber_is_active, false) THEN
        RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
      END IF;
      IF NOT COALESCE(v_barber_is_on_duty, false) THEN
        RAISE EXCEPTION 'barber_off_duty' USING ERRCODE = 'P0001';
      END IF;
    ELSIF p_new_status IN ('on_hold', 'checked_in') AND NOT COALESCE(v_barber_is_active, false) THEN
      RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  v_allowed := CASE v_res.status
    WHEN 'waiting' THEN p_new_status IN ('checked_in', 'cancelled')
    WHEN 'checked_in' THEN p_new_status IN ('in_service', 'on_hold', 'cancelled', 'cancellation_requested')
    WHEN 'on_hold' THEN p_new_status IN ('checked_in', 'in_service', 'cancelled', 'cancellation_requested')
    WHEN 'in_service' THEN p_new_status = 'completed'
    WHEN 'cancellation_requested' THEN v_jwt_role = 'service_role' AND p_new_status IN ('cancelled', 'checked_in')
    ELSE false
  END;

  IF NOT v_allowed THEN
    IF v_res.status = 'cancellation_requested' THEN
      RAISE EXCEPTION 'verified_online_requires_refund' USING ERRCODE = 'P0001';
    END IF;
    RAISE EXCEPTION 'Invalid status transition: % -> %', v_res.status, p_new_status
      USING ERRCODE = '22023';
  END IF;

  IF p_new_status = 'on_hold' AND v_res.queue_date > v_today_wib THEN
    RAISE EXCEPTION 'cannot_modify_future_reservation' USING ERRCODE = '22023';
  END IF;

  IF p_new_status = 'in_service' THEN
    IF v_res.queue_date > v_today_wib THEN
      RAISE EXCEPTION 'cannot_start_future_reservation' USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
      SELECT 1
      FROM public.queue_reservations q2
      WHERE q2.tenant_id = v_res.tenant_id
        AND q2.barber_id = v_res.barber_id
        AND q2.status = 'in_service'
        AND q2.id <> v_res.id
    ) THEN
      RAISE EXCEPTION 'barber_already_in_service' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_new_status = 'cancellation_requested' THEN
    SELECT * INTO v_payment
    FROM public.payments p
    WHERE p.reservation_id = v_res.id
      AND p.tenant_id = v_res.tenant_id
    ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
    LIMIT 1
    FOR UPDATE;

    v_paid_amount := COALESCE(v_payment.received_amount, v_payment.amount, 0);
    IF NOT FOUND
       OR v_payment.status <> 'verified'
       OR v_payment.payment_method = 'cash'
       OR v_paid_amount <= 0 THEN
      RAISE EXCEPTION 'refund_payment_not_eligible' USING ERRCODE = 'P0001';
    END IF;

    v_admin_fee := ROUND((v_paid_amount * 0.10)::numeric, 0);
    v_refund_amount := GREATEST(0, v_paid_amount - v_admin_fee);
  END IF;

  IF p_new_status = 'cancelled' THEN
    PERFORM 1
    FROM public.payments p
    WHERE p.reservation_id = v_res.id
      AND p.tenant_id = v_res.tenant_id
    FOR UPDATE;

    IF v_res.status = 'waiting' AND EXISTS (
      SELECT 1
      FROM public.payments p
      WHERE p.reservation_id = v_res.id
        AND p.tenant_id = v_res.tenant_id
        AND p.status = 'proof_submitted'
    ) THEN
      RAISE EXCEPTION 'payment_proof_pending_review' USING ERRCODE = 'P0001';
    END IF;

    IF v_jwt_role <> 'service_role'
       AND v_res.booking_type = 'online'
       AND v_res.status IN ('checked_in', 'on_hold', 'cancellation_requested')
       AND EXISTS (
         SELECT 1
         FROM public.payments p
         WHERE p.reservation_id = v_res.id
           AND p.tenant_id = v_res.tenant_id
           AND p.status = 'verified'
       ) THEN
      RAISE EXCEPTION 'verified_online_requires_refund' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.payments
    SET status = 'expired'
    WHERE reservation_id = v_res.id
      AND tenant_id = v_res.tenant_id
      AND status IN ('pending', 'rejected');
  END IF;

  IF p_new_status = 'completed' THEN
    v_actual_secs := GREATEST(0, EXTRACT(EPOCH FROM (now() - COALESCE(v_res.actual_start_time, now())))::integer);
    v_actual_mins := ROUND((v_actual_secs / 60.0)::numeric, 2);
  END IF;

  UPDATE public.queue_reservations
  SET
    status = p_new_status,
    pre_refund_status = CASE
      WHEN p_new_status = 'cancellation_requested' THEN v_res.status
      ELSE pre_refund_status
    END,
    refund_status = CASE
      WHEN p_new_status = 'cancellation_requested' THEN 'requested'
      ELSE refund_status
    END,
    refund_admin_fee = CASE
      WHEN p_new_status = 'cancellation_requested' THEN v_admin_fee
      ELSE refund_admin_fee
    END,
    refund_amount = CASE
      WHEN p_new_status = 'cancellation_requested' THEN v_refund_amount
      ELSE refund_amount
    END,
    refund_note = CASE
      WHEN p_new_status = 'cancellation_requested' THEN NULL
      ELSE refund_note
    END,
    arrived_at = CASE WHEN p_new_status = 'in_service' THEN COALESCE(arrived_at, now()) ELSE arrived_at END,
    actual_start_time = CASE WHEN p_new_status = 'in_service' THEN COALESCE(actual_start_time, now()) ELSE actual_start_time END,
    actual_end_time = CASE WHEN p_new_status = 'completed' THEN now() ELSE actual_end_time END,
    actual_duration_seconds = CASE WHEN p_new_status = 'completed' THEN v_actual_secs ELSE actual_duration_seconds END,
    actual_duration = CASE WHEN p_new_status = 'completed' THEN v_actual_mins ELSE actual_duration END,
    cancellation_reason = CASE
      WHEN p_new_status IN ('cancelled', 'cancellation_requested') THEN COALESCE(v_clean_note, cancellation_reason)
      ELSE cancellation_reason
    END
  WHERE id = v_res.id;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    p_new_status,
    v_caller_uid,
    v_actor_name,
    CASE
      WHEN p_new_status = 'cancellation_requested' THEN 'Pengajuan batal & refund (potongan admin 10%): ' || COALESCE(v_clean_note, '-')
      ELSE v_clean_note
    END
  );

  IF v_res.customer_id IS NOT NULL
     AND (
       p_new_status IN ('in_service', 'on_hold', 'completed', 'cancelled', 'cancellation_requested')
       OR (v_res.status = 'on_hold' AND p_new_status = 'checked_in')
     ) THEN
    CASE
      WHEN v_res.status = 'on_hold' AND p_new_status = 'checked_in' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Kembali Aktif';
        v_notif_body := 'Giliran Anda telah dikembalikan ke daftar antrean kursi. Mohon bersiap di ruang tunggu.';
      WHEN p_new_status = 'in_service' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Giliran ' || v_res.ticket_number || ' Dimulai';
        v_notif_body := 'Layanan Anda sedang dikerjakan sekarang. Terima kasih sudah menunggu.';
      WHEN p_new_status = 'on_hold' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Ditunda Sementara';
        v_notif_body := 'Giliran Anda ditunda karena belum hadir di lokasi. Segera hubungi kasir saat tiba.';
      WHEN p_new_status = 'completed' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Layanan ' || v_res.ticket_number || ' Selesai';
        v_notif_body := 'Terima kasih telah berkunjung. Semoga puas dengan hasil cukur hari ini.';
      WHEN p_new_status = 'cancelled' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Dibatalkan';
        v_notif_body := COALESCE('Alasan: ' || v_clean_note, 'Antrean Anda telah dibatalkan oleh pihak barbershop.');
      WHEN p_new_status = 'cancellation_requested' THEN
        v_notif_category := 'refund';
        v_notif_title := 'Pengajuan Refund ' || v_res.ticket_number || ' Dibuat';
        v_notif_body := 'Barbershop sedang memproses pembatalan dan pengembalian dana (potongan admin 10%). Alasan: ' || COALESCE(v_clean_note, '-');
    END CASE;

    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body
    )
    VALUES (
      v_res.customer_id,
      v_res.tenant_id,
      v_res.id,
      v_notif_category,
      v_notif_title,
      v_notif_body
    );
  END IF;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'old_status', v_res.status,
    'new_status', p_new_status,
    'actual_duration_seconds', v_actual_secs,
    'actual_duration', v_actual_mins,
    'refund_admin_fee', v_admin_fee,
    'refund_amount', v_refund_amount
  );
END;
$$;

REVOKE ALL ON FUNCTION public.transition_queue_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transition_queue_status(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. public.get_barberman_chair_console() (STABLE, SECURITY INVOKER)
--    Strictly excludes payments, prices, commission_rate, customer_phone, qr_token.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_barberman_chair_console()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_barber record;
  v_tenant record;
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_summary jsonb;
  v_active_reservation jsonb;
  v_upcoming_queue jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.avatar_url
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'barberman'
     OR v_profile.tenant_id IS NULL
     OR NOT (SELECT private.is_tenant_staff(v_profile.tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_barberman_access' USING ERRCODE = '42501';
  END IF;

  SELECT
    b.id,
    b.tenant_id,
    b.name,
    b.chair_number,
    b.is_on_duty,
    b.is_active,
    b.is_reserve_chair,
    b.speed_val,
    b.avatar_url
  INTO v_barber
  FROM public.barbers b
  WHERE b.user_id = v_uid
    AND b.tenant_id = v_profile.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_chair_not_linked' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.id, t.name, t.is_open, t.is_active
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = v_barber.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT jsonb_build_object(
    'completed_today', COUNT(*) FILTER (WHERE q.status = 'completed')::integer,
    'actionable_queue_count', COUNT(*) FILTER (WHERE q.status IN ('checked_in', 'on_hold'))::integer,
    'waiting_checkin_count', COUNT(*) FILTER (WHERE q.status = 'waiting')::integer,
    'avg_actual_duration_min', ROUND(
      AVG(q.actual_duration) FILTER (
        WHERE q.status = 'completed'
          AND q.actual_duration IS NOT NULL
          AND q.actual_duration > 0
      )::numeric,
      1
    )
  )
  INTO v_summary
  FROM public.queue_reservations q
  WHERE q.tenant_id = v_barber.tenant_id
    AND q.barber_id = v_barber.id
    AND q.queue_date = v_today_wib;

  SELECT jsonb_build_object(
    'id', q.id,
    'ticket_number', q.ticket_number,
    'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
    'booking_type', q.booking_type,
    'is_smart_dispatch', q.is_smart_dispatch,
    'status', q.status,
    'customer_name', q.customer_name,
    'notes', q.notes,
    'service_id', q.service_id,
    'service_name', COALESCE(s.name, 'Layanan'),
    'additional_service_names', COALESCE(
      (
        SELECT jsonb_agg(NULLIF(trim(elem ->> 'name'), ''))
        FROM jsonb_array_elements(
          CASE WHEN jsonb_typeof(q.additional_services) = 'array'
               THEN q.additional_services
               ELSE '[]'::jsonb
          END
        ) AS elem
        WHERE NULLIF(trim(elem ->> 'name'), '') IS NOT NULL
      ),
      '[]'::jsonb
    ),
    'estimated_duration', q.estimated_duration,
    'fuzzy_crisp_duration', q.fuzzy_crisp_duration,
    'estimated_start_time', q.estimated_start_time,
    'arrived_at', q.arrived_at,
    'actual_start_time', q.actual_start_time,
    'actual_end_time', q.actual_end_time,
    'actual_duration_seconds', q.actual_duration_seconds,
    'actual_duration', q.actual_duration,
    'last_called_at', cl.last_called_at,
    'call_count', COALESCE(cl.call_count, 0)
  )
  INTO v_active_reservation
  FROM public.queue_reservations q
  LEFT JOIN public.services s
    ON s.id = q.service_id AND s.tenant_id = q.tenant_id
  LEFT JOIN LATERAL (
    SELECT MAX(l.created_at) AS last_called_at, COUNT(*)::integer AS call_count
    FROM public.queue_logs l
    WHERE l.tenant_id = q.tenant_id
      AND l.reservation_id = q.id
      AND l.note LIKE 'Panggilan ulang kursi%'
  ) cl ON true
  WHERE q.tenant_id = v_barber.tenant_id
    AND q.barber_id = v_barber.id
    AND q.status = 'in_service'
  ORDER BY q.actual_start_time ASC NULLS LAST, q.created_at ASC, q.id ASC
  LIMIT 1;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.status_rank ASC, sub.estimated_start_time ASC, sub.created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_upcoming_queue
  FROM (
    SELECT
      CASE q.status
        WHEN 'checked_in' THEN 0
        WHEN 'on_hold' THEN 1
        ELSE 2
      END AS status_rank,
      q.estimated_start_time,
      q.created_at,
      q.id AS res_id,
      jsonb_build_object(
        'id', q.id,
        'ticket_number', q.ticket_number,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'booking_type', q.booking_type,
        'is_smart_dispatch', q.is_smart_dispatch,
        'status', q.status,
        'customer_name', q.customer_name,
        'notes', q.notes,
        'service_id', q.service_id,
        'service_name', COALESCE(s.name, 'Layanan'),
        'additional_service_names', COALESCE(
          (
            SELECT jsonb_agg(NULLIF(trim(elem ->> 'name'), ''))
            FROM jsonb_array_elements(
              CASE WHEN jsonb_typeof(q.additional_services) = 'array'
                   THEN q.additional_services
                   ELSE '[]'::jsonb
              END
            ) AS elem
            WHERE NULLIF(trim(elem ->> 'name'), '') IS NOT NULL
          ),
          '[]'::jsonb
        ),
        'estimated_duration', q.estimated_duration,
        'fuzzy_crisp_duration', q.fuzzy_crisp_duration,
        'estimated_start_time', q.estimated_start_time,
        'arrived_at', q.arrived_at,
        'actual_start_time', q.actual_start_time,
        'actual_end_time', q.actual_end_time,
        'actual_duration_seconds', q.actual_duration_seconds,
        'actual_duration', q.actual_duration,
        'last_called_at', cl.last_called_at,
        'call_count', COALESCE(cl.call_count, 0)
      ) AS row_obj
    FROM public.queue_reservations q
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    LEFT JOIN LATERAL (
      SELECT MAX(l.created_at) AS last_called_at, COUNT(*)::integer AS call_count
      FROM public.queue_logs l
      WHERE l.tenant_id = q.tenant_id
        AND l.reservation_id = q.id
        AND l.note LIKE 'Panggilan ulang kursi%'
    ) cl ON true
    WHERE q.tenant_id = v_barber.tenant_id
      AND q.barber_id = v_barber.id
      AND q.queue_date = v_today_wib
      AND q.status IN ('checked_in', 'on_hold', 'waiting')
    ORDER BY
      CASE q.status
        WHEN 'checked_in' THEN 0
        WHEN 'on_hold' THEN 1
        ELSE 2
      END ASC,
      q.estimated_start_time ASC,
      q.created_at ASC,
      q.id ASC
    LIMIT 100
  ) sub;

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'tenant_name', v_tenant.name,
    'tenant_is_open', v_tenant.is_open,
    'tenant_is_active', v_tenant.is_active,
    'today_wib', to_char(v_today_wib, 'YYYY-MM-DD'),
    'server_now', now(),
    'barber', jsonb_build_object(
      'id', v_barber.id,
      'name', v_barber.name,
      'chair_number', v_barber.chair_number,
      'is_on_duty', v_barber.is_on_duty,
      'is_active', v_barber.is_active,
      'is_reserve_chair', v_barber.is_reserve_chair,
      'speed_val', v_barber.speed_val,
      'avatar_url', COALESCE(v_barber.avatar_url, v_profile.avatar_url)
    ),
    'summary', v_summary,
    'active_reservation', v_active_reservation,
    'upcoming_queue', v_upcoming_queue
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_barberman_chair_console() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_barberman_chair_console() TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. public.toggle_barberman_duty_status(p_is_on_duty boolean) (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.toggle_barberman_duty_status(
  p_is_on_duty boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_tenant_active boolean;
  v_barber record;
  v_updated_at timestamptz;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_is_on_duty IS NULL THEN
    RAISE EXCEPTION 'invalid_duty_status' USING ERRCODE = '22023';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'barberman'
     OR v_profile.tenant_id IS NULL
     OR NOT (SELECT private.is_tenant_staff(v_profile.tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_barberman_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active
  INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_profile.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT b.id, b.tenant_id
  INTO v_barber
  FROM public.barbers b
  WHERE b.user_id = v_uid
    AND b.tenant_id = v_profile.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_chair_not_linked' USING ERRCODE = 'P0002';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || v_barber.id::text, 0));

  SELECT b.id, b.tenant_id, b.is_active
  INTO v_barber
  FROM public.barbers b
  WHERE b.id = v_barber.id
    AND b.tenant_id = v_profile.tenant_id
    AND b.user_id = v_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_chair_not_linked' USING ERRCODE = 'P0002';
  END IF;

  IF NOT COALESCE(v_barber.is_active, false) THEN
    RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
  END IF;

  IF p_is_on_duty = false AND EXISTS (
    SELECT 1
    FROM public.queue_reservations q
    WHERE q.tenant_id = v_barber.tenant_id
      AND q.barber_id = v_barber.id
      AND q.status = 'in_service'
  ) THEN
    RAISE EXCEPTION 'barber_has_in_service_queue' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.barbers
  SET is_on_duty = p_is_on_duty
  WHERE id = v_barber.id
    AND tenant_id = v_barber.tenant_id
  RETURNING updated_at INTO v_updated_at;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_chair_not_linked' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'barber_id', v_barber.id,
    'tenant_id', v_barber.tenant_id,
    'is_on_duty', p_is_on_duty,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_barberman_duty_status(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_barberman_duty_status(boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. public.call_barberman_queue_customer(p_reservation_id uuid)
--    SECURITY DEFINER keeps notifications & queue_logs write-locked from direct INSERT.
--    Rate-limited: 60s cooldown and max 5 calls per reservation.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.call_barberman_queue_customer(
  p_reservation_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_tenant_active boolean;
  v_barber record;
  v_res public.queue_reservations%ROWTYPE;
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_call_count integer := 0;
  v_last_called_at timestamptz;
  v_actor_name text;
  v_called_at timestamptz := now();
  v_customer_notified boolean := false;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.full_name
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'barberman'
     OR v_profile.tenant_id IS NULL
     OR NOT (SELECT private.is_tenant_staff(v_profile.tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_barberman_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active
  INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_profile.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT b.id, b.tenant_id, b.name, b.chair_number, b.is_active
  INTO v_barber
  FROM public.barbers b
  WHERE b.user_id = v_uid
    AND b.tenant_id = v_profile.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_chair_not_linked' USING ERRCODE = 'P0002';
  END IF;

  IF NOT COALESCE(v_barber.is_active, false) THEN
    RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('barber_call:' || p_reservation_id::text, 0));

  SELECT *
  INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_barber.tenant_id
    AND q.barber_id = v_barber.id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.queue_date <> v_today_wib OR v_res.status NOT IN ('checked_in', 'on_hold') THEN
    RAISE EXCEPTION 'invalid_call_status' USING ERRCODE = '22023';
  END IF;

  SELECT COUNT(*)::integer, MAX(l.created_at)
  INTO v_call_count, v_last_called_at
  FROM public.queue_logs l
  WHERE l.tenant_id = v_res.tenant_id
    AND l.reservation_id = v_res.id
    AND l.note LIKE 'Panggilan ulang kursi%';

  IF v_call_count >= 5 THEN
    RAISE EXCEPTION 'call_limit_reached' USING ERRCODE = 'P0001';
  END IF;

  IF v_last_called_at IS NOT NULL AND v_last_called_at > (v_called_at - interval '60 seconds') THEN
    RAISE EXCEPTION 'call_cooldown_active' USING ERRCODE = 'P0001';
  END IF;

  v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), v_barber.name);

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note,
    created_at
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    v_res.status,
    v_uid,
    v_actor_name,
    'Panggilan ulang kursi #' || lpad(v_barber.chair_number::text, 2, '0') || ' oleh ' || v_barber.name,
    v_called_at
  );

  IF v_res.customer_id IS NOT NULL THEN
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body,
      created_at
    )
    VALUES (
      v_res.customer_id,
      v_res.tenant_id,
      v_res.id,
      'queue',
      'Giliran ' || v_res.ticket_number || ' Dipanggil',
      'Silakan menuju Kursi #' || lpad(v_barber.chair_number::text, 2, '0') || ' (' || v_barber.name || ').',
      v_called_at
    );
    v_customer_notified := true;
  END IF;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'ticket_number', v_res.ticket_number,
    'customer_notified', v_customer_notified,
    'called_at', v_called_at,
    'call_count', v_call_count + 1,
    'cooldown_seconds', 60
  );
END;
$$;

REVOKE ALL ON FUNCTION public.call_barberman_queue_customer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.call_barberman_queue_customer(uuid) TO authenticated;
