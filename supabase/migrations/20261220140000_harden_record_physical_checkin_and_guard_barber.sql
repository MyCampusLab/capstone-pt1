-- Migration 36: Eliminate unassigned record v_profile hazards in
-- public.record_physical_checkin (service_role path) and private.guard_barber_self_update.
-- Strictly non-destructive (CREATE OR REPLACE FUNCTION, exact existing signatures).
-- Advisor baseline remains strictly 0 ERROR, 18 WARN.

-- ---------------------------------------------------------------------------
-- 1. public.record_physical_checkin: typed scalars instead of v_profile record
--    outside the IF v_jwt_role <> 'service_role' block.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_physical_checkin(p_qr_token text)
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
  v_clean_token text := trim(COALESCE(p_qr_token, ''));
  v_lookup_id uuid;
  v_lookup_tenant_id uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_tenant_active boolean;
  v_old_status text;
  v_already_checked_in boolean := false;
  v_actor_name text := 'cashier';
  v_barber_name text;
  v_chair_number integer;
  v_service_name text;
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

    IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
      RAISE EXCEPTION 'Forbidden to check in reservation for this tenant' USING ERRCODE = '42501';
    END IF;

    IF v_profile.role <> 'super_admin'
       AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
      RAISE EXCEPTION 'Forbidden to check in reservation for this tenant' USING ERRCODE = '42501';
    END IF;

    v_actor_role := v_profile.role;
    v_actor_tenant_id := v_profile.tenant_id;
    v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir');
  END IF;

  IF v_clean_token LIKE '000201%' OR v_clean_token !~ '^[A-Za-z0-9_-]{16,128}$' THEN
    RAISE EXCEPTION 'invalid_qr_token' USING ERRCODE = '22023';
  END IF;

  -- Check tenant ownership via unlocked read BEFORE acquiring FOR UPDATE row lock.
  SELECT q.id, q.tenant_id
  INTO v_lookup_id, v_lookup_tenant_id
  FROM public.queue_reservations q
  WHERE q.checkin_qr_token = v_clean_token;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'qr_token_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- Typed scalars avoid PL/pgSQL unassigned-record errors when v_jwt_role = 'service_role'.
  IF v_jwt_role <> 'service_role'
     AND v_actor_role <> 'super_admin'
     AND v_lookup_tenant_id <> v_actor_tenant_id THEN
    RAISE EXCEPTION 'Forbidden to check in reservation for this tenant' USING ERRCODE = '42501';
  END IF;

  IF v_jwt_role <> 'service_role' THEN
    SELECT t.is_active INTO v_tenant_active
    FROM public.tenants t
    WHERE t.id = v_lookup_tenant_id;

    IF NOT COALESCE(v_tenant_active, false) THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'qr_token_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.status = 'waiting' THEN
    RAISE EXCEPTION 'payment_not_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status NOT IN ('checked_in', 'on_hold') THEN
    RAISE EXCEPTION 'Reservation status % is not eligible for physical check-in', v_res.status
      USING ERRCODE = '22023';
  END IF;

  IF v_res.booking_type = 'walk_in' AND EXISTS (
    SELECT 1
    FROM public.payments p
    WHERE p.reservation_id = v_res.id
      AND p.tenant_id = v_res.tenant_id
      AND p.status <> 'verified'
  ) THEN
    RAISE EXCEPTION 'payment_not_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.queue_date > v_today_wib OR v_res.queue_date < (v_today_wib - 1) THEN
    RAISE EXCEPTION 'checkin_wrong_date' USING ERRCODE = '22023';
  END IF;

  v_old_status := v_res.status;
  v_already_checked_in := (v_res.arrived_at IS NOT NULL AND v_res.status = 'checked_in');

  IF NOT v_already_checked_in THEN
    UPDATE public.queue_reservations
    SET
      arrived_at = COALESCE(arrived_at, now()),
      status = 'checked_in'
    WHERE id = v_res.id
    RETURNING * INTO v_res;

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
      v_old_status,
      'checked_in',
      v_caller_uid,
      v_actor_name,
      'Physical H-10 QR check-in verified'
    );

    IF v_res.customer_id IS NOT NULL THEN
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
        'queue',
        'Check-In ' || v_res.ticket_number || ' Berhasil',
        'Kehadiran Anda sudah dicatat oleh kasir. Silakan tunggu panggilan ke kursi.'
      );
    END IF;
  END IF;

  SELECT b.name, b.chair_number
  INTO v_barber_name, v_chair_number
  FROM public.barbers b
  WHERE b.id = v_res.barber_id
    AND b.tenant_id = v_res.tenant_id;

  SELECT s.name
  INTO v_service_name
  FROM public.services s
  WHERE s.id = v_res.service_id
    AND s.tenant_id = v_res.tenant_id;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'ticket_number', v_res.ticket_number,
    'customer_name', v_res.customer_name,
    'barber_name', v_barber_name,
    'chair_number', v_chair_number,
    'service_name', v_service_name,
    'status', v_res.status,
    'arrived_at', v_res.arrived_at,
    'already_checked_in', v_already_checked_in
  );
END;
$$;

REVOKE ALL ON FUNCTION public.record_physical_checkin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_physical_checkin(text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. private.guard_barber_self_update: guard profile lookup inside
--    IF current_user = 'authenticated' and use typed scalars instead of record.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_barber_self_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_jwt_role text;
  v_profile_role text;
  v_profile_tenant_id uuid;
  v_profile_is_suspended boolean;
  v_tenant_active boolean;
BEGIN
  IF current_user = 'authenticated' THEN
    v_uid := (SELECT auth.uid());
    v_jwt_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', '');

    IF v_uid IS NOT NULL THEN
      SELECT pr.role, pr.tenant_id, pr.is_suspended
      INTO v_profile_role, v_profile_tenant_id, v_profile_is_suspended
      FROM public.profiles pr
      WHERE pr.id = v_uid;
    END IF;

    IF v_jwt_role = 'barberman' OR COALESCE(v_profile_role, '') = 'barberman' THEN
      IF v_uid IS NULL OR v_profile_role IS NULL THEN
        RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
      END IF;

      IF NOT (SELECT private.is_not_suspended()) OR COALESCE(v_profile_is_suspended, true) THEN
        RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
      END IF;

      IF v_profile_role <> 'barberman' OR v_profile_tenant_id IS DISTINCT FROM OLD.tenant_id THEN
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
         OR NEW.commission_rate IS DISTINCT FROM OLD.commission_rate
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Barberman may only update is_on_duty and avatar_url on their own record'
          USING ERRCODE = '42501';
      END IF;

      IF NEW.avatar_url IS DISTINCT FROM OLD.avatar_url
         AND NEW.avatar_url IS NOT NULL
         AND NOT private.is_safe_self_avatar_url(NEW.avatar_url, v_uid) THEN
        RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_barber_self_update() FROM PUBLIC, anon, authenticated;
