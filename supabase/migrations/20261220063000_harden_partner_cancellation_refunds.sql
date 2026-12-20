-- Migration 21: Harden Cancellation Refunds, Storage Immutability, Received-Amount
-- Accounting Basis, Refund Completion Date Cash Recap, and Category 'refund'.
-- Strictly non-destructive (ADD COLUMN IF NOT EXISTS, CREATE INDEX IF NOT EXISTS,
-- CREATE OR REPLACE VIEW/FUNCTION, policy tightening; zero DROP TABLE / TRUNCATE).
-- Fixes Independent QA Audit (d513de92): H1, H2, M3, M5, M6, M7, L8.

-- ---------------------------------------------------------------------------
-- 1. M6: Audit columns for completed refunds
-- ---------------------------------------------------------------------------
ALTER TABLE public.queue_reservations
  ADD COLUMN IF NOT EXISTS refund_completed_at timestamptz,
  ADD COLUMN IF NOT EXISTS refund_processed_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_queue_refund_processed_by
  ON public.queue_reservations (refund_processed_by_user_id)
  WHERE refund_processed_by_user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_queue_refund_completed_date
  ON public.queue_reservations (tenant_id, refund_completed_at)
  WHERE refund_status = 'completed';

-- ---------------------------------------------------------------------------
-- 2. M5 & M3: Immutable committed refund/locked proofs + scoped orphan cleanup
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS storage_payment_proofs_update ON storage.objects;
CREATE POLICY storage_payment_proofs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.refund_proof_path = storage.objects.name
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.payments py
      WHERE py.proof_storage_path = storage.objects.name
        AND py.proof_locked = true
    )
  )
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.refund_proof_path = storage.objects.name
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.payments py
      WHERE py.proof_storage_path = storage.objects.name
        AND py.proof_locked = true
    )
  );

DROP POLICY IF EXISTS storage_payment_proofs_delete_unreferenced_refund ON storage.objects;
CREATE POLICY storage_payment_proofs_delete_unreferenced_refund ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND storage.filename(name) ~ '^refund_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_[0-9]{10,16}\.(jpg|jpeg|png|webp)$'
    AND COALESCE(owner_id, owner::text) = (SELECT auth.uid())::text
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.refund_proof_path = storage.objects.name
    )
  );

-- ---------------------------------------------------------------------------
-- 3. H2: Append payment_received_amount to v_customer_bookings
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
  r.created_at AS rating_created_at,
  p.received_amount AS payment_received_amount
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
    py.received_amount,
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
-- 4. M6: Bucket refund_fee_revenue by refund_completed_at (WIB date)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_daily_cash_recap
WITH (security_invoker = true) AS
WITH rev AS (
  SELECT
    q.tenant_id,
    q.queue_date,
    COUNT(*) FILTER (WHERE q.status = 'completed')::integer AS completed_count,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed'), 0)::numeric(14, 2) AS gross_service_revenue,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'cash'), 0)::numeric(14, 2) AS cash_total,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'qris'), 0)::numeric(14, 2) AS qris_total,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'transfer_manual'), 0)::numeric(14, 2) AS transfer_manual_total
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.payment_method
    FROM public.payments py
    WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  GROUP BY q.tenant_id, q.queue_date
),
ref_rev AS (
  SELECT
    q.tenant_id,
    COALESCE((q.refund_completed_at AT TIME ZONE 'Asia/Jakarta')::date, q.queue_date) AS queue_date,
    COALESCE(SUM(q.refund_admin_fee), 0)::numeric(14, 2) AS refund_fee_revenue
  FROM public.queue_reservations q
  WHERE q.refund_status = 'completed'
  GROUP BY q.tenant_id, COALESCE((q.refund_completed_at AT TIME ZONE 'Asia/Jakarta')::date, q.queue_date)
),
exp AS (
  SELECT
    e.tenant_id,
    e.expense_date AS queue_date,
    COALESCE(SUM(e.amount), 0)::numeric(14, 2) AS total_expenses
  FROM public.daily_expenses e
  GROUP BY e.tenant_id, e.expense_date
),
unm AS (
  SELECT
    u.tenant_id,
    (u.received_at AT TIME ZONE 'Asia/Jakarta')::date AS queue_date,
    COUNT(*) FILTER (WHERE u.is_reconciled = false)::integer AS unreconciled_count
  FROM public.unmatched_payment_notifications u
  GROUP BY u.tenant_id, (u.received_at AT TIME ZONE 'Asia/Jakarta')::date
)
SELECT
  COALESCE(rev.tenant_id, ref_rev.tenant_id, exp.tenant_id, unm.tenant_id) AS tenant_id,
  COALESCE(rev.queue_date, ref_rev.queue_date, exp.queue_date, unm.queue_date) AS queue_date,
  COALESCE(rev.completed_count, 0) AS completed_count,
  COALESCE(rev.gross_service_revenue, 0) AS gross_service_revenue,
  COALESCE(ref_rev.refund_fee_revenue, 0) AS refund_fee_revenue,
  COALESCE(rev.cash_total, 0) AS cash_total,
  COALESCE(rev.qris_total, 0) AS qris_total,
  COALESCE(rev.transfer_manual_total, 0) AS transfer_manual_total,
  COALESCE(exp.total_expenses, 0) AS total_expenses,
  (COALESCE(rev.gross_service_revenue, 0) + COALESCE(ref_rev.refund_fee_revenue, 0) - COALESCE(exp.total_expenses, 0))::numeric(14, 2) AS net_revenue,
  COALESCE(unm.unreconciled_count, 0) AS unreconciled_notifications
FROM rev
FULL OUTER JOIN ref_rev ON ref_rev.tenant_id = rev.tenant_id AND ref_rev.queue_date = rev.queue_date
FULL OUTER JOIN exp ON exp.tenant_id = COALESCE(rev.tenant_id, ref_rev.tenant_id)
                   AND exp.queue_date = COALESCE(rev.queue_date, ref_rev.queue_date)
FULL OUTER JOIN unm ON unm.tenant_id = COALESCE(rev.tenant_id, ref_rev.tenant_id, exp.tenant_id)
                   AND unm.queue_date = COALESCE(rev.queue_date, ref_rev.queue_date, exp.queue_date);

REVOKE ALL ON public.v_daily_cash_recap FROM anon;
GRANT SELECT ON public.v_daily_cash_recap TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. H2: Align request_booking_refund to received_amount basis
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

  v_paid_amount := COALESCE(v_payment.received_amount, v_payment.amount, 0);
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
-- 6. H1 & L8: Block staff bypass of approve/reject refund RPCs in transition_queue_status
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
    -- Staff MUST process cancellation_requested tickets via approve_cancellation_refund / reject_cancellation_refund.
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
-- 7. M6 & L8: Record refund_completed_at, refund_processed_by_user_id, category='refund'
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.approve_cancellation_refund(
  p_reservation_id uuid,
  p_refund_note text,
  p_refund_proof_path text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_clean_note text := private.sanitize_note(p_refund_note);
  v_clean_path text := trim(COALESCE(p_refund_proof_path, ''));
  v_lookup_tenant_id uuid;
  v_lookup_customer_id uuid;
  v_tenant_active boolean;
  v_owner_segment text;
  v_expected_prefix text;
  v_suffix text;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_paid_amount numeric(12, 2);
  v_admin_fee numeric(12, 2);
  v_refund_amount numeric(12, 2);
  v_refund_label text;
  v_fee_label text;
  v_actor_name text;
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

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NULL OR char_length(v_clean_note) < 3 OR char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'refund_note_required' USING ERRCODE = '22023';
  END IF;

  IF v_clean_path = ''
     OR char_length(v_clean_path) > 255
     OR strpos(v_clean_path, '..') > 0
     OR strpos(v_clean_path, E'\\') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  SELECT q.tenant_id, q.customer_id
  INTO v_lookup_tenant_id, v_lookup_customer_id
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND (v_profile.role = 'super_admin' OR q.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  v_owner_segment := COALESCE(v_lookup_customer_id::text, 'walkin');
  v_expected_prefix := v_lookup_tenant_id::text || '/' || v_owner_segment || '/refund_' || p_reservation_id::text || '_';
  IF left(v_clean_path, char_length(v_expected_prefix)) <> v_expected_prefix THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  v_suffix := substr(v_clean_path, char_length(v_expected_prefix) + 1);
  IF v_suffix !~* '^[0-9]{10,16}\.(jpg|jpeg|png|webp)$' OR strpos(v_suffix, '..') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'payment-proofs'
      AND o.name = v_clean_path
      AND COALESCE(o.owner_id, o.owner::text) = v_uid::text
  ) THEN
    RAISE EXCEPTION 'refund_proof_not_found' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.refund_status = 'completed' THEN
    RAISE EXCEPTION 'refund_already_completed' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status <> 'cancellation_requested' THEN
    RAISE EXCEPTION 'reservation_not_cancellation_requested' USING ERRCODE = 'P0001';
  END IF;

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
  v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir');

  UPDATE public.payments
  SET status = 'refunded'
  WHERE id = v_payment.id;

  UPDATE public.queue_reservations
  SET
    status = 'cancelled',
    pre_refund_status = NULL,
    refund_status = 'completed',
    refund_admin_fee = v_admin_fee,
    refund_amount = v_refund_amount,
    refund_note = v_clean_note,
    refund_proof_path = v_clean_path,
    refund_completed_at = now(),
    refund_processed_by_user_id = v_uid
  WHERE id = v_res.id
  RETURNING * INTO v_res;

  v_refund_label := replace(trim(to_char(round(v_refund_amount), 'FM999,999,999,999')), ',', '.');
  v_fee_label := replace(trim(to_char(round(v_admin_fee), 'FM999,999,999,999')), ',', '.');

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
    'cancelled',
    v_uid,
    v_actor_name,
    'Refund disetujui: kembali Rp' || v_refund_label || ' (potongan admin 10% Rp' || v_fee_label || '). Catatan: ' || v_clean_note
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
      'refund',
      'Refund ' || v_res.ticket_number || ' Selesai Dikirim',
      'Dana Rp' || v_refund_label || ' (potongan admin 10% Rp' || v_fee_label || ') telah dikirim. Catatan: ' || v_clean_note
    );
  END IF;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'status', v_res.status,
    'refund_status', v_res.refund_status,
    'refund_admin_fee', v_res.refund_admin_fee,
    'refund_amount', v_res.refund_amount,
    'refund_note', v_res.refund_note,
    'refund_proof_path', v_res.refund_proof_path,
    'refund_completed_at', v_res.refund_completed_at,
    'payment_status', 'refunded'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.approve_cancellation_refund(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_cancellation_refund(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. M7 & L8: Clear stale cancellation/refund amounts on reject & category='refund'
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reject_cancellation_refund(
  p_reservation_id uuid,
  p_refund_note text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_clean_note text := private.sanitize_note(p_refund_note);
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_restore_status text;
  v_actor_name text;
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

  IF p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_reservation_id' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NULL OR char_length(v_clean_note) < 3 OR char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'refund_note_required' USING ERRCODE = '22023';
  END IF;

  SELECT q.tenant_id
  INTO v_lookup_tenant_id
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND (v_profile.role = 'super_admin' OR q.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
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

  IF v_res.status <> 'cancellation_requested' THEN
    RAISE EXCEPTION 'reservation_not_cancellation_requested' USING ERRCODE = 'P0001';
  END IF;

  v_restore_status := COALESCE(v_res.pre_refund_status, 'checked_in');
  v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir');

  UPDATE public.queue_reservations
  SET
    status = v_restore_status,
    pre_refund_status = NULL,
    cancellation_reason = NULL,
    refund_status = 'rejected',
    refund_admin_fee = NULL,
    refund_amount = NULL,
    refund_note = v_clean_note,
    refund_processed_by_user_id = v_uid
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
    'cancellation_requested',
    v_restore_status,
    v_uid,
    v_actor_name,
    'Pengajuan refund ditolak: ' || v_clean_note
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
      'refund',
      'Pengajuan Refund ' || v_res.ticket_number || ' Ditolak',
      'Alasan: ' || v_clean_note || '. Tiket Anda dikembalikan ke antrean aktif.'
    );
  END IF;

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'status', v_res.status,
    'refund_status', v_res.refund_status,
    'refund_note', v_res.refund_note
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reject_cancellation_refund(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_cancellation_refund(uuid, text) TO authenticated;
