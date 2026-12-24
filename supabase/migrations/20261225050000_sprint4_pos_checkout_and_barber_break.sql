-- Migration 41: Sprint 4 — Mode Operasional Tunggal (Selesai & Bayar POS) + Status Jeda Anti-Toxic
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- Adds:
--   1. public.barbers.break_reason & break_started_at (+ column-level grants & guard_barber_self_update allowlist)
--   2. public.verify_payment_manual() alignment for unpaid online pay-at-shop (cash) & walk_in statuses
--   3. public.complete_and_settle_queue_pos(p_reservation_id, p_payment_method, p_note)
--   4. public.set_barber_break_status(p_barber_id, p_is_on_duty, p_break_reason)
--   5. break_reason / break_started_at projected in get_partner_live_queue_board,
--      get_barberman_chair_console, and get_public_tenant_queue_snapshot.

-- ---------------------------------------------------------------------------
-- 1. Anti-toxic break columns on public.barbers + column-level grants
-- ---------------------------------------------------------------------------
ALTER TABLE public.barbers
  ADD COLUMN IF NOT EXISTS break_reason text
  CHECK (break_reason IS NULL OR break_reason IN ('shalat', 'makan', 'istirahat', 'urusan_toko'));

ALTER TABLE public.barbers
  ADD COLUMN IF NOT EXISTS break_started_at timestamptz;

GRANT SELECT (break_reason, break_started_at) ON public.barbers TO anon, authenticated;
GRANT UPDATE (break_reason, break_started_at) ON public.barbers TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Extend private.guard_barber_self_update() allowlist for break columns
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
        RAISE EXCEPTION 'Barberman may only update is_on_duty, break_reason, break_started_at, and avatar_url on their own record'
          USING ERRCODE = '42501';
      END IF;

      IF NEW.break_reason IS NOT NULL
         AND NEW.break_reason NOT IN ('shalat', 'makan', 'istirahat', 'urusan_toko') THEN
        RAISE EXCEPTION 'invalid_break_reason' USING ERRCODE = '22023';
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

-- ---------------------------------------------------------------------------
-- 3. Align verify_payment_manual with unpaid online pay-at-shop (cash) & walk_in
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.verify_payment_manual(
  p_payment_id uuid,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_clean_note text := private.sanitize_note(p_note);
  v_new_res_status text;
  v_amount_label text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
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

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_note' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND (v_profile.role = 'super_admin' OR p.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_res_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_payment.payment_method = 'cash'
     AND NOT (
       v_res.booking_type IN ('online', 'walk_in')
       AND v_res.status IN ('checked_in', 'on_hold', 'in_service', 'completed')
     ) THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_payment.status = 'verified' OR EXISTS (
    SELECT 1 FROM public.payments other_p
    WHERE other_p.reservation_id = v_res.id
      AND other_p.tenant_id = v_res.tenant_id
      AND other_p.status = 'verified'
  ) THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF NOT (
    v_res.status = 'waiting'
    OR (
      (v_res.booking_type = 'walk_in' OR v_payment.payment_method = 'cash')
      AND v_res.status IN ('checked_in', 'on_hold', 'in_service', 'completed')
    )
  ) THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  v_new_res_status := CASE WHEN v_res.status = 'waiting' THEN 'checked_in' ELSE v_res.status END;

  UPDATE public.payments
  SET
    status = 'verified',
    proof_locked = true,
    rejection_reason = NULL,
    received_amount = v_payment.amount,
    verified_by_user_id = v_uid,
    verified_at = now()
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  IF v_res.status = 'waiting' THEN
    UPDATE public.queue_reservations
    SET status = 'checked_in'
    WHERE id = v_res.id;
  ELSE
    UPDATE public.queue_reservations
    SET updated_at = now()
    WHERE id = v_res.id;
  END IF;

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
    v_new_res_status,
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    COALESCE(v_clean_note, 'Pembayaran diverifikasi manual oleh staf mitra')
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(v_payment.amount), 'FM999,999,999,999')), ',', '.');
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
      'payment',
      'Pembayaran ' || v_res.ticket_number || ' Lunas',
      'Pembayaran Rp' || v_amount_label || ' sudah diverifikasi oleh kasir. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'reservation_status', v_new_res_status,
    'verified_at', v_payment.verified_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_payment_manual(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_payment_manual(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. public.complete_and_settle_queue_pos
--    Atomically finishes in_service and/or settles pending payment at POS.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.complete_and_settle_queue_pos(
  p_reservation_id uuid,
  p_payment_method text DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_has_payment boolean := false;
  v_clean_note text := private.sanitize_note(p_note);
  v_method text := NULLIF(lower(trim(COALESCE(p_payment_method, ''))), '');
  v_final_method text;
  v_final_status text;
  v_actual_secs integer;
  v_actual_mins numeric(6, 2);
  v_actor_name text;
  v_amount_label text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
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

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  IF v_method IS NOT NULL AND v_method NOT IN ('cash', 'qris', 'transfer_manual') THEN
    RAISE EXCEPTION 'invalid_payment_method' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_note' USING ERRCODE = '22023';
  END IF;

  SELECT q.tenant_id
  INTO v_lookup_tenant_id
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND (v_profile.role = 'super_admin' OR q.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_lookup_tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.status NOT IN ('in_service', 'completed') THEN
    RAISE EXCEPTION 'invalid_reservation_status' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
  LIMIT 1
  FOR UPDATE;

  v_has_payment := FOUND;

  IF v_res.status = 'completed' AND v_has_payment AND v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_has_payment AND v_payment.status NOT IN ('verified', 'pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir');

  IF v_res.status = 'in_service' THEN
    v_actual_secs := GREATEST(1, EXTRACT(EPOCH FROM (now() - COALESCE(v_res.actual_start_time, now())))::integer);
    v_actual_mins := GREATEST(1.0, ROUND((v_actual_secs / 60.0)::numeric, 2));

    UPDATE public.queue_reservations
    SET
      status = 'completed',
      actual_end_time = now(),
      actual_duration_seconds = v_actual_secs,
      actual_duration = v_actual_mins,
      updated_at = now()
    WHERE id = v_res.id;

    v_final_status := 'completed';
  ELSE
    v_actual_secs := v_res.actual_duration_seconds;
    v_actual_mins := v_res.actual_duration;
    v_final_status := v_res.status;

    UPDATE public.queue_reservations
    SET updated_at = now()
    WHERE id = v_res.id;
  END IF;

  IF NOT v_has_payment THEN
    v_final_method := COALESCE(v_method, 'cash');
    INSERT INTO public.payments (
      tenant_id,
      reservation_id,
      payment_method,
      base_amount,
      unique_code,
      amount,
      received_amount,
      status,
      proof_locked,
      verified_by_user_id,
      verified_at
    )
    VALUES (
      v_res.tenant_id,
      v_res.id,
      v_final_method,
      v_res.charged_price,
      0,
      v_res.charged_price,
      v_res.charged_price,
      'verified',
      true,
      v_uid,
      now()
    )
    RETURNING * INTO v_payment;
  ELSIF v_payment.status <> 'verified' THEN
    v_final_method := COALESCE(v_method, v_payment.payment_method, 'cash');
    UPDATE public.payments
    SET
      payment_method = v_final_method,
      status = 'verified',
      proof_locked = true,
      rejection_reason = NULL,
      received_amount = v_payment.amount,
      verified_by_user_id = v_uid,
      verified_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  ELSE
    v_final_method := v_payment.payment_method;
  END IF;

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
    v_final_status,
    v_uid,
    v_actor_name,
    COALESCE(
      v_clean_note,
      CASE
        WHEN v_res.status = 'in_service' THEN 'Selesai & bayar di kasir (' || upper(v_final_method) || ')'
        ELSE 'Pelunasan di kasir (' || upper(v_final_method) || ')'
      END
    )
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(v_payment.amount), 'FM999,999,999,999')), ',', '.');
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
      CASE WHEN v_res.status = 'in_service' THEN 'queue' ELSE 'payment' END,
      CASE
        WHEN v_res.status = 'in_service' THEN 'Layanan ' || v_res.ticket_number || ' Selesai & Lunas'
        ELSE 'Pembayaran ' || v_res.ticket_number || ' Lunas'
      END,
      'Pembayaran Rp' || v_amount_label || ' (' || upper(v_final_method) || ') telah diterima di toko. Terima kasih telah berkunjung.'
    );
  END IF;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'ticket_number', v_res.ticket_number,
    'status', v_final_status,
    'payment_id', v_payment.id,
    'payment_method', v_payment.payment_method,
    'payment_status', v_payment.status,
    'amount', v_payment.amount,
    'actual_duration', v_actual_mins
  );
END;
$$;

REVOKE ALL ON FUNCTION public.complete_and_settle_queue_pos(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_and_settle_queue_pos(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. public.set_barber_break_status
--    Anti-toxic pause/resume with explicit reason (shalat/makan/istirahat/urusan_toko).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_barber_break_status(
  p_barber_id uuid,
  p_is_on_duty boolean,
  p_break_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_barber record;
  v_tenant_active boolean;
  v_clean_reason text := NULLIF(lower(trim(COALESCE(p_break_reason, ''))), '');
  v_break_reason text;
  v_break_started_at timestamptz;
  v_updated_at timestamptz;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_barber_id IS NULL THEN
    RAISE EXCEPTION 'invalid_barber_id' USING ERRCODE = '22023';
  END IF;

  IF p_is_on_duty IS NULL THEN
    RAISE EXCEPTION 'invalid_duty_status' USING ERRCODE = '22023';
  END IF;

  IF NOT p_is_on_duty THEN
    v_clean_reason := COALESCE(v_clean_reason, 'istirahat');
    IF v_clean_reason NOT IN ('shalat', 'makan', 'istirahat', 'urusan_toko') THEN
      RAISE EXCEPTION 'invalid_break_reason' USING ERRCODE = '22023';
    END IF;
  ELSE
    v_clean_reason := NULL;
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

  -- Lock row first so order matches BEFORE UPDATE trigger (barbers row -> barber_chair advisory lock).
  SELECT b.id, b.tenant_id, b.user_id, b.is_active
  INTO v_barber
  FROM public.barbers b
  WHERE b.id = p_barber_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = v_barber.tenant_id
      AND (SELECT private.is_tenant_cashier_or_admin(v_barber.tenant_id))
    )
    OR (
      v_profile.role = 'barberman'
      AND v_profile.tenant_id = v_barber.tenant_id
      AND v_barber.user_id = v_uid
      AND (SELECT private.is_tenant_staff(v_barber.tenant_id))
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_barber.tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('barber_chair:' || v_barber.id::text, 0));

  IF NOT COALESCE(v_barber.is_active, false) THEN
    RAISE EXCEPTION 'barber_inactive' USING ERRCODE = '42501';
  END IF;

  IF NOT p_is_on_duty AND EXISTS (
    SELECT 1
    FROM public.queue_reservations q
    WHERE q.tenant_id = v_barber.tenant_id
      AND q.barber_id = v_barber.id
      AND q.status = 'in_service'
  ) THEN
    RAISE EXCEPTION 'barber_has_active_service' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.barbers
  SET
    is_on_duty = p_is_on_duty,
    break_reason = CASE WHEN p_is_on_duty THEN NULL ELSE v_clean_reason END,
    break_started_at = CASE WHEN p_is_on_duty THEN NULL ELSE now() END
  WHERE id = v_barber.id
    AND tenant_id = v_barber.tenant_id
  RETURNING break_reason, break_started_at, updated_at
  INTO v_break_reason, v_break_started_at, v_updated_at;

  RETURN jsonb_build_object(
    'barber_id', v_barber.id,
    'tenant_id', v_barber.tenant_id,
    'is_on_duty', p_is_on_duty,
    'break_reason', v_break_reason,
    'break_started_at', v_break_started_at,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_barber_break_status(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_barber_break_status(uuid, boolean, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Project break_reason & break_started_at in read RPCs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_live_queue_board(
  p_tenant_id uuid,
  p_queue_date date DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_tenant record;
  v_queue_date date;
  v_barbers jsonb;
  v_total_count integer := 0;
  v_items jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_tenant_id' USING ERRCODE = '22023';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(p_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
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

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = p_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.id, t.name, t.is_open, t.is_active
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_queue_date := COALESCE(p_queue_date, (now() AT TIME ZONE 'Asia/Jakarta')::date);

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'name', b.name,
        'chair_number', b.chair_number,
        'is_on_duty', b.is_on_duty,
        'break_reason', b.break_reason,
        'break_started_at', b.break_started_at,
        'is_reserve_chair', b.is_reserve_chair,
        'speed_val', b.speed_val,
        'avatar_url', b.avatar_url
      )
      ORDER BY b.chair_number ASC, b.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_barbers
  FROM public.barbers b
  WHERE b.tenant_id = p_tenant_id
    AND b.is_active = true;

  SELECT COUNT(*)::integer
  INTO v_total_count
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = v_queue_date;

  SELECT COALESCE(
    jsonb_agg(
      sub.row_obj
      ORDER BY sub.status_rank ASC, sub.estimated_start_time ASC, sub.created_at ASC, sub.res_id ASC
    ),
    '[]'::jsonb
  )
  INTO v_items
  FROM (
    SELECT
      CASE q.status
        WHEN 'in_service' THEN 0
        WHEN 'checked_in' THEN 1
        WHEN 'on_hold' THEN 2
        WHEN 'waiting' THEN 3
        WHEN 'cancellation_requested' THEN 4
        WHEN 'completed' THEN 5
        ELSE 6
      END AS status_rank,
      q.estimated_start_time,
      q.created_at,
      q.id AS res_id,
      jsonb_build_object(
        'id', q.id,
        'tenant_id', q.tenant_id,
        'ticket_number', q.ticket_number,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'booking_type', q.booking_type,
        'is_smart_dispatch', q.is_smart_dispatch,
        'status', q.status,
        'customer_name', q.customer_name,
        'customer_phone', q.customer_phone,
        'notes', q.notes,
        'barber_id', q.barber_id,
        'barber_name', b.name,
        'chair_number', b.chair_number,
        'service_id', q.service_id,
        'service_name', s.name,
        'additional_services', q.additional_services,
        'charged_price', q.charged_price,
        'estimated_duration', q.estimated_duration,
        'estimated_start_time', q.estimated_start_time,
        'arrived_at', q.arrived_at,
        'actual_start_time', q.actual_start_time,
        'actual_end_time', q.actual_end_time,
        'actual_duration_seconds', q.actual_duration_seconds,
        'actual_duration', q.actual_duration,
        'cancellation_reason', q.cancellation_reason,
        'created_at', q.created_at,
        'updated_at', q.updated_at,
        'payment_id', p.id,
        'payment_method', p.payment_method,
        'payment_status', p.status,
        'payment_amount', p.amount,
        'payment_expires_at', COALESCE(p.expires_at, q.expires_at)
      ) AS row_obj
    FROM public.queue_reservations q
    LEFT JOIN LATERAL (
      SELECT py.id, py.payment_method, py.status, py.amount, py.expires_at
      FROM public.payments py
      WHERE py.reservation_id = q.id
        AND py.tenant_id = q.tenant_id
      ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
      LIMIT 1
    ) p ON true
    LEFT JOIN public.barbers b
      ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = p_tenant_id
      AND q.queue_date = v_queue_date
    ORDER BY
      CASE q.status
        WHEN 'in_service' THEN 0
        WHEN 'checked_in' THEN 1
        WHEN 'on_hold' THEN 2
        WHEN 'waiting' THEN 3
        WHEN 'cancellation_requested' THEN 4
        WHEN 'completed' THEN 5
        ELSE 6
      END ASC,
      q.estimated_start_time ASC,
      q.created_at ASC,
      q.id ASC
    LIMIT 200
  ) sub;

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'tenant_name', v_tenant.name,
    'tenant_is_open', v_tenant.is_open,
    'tenant_is_active', v_tenant.is_active,
    'queue_date', to_char(v_queue_date, 'YYYY-MM-DD'),
    'server_now', now(),
    'barbers', v_barbers,
    'total_count', v_total_count,
    'items', v_items
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_live_queue_board(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_live_queue_board(uuid, date) TO authenticated;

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
    b.break_reason,
    b.break_started_at,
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
    'completed_today', COUNT(*) FILTER (
      WHERE q.status = 'completed'
        AND (
          (q.actual_end_time AT TIME ZONE 'Asia/Jakarta')::date = v_today_wib
          OR (q.actual_end_time IS NULL AND q.queue_date = v_today_wib)
        )
    )::integer,
    'actionable_queue_count', COUNT(*) FILTER (
      WHERE q.status IN ('checked_in', 'on_hold')
        AND q.queue_date <= v_today_wib
    )::integer,
    'waiting_checkin_count', COUNT(*) FILTER (
      WHERE q.status = 'waiting'
        AND q.queue_date = v_today_wib
    )::integer,
    'avg_actual_duration_min', ROUND(
      AVG(q.actual_duration) FILTER (
        WHERE q.status = 'completed'
          AND q.actual_duration IS NOT NULL
          AND q.actual_duration > 0
          AND (
            (q.actual_end_time AT TIME ZONE 'Asia/Jakarta')::date = v_today_wib
            OR (q.actual_end_time IS NULL AND q.queue_date = v_today_wib)
          )
      )::numeric,
      1
    )
  )
  INTO v_summary
  FROM public.queue_reservations q
  WHERE q.tenant_id = v_barber.tenant_id
    AND q.barber_id = v_barber.id
    AND (
      q.queue_date <= v_today_wib
      OR (q.actual_end_time AT TIME ZONE 'Asia/Jakarta')::date = v_today_wib
    );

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
    'last_called_at', q.last_called_at,
    'call_count', q.call_count
  )
  INTO v_active_reservation
  FROM public.queue_reservations q
  LEFT JOIN public.services s
    ON s.id = q.service_id AND s.tenant_id = q.tenant_id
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
        'last_called_at', q.last_called_at,
        'call_count', q.call_count
      ) AS row_obj
    FROM public.queue_reservations q
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = v_barber.tenant_id
      AND q.barber_id = v_barber.id
      AND (
        (q.queue_date <= v_today_wib AND q.status IN ('checked_in', 'on_hold'))
        OR (q.queue_date = v_today_wib AND q.status = 'waiting')
      )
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
      'break_reason', v_barber.break_reason,
      'break_started_at', v_barber.break_started_at,
      'is_active', v_barber.is_active,
      'is_reserve_chair', v_barber.is_reserve_chair,
      'speed_val', v_barber.speed_val,
      'avatar_url', COALESCE(v_profile.avatar_url, v_barber.avatar_url)
    ),
    'summary', v_summary,
    'active_reservation', v_active_reservation,
    'upcoming_queue', v_upcoming_queue
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_barberman_chair_console() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_barberman_chair_console() TO authenticated;

CREATE OR REPLACE FUNCTION public.get_public_tenant_queue_snapshot(
  p_tenant_slug text,
  p_queue_date date DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_slug text := lower(trim(COALESCE(p_tenant_slug, '')));
  v_today_jakarta date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_target_date date := COALESCE(p_queue_date, v_today_jakarta);
  v_tenant record;
  v_summary jsonb;
  v_barbers jsonb;
  v_services jsonb;
BEGIN
  IF v_slug = '' THEN
    RETURN NULL;
  END IF;

  IF v_target_date < v_today_jakarta OR v_target_date > (v_today_jakarta + 14) THEN
    RETURN NULL;
  END IF;

  SELECT
    t.id, t.slug, t.name, t.address, t.google_maps_url, t.instagram_handle,
    t.open_time, t.close_time, t.default_off_day, t.chairs_count,
    t.has_cashier_desk, t.barber_selection_fee, t.is_open, t.avatar_url,
    t.cover_url, t.allow_pay_at_shop
  INTO v_tenant
  FROM public.tenants t
  WHERE lower(t.slug) = v_slug
    AND t.is_active = true
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT jsonb_build_object(
    'active_barbers_on_duty', (
      SELECT COUNT(*)::integer FROM public.barbers b
      WHERE b.tenant_id = v_tenant.id AND b.is_active = true
        AND b.is_reserve_chair = false AND b.is_on_duty = true
    ),
    'total_waiting_count', (
      SELECT COUNT(*)::integer FROM public.queue_reservations q
      INNER JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id AND q.queue_date = v_target_date
        AND b.is_active = true AND b.is_reserve_chair = false
        AND q.status IN ('waiting', 'checked_in', 'cancellation_requested')
    ),
    'in_service_count', (
      SELECT COUNT(*)::integer FROM public.queue_reservations q
      INNER JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id AND q.queue_date = v_target_date
        AND b.is_active = true AND b.is_reserve_chair = false
        AND q.status = 'in_service'
    ),
    'total_active_queue', (
      SELECT COUNT(*)::integer FROM public.queue_reservations q
      INNER JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id AND q.queue_date = v_target_date
        AND b.is_active = true AND b.is_reserve_chair = false
        AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
    )
  ) INTO v_summary;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id, 'name', b.name, 'chair_number', b.chair_number,
        'speed_val', b.speed_val, 'is_on_duty', b.is_on_duty,
        'break_reason', b.break_reason, 'break_started_at', b.break_started_at,
        'weekly_off_days', COALESCE(to_jsonb(b.weekly_off_days), '[]'::jsonb),
        'off_dates', COALESCE(od.off_dates, '[]'::jsonb),
        'active_queue_count', COALESCE(qagg.active_count, 0),
        'busy_slots', COALESCE(qagg.slots, '[]'::jsonb)
      )
      ORDER BY b.chair_number ASC
    ),
    '[]'::jsonb
  ) INTO v_barbers
  FROM public.barbers b
  LEFT JOIN LATERAL (
    SELECT jsonb_agg(to_char(bod.off_date, 'YYYY-MM-DD') ORDER BY bod.off_date ASC) AS off_dates
    FROM public.barber_off_dates bod
    WHERE bod.tenant_id = v_tenant.id AND bod.barber_id = b.id
      AND bod.off_date BETWEEN v_today_jakarta AND (v_today_jakarta + 14)
  ) od ON true
  LEFT JOIN LATERAL (
    SELECT
      COUNT(*)::integer AS active_count,
      jsonb_agg(
        jsonb_build_object(
          'start', q.estimated_start_time,
          'end', q.estimated_start_time + make_interval(mins => GREATEST(1, q.estimated_duration + 5))
        )
        ORDER BY q.estimated_start_time ASC
      ) AS slots
    FROM public.queue_reservations q
    WHERE q.tenant_id = v_tenant.id AND q.barber_id = b.id
      AND q.queue_date = v_target_date
      AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
  ) qagg ON true
  WHERE b.tenant_id = v_tenant.id AND b.is_active = true AND b.is_reserve_chair = false;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', s.id, 'service_group', s.service_group, 'name', s.name,
        'description', s.description, 'price', s.price, 'price_max', s.price_max,
        'is_starting_price', s.is_starting_price, 'complexity_score', s.complexity_score,
        'base_duration_min', s.base_duration_min, 'sort_order', s.sort_order,
        'barber_overrides', COALESCE(ov.overrides, '[]'::jsonb)
      )
      ORDER BY s.sort_order ASC, s.name ASC
    ),
    '[]'::jsonb
  ) INTO v_services
  FROM public.services s
  LEFT JOIN LATERAL (
    SELECT jsonb_agg(jsonb_build_object('barber_id', bsp.barber_id, 'price', bsp.price) ORDER BY bsp.price ASC) AS overrides
    FROM public.barber_service_prices bsp
    INNER JOIN public.barbers b ON b.id = bsp.barber_id AND b.tenant_id = bsp.tenant_id
    WHERE bsp.tenant_id = v_tenant.id AND bsp.service_id = s.id
      AND b.is_active = true AND b.is_reserve_chair = false
  ) ov ON true
  WHERE s.tenant_id = v_tenant.id AND s.is_active = true;

  RETURN jsonb_build_object(
    'queue_date', to_char(v_target_date, 'YYYY-MM-DD'),
    'today_jakarta', to_char(v_today_jakarta, 'YYYY-MM-DD'),
    'server_now', now(),
    'tenant', jsonb_build_object(
      'id', v_tenant.id, 'slug', v_tenant.slug, 'name', v_tenant.name,
      'address', v_tenant.address, 'google_maps_url', v_tenant.google_maps_url,
      'instagram_handle', v_tenant.instagram_handle,
      'open_time', to_char(v_tenant.open_time, 'HH24:MI'),
      'close_time', to_char(v_tenant.close_time, 'HH24:MI'),
      'default_off_day', v_tenant.default_off_day,
      'chairs_count', v_tenant.chairs_count,
      'has_cashier_desk', v_tenant.has_cashier_desk,
      'barber_selection_fee', v_tenant.barber_selection_fee,
      'is_open', v_tenant.is_open, 'avatar_url', v_tenant.avatar_url,
      'cover_url', v_tenant.cover_url,
      'allow_pay_at_shop', v_tenant.allow_pay_at_shop
    ),
    'summary', v_summary,
    'barbers', v_barbers,
    'services', v_services
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_public_tenant_queue_snapshot(text, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_tenant_queue_snapshot(text, date) TO anon, authenticated, service_role;
