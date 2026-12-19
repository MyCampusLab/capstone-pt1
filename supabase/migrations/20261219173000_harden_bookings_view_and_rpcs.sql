-- Migration 11: Security, integrity, and RLS hardening for Tahap 2.5 bookings & refunds
-- Strictly non-destructive (additive nullable column, CREATE OR REPLACE, policy tightening; zero DROP TABLE/TRUNCATE).
-- Fixes from independent QA audit (e564d377):
--   1. HIGH #1: withdraw_refund_request uses IS DISTINCT FROM (closes NULL bypass) and restores
--      pre_refund_status ('checked_in' or 'on_hold') instead of unconditionally promoting on_hold.
--   2. HIGH #2: v_customer_bookings uses LEFT JOIN on tenants/barbers/services so deactivated
--      entities never hide paid/historical customer bookings under security_invoker RLS.
--   3. HIGH #3: Tighten ratings_own_insert RLS so reservation-linked ratings MUST go through
--      submit_booking_rating and suspended accounts cannot insert ratings directly.
--   4. MEDIUM #1/#2/#3: Whole-Rupiah 10% refund rounding, > 0 payment check, ordered duplicate
--      refund guard, and deterministic payment/rating tie-breaking.

-- ---------------------------------------------------------------------------
-- 1. Track pre-refund status so withdrawing refund never promotes on_hold
-- ---------------------------------------------------------------------------
ALTER TABLE public.queue_reservations
  ADD COLUMN IF NOT EXISTS pre_refund_status text
  CHECK (pre_refund_status IS NULL OR pre_refund_status IN ('checked_in', 'on_hold'));

-- ---------------------------------------------------------------------------
-- 2. Tighten app_ratings direct INSERT policy (reservation-linked = RPC only)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS ratings_own_insert ON public.app_ratings;
CREATE POLICY ratings_own_insert ON public.app_ratings
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND reservation_id IS NULL
    AND (SELECT private.is_not_suspended())
  );

-- ---------------------------------------------------------------------------
-- 3. v_customer_bookings with LEFT JOIN + deterministic latest payment/rating
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_customer_bookings
WITH (security_invoker = true) AS
SELECT
  q.id,
  q.tenant_id,
  t.name AS tenant_name,
  t.avatar_url AS tenant_avatar_url,
  t.phone AS tenant_phone,
  t.address AS tenant_address,
  t.social_links AS tenant_social_links,
  q.customer_id,
  q.barber_id,
  b.name AS barber_name,
  b.avatar_url AS barber_avatar_url,
  b.chair_number,
  q.service_id,
  s.name AS service_name,
  q.additional_services,
  q.queue_date,
  q.ticket_number,
  q.customer_name,
  q.customer_phone,
  q.notes,
  q.booking_type,
  q.is_smart_dispatch,
  q.status,
  q.charged_price,
  q.barber_selection_fee,
  q.estimated_duration,
  q.fuzzy_crisp_duration,
  q.estimated_start_time,
  q.arrived_at,
  q.actual_start_time,
  q.actual_end_time,
  q.actual_duration,
  q.checkin_qr_token,
  q.expires_at,
  q.cancellation_reason,
  q.refund_amount,
  q.refund_admin_fee,
  q.refund_status,
  q.refund_note,
  q.refund_proof_path,
  q.created_at,
  q.updated_at,
  p.id AS payment_id,
  p.payment_method,
  p.base_amount,
  p.unique_code,
  p.amount AS payment_amount,
  p.status AS payment_status,
  p.proof_locked,
  p.rejection_reason AS payment_rejection_reason,
  p.app_source AS payment_app_source,
  p.verified_at AS payment_verified_at,
  p.expires_at AS payment_expires_at,
  r.id AS rating_id,
  r.stars AS rating_stars,
  r.feedback AS rating_feedback,
  r.created_at AS rating_created_at
FROM public.queue_reservations q
LEFT JOIN public.tenants t ON t.id = q.tenant_id
LEFT JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
LEFT JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
LEFT JOIN LATERAL (
  SELECT
    py.id,
    py.payment_method,
    py.base_amount,
    py.unique_code,
    py.amount,
    py.status,
    py.proof_locked,
    py.rejection_reason,
    py.app_source,
    py.verified_at,
    py.expires_at
  FROM public.payments py
  WHERE py.reservation_id = q.id
    AND py.tenant_id = q.tenant_id
  ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
  LIMIT 1
) p ON true
LEFT JOIN LATERAL (
  SELECT
    ar.id,
    ar.stars,
    ar.feedback,
    ar.created_at
  FROM public.app_ratings ar
  WHERE ar.reservation_id = q.id
    AND ar.user_id = q.customer_id
  ORDER BY ar.created_at DESC, ar.id DESC
  LIMIT 1
) r ON true;

REVOKE ALL ON public.v_customer_bookings FROM PUBLIC, anon;
GRANT SELECT ON public.v_customer_bookings TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. public.request_booking_refund v2 (whole-Rupiah 10%, >0 guard, pre_refund_status)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_booking_refund(
  p_reservation_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_clean_reason text;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_old_status text;
  v_paid_amount numeric(12, 2);
  v_admin_fee numeric(12, 2);
  v_refund_amount numeric(12, 2);
  v_actor_name text;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  v_clean_reason := trim(
    regexp_replace(COALESCE(p_reason, ''), E'[\\x00-\\x1F\\x7F\\u202A-\\u202E\\u2066-\\u2069]+', ' ', 'g')
  );
  IF char_length(v_clean_reason) < 5 OR char_length(v_clean_reason) > 500 THEN
    RAISE EXCEPTION 'invalid_refund_reason' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.customer_id IS DISTINCT FROM v_caller_uid THEN
    RAISE EXCEPTION 'forbidden_booking_access' USING ERRCODE = '42501';
  END IF;

  -- Check active/completed refund first so duplicates report refund_already_requested.
  IF v_res.refund_status IN ('requested', 'approved', 'completed') THEN
    RAISE EXCEPTION 'refund_already_requested' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status NOT IN ('checked_in', 'on_hold') OR v_res.arrived_at IS NOT NULL THEN
    RAISE EXCEPTION 'refund_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
  LIMIT 1
  FOR UPDATE;

  v_paid_amount := COALESCE(v_payment.amount, 0);
  IF NOT FOUND
     OR v_payment.status <> 'verified'
     OR v_payment.payment_method = 'cash'
     OR v_paid_amount <= 0 THEN
    RAISE EXCEPTION 'refund_payment_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  v_old_status := v_res.status;
  v_admin_fee := ROUND((v_paid_amount * 0.10)::numeric, 0);
  v_refund_amount := GREATEST(0, v_paid_amount - v_admin_fee);

  UPDATE public.queue_reservations
  SET
    status = 'cancellation_requested',
    pre_refund_status = v_old_status,
    cancellation_reason = v_clean_reason,
    refund_status = 'requested',
    refund_admin_fee = v_admin_fee,
    refund_amount = v_refund_amount,
    refund_note = NULL
  WHERE id = v_res.id
  RETURNING * INTO v_res;

  SELECT p.full_name INTO v_actor_name
  FROM public.profiles p
  WHERE p.id = v_caller_uid;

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
    'cancellation_requested',
    v_caller_uid,
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
    'Pengajuan refund (potongan admin 10%): ' || v_clean_reason
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'status', v_res.status,
    'refund_status', v_res.refund_status,
    'refund_admin_fee', v_res.refund_admin_fee,
    'refund_amount', v_res.refund_amount,
    'updated_at', v_res.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.request_booking_refund(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_booking_refund(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. public.withdraw_refund_request v2 (NULL-safe guard + restore pre_refund_status)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.withdraw_refund_request(
  p_reservation_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_restore_status text;
  v_actor_name text;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.customer_id IS DISTINCT FROM v_caller_uid THEN
    RAISE EXCEPTION 'forbidden_booking_access' USING ERRCODE = '42501';
  END IF;

  -- IS DISTINCT FROM avoids NULL three-valued logic bypass when refund_status IS NULL.
  IF v_res.status IS DISTINCT FROM 'cancellation_requested'
     OR v_res.refund_status IS DISTINCT FROM 'requested' THEN
    RAISE EXCEPTION 'withdraw_refund_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  v_restore_status := COALESCE(v_res.pre_refund_status, 'checked_in');

  UPDATE public.queue_reservations
  SET
    status = v_restore_status,
    pre_refund_status = NULL,
    cancellation_reason = NULL,
    refund_status = NULL,
    refund_amount = NULL,
    refund_admin_fee = NULL,
    refund_note = NULL
  WHERE id = v_res.id
  RETURNING * INTO v_res;

  SELECT p.full_name INTO v_actor_name
  FROM public.profiles p
  WHERE p.id = v_caller_uid;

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
    'cancellation_requested',
    v_restore_status,
    v_caller_uid,
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
    'Pelanggan menarik kembali pengajuan refund'
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'status', v_res.status,
    'refund_status', v_res.refund_status,
    'updated_at', v_res.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.withdraw_refund_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.withdraw_refund_request(uuid) TO authenticated;
