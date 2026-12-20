-- Migration 23: Harden Tahap 3.5A Barbers & Services (QA Audit 552d90b5 fixes)
-- Strictly non-destructive (CREATE OR REPLACE VIEW/FUNCTION, CREATE INDEX IF NOT EXISTS,
-- policy tightening; zero DROP TABLE / TRUNCATE).
-- Fixes: H1, H2, H3, M1, M2, M4, M6, M7, M9, M10, L1, L3.

-- ---------------------------------------------------------------------------
-- 1. L1: Composite index for tenant-scoped service usage lookup
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_queue_tenant_service
  ON public.queue_reservations (tenant_id, service_id);

-- ---------------------------------------------------------------------------
-- 2. H1: Keep active tickets visible on v_active_queue_board even if barber
--    is deactivated or service is archived; allow customers to read archived
--    services referenced by their own reservations (no recursion with queues_select).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_active_queue_board
WITH (security_invoker = true) AS
SELECT
  q.id,
  q.tenant_id,
  t.slug AS tenant_slug,
  t.name AS tenant_name,
  q.queue_date,
  q.ticket_number,
  q.customer_name,
  q.booking_type,
  q.is_smart_dispatch,
  q.status,
  q.barber_id,
  COALESCE(b.name, 'Kapster') AS barber_name,
  b.chair_number,
  q.service_id,
  COALESCE(s.name, 'Layanan') AS service_name,
  q.charged_price,
  q.estimated_duration,
  q.fuzzy_crisp_duration,
  q.estimated_start_time,
  q.arrived_at,
  q.actual_start_time,
  q.expires_at,
  p.status AS payment_status,
  p.amount AS expected_amount,
  p.unique_code,
  q.customer_id
FROM public.queue_reservations q
JOIN public.tenants t ON t.id = q.tenant_id
LEFT JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
LEFT JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
LEFT JOIN LATERAL (
  SELECT py.status, py.amount, py.unique_code
  FROM public.payments py
  WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
  ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
  LIMIT 1
) p ON true
WHERE q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested');

REVOKE ALL ON public.v_active_queue_board FROM PUBLIC, anon;
GRANT SELECT ON public.v_active_queue_board TO authenticated;

DROP POLICY IF EXISTS services_auth_read ON public.services;
CREATE POLICY services_auth_read ON public.services
  FOR SELECT TO authenticated
  USING (
    (
      is_active = true
      AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = services.tenant_id AND t.is_active = true)
    )
    OR (SELECT private.is_tenant_staff(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.service_id = services.id
        AND q.tenant_id = services.tenant_id
        AND q.customer_id = (SELECT auth.uid())
    )
  );

-- ---------------------------------------------------------------------------
-- 3. M2: Tighten storage_public_media_{insert,update,delete} (active tenant +
--    top-level JWT suspension check on avatars/ branch)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS storage_public_media_insert ON storage.objects;
CREATE POLICY storage_public_media_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (SELECT private.is_not_suspended())
        AND (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
        AND (
          (SELECT private.is_super_admin())
          OR EXISTS (
            SELECT 1 FROM public.tenants t
            WHERE t.id = ((storage.foldername(name))[1])::uuid
              AND t.is_active = true
          )
        )
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_update ON storage.objects;
CREATE POLICY storage_public_media_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (SELECT private.is_not_suspended())
        AND (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
        AND (
          (SELECT private.is_super_admin())
          OR EXISTS (
            SELECT 1 FROM public.tenants t
            WHERE t.id = ((storage.foldername(name))[1])::uuid
              AND t.is_active = true
          )
        )
      )
    )
  )
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (SELECT private.is_not_suspended())
        AND (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
        AND (
          (SELECT private.is_super_admin())
          OR EXISTS (
            SELECT 1 FROM public.tenants t
            WHERE t.id = ((storage.foldername(name))[1])::uuid
              AND t.is_active = true
          )
        )
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_delete ON storage.objects;
CREATE POLICY storage_public_media_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (SELECT private.is_not_suspended())
        AND (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
        AND (
          (SELECT private.is_super_admin())
          OR EXISTS (
            SELECT 1 FROM public.tenants t
            WHERE t.id = ((storage.foldername(name))[1])::uuid
              AND t.is_active = true
          )
        )
      )
    )
  );

-- ---------------------------------------------------------------------------
-- 4. M1 helper: resolve caller live admin profile before resource lookup
--    (prevents cross-tenant UUID existence oracle)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.get_live_admin_scope()
RETURNS TABLE(role text, tenant_id uuid)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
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

  IF v_profile.role NOT IN ('super_admin', 'admin_owner')
     OR (v_profile.role = 'admin_owner' AND v_profile.tenant_id IS NULL) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF (SELECT private.jwt_role()) NOT IN ('super_admin', 'admin_owner') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY SELECT v_profile.role, v_profile.tenant_id;
END;
$$;

REVOKE ALL ON FUNCTION private.get_live_admin_scope() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.get_live_admin_scope() TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. H3 & M6: Harden guard_barber_self_update & guard_barber_integrity
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_barber_self_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_jwt_role text;
  v_live_role text;
BEGIN
  v_jwt_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', '');
  SELECT pr.role INTO v_live_role
  FROM public.profiles pr
  WHERE pr.id = (SELECT auth.uid());

  IF current_user = 'authenticated'
     AND (v_jwt_role = 'barberman' OR COALESCE(v_live_role, '') = 'barberman') THEN
    IF NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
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
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_barber_self_update() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_barber_integrity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_day text;
  v_clean_days text[] := ARRAY[]::text[];
  v_norm text;
BEGIN
  -- Avatar URL check: valid HTTPS URL with host and no whitespace/Base64/javascript:
  IF NEW.avatar_url IS NOT NULL THEN
    NEW.avatar_url := NULLIF(trim(NEW.avatar_url), '');
    IF NEW.avatar_url IS NOT NULL THEN
      IF char_length(NEW.avatar_url) > 1000
         OR NEW.avatar_url !~* '^https://[^\s/$.?#][^\s]*$' THEN
        RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  -- Weekly off days normalization & validation
  IF NEW.weekly_off_days IS NULL THEN
    NEW.weekly_off_days := ARRAY[]::text[];
  ELSE
    FOREACH v_day IN ARRAY NEW.weekly_off_days LOOP
      v_norm := lower(trim(COALESCE(v_day, '')));
      IF v_norm NOT IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday') THEN
        RAISE EXCEPTION 'invalid_weekday' USING ERRCODE = '22023';
      END IF;
      IF NOT (v_norm = ANY(v_clean_days)) THEN
        v_clean_days := array_append(v_clean_days, v_norm);
      END IF;
    END LOOP;
    NEW.weekly_off_days := v_clean_days;
  END IF;

  IF NEW.is_active = false THEN
    NEW.is_on_duty := false;
  END IF;

  -- Verify linked user_id belongs to same tenant with active barberman role.
  IF NEW.user_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.user_id IS DISTINCT FROM OLD.user_id) THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = NEW.user_id
        AND p.role = 'barberman'
        AND p.tenant_id = NEW.tenant_id
        AND p.is_suspended = false
    ) THEN
      RAISE EXCEPTION 'invalid_barber_user_link' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- H3: Serialize with transition_queue_status('in_service') on the exact same chair lock.
  IF TG_OP = 'UPDATE'
     AND ((OLD.is_active = true AND NEW.is_active = false)
          OR (OLD.is_on_duty = true AND NEW.is_on_duty = false)) THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || NEW.id::text, 0));
    IF EXISTS (
      SELECT 1
      FROM public.queue_reservations q
      WHERE q.tenant_id = NEW.tenant_id
        AND q.barber_id = NEW.id
        AND q.status = 'in_service'
    ) THEN
      RAISE EXCEPTION 'barber_has_active_service' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_barber_integrity() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. H3: Ensure transition_queue_status rejects starting in_service on inactive barber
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
  v_is_own_barber boolean := false;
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

  IF p_new_status = 'in_service' THEN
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
    SELECT EXISTS (
      SELECT 1 FROM public.barbers b
      WHERE b.id = v_res.barber_id
        AND b.tenant_id = v_res.tenant_id
        AND b.user_id = v_caller_uid
    ) INTO v_is_own_barber;

    IF NOT v_is_own_barber OR p_new_status NOT IN ('in_service', 'completed', 'on_hold') THEN
      RAISE EXCEPTION 'Barberman may only start, hold, or finish their own chair queue'
        USING ERRCODE = '42501';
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

  IF p_new_status = 'in_service' THEN
    IF v_res.queue_date > v_today_wib THEN
      RAISE EXCEPTION 'cannot_start_future_reservation' USING ERRCODE = '22023';
    END IF;

    -- H3: Ensure barber chair is still active under the same chair lock.
    IF NOT EXISTS (
      SELECT 1 FROM public.barbers b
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
     AND p_new_status IN ('in_service', 'on_hold', 'completed', 'cancelled', 'cancellation_requested') THEN
    CASE p_new_status
      WHEN 'in_service' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Giliran ' || v_res.ticket_number || ' Dimulai';
        v_notif_body := 'Layanan Anda sedang dikerjakan sekarang. Terima kasih sudah menunggu.';
      WHEN 'on_hold' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Ditunda Sementara';
        v_notif_body := 'Giliran Anda ditunda karena belum hadir di lokasi. Segera hubungi kasir saat tiba.';
      WHEN 'completed' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Layanan ' || v_res.ticket_number || ' Selesai';
        v_notif_body := 'Terima kasih telah berkunjung. Semoga puas dengan hasil cukur hari ini.';
      WHEN 'cancelled' THEN
        v_notif_category := 'queue';
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Dibatalkan';
        v_notif_body := COALESCE('Alasan: ' || v_clean_note, 'Antrean Anda telah dibatalkan oleh pihak barbershop.');
      WHEN 'cancellation_requested' THEN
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
-- 7. H2, M10, L1: Harden get_partner_barbers_board
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_barbers_board(
  p_tenant_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_today_wib date;
  v_month_start date;
  v_rolling_start date;
  v_tenant_is_active boolean;
  v_barbers jsonb;
  v_services jsonb;
  v_staff_profiles jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month_start := date_trunc('month', v_today_wib::timestamp)::date;
  v_rolling_start := v_today_wib - 90;

  SELECT t.is_active INTO v_tenant_is_active
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  SELECT COALESCE(jsonb_agg(row_json ORDER BY is_active DESC, is_reserve_chair ASC, chair_number ASC), '[]'::jsonb)
  INTO v_barbers
  FROM (
    SELECT
      b.is_active,
      b.is_reserve_chair,
      b.chair_number,
      jsonb_build_object(
        'id', b.id,
        'tenant_id', b.tenant_id,
        'user_id', b.user_id,
        'name', b.name,
        'avatar_url', b.avatar_url,
        'age', b.age,
        'chair_number', b.chair_number,
        'speed_val', b.speed_val,
        'is_on_duty', b.is_on_duty,
        'is_reserve_chair', b.is_reserve_chair,
        'is_active', b.is_active,
        'weekly_off_days', to_jsonb(b.weekly_off_days),
        'annual_leave_quota', b.annual_leave_quota,
        'commission_rate', b.commission_rate,
        'updated_at', b.updated_at,
        'monthly_completed_cuts', COALESCE(stats.monthly_completed_cuts, 0),
        'avg_actual_duration_min', stats.avg_actual_duration_min,
        'active_queue_count', COALESCE(stats.active_queue_count, 0),
        'in_service_count', COALESCE(stats.in_service_count, 0),
        'upcoming_off_dates', COALESCE(offs.items, '[]'::jsonb),
        'future_booked_dates', COALESCE(bkd.items, '[]'::jsonb),
        'price_overrides', COALESCE(ovr.items, '[]'::jsonb)
      ) AS row_json
    FROM public.barbers b
    LEFT JOIN LATERAL (
      SELECT
        COUNT(*) FILTER (
          WHERE q.status = 'completed'
            AND q.queue_date >= v_month_start
            AND q.queue_date <= v_today_wib
        )::integer AS monthly_completed_cuts,
        ROUND(
          AVG(q.actual_duration) FILTER (
            WHERE q.status = 'completed'
              AND q.queue_date >= v_rolling_start
              AND q.actual_duration IS NOT NULL
              AND q.actual_duration > 0
          )::numeric,
          1
        ) AS avg_actual_duration_min,
        COUNT(*) FILTER (
          WHERE q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested')
        )::integer AS active_queue_count,
        COUNT(*) FILTER (WHERE q.status = 'in_service')::integer AS in_service_count
      FROM public.queue_reservations q
      WHERE q.tenant_id = p_tenant_id
        AND q.barber_id = b.id
    ) stats ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', bo.id,
          'off_date', bo.off_date::text,
          'reason', bo.reason
        ) ORDER BY bo.off_date ASC
      ) AS items
      FROM public.barber_off_dates bo
      WHERE bo.tenant_id = p_tenant_id
        AND bo.barber_id = b.id
        AND bo.off_date >= v_today_wib
    ) offs ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'queue_date', fd.queue_date::text,
          'count', fd.cnt
        ) ORDER BY fd.queue_date ASC
      ) AS items
      FROM (
        SELECT q.queue_date, COUNT(*)::integer AS cnt
        FROM public.queue_reservations q
        WHERE q.tenant_id = p_tenant_id
          AND q.barber_id = b.id
          AND q.queue_date >= v_today_wib
          AND q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested')
        GROUP BY q.queue_date
      ) fd
    ) bkd ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', bsp.id,
          'service_id', bsp.service_id,
          'service_name', s.name,
          'base_price', s.price,
          'price', bsp.price,
          'service_is_active', s.is_active
        ) ORDER BY s.is_active DESC, s.sort_order ASC, s.name ASC
      ) AS items
      FROM public.barber_service_prices bsp
      JOIN public.services s
        ON s.id = bsp.service_id
       AND s.tenant_id = bsp.tenant_id
      WHERE bsp.tenant_id = p_tenant_id
        AND bsp.barber_id = b.id
    ) ovr ON true
    WHERE b.tenant_id = p_tenant_id
  ) sub;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', s.id,
      'name', s.name,
      'service_group', s.service_group,
      'price', s.price,
      'is_active', s.is_active,
      'sort_order', s.sort_order
    ) ORDER BY s.sort_order ASC, s.name ASC
  ), '[]'::jsonb)
  INTO v_services
  FROM public.services s
  WHERE s.tenant_id = p_tenant_id
    AND s.is_active = true;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', pr.id,
      'full_name', pr.full_name,
      'email', pr.email,
      'is_suspended', pr.is_suspended
    ) ORDER BY pr.full_name ASC
  ), '[]'::jsonb)
  INTO v_staff_profiles
  FROM public.profiles pr
  WHERE pr.tenant_id = p_tenant_id
    AND pr.role = 'barberman';

  RETURN jsonb_build_object(
    'today_wib', v_today_wib::text,
    'tenant_is_active', COALESCE(v_tenant_is_active, false),
    'barbers', v_barbers,
    'services', v_services,
    'staff_profiles', v_staff_profiles
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_barbers_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_barbers_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. M6, M7, M9: Harden upsert_partner_barber
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_partner_barber(
  p_tenant_id uuid,
  p_barber_id uuid,
  p_name text,
  p_chair_number integer,
  p_speed_val numeric,
  p_age integer,
  p_is_reserve_chair boolean,
  p_annual_leave_quota integer,
  p_commission_rate numeric,
  p_avatar_url text,
  p_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_clean_name text;
  v_clean_avatar text;
  v_quota integer;
  v_is_reserve boolean;
  v_id uuid;
  v_constraint text;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

  v_clean_name := private.sanitize_note(p_name);
  IF v_clean_name IS NULL OR char_length(v_clean_name) > 100 THEN
    RAISE EXCEPTION 'invalid_barber_name' USING ERRCODE = '22023';
  END IF;

  IF p_chair_number IS NULL OR p_chair_number < 1 OR p_chair_number > 50 THEN
    RAISE EXCEPTION 'invalid_chair_number' USING ERRCODE = '22023';
  END IF;

  IF p_speed_val IS NULL OR p_speed_val < 15.0 OR p_speed_val > 45.0 THEN
    RAISE EXCEPTION 'invalid_speed_val' USING ERRCODE = '22023';
  END IF;

  IF p_age IS NOT NULL AND (p_age < 15 OR p_age > 85) THEN
    RAISE EXCEPTION 'invalid_age' USING ERRCODE = '22023';
  END IF;

  v_quota := COALESCE(p_annual_leave_quota, 12);
  IF v_quota < 0 OR v_quota > 365 THEN
    RAISE EXCEPTION 'invalid_leave_quota' USING ERRCODE = '22023';
  END IF;

  IF p_commission_rate IS NOT NULL AND (p_commission_rate < 0 OR p_commission_rate > 100) THEN
    RAISE EXCEPTION 'invalid_commission_rate' USING ERRCODE = '22023';
  END IF;

  v_clean_avatar := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
  IF v_clean_avatar IS NOT NULL
     AND (char_length(v_clean_avatar) > 1000 OR v_clean_avatar !~* '^https://[^\s/$.?#][^\s]*$') THEN
    RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
  END IF;

  v_is_reserve := COALESCE(p_is_reserve_chair, false);

  BEGIN
    IF p_barber_id IS NULL THEN
      INSERT INTO public.barbers (
        tenant_id,
        user_id,
        name,
        avatar_url,
        age,
        chair_number,
        speed_val,
        is_on_duty,
        is_reserve_chair,
        is_active,
        annual_leave_quota,
        commission_rate
      )
      VALUES (
        p_tenant_id,
        p_user_id,
        v_clean_name,
        v_clean_avatar,
        p_age,
        p_chair_number,
        round(p_speed_val::numeric, 1),
        NOT v_is_reserve,
        v_is_reserve,
        true,
        v_quota,
        CASE WHEN p_commission_rate IS NULL THEN NULL ELSE round(p_commission_rate::numeric, 2) END
      )
      RETURNING id INTO v_id;
    ELSE
      UPDATE public.barbers
      SET
        user_id = p_user_id,
        name = v_clean_name,
        avatar_url = v_clean_avatar,
        age = p_age,
        chair_number = p_chair_number,
        speed_val = round(p_speed_val::numeric, 1),
        is_reserve_chair = v_is_reserve,
        annual_leave_quota = v_quota,
        commission_rate = CASE WHEN p_commission_rate IS NULL THEN NULL ELSE round(p_commission_rate::numeric, 2) END
      WHERE id = p_barber_id
        AND tenant_id = p_tenant_id
      RETURNING id INTO v_id;

      IF v_id IS NULL THEN
        RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
      END IF;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'uq_barbers_tenant_chair' THEN
      RAISE EXCEPTION 'chair_number_taken' USING ERRCODE = '23505';
    ELSIF v_constraint = 'barbers_user_id_key' THEN
      RAISE EXCEPTION 'barber_user_already_linked' USING ERRCODE = '23505';
    ELSE
      RAISE;
    END IF;
  END;

  RETURN jsonb_build_object(
    'id', v_id,
    'tenant_id', p_tenant_id,
    'chair_number', p_chair_number
  );
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_partner_barber(uuid, uuid, text, integer, numeric, integer, boolean, integer, numeric, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_partner_barber(uuid, uuid, text, integer, numeric, integer, boolean, integer, numeric, text, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. H1, H3, M1: Harden set_partner_barber_active
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_partner_barber_active(
  p_barber_id uuid,
  p_is_active boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_active_queue_count integer := 0;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_barber_id IS NULL OR p_is_active IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id
    AND (v_scope.role = 'super_admin' OR b.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));
  PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || p_barber_id::text, 0));

  UPDATE public.barbers
  SET
    is_active = p_is_active,
    is_on_duty = CASE WHEN p_is_active THEN is_on_duty ELSE false END
  WHERE id = p_barber_id
    AND tenant_id = v_tenant_id;

  SELECT COUNT(*)::integer INTO v_active_queue_count
  FROM public.queue_reservations q
  WHERE q.tenant_id = v_tenant_id
    AND q.barber_id = p_barber_id
    AND q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested');

  RETURN jsonb_build_object(
    'id', p_barber_id,
    'tenant_id', v_tenant_id,
    'is_active', p_is_active,
    'active_queue_count', v_active_queue_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_partner_barber_active(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_partner_barber_active(uuid, boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. H3 & L3: Harden bulk_set_barbers_duty (sorted per-chair locks + max size)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.bulk_set_barbers_duty(
  p_tenant_id uuid,
  p_is_on_duty boolean,
  p_barber_ids uuid[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_updated_ids uuid[] := ARRAY[]::uuid[];
  v_skipped integer := 0;
  v_lock_barber_id uuid;
BEGIN
  IF p_is_on_duty IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF p_barber_ids IS NOT NULL AND COALESCE(array_length(p_barber_ids, 1), 0) > 100 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

  -- Acquire chair locks in deterministic UUID order to prevent deadlocks with transition_queue_status.
  IF p_is_on_duty = false THEN
    FOR v_lock_barber_id IN
      SELECT b.id
      FROM public.barbers b
      WHERE b.tenant_id = p_tenant_id
        AND b.is_active = true
        AND (
          (p_barber_ids IS NULL AND b.is_reserve_chair = false AND b.is_on_duty = true)
          OR (p_barber_ids IS NOT NULL AND b.id = ANY(p_barber_ids))
        )
      ORDER BY b.id ASC
    LOOP
      PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || v_lock_barber_id::text, 0));
    END LOOP;
  END IF;

  IF p_barber_ids IS NULL THEN
    IF p_is_on_duty = false THEN
      SELECT COUNT(*)::integer INTO v_skipped
      FROM public.barbers b
      WHERE b.tenant_id = p_tenant_id
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND b.is_on_duty = true
        AND EXISTS (
          SELECT 1 FROM public.queue_reservations q
          WHERE q.tenant_id = p_tenant_id
            AND q.barber_id = b.id
            AND q.status = 'in_service'
        );

      WITH updated AS (
        UPDATE public.barbers b
        SET is_on_duty = false
        WHERE b.tenant_id = p_tenant_id
          AND b.is_active = true
          AND b.is_reserve_chair = false
          AND b.is_on_duty = true
          AND NOT EXISTS (
            SELECT 1 FROM public.queue_reservations q
            WHERE q.tenant_id = p_tenant_id
              AND q.barber_id = b.id
              AND q.status = 'in_service'
          )
        RETURNING b.id
      )
      SELECT COALESCE(array_agg(id ORDER BY id ASC), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
    ELSE
      WITH updated AS (
        UPDATE public.barbers b
        SET is_on_duty = true
        WHERE b.tenant_id = p_tenant_id
          AND b.is_active = true
          AND b.is_reserve_chair = false
          AND b.is_on_duty = false
        RETURNING b.id
      )
      SELECT COALESCE(array_agg(id ORDER BY id ASC), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
    END IF;
  ELSE
    IF COALESCE(array_length(p_barber_ids, 1), 0) = 0 THEN
      RETURN jsonb_build_object(
        'updated_ids', '[]'::jsonb,
        'updated_count', 0,
        'skipped_in_service_count', 0
      );
    END IF;

    IF p_is_on_duty = false AND EXISTS (
      SELECT 1
      FROM public.barbers b
      JOIN public.queue_reservations q
        ON q.tenant_id = b.tenant_id
       AND q.barber_id = b.id
      WHERE b.tenant_id = p_tenant_id
        AND b.id = ANY(p_barber_ids)
        AND b.is_active = true
        AND q.status = 'in_service'
    ) THEN
      RAISE EXCEPTION 'barber_has_active_service' USING ERRCODE = 'P0001';
    END IF;

    WITH updated AS (
      UPDATE public.barbers b
      SET is_on_duty = p_is_on_duty
      WHERE b.tenant_id = p_tenant_id
        AND b.id = ANY(p_barber_ids)
        AND b.is_active = true
        AND b.is_on_duty IS DISTINCT FROM p_is_on_duty
      RETURNING b.id
    )
    SELECT COALESCE(array_agg(id ORDER BY id ASC), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
  END IF;

  RETURN jsonb_build_object(
    'updated_ids', to_jsonb(v_updated_ids),
    'updated_count', COALESCE(array_length(v_updated_ids, 1), 0),
    'skipped_in_service_count', v_skipped
  );
END;
$$;

REVOKE ALL ON FUNCTION public.bulk_set_barbers_duty(uuid, boolean, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bulk_set_barbers_duty(uuid, boolean, uuid[]) TO authenticated;

-- ---------------------------------------------------------------------------
-- 11. M1 & M7: Harden set_barber_schedule
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_barber_schedule(
  p_barber_id uuid,
  p_weekly_off_days text[],
  p_off_dates jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_today_wib date;
  v_payload jsonb;
  v_elem jsonb;
  v_raw_date text;
  v_parsed_date date;
  v_reason text;
  v_seen_dates date[] := ARRAY[]::date[];
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_barber_id IS NULL THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id
    AND (v_scope.role = 'super_admin' OR b.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_payload := COALESCE(p_off_dates, '[]'::jsonb);

  IF jsonb_typeof(v_payload) <> 'array' OR jsonb_array_length(v_payload) > 120 THEN
    RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
  END IF;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    IF jsonb_typeof(v_elem) <> 'object' THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    v_raw_date := trim(COALESCE(v_elem ->> 'off_date', ''));
    IF v_raw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    BEGIN
      v_parsed_date := v_raw_date::date;
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END;
    IF v_parsed_date < v_today_wib OR v_parsed_date = ANY(v_seen_dates) THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    v_seen_dates := array_append(v_seen_dates, v_parsed_date);
  END LOOP;

  UPDATE public.barbers
  SET weekly_off_days = COALESCE(p_weekly_off_days, ARRAY[]::text[])
  WHERE id = p_barber_id
    AND tenant_id = v_tenant_id;

  DELETE FROM public.barber_off_dates bo
  WHERE bo.tenant_id = v_tenant_id
    AND bo.barber_id = p_barber_id
    AND bo.off_date >= v_today_wib
    AND NOT (bo.off_date = ANY(v_seen_dates));

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    v_parsed_date := (trim(v_elem ->> 'off_date'))::date;
    v_reason := left(private.sanitize_note(v_elem ->> 'reason'), 120);
    INSERT INTO public.barber_off_dates (tenant_id, barber_id, off_date, reason)
    VALUES (v_tenant_id, p_barber_id, v_parsed_date, v_reason)
    ON CONFLICT (barber_id, off_date) DO UPDATE
      SET reason = EXCLUDED.reason;
  END LOOP;

  RETURN jsonb_build_object(
    'barber_id', p_barber_id,
    'tenant_id', v_tenant_id,
    'off_dates_count', COALESCE(array_length(v_seen_dates, 1), 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_barber_schedule(uuid, text[], jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_barber_schedule(uuid, text[], jsonb) TO authenticated;

-- ---------------------------------------------------------------------------
-- 12. H2 & M1: Harden set_barber_price_overrides (preserve archived service overrides)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_barber_price_overrides(
  p_barber_id uuid,
  p_overrides jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_payload jsonb;
  v_elem jsonb;
  v_raw_sid text;
  v_sid uuid;
  v_raw_price text;
  v_price numeric(12, 2);
  v_seen_sids uuid[] := ARRAY[]::uuid[];
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_barber_id IS NULL THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id
    AND (v_scope.role = 'super_admin' OR b.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));

  v_payload := COALESCE(p_overrides, '[]'::jsonb);
  IF jsonb_typeof(v_payload) <> 'array' OR jsonb_array_length(v_payload) > 100 THEN
    RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
  END IF;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    IF jsonb_typeof(v_elem) <> 'object' THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_raw_sid := trim(COALESCE(v_elem ->> 'service_id', ''));
    IF v_raw_sid !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
    v_sid := v_raw_sid::uuid;
    IF v_sid = ANY(v_seen_sids) THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.services s
      WHERE s.id = v_sid AND s.tenant_id = v_tenant_id
    ) THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
    v_raw_price := trim(COALESCE(v_elem ->> 'price', ''));
    IF v_raw_price !~ '^\d+(\.\d{1,2})?$' THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_price := v_raw_price::numeric(12, 2);
    IF v_price < 0 OR v_price > 10000000 THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_seen_sids := array_append(v_seen_sids, v_sid);
  END LOOP;

  -- H2: Only remove omitted overrides for ACTIVE services so archived service overrides persist.
  DELETE FROM public.barber_service_prices bsp
  USING public.services s
  WHERE bsp.tenant_id = v_tenant_id
    AND bsp.barber_id = p_barber_id
    AND s.id = bsp.service_id
    AND s.tenant_id = bsp.tenant_id
    AND s.is_active = true
    AND NOT (bsp.service_id = ANY(v_seen_sids));

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    v_sid := (trim(v_elem ->> 'service_id'))::uuid;
    v_price := round((trim(v_elem ->> 'price'))::numeric, 2);
    INSERT INTO public.barber_service_prices (tenant_id, barber_id, service_id, price)
    VALUES (v_tenant_id, p_barber_id, v_sid, v_price)
    ON CONFLICT (tenant_id, barber_id, service_id) DO UPDATE
      SET price = EXCLUDED.price;
  END LOOP;

  RETURN jsonb_build_object(
    'barber_id', p_barber_id,
    'tenant_id', v_tenant_id,
    'override_count', (
      SELECT COUNT(*)::integer FROM public.barber_service_prices bsp
      WHERE bsp.tenant_id = v_tenant_id AND bsp.barber_id = p_barber_id
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_barber_price_overrides(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_barber_price_overrides(uuid, jsonb) TO authenticated;

-- ---------------------------------------------------------------------------
-- 13. M4 & M7: Harden upsert_partner_service (Fuzzy class/score alignment + sanitize_note)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_partner_service(
  p_tenant_id uuid,
  p_service_id uuid,
  p_service_group text,
  p_name text,
  p_description text,
  p_price numeric,
  p_price_max numeric,
  p_is_starting_price boolean,
  p_complexity_score numeric,
  p_complexity_class text,
  p_base_duration_min integer,
  p_sort_order integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_group text;
  v_name text;
  v_desc text;
  v_score numeric(3, 1);
  v_class text;
  v_expected_class text;
  v_sort integer;
  v_id uuid;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_services:' || p_tenant_id::text));

  v_name := private.sanitize_note(p_name);
  IF v_name IS NULL OR char_length(v_name) > 120 THEN
    RAISE EXCEPTION 'invalid_service_name' USING ERRCODE = '22023';
  END IF;

  v_group := private.sanitize_note(p_service_group);
  IF v_group IS NULL OR char_length(v_group) > 60 THEN
    RAISE EXCEPTION 'invalid_service_group' USING ERRCODE = '22023';
  END IF;

  v_desc := left(private.sanitize_note(p_description), 300);

  IF p_price IS NULL OR p_price < 0 OR p_price > 10000000 THEN
    RAISE EXCEPTION 'invalid_price' USING ERRCODE = '22023';
  END IF;

  IF p_price_max IS NOT NULL AND (p_price_max < p_price OR p_price_max > 10000000) THEN
    RAISE EXCEPTION 'invalid_price_max' USING ERRCODE = '22023';
  END IF;

  IF p_complexity_score IS NULL OR p_complexity_score < 1.0 OR p_complexity_score > 10.0 THEN
    RAISE EXCEPTION 'invalid_complexity' USING ERRCODE = '22023';
  END IF;

  v_score := round(p_complexity_score::numeric, 1);
  v_expected_class := CASE
    WHEN v_score <= 3.5 THEN 'ringan'
    WHEN v_score <= 6.5 THEN 'sedang'
    ELSE 'rumit'
  END;

  v_class := lower(trim(COALESCE(p_complexity_class, '')));
  IF v_class NOT IN ('ringan', 'sedang', 'rumit') OR v_class <> v_expected_class THEN
    RAISE EXCEPTION 'invalid_complexity' USING ERRCODE = '22023';
  END IF;

  IF p_base_duration_min IS NULL OR p_base_duration_min < 5 OR p_base_duration_min > 300 THEN
    RAISE EXCEPTION 'invalid_duration' USING ERRCODE = '22023';
  END IF;

  v_sort := COALESCE(p_sort_order, 0);
  IF v_sort < 0 OR v_sort > 9999 THEN
    RAISE EXCEPTION 'invalid_sort_order' USING ERRCODE = '22023';
  END IF;

  IF p_service_id IS NULL THEN
    INSERT INTO public.services (
      tenant_id,
      service_group,
      name,
      description,
      price,
      price_max,
      is_starting_price,
      complexity_score,
      complexity_class,
      base_duration_min,
      is_active,
      sort_order
    )
    VALUES (
      p_tenant_id,
      v_group,
      v_name,
      v_desc,
      round(p_price::numeric, 2),
      CASE WHEN p_price_max IS NULL THEN NULL ELSE round(p_price_max::numeric, 2) END,
      COALESCE(p_is_starting_price, false),
      v_score,
      v_class,
      p_base_duration_min,
      true,
      v_sort
    )
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.services
    SET
      service_group = v_group,
      name = v_name,
      description = v_desc,
      price = round(p_price::numeric, 2),
      price_max = CASE WHEN p_price_max IS NULL THEN NULL ELSE round(p_price_max::numeric, 2) END,
      is_starting_price = COALESCE(p_is_starting_price, false),
      complexity_score = v_score,
      complexity_class = v_class,
      base_duration_min = p_base_duration_min,
      sort_order = v_sort
    WHERE id = p_service_id
      AND tenant_id = p_tenant_id
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'id', v_id,
    'tenant_id', p_tenant_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_partner_service(uuid, uuid, text, text, text, numeric, numeric, boolean, numeric, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_partner_service(uuid, uuid, text, text, text, numeric, numeric, boolean, numeric, text, integer, integer) TO authenticated;

-- ---------------------------------------------------------------------------
-- 14. H1 & M1: Harden set_partner_service_active
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_partner_service_active(
  p_service_id uuid,
  p_is_active boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_other_active integer;
  v_active_queue_count integer := 0;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_service_id IS NULL OR p_is_active IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  SELECT s.tenant_id INTO v_tenant_id
  FROM public.services s
  WHERE s.id = p_service_id
    AND (v_scope.role = 'super_admin' OR s.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_services:' || v_tenant_id::text));

  IF p_is_active = false THEN
    SELECT COUNT(*)::integer INTO v_other_active
    FROM public.services s
    WHERE s.tenant_id = v_tenant_id
      AND s.is_active = true
      AND s.id <> p_service_id;

    IF v_other_active = 0 THEN
      RAISE EXCEPTION 'cannot_archive_last_service' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  UPDATE public.services
  SET is_active = p_is_active
  WHERE id = p_service_id
    AND tenant_id = v_tenant_id;

  SELECT COUNT(*)::integer INTO v_active_queue_count
  FROM public.queue_reservations q
  WHERE q.tenant_id = v_tenant_id
    AND q.service_id = p_service_id
    AND q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested');

  RETURN jsonb_build_object(
    'id', p_service_id,
    'tenant_id', v_tenant_id,
    'is_active', p_is_active,
    'active_queue_count', v_active_queue_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_partner_service_active(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_partner_service_active(uuid, boolean) TO authenticated;
