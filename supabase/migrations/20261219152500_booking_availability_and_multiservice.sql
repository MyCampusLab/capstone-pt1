-- Migration 6: Anonymized Booking Availability RPC, Server-Side Multi-Service Pricing,
-- and Defense-in-Depth customer_id column on v_active_queue_board.
-- Strictly non-destructive (CREATE OR REPLACE only; zero DROP/TRUNCATE).

-- ---------------------------------------------------------------------------
-- 1. public.get_tenant_booking_availability (authenticated + service_role ONLY)
--    Returns anonymized busy slots and active queue counts per non-reserve barber.
--    ZERO customer PII (no names, phones, notes, emails, or tokens).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_tenant_booking_availability(
  p_tenant_id uuid,
  p_queue_date date
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_today_jakarta date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_result jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_queue_date IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  IF p_queue_date < (v_today_jakarta - 1) OR p_queue_date > (v_today_jakarta + 30) THEN
    RETURN '[]'::jsonb;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.tenants t
    WHERE t.id = p_tenant_id AND t.is_active = true
  ) THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'barber_id', b.id,
        'active_queue_count', COALESCE(qagg.active_count, 0),
        'busy_slots', COALESCE(qagg.slots, '[]'::jsonb)
      )
      ORDER BY b.chair_number ASC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM public.barbers b
  LEFT JOIN LATERAL (
    SELECT
      COUNT(*)::integer AS active_count,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'start', q.estimated_start_time,
            'end', q.estimated_start_time + make_interval(mins => GREATEST(1, q.estimated_duration + 5))
          )
          ORDER BY q.estimated_start_time ASC
        ),
        '[]'::jsonb
      ) AS slots
    FROM public.queue_reservations q
    WHERE q.tenant_id = p_tenant_id
      AND q.barber_id = b.id
      AND q.queue_date = p_queue_date
      AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
  ) qagg ON true
  WHERE b.tenant_id = p_tenant_id
    AND b.is_active = true
    AND b.is_reserve_chair = false;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_tenant_booking_availability(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_tenant_booking_availability(uuid, date) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. public.create_reservation_atomic (service_role ONLY)
--    Keeps EXACT 22-parameter signature & return JSON shape from Migration 4.
--    Adds server-side validation & per-barber override pricing for additional_services.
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
  v_additional_elem jsonb;
  v_raw_add_id text;
  v_add_uuid uuid;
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

  -- Resolve authoritative per-barber tariff override for primary service (e.g., Febrian owner tier)
  SELECT bsp.price INTO v_override_price
  FROM public.barber_service_prices bsp
  WHERE bsp.tenant_id = p_tenant_id
    AND bsp.barber_id = p_barber_id
    AND bsp.service_id = p_service_id;

  v_base_service_price := COALESCE(v_override_price, v_service.price);

  -- Validate and sum additional_services (deduplicated, excludes primary p_service_id)
  IF p_additional_services IS NOT NULL AND jsonb_typeof(p_additional_services) = 'array' THEN
    FOR v_additional_elem IN SELECT * FROM jsonb_array_elements(p_additional_services) LOOP
      v_raw_add_id := NULL;
      IF jsonb_typeof(v_additional_elem) = 'string' THEN
        v_raw_add_id := trim(COALESCE(v_additional_elem #>> '{}', ''));
      ELSIF jsonb_typeof(v_additional_elem) = 'object' AND (v_additional_elem ? 'service_id') THEN
        v_raw_add_id := trim(COALESCE(v_additional_elem ->> 'service_id', ''));
      END IF;

      IF v_raw_add_id IS NULL THEN
        CONTINUE;
      END IF;

      IF v_raw_add_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RAISE EXCEPTION 'invalid_additional_service: malformed service UUID %', v_raw_add_id
          USING ERRCODE = '22023';
      END IF;

      v_add_uuid := v_raw_add_id::uuid;
      IF v_add_uuid = p_service_id OR v_add_uuid = ANY(v_additional_ids) THEN
        CONTINUE;
      END IF;

      SELECT COALESCE(bsp.price, s.price)
      INTO v_add_service_price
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
    END LOOP;
  END IF;

  IF NOT p_is_smart_dispatch THEN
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
-- 3. public.v_active_queue_board (append q.customer_id non-destructively)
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
  b.id AS barber_id,
  b.name AS barber_name,
  b.chair_number,
  s.id AS service_id,
  s.name AS service_name,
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
JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
LEFT JOIN LATERAL (
  SELECT py.status, py.amount, py.unique_code
  FROM public.payments py
  WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
  ORDER BY py.created_at DESC
  LIMIT 1
) p ON true
WHERE q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested');

REVOKE ALL ON public.v_active_queue_board FROM anon;
GRANT SELECT ON public.v_active_queue_board TO authenticated;
