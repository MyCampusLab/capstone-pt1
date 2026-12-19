-- Migration 4: Concurrency-Safe Atomic RPCs & Barber Self-Update Guard
-- Security rules:
--   - SECURITY DEFINER functions strictly use SET search_path = ''
--   - Revoke EXECUTE from PUBLIC and grant ONLY to required roles
--   - Enforce caller auth.uid()/role/tenant checks inside every authenticated RPC

-- ---------------------------------------------------------------------------
-- 0. Defense-in-depth trigger: barberman updating own row may ONLY change shift/avatar
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_barber_self_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_role text;
BEGIN
  v_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', '');
  IF current_user = 'authenticated' AND v_role = 'barberman' THEN
    IF NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.name IS DISTINCT FROM OLD.name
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

CREATE TRIGGER trg_barbers_guard_self_update
  BEFORE UPDATE ON public.barbers
  FOR EACH ROW EXECUTE FUNCTION private.guard_barber_self_update();

-- ---------------------------------------------------------------------------
-- 1. create_reservation_atomic (service_role ONLY — invoked by Edge Function book-queue)
--    Server resolves exact price + per-barber override, locks daily ticket counter,
--    allocates collision-free unique code (1..50, fallback 51..999), inserts queue +
--    payment + initial queue_log in ONE ACID transaction.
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

  -- Serialize daily ticket + unique-code allocation per tenant & queue_date
  PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':' || p_queue_date::text, 0));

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

  -- Resolve authoritative per-barber tariff override (e.g., Febrian owner pricing)
  SELECT bsp.price INTO v_override_price
  FROM public.barber_service_prices bsp
  WHERE bsp.tenant_id = p_tenant_id
    AND bsp.barber_id = p_barber_id
    AND bsp.service_id = p_service_id;

  v_base_service_price := COALESCE(v_override_price, v_service.price);
  IF NOT p_is_smart_dispatch THEN
    v_selection_fee := v_tenant.barber_selection_fee;
  END IF;
  v_charged_price := v_base_service_price + v_selection_fee;

  -- Generate collision-free daily ticket number
  v_prefix := CASE WHEN p_booking_type = 'walk_in' THEN 'W-' ELSE 'S-' END;
  SELECT COALESCE(MAX(NULLIF(regexp_replace(q.ticket_number, '\D', '', 'g'), '')::integer), 0) + 1
  INTO v_seq
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = p_queue_date
    AND q.booking_type = p_booking_type;

  v_ticket_number := v_prefix || lpad(v_seq::text, 2, '0');

  -- State & unique code allocation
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

    -- Prefer 1..50, fallback 51..999; explicit failure when exhausted
    FOR v_candidate IN 1..999 LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.payments py
        WHERE py.tenant_id = p_tenant_id
          AND py.status IN ('pending', 'proof_submitted')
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
    COALESCE(p_additional_services, '[]'::jsonb),
    p_queue_date,
    v_ticket_number,
    trim(p_customer_name),
    NULLIF(trim(COALESCE(p_customer_phone, '')), ''),
    NULLIF(trim(COALESCE(p_notes, '')), ''),
    p_booking_type,
    p_is_smart_dispatch,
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
-- 2. transition_queue_status (strict RBAC + state machine + stopwatch precision)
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
  v_res public.queue_reservations%ROWTYPE;
  v_caller_uid uuid;
  v_jwt_role text;
  v_caller_role text;
  v_caller_tenant uuid;
  v_is_suspended boolean;
  v_is_own_barber boolean := false;
  v_allowed boolean := false;
  v_actual_secs integer;
  v_actual_mins numeric(6, 2);
  v_actor_name text;
BEGIN
  IF p_new_status NOT IN ('waiting', 'checked_in', 'in_service', 'completed', 'cancelled', 'on_hold', 'cancellation_requested') THEN
    RAISE EXCEPTION 'Invalid target status: %', p_new_status USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations
  WHERE id = p_reservation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found' USING ERRCODE = 'P0002';
  END IF;

  v_caller_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) ->> 'role', '');

  IF v_jwt_role <> 'service_role' THEN
    IF v_caller_uid IS NULL THEN
      RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_caller_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
    v_caller_tenant := NULLIF((SELECT auth.jwt()) -> 'app_metadata' ->> 'tenant_id', '')::uuid;
    v_is_suspended := COALESCE(((SELECT auth.jwt()) -> 'app_metadata' ->> 'is_suspended')::boolean, false);

    IF v_is_suspended THEN
      RAISE EXCEPTION 'Account is suspended' USING ERRCODE = '42501';
    END IF;

    IF v_caller_role = 'super_admin' THEN
      -- allowed
      NULL;
    ELSIF v_caller_role IN ('admin_owner', 'cashier') AND v_caller_tenant = v_res.tenant_id THEN
      -- allowed
      NULL;
    ELSIF v_caller_role = 'barberman' AND v_caller_tenant = v_res.tenant_id THEN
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
    ELSE
      RAISE EXCEPTION 'Forbidden to transition this reservation' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- Strict state-machine allowlist
  v_allowed := CASE v_res.status
    WHEN 'waiting' THEN p_new_status IN ('checked_in', 'cancelled')
    WHEN 'checked_in' THEN p_new_status IN ('in_service', 'on_hold', 'cancelled', 'cancellation_requested')
    WHEN 'on_hold' THEN p_new_status IN ('checked_in', 'in_service', 'cancelled')
    WHEN 'in_service' THEN p_new_status = 'completed'
    WHEN 'cancellation_requested' THEN p_new_status IN ('cancelled', 'checked_in')
    ELSE false
  END;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Invalid status transition: % -> %', v_res.status, p_new_status
      USING ERRCODE = '22023';
  END IF;

  IF p_new_status = 'completed' THEN
    v_actual_secs := GREATEST(0, EXTRACT(EPOCH FROM (now() - COALESCE(v_res.actual_start_time, now())))::integer);
    v_actual_mins := ROUND((v_actual_secs / 60.0)::numeric, 2);
  END IF;

  UPDATE public.queue_reservations
  SET
    status = p_new_status,
    actual_start_time = CASE WHEN p_new_status = 'in_service' THEN COALESCE(actual_start_time, now()) ELSE actual_start_time END,
    actual_end_time = CASE WHEN p_new_status = 'completed' THEN now() ELSE actual_end_time END,
    actual_duration_seconds = CASE WHEN p_new_status = 'completed' THEN v_actual_secs ELSE actual_duration_seconds END,
    actual_duration = CASE WHEN p_new_status = 'completed' THEN v_actual_mins ELSE actual_duration END
  WHERE id = v_res.id;

  SELECT full_name INTO v_actor_name FROM public.profiles WHERE id = v_caller_uid;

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
    COALESCE(v_actor_name, 'system'),
    p_note
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'old_status', v_res.status,
    'new_status', p_new_status,
    'actual_duration_seconds', v_actual_secs,
    'actual_duration', v_actual_mins
  );
END;
$$;

REVOKE ALL ON FUNCTION public.transition_queue_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transition_queue_status(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. record_physical_checkin (cashier/admin scans H-10 QR token)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_physical_checkin(p_qr_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_res public.queue_reservations%ROWTYPE;
  v_caller_uid uuid;
  v_jwt_role text;
  v_caller_role text;
  v_caller_tenant uuid;
  v_is_suspended boolean;
  v_old_status text;
  v_new_status text;
  v_actor_name text;
BEGIN
  SELECT * INTO v_res
  FROM public.queue_reservations
  WHERE checkin_qr_token = p_qr_token
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Check-in QR token not found' USING ERRCODE = 'P0002';
  END IF;

  v_caller_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) ->> 'role', '');

  IF v_jwt_role <> 'service_role' THEN
    IF v_caller_uid IS NULL THEN
      RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_caller_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
    v_caller_tenant := NULLIF((SELECT auth.jwt()) -> 'app_metadata' ->> 'tenant_id', '')::uuid;
    v_is_suspended := COALESCE(((SELECT auth.jwt()) -> 'app_metadata' ->> 'is_suspended')::boolean, false);

    IF v_is_suspended OR NOT (
      v_caller_role = 'super_admin'
      OR (v_caller_role IN ('admin_owner', 'cashier') AND v_caller_tenant = v_res.tenant_id)
    ) THEN
      RAISE EXCEPTION 'Forbidden to check in reservation for this tenant' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF v_res.status NOT IN ('checked_in', 'on_hold') THEN
    RAISE EXCEPTION 'Reservation status % is not eligible for physical check-in', v_res.status
      USING ERRCODE = '22023';
  END IF;

  v_old_status := v_res.status;
  v_new_status := 'checked_in';

  UPDATE public.queue_reservations
  SET
    arrived_at = COALESCE(arrived_at, now()),
    status = v_new_status
  WHERE id = v_res.id
  RETURNING * INTO v_res;

  SELECT full_name INTO v_actor_name FROM public.profiles WHERE id = v_caller_uid;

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
    v_new_status,
    v_caller_uid,
    COALESCE(v_actor_name, 'cashier'),
    'Physical H-10 QR check-in verified'
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'ticket_number', v_res.ticket_number,
    'status', v_res.status,
    'arrived_at', v_res.arrived_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.record_physical_checkin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_physical_checkin(text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. expire_stale_waiting_reservations (service_role / cron ONLY)
--    Expires pending payments AND cancels waiting reservations atomically.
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
BEGIN
  FOR v_row IN
    SELECT q.id AS reservation_id, q.tenant_id, q.status AS old_status
    FROM public.queue_reservations q
    WHERE q.status = 'waiting'
      AND q.expires_at IS NOT NULL
      AND q.expires_at < now()
    FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.payments
    SET status = 'expired'
    WHERE reservation_id = v_row.reservation_id
      AND tenant_id = v_row.tenant_id
      AND status = 'pending';

    UPDATE public.queue_reservations
    SET
      status = 'cancelled',
      cancellation_reason = 'Batas waktu pembayaran QRIS 15 menit habis'
    WHERE id = v_row.reservation_id;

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
  END LOOP;

  -- Also expire orphan pending payments whose expires_at passed
  UPDATE public.payments
  SET status = 'expired'
  WHERE status = 'pending'
    AND expires_at IS NOT NULL
    AND expires_at < now();

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_waiting_reservations() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_stale_waiting_reservations() TO service_role;
