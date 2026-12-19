-- Migration 16: Partner Payment Verification RPCs & Rejected Grace-Window Alignment
-- Strictly non-destructive (ADD COLUMN IF NOT EXISTS, partial unique index refresh,
-- CREATE OR REPLACE FUNCTION; zero DROP TABLE / TRUNCATE).
-- Security notes:
--   - get_partner_payment_verification_board runs SECURITY INVOKER (RLS enforces row isolation).
--   - All 4 mutating RPCs run SECURITY DEFINER with SET search_path = '', live public.profiles
--     role/tenant/suspension checks, active-tenant check, and strict lock order:
--     queue_reservations -> payments -> unmatched_payment_notifications.

-- ---------------------------------------------------------------------------
-- 1. Reconciliation note column & partial unique index covering rejected grace window
-- ---------------------------------------------------------------------------
ALTER TABLE public.unmatched_payment_notifications
  ADD COLUMN IF NOT EXISTS reconciliation_note text;

DROP INDEX IF EXISTS public.idx_unique_pending_amount_per_tenant;
CREATE UNIQUE INDEX idx_unique_pending_amount_per_tenant
  ON public.payments (tenant_id, amount)
  WHERE status IN ('pending', 'proof_submitted', 'rejected');

-- ---------------------------------------------------------------------------
-- 2. Align create_reservation_atomic unique-code check with rejected grace window
--    (service_role ONLY; exact Migration 7 body + 'rejected' predicate)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_reservation_atomic(
  p_tenant_id uuid,
  p_customer_id uuid,
  p_created_by_user_id uuid,
  p_barber_id uuid,
  p_service_id uuid,
  p_additional_services jsonb,
  p_queue_date date,
  p_customer_name text,
  p_customer_phone text,
  p_notes text,
  p_booking_type text,
  p_is_smart_dispatch boolean,
  p_payment_method text,
  p_complexity_score_snapshot numeric,
  p_barber_speed_snapshot numeric,
  p_fuzzy_crisp_duration numeric,
  p_estimated_duration integer,
  p_estimated_start_time timestamptz,
  p_dispatch_backlog_snapshot jsonb DEFAULT NULL,
  p_booking_latency_ms numeric DEFAULT NULL,
  p_qris_dynamic_payload text DEFAULT NULL,
  p_expires_minutes integer DEFAULT 15
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tenant public.tenants%ROWTYPE;
  v_barber public.barbers%ROWTYPE;
  v_service public.services%ROWTYPE;
  v_override_price numeric(12, 2);
  v_base_service_price numeric(12, 2);
  v_additional_ids uuid[] := ARRAY[]::uuid[];
  v_canonical_additional jsonb := '[]'::jsonb;
  v_additional_elem jsonb;
  v_raw_add_id text;
  v_add_uuid uuid;
  v_add_name text;
  v_add_service_price numeric(12, 2);
  v_additional_total numeric(12, 2) := 0;
  v_selection_fee numeric(12, 2) := 0;
  v_charged_price numeric(12, 2);
  v_prefix text;
  v_seq integer;
  v_ticket_number text;
  v_unique_code integer := 0;
  v_code_found boolean := false;
  v_candidate integer;
  v_res_status text;
  v_pay_status text;
  v_expires_at timestamptz;
  v_arrived_at timestamptz;
  v_reservation public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
BEGIN
  IF p_booking_type NOT IN ('online', 'walk_in') THEN
    RAISE EXCEPTION 'Invalid booking_type: %', p_booking_type USING ERRCODE = '22023';
  END IF;
  IF p_payment_method NOT IN ('qris', 'cash', 'transfer_manual') THEN
    RAISE EXCEPTION 'Invalid payment_method: %', p_payment_method USING ERRCODE = '22023';
  END IF;

  -- Tenant-scoped advisory lock matches book_queue_atomic and protects cross-date unique payment amounts
  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  SELECT * INTO v_tenant FROM public.tenants WHERE id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found or inactive' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_barber FROM public.barbers
  WHERE id = p_barber_id AND tenant_id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Barber not found or inactive for tenant' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_service FROM public.services
  WHERE id = p_service_id AND tenant_id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service not found or inactive for tenant' USING ERRCODE = 'P0002';
  END IF;

  -- Authoritative primary service price + per-barber override
  SELECT bsp.price INTO v_override_price
  FROM public.barber_service_prices bsp
  WHERE bsp.tenant_id = p_tenant_id
    AND bsp.barber_id = p_barber_id
    AND bsp.service_id = p_service_id;

  v_base_service_price := COALESCE(v_override_price, v_service.price);

  -- Strict validation & canonicalization of additional_services
  IF p_additional_services IS NOT NULL THEN
    IF jsonb_typeof(p_additional_services) <> 'array' THEN
      RAISE EXCEPTION 'invalid_additional_service: expected JSON array'
        USING ERRCODE = '22023';
    END IF;
    IF jsonb_array_length(p_additional_services) > 10 THEN
      RAISE EXCEPTION 'invalid_additional_service: max 10 additional services allowed'
        USING ERRCODE = '22023';
    END IF;

    FOR v_additional_elem IN SELECT * FROM jsonb_array_elements(p_additional_services) LOOP
      IF jsonb_typeof(v_additional_elem) = 'string' THEN
        v_raw_add_id := trim(COALESCE(v_additional_elem #>> '{}', ''));
      ELSIF jsonb_typeof(v_additional_elem) = 'object'
            AND (v_additional_elem ? 'service_id')
            AND jsonb_typeof(v_additional_elem -> 'service_id') = 'string' THEN
        v_raw_add_id := trim(COALESCE(v_additional_elem ->> 'service_id', ''));
      ELSE
        RAISE EXCEPTION 'invalid_additional_service: each item must be a service UUID or object with string service_id'
          USING ERRCODE = '22023';
      END IF;

      IF v_raw_add_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RAISE EXCEPTION 'invalid_additional_service: malformed service UUID %', v_raw_add_id
          USING ERRCODE = '22023';
      END IF;

      v_add_uuid := v_raw_add_id::uuid;
      IF v_add_uuid = p_service_id OR v_add_uuid = ANY(v_additional_ids) THEN
        CONTINUE;
      END IF;

      SELECT s.name, COALESCE(bsp.price, s.price)
      INTO v_add_name, v_add_service_price
      FROM public.services s
      LEFT JOIN public.barber_service_prices bsp
        ON bsp.tenant_id = p_tenant_id
       AND bsp.barber_id = p_barber_id
       AND bsp.service_id = s.id
      WHERE s.id = v_add_uuid
        AND s.tenant_id = p_tenant_id
        AND s.is_active = true;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid_additional_service: service % not found or inactive for tenant', v_add_uuid
          USING ERRCODE = '22023';
      END IF;

      v_additional_ids := array_append(v_additional_ids, v_add_uuid);
      v_additional_total := v_additional_total + v_add_service_price;
      v_canonical_additional := v_canonical_additional || jsonb_build_array(
        jsonb_build_object(
          'service_id', v_add_uuid,
          'name', v_add_name,
          'price', v_add_service_price
        )
      );
    END LOOP;
  END IF;

  IF NOT COALESCE(p_is_smart_dispatch, false) THEN
    v_selection_fee := v_tenant.barber_selection_fee;
  END IF;
  v_charged_price := v_base_service_price + v_additional_total + v_selection_fee;

  -- Generate collision-free daily ticket number
  v_prefix := CASE WHEN p_booking_type = 'walk_in' THEN 'W-' ELSE 'S-' END;
  SELECT COALESCE(MAX(NULLIF(regexp_replace(q.ticket_number, '\D', '', 'g'), '')::integer), 0) + 1
  INTO v_seq
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = p_queue_date
    AND q.booking_type = p_booking_type;

  v_ticket_number := v_prefix || lpad(v_seq::text, 2, '0');

  -- State & unique code allocation (includes rejected payments inside 15-minute re-upload grace window)
  IF p_booking_type = 'walk_in' AND p_payment_method = 'cash' THEN
    v_res_status := 'checked_in';
    v_pay_status := 'verified';
    v_expires_at := NULL;
    v_arrived_at := now();
    v_unique_code := 0;
    v_code_found := true;
  ELSE
    v_res_status := CASE WHEN p_booking_type = 'walk_in' THEN 'checked_in' ELSE 'waiting' END;
    v_pay_status := 'pending';
    v_expires_at := now() + make_interval(mins => GREATEST(1, p_expires_minutes));
    v_arrived_at := CASE WHEN p_booking_type = 'walk_in' THEN now() ELSE NULL END;

    FOR v_candidate IN 1..999 LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.payments py
        WHERE py.tenant_id = p_tenant_id
          AND py.status IN ('pending', 'proof_submitted', 'rejected')
          AND py.amount = (v_charged_price + v_candidate)
      ) THEN
        v_unique_code := v_candidate;
        v_code_found := true;
        EXIT;
      END IF;
    END LOOP;

    IF NOT v_code_found THEN
      RAISE EXCEPTION 'unique_code_exhausted: all 999 active payment slots are occupied for tenant %', p_tenant_id
        USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.queue_reservations (
    tenant_id,
    customer_id,
    created_by_user_id,
    barber_id,
    service_id,
    additional_services,
    queue_date,
    ticket_number,
    customer_name,
    customer_phone,
    notes,
    booking_type,
    is_smart_dispatch,
    status,
    charged_price,
    barber_selection_fee,
    complexity_score_snapshot,
    barber_speed_snapshot,
    fuzzy_crisp_duration,
    estimated_duration,
    estimated_start_time,
    arrived_at,
    expires_at,
    dispatch_backlog_snapshot,
    booking_latency_ms
  )
  VALUES (
    p_tenant_id,
    p_customer_id,
    p_created_by_user_id,
    p_barber_id,
    p_service_id,
    v_canonical_additional,
    p_queue_date,
    v_ticket_number,
    trim(p_customer_name),
    NULLIF(trim(COALESCE(p_customer_phone, '')), ''),
    NULLIF(trim(COALESCE(p_notes, '')), ''),
    p_booking_type,
    COALESCE(p_is_smart_dispatch, false),
    v_res_status,
    v_charged_price,
    v_selection_fee,
    p_complexity_score_snapshot,
    p_barber_speed_snapshot,
    p_fuzzy_crisp_duration,
    p_estimated_duration,
    p_estimated_start_time,
    v_arrived_at,
    v_expires_at,
    p_dispatch_backlog_snapshot,
    p_booking_latency_ms
  )
  RETURNING * INTO v_reservation;

  INSERT INTO public.payments (
    tenant_id,
    reservation_id,
    payment_method,
    base_amount,
    unique_code,
    amount,
    qris_dynamic_payload,
    status,
    verified_by_user_id,
    verified_at,
    expires_at
  )
  VALUES (
    p_tenant_id,
    v_reservation.id,
    p_payment_method,
    v_charged_price,
    v_unique_code,
    v_charged_price + v_unique_code,
    p_qris_dynamic_payload,
    v_pay_status,
    CASE WHEN v_pay_status = 'verified' THEN p_created_by_user_id ELSE NULL END,
    CASE WHEN v_pay_status = 'verified' THEN now() ELSE NULL END,
    v_expires_at
  )
  RETURNING * INTO v_payment;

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
    p_tenant_id,
    v_reservation.id,
    NULL,
    v_res_status,
    COALESCE(p_created_by_user_id, p_customer_id),
    trim(p_customer_name),
    CASE WHEN p_booking_type = 'walk_in' THEN 'Walk-in created at cashier' ELSE 'Online reservation created' END
  );

  RETURN jsonb_build_object(
    'reservation_id', v_reservation.id,
    'payment_id', v_payment.id,
    'tenant_id', v_reservation.tenant_id,
    'barber_id', v_reservation.barber_id,
    'barber_name', v_barber.name,
    'chair_number', v_barber.chair_number,
    'service_id', v_reservation.service_id,
    'service_name', v_service.name,
    'queue_date', v_reservation.queue_date,
    'ticket_number', v_reservation.ticket_number,
    'status', v_reservation.status,
    'payment_status', v_payment.status,
    'base_amount', v_payment.base_amount,
    'unique_code', v_payment.unique_code,
    'expected_amount', v_payment.amount,
    'estimated_duration', v_reservation.estimated_duration,
    'fuzzy_crisp_duration', v_reservation.fuzzy_crisp_duration,
    'estimated_start_time', v_reservation.estimated_start_time,
    'checkin_qr_token', v_reservation.checkin_qr_token,
    'expires_at', v_reservation.expires_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_reservation_atomic(
  uuid, uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, text,
  numeric, numeric, numeric, integer, timestamptz, jsonb, numeric, text, integer
) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.create_reservation_atomic(
  uuid, uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, text,
  numeric, numeric, numeric, integer, timestamptz, jsonb, numeric, text, integer
) TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Align expire_stale_waiting_reservations with rejected grace window
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.expire_stale_waiting_reservations()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count integer := 0;
  v_row record;
  v_has_protected_payment boolean;
BEGIN
  FOR v_row IN
    SELECT q.id AS reservation_id, q.tenant_id, q.status AS old_status
    FROM public.queue_reservations q
    WHERE q.status = 'waiting'
      AND q.expires_at IS NOT NULL
      AND q.expires_at < now()
      AND NOT EXISTS (
        SELECT 1 FROM public.payments p
        WHERE p.reservation_id = q.id
          AND p.tenant_id = q.tenant_id
          AND p.status IN ('verified', 'proof_submitted')
      )
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM 1
      FROM public.payments p
      WHERE p.reservation_id = v_row.reservation_id
        AND p.tenant_id = v_row.tenant_id
      FOR UPDATE NOWAIT;
    EXCEPTION
      WHEN lock_not_available THEN
        CONTINUE;
    END;

    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.reservation_id = v_row.reservation_id
        AND p.tenant_id = v_row.tenant_id
        AND p.status IN ('verified', 'proof_submitted')
    ) INTO v_has_protected_payment;

    IF v_has_protected_payment THEN
      CONTINUE;
    END IF;

    UPDATE public.payments
    SET status = 'expired'
    WHERE reservation_id = v_row.reservation_id
      AND tenant_id = v_row.tenant_id
      AND status IN ('pending', 'rejected');

    UPDATE public.queue_reservations
    SET
      status = 'cancelled',
      cancellation_reason = 'Batas waktu pembayaran QRIS 15 menit habis'
    WHERE id = v_row.reservation_id
      AND status = 'waiting';

    IF FOUND THEN
      INSERT INTO public.queue_logs (
        tenant_id,
        reservation_id,
        old_status,
        new_status,
        actor_name,
        note
      )
      VALUES (
        v_row.tenant_id,
        v_row.reservation_id,
        v_row.old_status,
        'cancelled',
        'system_expiry',
        'Auto-expired after 15-minute payment window'
      );

      v_count := v_count + 1;
    END IF;
  END LOOP;

  UPDATE public.payments
  SET status = 'expired'
  WHERE status IN ('pending', 'rejected')
    AND expires_at IS NOT NULL
    AND expires_at < now()
    AND NOT EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.id = payments.reservation_id
        AND q.status IN ('in_service', 'completed')
    );

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_waiting_reservations() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_stale_waiting_reservations() TO service_role;

-- ---------------------------------------------------------------------------
-- 4. Update submit_payment_proof: enforce grace expires_at for rejected AND
--    touch queue_reservations.updated_at for Realtime listeners
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_payment_proof(
  p_payment_id uuid,
  p_proof_storage_path text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_clean_path text;
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_expected_prefix text;
  v_suffix text;
  v_old_payment_status text;
  v_actor_name text;
  v_log_note text;
  v_constraint text;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  v_clean_path := trim(COALESCE(p_proof_storage_path, ''));
  IF v_clean_path = ''
     OR char_length(v_clean_path) > 255
     OR strpos(v_clean_path, '..') > 0
     OR strpos(v_clean_path, E'\\') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- Lock order: queue_reservations -> payments (prevents deadlock with webhook & expiry cron).
  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_res_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.customer_id IS DISTINCT FROM v_caller_uid THEN
    RAISE EXCEPTION 'forbidden_payment_access' USING ERRCODE = '42501';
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

  -- Strict canonical path check + disallow reusing the exact rejected object path.
  v_expected_prefix := v_payment.tenant_id::text || '/' || v_caller_uid::text || '/' || v_payment.id::text || '_';
  IF left(v_clean_path, char_length(v_expected_prefix)) <> v_expected_prefix THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  v_suffix := substr(v_clean_path, char_length(v_expected_prefix) + 1);
  IF v_suffix !~* '^[0-9]{10,16}\.(jpg|jpeg|png|webp)$' OR strpos(v_suffix, '..') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF v_payment.proof_storage_path IS NOT NULL AND v_clean_path = v_payment.proof_storage_path THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'payment-proofs'
      AND o.name = v_clean_path
      AND COALESCE(o.owner_id, o.owner::text) = v_caller_uid::text
  ) THEN
    RAISE EXCEPTION 'proof_file_not_found' USING ERRCODE = '22023';
  END IF;

  IF v_payment.payment_method = 'cash' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status = 'proof_submitted'
     OR (v_payment.status = 'pending' AND v_payment.proof_locked = true) THEN
    RAISE EXCEPTION 'proof_already_submitted' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status IN ('expired', 'refunded') THEN
    RAISE EXCEPTION 'payment_expired' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  -- Enforce expiry window for both pending and rejected (15-minute re-upload grace window).
  IF v_payment.status IN ('pending', 'rejected')
     AND (
       (v_payment.expires_at IS NOT NULL AND v_payment.expires_at <= now())
       OR (v_res.expires_at IS NOT NULL AND v_res.expires_at <= now())
     ) THEN
    RAISE EXCEPTION 'payment_expired' USING ERRCODE = 'P0001';
  END IF;

  v_old_payment_status := v_payment.status;

  BEGIN
    UPDATE public.payments
    SET
      proof_storage_path = v_clean_path,
      status = 'proof_submitted',
      proof_locked = true,
      rejection_reason = NULL
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'idx_unique_pending_amount_per_tenant' THEN
        RAISE EXCEPTION 'payment_amount_conflict' USING ERRCODE = 'P0001';
      END IF;
      RAISE;
  END;

  UPDATE public.queue_reservations
  SET updated_at = now()
  WHERE id = v_res.id;

  SELECT p.full_name INTO v_actor_name
  FROM public.profiles p
  WHERE p.id = v_caller_uid;

  v_log_note := CASE
    WHEN v_old_payment_status = 'rejected' THEN 'Pelanggan mengunggah ulang bukti pembayaran setelah penolakan'
    ELSE 'Pelanggan mengunggah bukti pembayaran'
  END;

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
    v_res.status,
    v_caller_uid,
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
    v_log_note
  );

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_payment.reservation_id,
    'tenant_id', v_payment.tenant_id,
    'status', v_payment.status,
    'proof_storage_path', v_payment.proof_storage_path,
    'proof_locked', v_payment.proof_locked,
    'updated_at', v_payment.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_payment_proof(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_payment_proof(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. public.get_partner_payment_verification_board(p_tenant_id uuid)
--    Single round-trip 3-tab board (SECURITY INVOKER; RLS enforces isolation)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_payment_verification_board(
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
  v_active_qris jsonb;
  v_unmatched jsonb;
  v_manual_proofs jsonb;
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

  SELECT p.role, p.tenant_id, p.is_suspended
  INTO v_profile
  FROM public.profiles p
  WHERE p.id = v_uid;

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

  SELECT COALESCE(jsonb_agg(row_obj), '[]'::jsonb)
  INTO v_active_qris
  FROM (
    SELECT jsonb_build_object(
      'payment_id', p.id,
      'reservation_id', q.id,
      'tenant_id', q.tenant_id,
      'ticket_number', q.ticket_number,
      'customer_name', q.customer_name,
      'customer_phone', q.customer_phone,
      'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
      'estimated_start_time', q.estimated_start_time,
      'estimated_duration', q.estimated_duration,
      'barber_name', b.name,
      'chair_number', b.chair_number,
      'service_name', s.name,
      'payment_method', p.payment_method,
      'payment_status', p.status,
      'base_amount', p.base_amount,
      'unique_code', p.unique_code,
      'amount', p.amount,
      'proof_storage_path', p.proof_storage_path,
      'proof_locked', p.proof_locked,
      'rejection_reason', p.rejection_reason,
      'expires_at', COALESCE(p.expires_at, q.expires_at),
      'created_at', p.created_at,
      'updated_at', p.updated_at
    ) AS row_obj
    FROM public.queue_reservations q
    JOIN LATERAL (
      SELECT py.*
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
      AND q.status = 'waiting'
      AND p.status IN ('pending', 'rejected')
    ORDER BY q.queue_date ASC, q.estimated_start_time ASC, q.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  SELECT COALESCE(jsonb_agg(row_obj), '[]'::jsonb)
  INTO v_unmatched
  FROM (
    SELECT jsonb_build_object(
      'id', u.id,
      'tenant_id', u.tenant_id,
      'dompetku_tx_id', u.dompetku_tx_id,
      'amount', u.amount,
      'app_source', u.app_source,
      'payer_name', u.payer_name,
      'raw_message', u.raw_message,
      'received_at', u.received_at
    ) AS row_obj
    FROM public.unmatched_payment_notifications u
    WHERE u.tenant_id = p_tenant_id
      AND u.is_reconciled = false
    ORDER BY u.received_at DESC, u.id DESC
    LIMIT 100
  ) sub;

  SELECT COALESCE(jsonb_agg(row_obj), '[]'::jsonb)
  INTO v_manual_proofs
  FROM (
    SELECT jsonb_build_object(
      'payment_id', p.id,
      'reservation_id', q.id,
      'tenant_id', q.tenant_id,
      'ticket_number', q.ticket_number,
      'customer_name', q.customer_name,
      'customer_phone', q.customer_phone,
      'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
      'estimated_start_time', q.estimated_start_time,
      'estimated_duration', q.estimated_duration,
      'barber_name', b.name,
      'chair_number', b.chair_number,
      'service_name', s.name,
      'payment_method', p.payment_method,
      'payment_status', p.status,
      'base_amount', p.base_amount,
      'unique_code', p.unique_code,
      'amount', p.amount,
      'proof_storage_path', p.proof_storage_path,
      'proof_locked', p.proof_locked,
      'rejection_reason', p.rejection_reason,
      'expires_at', COALESCE(p.expires_at, q.expires_at),
      'created_at', p.created_at,
      'updated_at', p.updated_at
    ) AS row_obj
    FROM public.queue_reservations q
    JOIN LATERAL (
      SELECT py.*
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
      AND q.status = 'waiting'
      AND p.status = 'proof_submitted'
    ORDER BY p.updated_at ASC, p.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  RETURN jsonb_build_object(
    'active_qris', v_active_qris,
    'unmatched_notifications', v_unmatched,
    'manual_proofs', v_manual_proofs
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_payment_verification_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_payment_verification_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. public.verify_payment_manual(p_payment_id uuid, p_note text DEFAULT NULL)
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
  v_clean_note text := NULLIF(trim(COALESCE(p_note, '')), '');
  v_amount_label text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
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
  WHERE p.id = p_payment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(v_lookup_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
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

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = v_lookup_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  -- Unified lock order: queue_reservations -> payments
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

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.payments
  SET
    status = 'verified',
    proof_locked = true,
    rejection_reason = NULL,
    verified_by_user_id = v_uid,
    verified_at = now()
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  UPDATE public.queue_reservations
  SET status = 'checked_in'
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
    'checked_in',
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    COALESCE(v_clean_note, 'Pembayaran diverifikasi manual oleh staf mitra')
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(v_payment.amount, 'FM999,999,999')), ',', '.');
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
    'reservation_status', 'checked_in',
    'verified_at', v_payment.verified_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_payment_manual(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_payment_manual(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. public.reject_payment_proof(p_payment_id uuid, p_reason text)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reject_payment_proof(
  p_payment_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_reason text := trim(COALESCE(p_reason, ''));
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_grace_expires timestamptz;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  IF char_length(v_reason) < 5 OR char_length(v_reason) > 300 THEN
    RAISE EXCEPTION 'invalid_rejection_reason' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(v_lookup_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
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

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = v_lookup_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  -- Unified lock order: queue_reservations -> payments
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

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status <> 'proof_submitted' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  -- 15-minute grace window so customer can re-upload a clearer/corrected proof.
  v_grace_expires := GREATEST(COALESCE(v_res.expires_at, now()), now() + interval '15 minutes');

  UPDATE public.payments
  SET
    status = 'rejected',
    proof_locked = false,
    rejection_reason = v_reason,
    expires_at = v_grace_expires
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  UPDATE public.queue_reservations
  SET
    expires_at = v_grace_expires,
    updated_at = now()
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
    v_res.status,
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    'Bukti transfer ditolak: ' || v_reason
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
      'Bukti Pembayaran ' || v_res.ticket_number || ' Ditolak',
      'Alasan: ' || v_reason || '. Silakan unggah ulang bukti dalam 15 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'rejection_reason', v_payment.rejection_reason,
    'expires_at', v_grace_expires
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reject_payment_proof(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_payment_proof(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. public.reconcile_unmatched_payment(p_unmatched_id uuid, p_reservation_id uuid, p_note text)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reconcile_unmatched_payment(
  p_unmatched_id uuid,
  p_reservation_id uuid,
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
  v_unmatched public.unmatched_payment_notifications%ROWTYPE;
  v_clean_note text := NULLIF(trim(COALESCE(p_note, '')), '');
  v_final_note text;
  v_delta numeric(12, 2);
  v_constraint text;
  v_amount_label text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_unmatched_id IS NULL OR p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_reconciliation_note' USING ERRCODE = '22023';
  END IF;

  SELECT u.tenant_id INTO v_lookup_tenant_id
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(v_lookup_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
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

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = v_lookup_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  -- Unified lock order: queue_reservations -> payments -> unmatched_payment_notifications
  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_lookup_tenant_id
  ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_unmatched
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND u.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_unmatched.is_reconciled THEN
    RAISE EXCEPTION 'already_reconciled' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  v_delta := v_unmatched.amount - v_payment.amount;
  v_final_note := COALESCE(v_clean_note, 'Dicocokkan manual dengan notifikasi DompetKu');
  IF v_delta <> 0 THEN
    v_final_note := v_final_note || ' (Selisih nominal: Rp ' || v_delta::text || ')';
  END IF;

  BEGIN
    UPDATE public.payments
    SET
      status = 'verified',
      proof_locked = true,
      rejection_reason = NULL,
      dompetku_tx_id = v_unmatched.dompetku_tx_id,
      app_source = v_unmatched.app_source,
      payer_name = COALESCE(v_unmatched.payer_name, payer_name),
      verified_by_user_id = v_uid,
      verified_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'idx_unique_dompetku_tx_per_tenant' THEN
        RAISE EXCEPTION 'dompetku_tx_already_used' USING ERRCODE = 'P0001';
      END IF;
      RAISE;
  END;

  UPDATE public.queue_reservations
  SET status = 'checked_in'
  WHERE id = v_res.id;

  UPDATE public.unmatched_payment_notifications
  SET
    is_reconciled = true,
    reconciled_reservation_id = v_res.id,
    reconciled_by_user_id = v_uid,
    reconciled_at = now(),
    reconciliation_note = left(v_final_note, 380)
  WHERE id = v_unmatched.id;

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
    'checked_in',
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    v_final_note || ' [TX ' || v_unmatched.dompetku_tx_id || ']'
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(v_unmatched.amount, 'FM999,999,999')), ',', '.');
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
      'Mutasi Rp' || v_amount_label || ' via ' || v_unmatched.app_source || ' sudah dicocokkan oleh kasir. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'unmatched_id', v_unmatched.id,
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'reservation_status', 'checked_in',
    'amount_delta', v_delta
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. public.dismiss_unmatched_payment(p_unmatched_id uuid, p_note text)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.dismiss_unmatched_payment(
  p_unmatched_id uuid,
  p_note text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_clean_note text := trim(COALESCE(p_note, ''));
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_unmatched public.unmatched_payment_notifications%ROWTYPE;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_unmatched_id IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF char_length(v_clean_note) < 3 OR char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_reconciliation_note' USING ERRCODE = '22023';
  END IF;

  SELECT u.tenant_id INTO v_lookup_tenant_id
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(v_lookup_tenant_id)) THEN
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
      AND v_profile.tenant_id = v_lookup_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_unmatched
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND u.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_unmatched.is_reconciled THEN
    RAISE EXCEPTION 'already_reconciled' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.unmatched_payment_notifications
  SET
    is_reconciled = true,
    reconciled_reservation_id = NULL,
    reconciled_by_user_id = v_uid,
    reconciled_at = now(),
    reconciliation_note = v_clean_note
  WHERE id = v_unmatched.id
  RETURNING * INTO v_unmatched;

  RETURN jsonb_build_object(
    'unmatched_id', v_unmatched.id,
    'tenant_id', v_unmatched.tenant_id,
    'is_reconciled', v_unmatched.is_reconciled,
    'reconciled_at', v_unmatched.reconciled_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.dismiss_unmatched_payment(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dismiss_unmatched_payment(uuid, text) TO authenticated;
