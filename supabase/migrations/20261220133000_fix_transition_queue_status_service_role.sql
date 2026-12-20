-- Migration 35: Fix unassigned record v_profile in public.transition_queue_status
-- when executed by service_role (caught by local pgTAP suites 03 & 05).
-- Strictly non-destructive (CREATE OR REPLACE FUNCTION, exact 3-arg signature).
-- Advisor baseline remains strictly 0 ERROR, 18 WARN.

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
  v_actor_role text;
  v_actor_tenant_id uuid;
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

    v_actor_role := v_profile.role;
    v_actor_tenant_id := v_profile.tenant_id;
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

  -- Typed scalars avoid PL/pgSQL unassigned-record errors when v_jwt_role = 'service_role'.
  SELECT q.tenant_id, q.barber_id
  INTO v_lookup_tenant_id, v_lookup_barber_id
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND (
      v_jwt_role = 'service_role'
      OR v_actor_role = 'super_admin'
      OR q.tenant_id = v_actor_tenant_id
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
     OR (v_jwt_role <> 'service_role' AND v_actor_role = 'barberman') THEN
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

  -- M6: Guard against TOCTOU barber reassignment between unlocked lookup and FOR UPDATE.
  IF v_res.barber_id IS DISTINCT FROM v_lookup_barber_id THEN
    RAISE EXCEPTION 'reservation_barber_changed' USING ERRCODE = '40001';
  END IF;

  IF v_jwt_role <> 'service_role' AND v_actor_role = 'barberman' THEN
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

    -- H1: Restore unconditional active-barber guard for ALL callers (including cashier/admin/service_role).
    IF NOT EXISTS (
      SELECT 1
      FROM public.barbers b
      WHERE b.id = v_res.barber_id
        AND b.tenant_id = v_res.tenant_id
        AND b.is_active = true
    ) THEN
      RAISE EXCEPTION 'barber_inactive' USING ERRCODE = 'P0001';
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
