-- Migration 20: Partner Cancellation Requests Board, Atomic Approve/Reject Refund RPCs,
-- and transition_queue_status Staff-Initiated cancellation_requested Alignment.
-- Strictly non-destructive (CREATE INDEX IF NOT EXISTS, CREATE OR REPLACE FUNCTION,
-- REVOKE/GRANT; zero DROP TABLE / TRUNCATE).

-- ---------------------------------------------------------------------------
-- 1. Partial index for completed/rejected refund history tab
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_queue_tenant_refund_history
  ON public.queue_reservations (tenant_id, updated_at DESC, id DESC)
  WHERE refund_status IN ('completed', 'rejected');

-- ---------------------------------------------------------------------------
-- 2. Align transition_queue_status for staff-initiated cancellation_requested
--    (includes on_hold -> cancellation_requested, verifies paid non-cash ticket,
--     computes whole-Rupiah 10% fee, stores pre_refund_status, notifies customer)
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
    WHEN 'cancellation_requested' THEN p_new_status IN ('cancelled', 'checked_in')
    ELSE false
  END;

  IF NOT v_allowed THEN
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
       AND v_res.status IN ('checked_in', 'on_hold')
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
        v_notif_category := 'payment';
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
-- 3. public.get_partner_cancellation_requests (SECURITY INVOKER, live profiles check)
--    Returns pending_requests (FIFO) and history (newest first). Never leaks checkin_qr_token.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_cancellation_requests(
  p_tenant_id uuid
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
  v_pending_total integer := 0;
  v_pending_requests jsonb;
  v_history_total integer := 0;
  v_history jsonb;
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

  SELECT COUNT(*)::integer
  INTO v_pending_total
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.status = 'cancellation_requested';

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.updated_at ASC, sub.created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_pending_requests
  FROM (
    SELECT
      q.updated_at,
      q.created_at,
      q.id AS res_id,
      jsonb_build_object(
        'reservation_id', q.id,
        'tenant_id', q.tenant_id,
        'customer_id', q.customer_id,
        'ticket_number', q.ticket_number,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'booking_type', q.booking_type,
        'status', q.status,
        'pre_refund_status', q.pre_refund_status,
        'customer_name', q.customer_name,
        'customer_phone', q.customer_phone,
        'barber_name', b.name,
        'chair_number', b.chair_number,
        'service_name', s.name,
        'estimated_start_time', q.estimated_start_time,
        'estimated_duration', q.estimated_duration,
        'charged_price', q.charged_price,
        'cancellation_reason', q.cancellation_reason,
        'refund_status', q.refund_status,
        'refund_admin_fee', q.refund_admin_fee,
        'refund_amount', q.refund_amount,
        'refund_note', q.refund_note,
        'refund_proof_path', q.refund_proof_path,
        'payment_id', p.id,
        'payment_method', p.payment_method,
        'payment_status', p.status,
        'payment_amount', p.amount,
        'payment_received_amount', p.received_amount,
        'created_at', q.created_at,
        'updated_at', q.updated_at
      ) AS row_obj
    FROM public.queue_reservations q
    LEFT JOIN LATERAL (
      SELECT py.id, py.payment_method, py.status, py.amount, py.received_amount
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
      AND q.status = 'cancellation_requested'
    ORDER BY q.updated_at ASC, q.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  SELECT COUNT(*)::integer
  INTO v_history_total
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.refund_status IN ('completed', 'rejected')
    AND q.status <> 'cancellation_requested';

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.updated_at DESC, sub.res_id DESC),
    '[]'::jsonb
  )
  INTO v_history
  FROM (
    SELECT
      q.updated_at,
      q.id AS res_id,
      jsonb_build_object(
        'reservation_id', q.id,
        'tenant_id', q.tenant_id,
        'customer_id', q.customer_id,
        'ticket_number', q.ticket_number,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'booking_type', q.booking_type,
        'status', q.status,
        'pre_refund_status', q.pre_refund_status,
        'customer_name', q.customer_name,
        'customer_phone', q.customer_phone,
        'barber_name', b.name,
        'chair_number', b.chair_number,
        'service_name', s.name,
        'estimated_start_time', q.estimated_start_time,
        'estimated_duration', q.estimated_duration,
        'charged_price', q.charged_price,
        'cancellation_reason', q.cancellation_reason,
        'refund_status', q.refund_status,
        'refund_admin_fee', q.refund_admin_fee,
        'refund_amount', q.refund_amount,
        'refund_note', q.refund_note,
        'refund_proof_path', q.refund_proof_path,
        'payment_id', p.id,
        'payment_method', p.payment_method,
        'payment_status', p.status,
        'payment_amount', p.amount,
        'payment_received_amount', p.received_amount,
        'created_at', q.created_at,
        'updated_at', q.updated_at
      ) AS row_obj
    FROM public.queue_reservations q
    LEFT JOIN LATERAL (
      SELECT py.id, py.payment_method, py.status, py.amount, py.received_amount
      FROM public.payments py
      WHERE py.reservation_id = q.id
        AND py.tenant_id = q.tenant_id
      ORDER BY (py.status IN ('refunded', 'verified')) DESC, py.created_at DESC, py.id DESC
      LIMIT 1
    ) p ON true
    LEFT JOIN public.barbers b
      ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = p_tenant_id
      AND q.refund_status IN ('completed', 'rejected')
      AND q.status <> 'cancellation_requested'
    ORDER BY q.updated_at DESC, q.id DESC
    LIMIT 100
  ) sub;

  RETURN jsonb_build_object(
    'pending_total', v_pending_total,
    'pending_requests', v_pending_requests,
    'history_total', v_history_total,
    'history', v_history
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_cancellation_requests(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_cancellation_requests(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. public.approve_cancellation_refund
--    Authorizes caller BEFORE UUID lookup, validates uploader-owned refund proof
--    object in payment-proofs bucket, recomputes whole-Rupiah 10% fee server-side,
--    atomically marks payments.status='refunded' & queue_reservations='cancelled'.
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

  -- Strict lock order: queue_reservations -> payments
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
    refund_proof_path = v_clean_path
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
      'payment',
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
    'payment_status', 'refunded'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.approve_cancellation_refund(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_cancellation_refund(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. public.reject_cancellation_refund
--    Restores pre_refund_status ('checked_in' or 'on_hold'), keeps payment verified.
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
    refund_status = 'rejected',
    refund_note = v_clean_note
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
      'payment',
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
