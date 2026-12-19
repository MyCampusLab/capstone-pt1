-- Migration 10: Customer bookings joined view (v_customer_bookings) + 4 atomic customer RPCs
-- Strictly non-destructive (CREATE OR REPLACE / CREATE UNIQUE INDEX IF NOT EXISTS; zero DROP/TRUNCATE).
-- Security notes:
--   - View uses WITH (security_invoker = true) and excludes qris_raw_payload.
--   - All 4 RPCs run SECURITY DEFINER with SET search_path = '', enforce (SELECT auth.uid()),
--     (SELECT private.is_not_suspended()), strict customer ownership, and queue_reservations -> payments lock order.

-- ---------------------------------------------------------------------------
-- 1. Race-free unique rating guard (1 rating per customer per reservation)
-- ---------------------------------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS idx_unique_rating_per_reservation
  ON public.app_ratings (user_id, reservation_id)
  WHERE reservation_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 2. Single-query joined view for MyBookingsScreen & BookingDetailScreen (zero N+1)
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
JOIN public.tenants t ON t.id = q.tenant_id
JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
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
  ORDER BY py.created_at DESC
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
  ORDER BY ar.created_at DESC
  LIMIT 1
) r ON true;

REVOKE ALL ON public.v_customer_bookings FROM PUBLIC, anon;
GRANT SELECT ON public.v_customer_bookings TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. public.cancel_unpaid_reservation
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_unpaid_reservation(
  p_reservation_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_has_protected_payment boolean;
  v_clean_reason text;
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

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'cannot_cancel_non_waiting' USING ERRCODE = 'P0001';
  END IF;

  -- Lock child payments after queue_reservations (deadlock-safe order).
  PERFORM 1
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  FOR UPDATE;

  SELECT EXISTS (
    SELECT 1
    FROM public.payments p
    WHERE p.reservation_id = v_res.id
      AND p.tenant_id = v_res.tenant_id
      AND (
        p.status IN ('verified', 'proof_submitted')
        OR (p.status = 'pending' AND p.proof_locked = true)
      )
  ) INTO v_has_protected_payment;

  IF v_has_protected_payment THEN
    RAISE EXCEPTION 'payment_already_protected' USING ERRCODE = 'P0001';
  END IF;

  v_clean_reason := NULLIF(
    left(
      trim(regexp_replace(COALESCE(p_reason, ''), E'[\\x00-\\x1F\\x7F\\u202A-\\u202E\\u2066-\\u2069]+', ' ', 'g')),
      250
    ),
    ''
  );
  v_clean_reason := COALESCE(v_clean_reason, 'Dibatalkan oleh pelanggan sebelum pembayaran');

  UPDATE public.payments
  SET status = 'expired'
  WHERE reservation_id = v_res.id
    AND tenant_id = v_res.tenant_id
    AND status IN ('pending', 'rejected');

  UPDATE public.queue_reservations
  SET
    status = 'cancelled',
    cancellation_reason = v_clean_reason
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
    'waiting',
    'cancelled',
    v_caller_uid,
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
    v_clean_reason
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'status', v_res.status,
    'cancellation_reason', v_res.cancellation_reason,
    'updated_at', v_res.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_unpaid_reservation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_unpaid_reservation(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. public.request_booking_refund (server-authoritative 10% admin fee)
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

  IF v_res.status NOT IN ('checked_in', 'on_hold') OR v_res.arrived_at IS NOT NULL THEN
    RAISE EXCEPTION 'refund_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.refund_status IN ('requested', 'approved', 'completed') THEN
    RAISE EXCEPTION 'refund_already_requested' USING ERRCODE = 'P0001';
  END IF;

  -- Lock latest payment after queue_reservations.
  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  ORDER BY p.created_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND OR v_payment.status <> 'verified' OR v_payment.payment_method = 'cash' THEN
    RAISE EXCEPTION 'refund_payment_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  v_old_status := v_res.status;
  v_paid_amount := COALESCE(v_payment.amount, v_res.charged_price, 0);
  v_admin_fee := ROUND((v_paid_amount * 0.10)::numeric, 2);
  v_refund_amount := GREATEST(0, v_paid_amount - v_admin_fee);

  UPDATE public.queue_reservations
  SET
    status = 'cancellation_requested',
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
-- 5. public.withdraw_refund_request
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

  IF v_res.status <> 'cancellation_requested' OR v_res.refund_status <> 'requested' THEN
    RAISE EXCEPTION 'withdraw_refund_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.queue_reservations
  SET
    status = 'checked_in',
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
    'checked_in',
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

-- ---------------------------------------------------------------------------
-- 6. public.submit_booking_rating (1..5 stars, once per completed booking)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_booking_rating(
  p_reservation_id uuid,
  p_stars integer,
  p_feedback text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_clean_feedback text;
  v_rating public.app_ratings%ROWTYPE;
  v_constraint text;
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

  IF p_stars IS NULL OR p_stars < 1 OR p_stars > 5 THEN
    RAISE EXCEPTION 'invalid_rating_stars' USING ERRCODE = '22023';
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

  IF v_res.status <> 'completed' THEN
    RAISE EXCEPTION 'rating_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  v_clean_feedback := NULLIF(
    left(
      trim(regexp_replace(COALESCE(p_feedback, ''), E'[\\x00-\\x1F\\x7F\\u202A-\\u202E\\u2066-\\u2069]+', ' ', 'g')),
      500
    ),
    ''
  );

  BEGIN
    INSERT INTO public.app_ratings (
      user_id,
      tenant_id,
      reservation_id,
      stars,
      feedback
    )
    VALUES (
      v_caller_uid,
      v_res.tenant_id,
      v_res.id,
      p_stars::smallint,
      v_clean_feedback
    )
    RETURNING * INTO v_rating;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'idx_unique_rating_per_reservation' THEN
        RAISE EXCEPTION 'booking_already_rated' USING ERRCODE = 'P0001';
      END IF;
      RAISE;
  END;

  RETURN jsonb_build_object(
    'rating_id', v_rating.id,
    'reservation_id', v_rating.reservation_id,
    'stars', v_rating.stars,
    'feedback', v_rating.feedback,
    'created_at', v_rating.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_booking_rating(uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_booking_rating(uuid, integer, text) TO authenticated;
