-- Migration 7: Hardening booking atomicity, strict add-on service pricing/canonicalization,
-- max complexity Fuzzy Sugeno evaluation, tenant-scoped advisory lock, and availability guards.
-- Strictly non-destructive (CREATE OR REPLACE only; zero DROP/TRUNCATE).

-- ---------------------------------------------------------------------------
-- 1. public.get_tenant_booking_availability (authenticated + service_role ONLY)
--    Adds suspended-user guard and disallows past dates (< today WIB).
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

  IF NOT (SELECT private.is_not_suspended()) THEN
    RETURN '[]'::jsonb;
  END IF;

  IF p_queue_date < v_today_jakarta OR p_queue_date > (v_today_jakarta + 30) THEN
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
--    - Tenant-scoped advisory lock matches book_queue_atomic (zero cross-date 23505)
--    - Strictly rejects non-array, >10 items, missing/non-string service_id
--    - Stores canonical authoritative additional_services JSONB (never caller-supplied names)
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
-- 3. public.book_queue_atomic (service_role ONLY)
--    - Tenant-scoped advisory lock matches create_reservation_atomic
--    - Uses MAX(complexity_score) across primary + validated additional_services
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.book_queue_atomic(
  p_tenant_id uuid,
  p_customer_id uuid,
  p_created_by_user_id uuid,
  p_service_id uuid,
  p_additional_services jsonb,
  p_queue_date date,
  p_customer_name text,
  p_customer_phone text,
  p_notes text,
  p_booking_type text,
  p_is_smart_dispatch boolean,
  p_preferred_barber_id uuid,
  p_allow_reserve_chair boolean,
  p_payment_method text,
  p_expires_minutes integer DEFAULT 15,
  p_buffer_minutes integer DEFAULT 5
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_started_at timestamptz := clock_timestamp();
  v_today_jakarta date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_weekday text;
  v_buffer integer := GREATEST(0, COALESCE(p_buffer_minutes, 5));
  v_tenant public.tenants%ROWTYPE;
  v_service public.services%ROWTYPE;
  v_effective_complexity numeric(3, 1);
  v_additional_elem jsonb;
  v_raw_add_id text;
  v_add_uuid uuid;
  v_add_complexity numeric(3, 1);
  v_ref_time timestamptz;
  v_total_day_count integer := 0;
  v_dispatch_row record;
  v_snapshot jsonb;
  v_estimated_start_time timestamptz;
  v_res_json jsonb;
  v_qris_dynamic text := NULL;
  v_db_latency_ms numeric(8, 2);
BEGIN
  IF p_booking_type NOT IN ('online', 'walk_in') THEN
    RAISE EXCEPTION 'Invalid booking_type: %', p_booking_type USING ERRCODE = '22023';
  END IF;
  IF p_payment_method NOT IN ('qris', 'cash', 'transfer_manual') THEN
    RAISE EXCEPTION 'Invalid payment_method: %', p_payment_method USING ERRCODE = '22023';
  END IF;
  IF p_booking_type = 'online' AND p_payment_method = 'cash' THEN
    RAISE EXCEPTION 'cash_not_allowed_for_online_booking' USING ERRCODE = '22023';
  END IF;
  IF p_queue_date IS NULL OR p_queue_date < v_today_jakarta THEN
    RAISE EXCEPTION 'past_queue_date_not_allowed' USING ERRCODE = '22023';
  END IF;
  IF NOT COALESCE(p_is_smart_dispatch, false) AND p_preferred_barber_id IS NULL THEN
    RAISE EXCEPTION 'preferred_barber_id_required' USING ERRCODE = '22023';
  END IF;

  -- Tenant-scoped advisory lock prevents cross-date unique_code collisions & deadlocks
  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  SELECT * INTO v_tenant FROM public.tenants WHERE id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found or inactive' USING ERRCODE = 'P0002';
  END IF;
  IF p_booking_type = 'online' AND NOT v_tenant.is_open THEN
    RAISE EXCEPTION 'tenant_closed' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_service
  FROM public.services
  WHERE id = p_service_id AND tenant_id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service not found or inactive for tenant' USING ERRCODE = 'P0002';
  END IF;

  v_effective_complexity := v_service.complexity_score;

  -- Validate additional_services and elevate complexity to MAX across primary + add-ons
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
      SELECT s.complexity_score INTO v_add_complexity
      FROM public.services s
      WHERE s.id = v_add_uuid
        AND s.tenant_id = p_tenant_id
        AND s.is_active = true;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid_additional_service: service % not found or inactive for tenant', v_add_uuid
          USING ERRCODE = '22023';
      END IF;

      v_effective_complexity := GREATEST(v_effective_complexity, v_add_complexity);
    END LOOP;
  END IF;

  v_weekday := (ARRAY['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'])[
    EXTRACT(DOW FROM p_queue_date)::integer + 1
  ];

  IF p_queue_date > v_today_jakarta THEN
    v_ref_time := (p_queue_date::text || ' ' || v_tenant.open_time::text)::timestamp AT TIME ZONE 'Asia/Jakarta';
  ELSE
    v_ref_time := now();
  END IF;

  SELECT COUNT(*)::integer INTO v_total_day_count
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = p_queue_date;

  WITH workloads AS (
    SELECT
      b.id AS barber_id,
      b.name AS barber_name,
      b.chair_number,
      b.speed_val,
      b.is_reserve_chair,
      COALESCE(qstat.active_queues, 0) AS active_queues,
      COALESCE(qstat.remaining_sum, 0) + (COALESCE(qstat.active_queues, 0) * v_buffer) AS backlog_minutes,
      qstat.max_existing_end,
      f.crisp_duration AS fuzzy_crisp,
      f.rounded_duration AS fuzzy_rounded,
      COALESCE(qstat.remaining_sum, 0) + (COALESCE(qstat.active_queues, 0) * v_buffer) + f.rounded_duration AS projected_finish_minutes
    FROM public.barbers b
    CROSS JOIN LATERAL private.calculate_fuzzy_sugeno(v_effective_complexity, b.speed_val) f
    LEFT JOIN LATERAL (
      SELECT
        COUNT(*)::integer AS active_queues,
        COALESCE(SUM(
          CASE
            WHEN q.status = 'in_service' THEN
              GREATEST(
                5,
                CEIL(
                  q.estimated_duration - GREATEST(
                    0,
                    EXTRACT(EPOCH FROM (v_ref_time - COALESCE(q.actual_start_time, q.estimated_start_time))) / 60.0
                  )
                )::integer
              )
            ELSE
              GREATEST(1, CEIL(q.estimated_duration)::integer)
          END
        ), 0)::integer AS remaining_sum,
        MAX(q.estimated_start_time + make_interval(mins => GREATEST(0, q.estimated_duration + v_buffer))) AS max_existing_end
      FROM public.queue_reservations q
      WHERE q.tenant_id = p_tenant_id
        AND q.queue_date = p_queue_date
        AND q.barber_id = b.id
        AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
    ) qstat ON true
    WHERE b.tenant_id = p_tenant_id
      AND b.is_active = true
      AND b.is_on_duty = true
      AND (
        b.is_reserve_chair = false
        OR (NOT COALESCE(p_is_smart_dispatch, false) AND COALESCE(p_allow_reserve_chair, false) = true)
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.barber_off_dates bod
        WHERE bod.tenant_id = p_tenant_id
          AND bod.barber_id = b.id
          AND bod.off_date = p_queue_date
      )
      AND NOT EXISTS (
        SELECT 1 FROM unnest(COALESCE(b.weekly_off_days, ARRAY[]::text[])) AS d(day_name)
        WHERE lower(trim(d.day_name)) = v_weekday
      )
      AND (
        v_tenant.default_off_day IS NULL
        OR lower(trim(v_tenant.default_off_day)) <> v_weekday
      )
  ),
  picked AS (
    SELECT *
    FROM workloads w
    WHERE (
      p_is_smart_dispatch = true AND w.is_reserve_chair = false
    ) OR (
      p_is_smart_dispatch = false AND w.barber_id = p_preferred_barber_id
    )
    ORDER BY w.backlog_minutes ASC, w.active_queues ASC, w.chair_number ASC
    LIMIT 1
  ),
  smart_only AS (
    SELECT * FROM workloads WHERE is_reserve_chair = false
  ),
  fcfs_headcount AS (
    SELECT s.barber_id FROM smart_only s ORDER BY s.active_queues ASC, s.chair_number ASC LIMIT 1
  ),
  fcfs_rr AS (
    SELECT s.barber_id
    FROM (
      SELECT
        so.barber_id,
        ROW_NUMBER() OVER (ORDER BY so.chair_number ASC) - 1 AS rn,
        COUNT(*) OVER () AS cnt
      FROM smart_only so
    ) s
    WHERE s.cnt > 0 AND s.rn = (v_total_day_count % s.cnt)
    LIMIT 1
  ),
  workloads_agg AS (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'barber_id', w.barber_id,
          'barber_name', w.barber_name,
          'chair_number', w.chair_number,
          'speed_val', w.speed_val,
          'active_queues', w.active_queues,
          'backlog_minutes', w.backlog_minutes,
          'fuzzy_crisp_duration', w.fuzzy_crisp,
          'fuzzy_rounded_duration', w.fuzzy_rounded,
          'projected_finish_minutes', w.projected_finish_minutes
        )
        ORDER BY w.backlog_minutes ASC, w.active_queues ASC, w.chair_number ASC
      ),
      '[]'::jsonb
    ) AS workloads_json
    FROM workloads w
  )
  SELECT
    p.barber_id,
    p.speed_val,
    p.backlog_minutes,
    p.max_existing_end,
    p.fuzzy_crisp,
    p.fuzzy_rounded,
    (SELECT barber_id FROM fcfs_headcount) AS fcfs_headcount_barber_id,
    (SELECT barber_id FROM fcfs_rr) AS fcfs_round_robin_barber_id,
    wa.workloads_json
  INTO v_dispatch_row
  FROM picked p
  CROSS JOIN workloads_agg wa;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'no_available_barber: no eligible barber on duty for this date' USING ERRCODE = 'P0001';
  END IF;

  v_estimated_start_time := GREATEST(
    v_ref_time + make_interval(mins => v_dispatch_row.backlog_minutes),
    COALESCE(v_dispatch_row.max_existing_end, v_ref_time)
  );

  v_snapshot := jsonb_build_object(
    'algorithm', CASE WHEN p_is_smart_dispatch THEN 'smart_dispatch' ELSE 'manual_selection' END,
    'reference_time', v_ref_time,
    'queue_date', p_queue_date,
    'buffer_minutes', v_buffer,
    'selected_barber_id', v_dispatch_row.barber_id,
    'selected_backlog_minutes', v_dispatch_row.backlog_minutes,
    'fcfs_headcount_barber_id', v_dispatch_row.fcfs_headcount_barber_id,
    'fcfs_round_robin_barber_id', v_dispatch_row.fcfs_round_robin_barber_id,
    'barber_workloads', v_dispatch_row.workloads_json
  );

  v_res_json := public.create_reservation_atomic(
    p_tenant_id := p_tenant_id,
    p_customer_id := p_customer_id,
    p_created_by_user_id := p_created_by_user_id,
    p_barber_id := v_dispatch_row.barber_id,
    p_service_id := p_service_id,
    p_additional_services := COALESCE(p_additional_services, '[]'::jsonb),
    p_queue_date := p_queue_date,
    p_customer_name := p_customer_name,
    p_customer_phone := p_customer_phone,
    p_notes := p_notes,
    p_booking_type := p_booking_type,
    p_is_smart_dispatch := p_is_smart_dispatch,
    p_payment_method := p_payment_method,
    p_complexity_score_snapshot := v_effective_complexity,
    p_barber_speed_snapshot := v_dispatch_row.speed_val,
    p_fuzzy_crisp_duration := v_dispatch_row.fuzzy_crisp,
    p_estimated_duration := v_dispatch_row.fuzzy_rounded,
    p_estimated_start_time := v_estimated_start_time,
    p_dispatch_backlog_snapshot := v_snapshot,
    p_booking_latency_ms := NULL,
    p_qris_dynamic_payload := NULL,
    p_expires_minutes := p_expires_minutes
  );

  IF p_payment_method = 'qris' AND NULLIF(trim(COALESCE(v_tenant.qris_raw_payload, '')), '') IS NOT NULL THEN
    IF (v_res_json ->> 'expected_amount')::numeric <> trunc((v_res_json ->> 'expected_amount')::numeric) THEN
      RAISE EXCEPTION 'invalid_qris_amount: expected integer Rupiah, got %', v_res_json ->> 'expected_amount'
        USING ERRCODE = '22023';
    END IF;
    v_qris_dynamic := private.generate_dynamic_qris(
      v_tenant.qris_raw_payload,
      (v_res_json ->> 'expected_amount')::numeric::integer
    );
    UPDATE public.payments
    SET qris_dynamic_payload = v_qris_dynamic
    WHERE id = (v_res_json ->> 'payment_id')::uuid
      AND tenant_id = p_tenant_id;
  END IF;

  v_db_latency_ms := ROUND(
    GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_started_at)) * 1000.0)::numeric,
    2
  );

  UPDATE public.queue_reservations
  SET booking_latency_ms = v_db_latency_ms
  WHERE id = (v_res_json ->> 'reservation_id')::uuid;

  RETURN v_res_json || jsonb_build_object(
    'qris_dynamic_payload', v_qris_dynamic,
    'dispatch_backlog_snapshot', v_snapshot,
    'db_latency_ms', v_db_latency_ms
  );
END;
$$;

REVOKE ALL ON FUNCTION public.book_queue_atomic(
  uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer
) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.book_queue_atomic(
  uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer
) TO service_role;

-- Explicit PUBLIC + anon revoke on v_active_queue_board
REVOKE ALL ON public.v_active_queue_board FROM PUBLIC, anon;
GRANT SELECT ON public.v_active_queue_board TO authenticated;
