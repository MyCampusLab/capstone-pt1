-- Migration 18: Partner Live Queue Board, Check-In & Transition Hardening,
-- Walk-In Payment Alignment, and Staff Reserve-Chair Availability
-- Strictly non-destructive (CREATE INDEX IF NOT EXISTS, CREATE OR REPLACE FUNCTION,
-- REVOKE/GRANT; zero DROP TABLE / TRUNCATE).

-- ---------------------------------------------------------------------------
-- 1. Partial & composite indexes for Live Queue Board & same-chair lock checks
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_queue_tenant_barber_in_service
  ON public.queue_reservations (tenant_id, barber_id)
  WHERE status = 'in_service';

CREATE INDEX IF NOT EXISTS idx_queue_tenant_date_start
  ON public.queue_reservations (tenant_id, queue_date, estimated_start_time, created_at, id);

-- ---------------------------------------------------------------------------
-- 2. public.get_partner_live_queue_board (SECURITY INVOKER, live profiles check)
--    Returns active barbers, total count, and up to 200 reservations for queue_date.
--    Never exposes checkin_qr_token.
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

-- ---------------------------------------------------------------------------
-- 3. public.get_tenant_booking_availability
--    Includes reserve chairs exclusively for tenant cashiers/admins/super_admin.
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
    AND (
      b.is_reserve_chair = false
      OR (SELECT private.is_tenant_cashier_or_admin(p_tenant_id))
    );

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_tenant_booking_availability(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_tenant_booking_availability(uuid, date) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. public.create_reservation_atomic (service_role ONLY)
--    Sets received_amount for cash walk-ins and sanitizes notes on insert.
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
    private.sanitize_note(p_notes),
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
    received_amount,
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
    CASE WHEN v_pay_status = 'verified' THEN v_charged_price ELSE NULL END,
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
-- 5. Align get_partner_payment_verification_board Tab 1 with unpaid walk-ins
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
  v_active_qris_total integer := 0;
  v_unmatched_total integer := 0;
  v_manual_proofs_total integer := 0;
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

  SELECT COUNT(*)::integer
  INTO v_active_qris_total
  FROM public.queue_reservations q
  JOIN LATERAL (
    SELECT py.status
    FROM public.payments py
    WHERE py.reservation_id = q.id
      AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id
    AND (
      q.status = 'waiting'
      OR (q.booking_type = 'walk_in' AND q.status IN ('checked_in', 'on_hold', 'in_service'))
    )
    AND p.status IN ('pending', 'rejected');

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.queue_date ASC, sub.estimated_start_time ASC, sub.created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_active_qris
  FROM (
    SELECT
      q.queue_date,
      q.estimated_start_time,
      q.created_at,
      q.id AS res_id,
      jsonb_build_object(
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
      AND (
        q.status = 'waiting'
        OR (q.booking_type = 'walk_in' AND q.status IN ('checked_in', 'on_hold', 'in_service'))
      )
      AND p.status IN ('pending', 'rejected')
    ORDER BY q.queue_date ASC, q.estimated_start_time ASC, q.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  SELECT COUNT(*)::integer
  INTO v_unmatched_total
  FROM public.unmatched_payment_notifications u
  WHERE u.tenant_id = p_tenant_id
    AND u.is_reconciled = false;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.received_at DESC, sub.unm_id DESC),
    '[]'::jsonb
  )
  INTO v_unmatched
  FROM (
    SELECT
      u.received_at,
      u.id AS unm_id,
      jsonb_build_object(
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

  SELECT COUNT(*)::integer
  INTO v_manual_proofs_total
  FROM public.queue_reservations q
  JOIN LATERAL (
    SELECT py.status
    FROM public.payments py
    WHERE py.reservation_id = q.id
      AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id
    AND q.status = 'waiting'
    AND p.status = 'proof_submitted';

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.pay_updated_at ASC, sub.pay_created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_manual_proofs
  FROM (
    SELECT
      p.updated_at AS pay_updated_at,
      p.created_at AS pay_created_at,
      q.id AS res_id,
      jsonb_build_object(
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
    'active_qris_total', v_active_qris_total,
    'unmatched_notifications', v_unmatched,
    'unmatched_total', v_unmatched_total,
    'manual_proofs', v_manual_proofs,
    'manual_proofs_total', v_manual_proofs_total
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_payment_verification_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_payment_verification_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. Align verify_payment_manual with unpaid walk-in statuses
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

  IF v_payment.payment_method = 'cash' THEN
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
    OR (v_res.booking_type = 'walk_in' AND v_res.status IN ('checked_in', 'on_hold', 'in_service', 'completed'))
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
-- 7. Align verify_dompetku_payment_atomic (service_role ONLY) with walk-ins
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.verify_dompetku_payment_atomic(
  p_tenant_id uuid,
  p_dompetku_tx_id text,
  p_amount numeric,
  p_app_source text,
  p_payer_name text DEFAULT NULL,
  p_raw_message text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tx_id text := trim(COALESCE(p_dompetku_tx_id, ''));
  v_app_source text := trim(COALESCE(p_app_source, ''));
  v_existing_payment_id uuid;
  v_candidate_payment_id uuid;
  v_candidate_res_id uuid;
  v_payment public.payments%ROWTYPE;
  v_res public.queue_reservations%ROWTYPE;
  v_new_res_status text;
  v_amount_label text;
  v_attempt integer := 0;
  v_locked boolean := false;
BEGIN
  IF v_tx_id = '' THEN
    RAISE EXCEPTION 'Missing dompetku_tx_id' USING ERRCODE = '22023';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> trunc(p_amount) THEN
    RAISE EXCEPTION 'Amount must be a positive integer' USING ERRCODE = '22023';
  END IF;
  IF v_app_source = '' THEN
    RAISE EXCEPTION 'Missing app_source' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('dompetku:' || p_tenant_id::text, 0));

  SELECT p.id INTO v_existing_payment_id
  FROM public.payments p
  WHERE p.tenant_id = p_tenant_id
    AND p.dompetku_tx_id = v_tx_id
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'status', 'duplicate_ignored',
      'payment_id', v_existing_payment_id
    );
  END IF;

  WHILE v_attempt < 2 AND NOT v_locked LOOP
    v_attempt := v_attempt + 1;
    SELECT p.id, p.reservation_id
    INTO v_candidate_payment_id, v_candidate_res_id
    FROM public.payments p
    JOIN public.queue_reservations q
      ON q.id = p.reservation_id
     AND q.tenant_id = p.tenant_id
    WHERE p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted', 'rejected')
      AND (
        q.status = 'waiting'
        OR (q.booking_type = 'walk_in' AND q.status IN ('checked_in', 'on_hold', 'in_service'))
      )
    ORDER BY p.created_at ASC, p.id ASC
    LIMIT 1;

    IF NOT FOUND THEN
      EXIT;
    END IF;

    SELECT * INTO v_res
    FROM public.queue_reservations q
    WHERE q.id = v_candidate_res_id
      AND q.tenant_id = p_tenant_id
      AND (
        q.status = 'waiting'
        OR (q.booking_type = 'walk_in' AND q.status IN ('checked_in', 'on_hold', 'in_service'))
      )
    FOR UPDATE;

    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_payment
    FROM public.payments p
    WHERE p.id = v_candidate_payment_id
      AND p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted', 'rejected')
    FOR UPDATE;

    IF FOUND THEN
      v_locked := true;
    END IF;
  END LOOP;

  IF NOT v_locked THEN
    INSERT INTO public.unmatched_payment_notifications (
      tenant_id,
      dompetku_tx_id,
      amount,
      app_source,
      payer_name,
      raw_message
    )
    VALUES (
      p_tenant_id,
      v_tx_id,
      p_amount,
      v_app_source,
      private.sanitize_note(p_payer_name),
      private.sanitize_note(p_raw_message)
    )
    ON CONFLICT (tenant_id, dompetku_tx_id) DO NOTHING;

    RETURN jsonb_build_object(
      'status', 'recorded_unmatched',
      'dompetku_tx_id', v_tx_id
    );
  END IF;

  v_new_res_status := CASE WHEN v_res.status = 'waiting' THEN 'checked_in' ELSE v_res.status END;

  UPDATE public.payments
  SET
    status = 'verified',
    proof_locked = true,
    rejection_reason = NULL,
    received_amount = p_amount,
    dompetku_tx_id = v_tx_id,
    app_source = v_app_source,
    payer_name = COALESCE(private.sanitize_note(p_payer_name), payer_name),
    verified_at = now()
  WHERE id = v_payment.id;

  IF v_res.status = 'waiting' THEN
    UPDATE public.queue_reservations
    SET status = 'checked_in'
    WHERE id = v_res.id
      AND status = 'waiting';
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
    actor_name,
    note
  )
  VALUES (
    p_tenant_id,
    v_res.id,
    v_res.status,
    v_new_res_status,
    'dompetku_webhook',
    'Pembayaran QRIS terverifikasi otomatis (' || v_app_source || ', TX ' || v_tx_id || ')'
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(p_amount), 'FM999,999,999,999')), ',', '.');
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
      p_tenant_id,
      v_res.id,
      'payment',
      'Pembayaran ' || v_res.ticket_number || ' Lunas',
      'Pembayaran Rp' || v_amount_label || ' via ' || v_app_source || ' berhasil diverifikasi. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'status', 'matched',
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'ticket_number', v_res.ticket_number
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_dompetku_payment_atomic(uuid, text, numeric, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_dompetku_payment_atomic(uuid, text, numeric, text, text, text)
  TO service_role;

-- ---------------------------------------------------------------------------
-- 8. Align reconcile_unmatched_payment with unpaid walk-in statuses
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
  v_clean_note text := private.sanitize_note(p_note);
  v_final_note text;
  v_delta numeric(12, 2);
  v_constraint text;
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

  IF p_unmatched_id IS NULL OR p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_reconciliation_note' USING ERRCODE = '22023';
  END IF;

  SELECT u.tenant_id INTO v_lookup_tenant_id
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND (v_profile.role = 'super_admin' OR u.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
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

  IF NOT (
    v_res.status = 'waiting'
    OR (v_res.booking_type = 'walk_in' AND v_res.status IN ('checked_in', 'on_hold', 'in_service', 'completed'))
  ) THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.payment_method = 'cash' THEN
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

  v_new_res_status := CASE WHEN v_res.status = 'waiting' THEN 'checked_in' ELSE v_res.status END;
  v_delta := v_unmatched.amount - v_payment.amount;
  v_final_note := COALESCE(v_clean_note, 'Dicocokkan manual dengan notifikasi DompetKu');
  IF v_delta <> 0 THEN
    v_final_note := v_final_note || ' (Selisih nominal: Rp ' || round(v_delta)::bigint::text || ')';
  END IF;

  BEGIN
    UPDATE public.payments
    SET
      status = 'verified',
      proof_locked = true,
      rejection_reason = NULL,
      received_amount = v_unmatched.amount,
      dompetku_tx_id = v_unmatched.dompetku_tx_id,
      app_source = v_unmatched.app_source,
      payer_name = COALESCE(private.sanitize_note(v_unmatched.payer_name), payer_name),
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

  IF v_res.status = 'waiting' THEN
    UPDATE public.queue_reservations
    SET status = 'checked_in'
    WHERE id = v_res.id;
  ELSE
    UPDATE public.queue_reservations
    SET updated_at = now()
    WHERE id = v_res.id;
  END IF;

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
    v_new_res_status,
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    v_final_note || ' [TX ' || v_unmatched.dompetku_tx_id || ']'
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(v_unmatched.amount), 'FM999,999,999,999')), ',', '.');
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
    'reservation_status', v_new_res_status,
    'received_amount', v_unmatched.amount,
    'amount_delta', v_delta
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. Harden public.transition_queue_status
--    - Auth BEFORE target UUID lookup (closes cross-tenant existence oracle)
--    - Live public.profiles role/tenant/suspension check & active tenant check
--    - Per-barber chair advisory lock preventing concurrent in_service races
--    - Future-date guard on in_service & mandatory reason on user cancel
--    - Protects proof_submitted waiting payments; expires pending/rejected on cancel
--    - Emits customer notification on in_service / on_hold / completed / cancelled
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
  v_is_own_barber boolean := false;
  v_allowed boolean := false;
  v_actual_secs integer;
  v_actual_mins numeric(6, 2);
  v_actor_name text := 'system';
  v_notif_title text;
  v_notif_body text;
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) ->> 'role', '');

  -- Authorize caller BEFORE looking up p_reservation_id (no cross-tenant UUID oracle).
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

  IF p_new_status = 'cancelled'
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

  -- Serialize concurrent starts per barber chair BEFORE locking queue_reservations.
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
    WHEN 'on_hold' THEN p_new_status IN ('checked_in', 'in_service', 'cancelled')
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

  IF p_new_status = 'cancelled' THEN
    -- Strict lock order: queue_reservations (locked above) -> payments.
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
    arrived_at = CASE WHEN p_new_status = 'in_service' THEN COALESCE(arrived_at, now()) ELSE arrived_at END,
    actual_start_time = CASE WHEN p_new_status = 'in_service' THEN COALESCE(actual_start_time, now()) ELSE actual_start_time END,
    actual_end_time = CASE WHEN p_new_status = 'completed' THEN now() ELSE actual_end_time END,
    actual_duration_seconds = CASE WHEN p_new_status = 'completed' THEN v_actual_secs ELSE actual_duration_seconds END,
    actual_duration = CASE WHEN p_new_status = 'completed' THEN v_actual_mins ELSE actual_duration END,
    cancellation_reason = CASE WHEN p_new_status = 'cancelled' THEN COALESCE(v_clean_note, cancellation_reason) ELSE cancellation_reason END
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
    v_clean_note
  );

  IF v_res.customer_id IS NOT NULL
     AND p_new_status IN ('in_service', 'on_hold', 'completed', 'cancelled') THEN
    CASE p_new_status
      WHEN 'in_service' THEN
        v_notif_title := 'Giliran ' || v_res.ticket_number || ' Dimulai';
        v_notif_body := 'Layanan Anda sedang dikerjakan sekarang. Terima kasih sudah menunggu.';
      WHEN 'on_hold' THEN
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Ditunda Sementara';
        v_notif_body := 'Giliran Anda ditunda karena belum hadir di lokasi. Segera hubungi kasir saat tiba.';
      WHEN 'completed' THEN
        v_notif_title := 'Layanan ' || v_res.ticket_number || ' Selesai';
        v_notif_body := 'Terima kasih telah berkunjung. Semoga puas dengan hasil cukur hari ini.';
      WHEN 'cancelled' THEN
        v_notif_title := 'Antrean ' || v_res.ticket_number || ' Dibatalkan';
        v_notif_body := COALESCE('Alasan: ' || v_clean_note, 'Antrean Anda telah dibatalkan oleh pihak barbershop.');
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
      'queue',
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
    'actual_duration', v_actual_mins
  );
END;
$$;

REVOKE ALL ON FUNCTION public.transition_queue_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transition_queue_status(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 10. Harden public.record_physical_checkin
--     - Live public.profiles role/tenant/suspension check BEFORE lookup
--     - Validates token regex (rejects blank, URLs, EMVCo QRIS payloads)
--     - Keeps 42501 for cross-tenant tokens (pgTAP Test 4 compatibility)
--     - Checks active tenant, payment verified, WIB date window, idempotency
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
  v_clean_token text := trim(COALESCE(p_qr_token, ''));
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

    v_actor_name := COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir');
  END IF;

  IF v_clean_token !~ '^[A-Za-z0-9_-]{16,128}$' THEN
    RAISE EXCEPTION 'invalid_qr_token' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.checkin_qr_token = v_clean_token
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'qr_token_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_jwt_role <> 'service_role'
     AND v_profile.role <> 'super_admin'
     AND v_res.tenant_id <> v_profile.tenant_id THEN
    RAISE EXCEPTION 'Forbidden to check in reservation for this tenant' USING ERRCODE = '42501';
  END IF;

  IF v_jwt_role <> 'service_role' THEN
    SELECT t.is_active INTO v_tenant_active
    FROM public.tenants t
    WHERE t.id = v_res.tenant_id;

    IF NOT COALESCE(v_tenant_active, false) THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF v_res.status = 'waiting' THEN
    RAISE EXCEPTION 'payment_not_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status NOT IN ('checked_in', 'on_hold') THEN
    RAISE EXCEPTION 'Reservation status % is not eligible for physical check-in', v_res.status
      USING ERRCODE = '22023';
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
