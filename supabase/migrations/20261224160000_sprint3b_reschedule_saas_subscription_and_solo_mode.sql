-- Migration 39: Sprint 3B — Free 1x Reschedule, SaaS Subscription & Grace Period,
-- Barber Seat Cap, and Solo Barber Pay-at-Shop Mode.
-- Strictly non-destructive (ZERO DROP TABLE / DROP COLUMN / TRUNCATE).
-- Preserves all existing function signatures (no ambiguous overloads).

-- ---------------------------------------------------------------------------
-- 1. Additive columns & strict column-level grants on public.tenants
-- ---------------------------------------------------------------------------
ALTER TABLE public.tenants
  ADD COLUMN IF NOT EXISTS subscription_tier text NOT NULL DEFAULT 'trial_pilot'
    CHECK (subscription_tier IN ('starter', 'pro', 'enterprise', 'trial_pilot')),
  ADD COLUMN IF NOT EXISTS subscription_status text NOT NULL DEFAULT 'trial'
    CHECK (subscription_status IN ('trial', 'active', 'grace_period', 'suspended_readonly')),
  ADD COLUMN IF NOT EXISTS max_active_barbers integer NOT NULL DEFAULT 10
    CHECK (max_active_barbers >= 1 AND max_active_barbers <= 50),
  ADD COLUMN IF NOT EXISTS subscription_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS grace_period_ends_at timestamptz,
  ADD COLUMN IF NOT EXISTS allow_pay_at_shop boolean NOT NULL DEFAULT false;

ALTER TABLE public.queue_reservations
  ADD COLUMN IF NOT EXISTS reschedule_count integer NOT NULL DEFAULT 0
    CHECK (reschedule_count >= 0 AND reschedule_count <= 5),
  ADD COLUMN IF NOT EXISTS rescheduled_at timestamptz;

GRANT SELECT (allow_pay_at_shop) ON public.tenants TO anon, authenticated;
GRANT SELECT (
  subscription_tier,
  subscription_status,
  max_active_barbers,
  subscription_expires_at,
  grace_period_ends_at
) ON public.tenants TO authenticated;
-- Intentionally NO UPDATE grant on subscription_* or allow_pay_at_shop to authenticated;
-- mutations go solely through guarded RPCs below.

-- ---------------------------------------------------------------------------
-- 2. Extend v_customer_bookings (append reschedule_count, rescheduled_at)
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
  p.received_amount AS payment_received_amount,
  q.reschedule_count,
  q.rescheduled_at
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
-- 3. RPC: reschedule_customer_booking (Free 1x >= 2h before estimated_start)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reschedule_customer_booking(
  p_reservation_id uuid,
  p_new_queue_date date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_today_jakarta date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_res public.queue_reservations%ROWTYPE;
  v_tenant public.tenants%ROWTYPE;
  v_old_status text;
  v_old_date date;
  v_weekday text;
  v_ref_time timestamptz;
  v_picked record;
  v_seq integer;
  v_ticket_number text;
  v_new_start timestamptz;
  v_actor_name text;
  v_note text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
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

  IF v_res.customer_id IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'forbidden_booking_access' USING ERRCODE = '42501';
  END IF;

  IF v_res.booking_type <> 'online'
     OR v_res.status NOT IN ('checked_in', 'on_hold')
     OR v_res.arrived_at IS NOT NULL
     OR v_res.refund_status IS NOT NULL THEN
    RAISE EXCEPTION 'reschedule_not_eligible' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.reschedule_count >= 1 THEN
    RAISE EXCEPTION 'reschedule_limit_reached' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.estimated_start_time < (now() + interval '2 hours') THEN
    RAISE EXCEPTION 'reschedule_too_late' USING ERRCODE = 'P0001';
  END IF;

  IF p_new_queue_date IS NULL
     OR p_new_queue_date < v_today_jakarta
     OR p_new_queue_date > (v_today_jakarta + 14)
     OR p_new_queue_date = v_res.queue_date THEN
    RAISE EXCEPTION 'invalid_reschedule_date' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_tenant
  FROM public.tenants t
  WHERE t.id = v_res.tenant_id
    AND t.is_active = true;

  IF NOT FOUND OR v_tenant.subscription_status = 'suspended_readonly' THEN
    RAISE EXCEPTION 'tenant_closed' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('reschedule:' || v_res.tenant_id::text || ':' || p_new_queue_date::text, 0)
  );

  v_weekday := (ARRAY['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'])[
    EXTRACT(DOW FROM p_new_queue_date)::integer + 1
  ];

  IF p_new_queue_date > v_today_jakarta THEN
    v_ref_time := (p_new_queue_date::text || ' ' || v_tenant.open_time::text)::timestamp AT TIME ZONE 'Asia/Jakarta';
  ELSE
    v_ref_time := now();
  END IF;

  SELECT
    b.id AS barber_id,
    b.name AS barber_name,
    b.chair_number,
    COALESCE(qstat.active_queues, 0) AS active_queues,
    COALESCE(qstat.remaining_sum, 0) + (COALESCE(qstat.active_queues, 0) * 5) AS backlog_minutes,
    qstat.max_existing_end
  INTO v_picked
  FROM public.barbers b
  LEFT JOIN LATERAL (
    SELECT
      COUNT(*)::integer AS active_queues,
      COALESCE(SUM(GREATEST(1, CEIL(q.estimated_duration)::integer)), 0)::integer AS remaining_sum,
      MAX(q.estimated_start_time + make_interval(mins => GREATEST(0, q.estimated_duration + 5))) AS max_existing_end
    FROM public.queue_reservations q
    WHERE q.tenant_id = v_res.tenant_id
      AND q.queue_date = p_new_queue_date
      AND q.barber_id = b.id
      AND q.id <> v_res.id
      AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
  ) qstat ON true
  WHERE b.tenant_id = v_res.tenant_id
    AND b.is_active = true
    AND b.is_on_duty = true
    AND b.is_reserve_chair = false
    AND (
      v_res.is_smart_dispatch = true
      OR b.id = v_res.barber_id
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.barber_off_dates bod
      WHERE bod.tenant_id = v_res.tenant_id
        AND bod.barber_id = b.id
        AND bod.off_date = p_new_queue_date
    )
    AND NOT EXISTS (
      SELECT 1 FROM unnest(COALESCE(b.weekly_off_days, ARRAY[]::text[])) AS d(day_name)
      WHERE lower(trim(d.day_name)) = v_weekday
    )
    AND (
      v_tenant.default_off_day IS NULL
      OR lower(trim(v_tenant.default_off_day)) <> v_weekday
    )
  ORDER BY backlog_minutes ASC, active_queues ASC, b.chair_number ASC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'no_available_barber' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(MAX(NULLIF(regexp_replace(q.ticket_number, '\D', '', 'g'), '')::integer), 0) + 1
  INTO v_seq
  FROM public.queue_reservations q
  WHERE q.tenant_id = v_res.tenant_id
    AND q.queue_date = p_new_queue_date
    AND q.booking_type = 'online';

  v_ticket_number := 'S-' || lpad(v_seq::text, 2, '0');
  v_new_start := GREATEST(
    v_ref_time + make_interval(mins => v_picked.backlog_minutes),
    COALESCE(v_picked.max_existing_end, v_ref_time)
  );

  v_old_status := v_res.status;
  v_old_date := v_res.queue_date;

  UPDATE public.queue_reservations
  SET
    queue_date = p_new_queue_date,
    barber_id = v_picked.barber_id,
    ticket_number = v_ticket_number,
    estimated_start_time = v_new_start,
    status = 'checked_in',
    reschedule_count = v_res.reschedule_count + 1,
    rescheduled_at = now()
  WHERE id = v_res.id
  RETURNING * INTO v_res;

  SELECT pr.full_name INTO v_actor_name
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  v_note := 'Reschedule gratis 1x dari ' || to_char(v_old_date, 'YYYY-MM-DD')
    || ' ke ' || to_char(p_new_queue_date, 'YYYY-MM-DD');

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
    v_uid,
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
    v_note
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'ticket_number', v_res.ticket_number,
    'queue_date', to_char(v_res.queue_date, 'YYYY-MM-DD'),
    'barber_id', v_picked.barber_id,
    'barber_name', v_picked.barber_name,
    'chair_number', v_picked.chair_number,
    'estimated_start_time', v_res.estimated_start_time,
    'reschedule_count', v_res.reschedule_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reschedule_customer_booking(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reschedule_customer_booking(uuid, date) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Update cancel_unpaid_reservation to allow pending online+cash cancellation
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
  v_old_status text;
  v_is_pending_online_cash boolean := false;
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
      AND p.payment_method = 'cash'
      AND p.status = 'pending'
  ) INTO v_is_pending_online_cash;

  IF v_res.status <> 'waiting'
     AND NOT (
       v_res.booking_type = 'online'
       AND v_res.status = 'checked_in'
       AND v_res.arrived_at IS NULL
       AND v_is_pending_online_cash
     ) THEN
    RAISE EXCEPTION 'cannot_cancel_non_waiting' USING ERRCODE = 'P0001';
  END IF;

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

  v_old_status := v_res.status;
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
    v_old_status,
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
-- 5. Update create_reservation_atomic (online+cash branch + suspended_readonly)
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
  v_actor_name text;
  v_reservation public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
BEGIN
  IF p_booking_type NOT IN ('online', 'walk_in') THEN
    RAISE EXCEPTION 'Invalid booking_type: %', p_booking_type USING ERRCODE = '22023';
  END IF;
  IF p_payment_method NOT IN ('qris', 'cash', 'transfer_manual') THEN
    RAISE EXCEPTION 'Invalid payment_method: %', p_payment_method USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  SELECT * INTO v_tenant FROM public.tenants WHERE id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found or inactive' USING ERRCODE = 'P0002';
  END IF;
  IF v_tenant.subscription_status = 'suspended_readonly' THEN
    RAISE EXCEPTION 'tenant_closed' USING ERRCODE = 'P0001';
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

  SELECT bsp.price INTO v_override_price
  FROM public.barber_service_prices bsp
  WHERE bsp.tenant_id = p_tenant_id
    AND bsp.barber_id = p_barber_id
    AND bsp.service_id = p_service_id;

  v_base_service_price := COALESCE(v_override_price, v_service.price);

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

  v_prefix := CASE WHEN p_booking_type = 'walk_in' THEN 'W-' ELSE 'S-' END;
  SELECT COALESCE(MAX(NULLIF(regexp_replace(q.ticket_number, '\D', '', 'g'), '')::integer), 0) + 1
  INTO v_seq
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = p_queue_date
    AND q.booking_type = p_booking_type;

  v_ticket_number := v_prefix || lpad(v_seq::text, 2, '0');

  IF p_booking_type = 'walk_in' AND p_payment_method = 'cash' THEN
    v_res_status := 'checked_in';
    v_pay_status := 'verified';
    v_expires_at := NULL;
    v_arrived_at := now();
    v_unique_code := 0;
    v_code_found := true;
  ELSIF p_booking_type = 'online' AND p_payment_method = 'cash' THEN
    v_res_status := 'checked_in';
    v_pay_status := 'pending';
    v_expires_at := NULL;
    v_arrived_at := NULL;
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
    tenant_id, customer_id, created_by_user_id, barber_id, service_id,
    additional_services, queue_date, ticket_number, customer_name, customer_phone,
    notes, booking_type, is_smart_dispatch, status, charged_price,
    barber_selection_fee, complexity_score_snapshot, barber_speed_snapshot,
    fuzzy_crisp_duration, estimated_duration, estimated_start_time,
    arrived_at, expires_at, dispatch_backlog_snapshot, booking_latency_ms
  )
  VALUES (
    p_tenant_id, p_customer_id, p_created_by_user_id, p_barber_id, p_service_id,
    v_canonical_additional, p_queue_date, v_ticket_number, trim(p_customer_name),
    NULLIF(trim(COALESCE(p_customer_phone, '')), ''), private.sanitize_note(p_notes),
    p_booking_type, COALESCE(p_is_smart_dispatch, false), v_res_status, v_charged_price,
    v_selection_fee, p_complexity_score_snapshot, p_barber_speed_snapshot,
    p_fuzzy_crisp_duration, p_estimated_duration, p_estimated_start_time,
    v_arrived_at, v_expires_at, p_dispatch_backlog_snapshot, p_booking_latency_ms
  )
  RETURNING * INTO v_reservation;

  INSERT INTO public.payments (
    tenant_id, reservation_id, payment_method, base_amount, unique_code,
    amount, received_amount, qris_dynamic_payload, status,
    verified_by_user_id, verified_at, expires_at
  )
  VALUES (
    p_tenant_id, v_reservation.id, p_payment_method, v_charged_price, v_unique_code,
    v_charged_price + v_unique_code,
    CASE WHEN v_pay_status = 'verified' THEN v_charged_price ELSE NULL END,
    p_qris_dynamic_payload, v_pay_status,
    CASE WHEN v_pay_status = 'verified' THEN p_created_by_user_id ELSE NULL END,
    CASE WHEN v_pay_status = 'verified' THEN now() ELSE NULL END,
    v_expires_at
  )
  RETURNING * INTO v_payment;

  v_actor_name := trim(p_customer_name);
  IF p_booking_type = 'walk_in' AND p_created_by_user_id IS NOT NULL THEN
    SELECT COALESCE(NULLIF(trim(pr.full_name), ''), v_actor_name)
    INTO v_actor_name
    FROM public.profiles pr
    WHERE pr.id = p_created_by_user_id;
  END IF;

  INSERT INTO public.queue_logs (
    tenant_id, reservation_id, old_status, new_status, actor_user_id, actor_name, note
  )
  VALUES (
    p_tenant_id, v_reservation.id, NULL, v_res_status,
    COALESCE(p_created_by_user_id, p_customer_id),
    COALESCE(v_actor_name, trim(p_customer_name)),
    CASE
      WHEN p_booking_type = 'walk_in' THEN 'Walk-in created at cashier'
      WHEN p_payment_method = 'cash' THEN 'Online reservation created (pay at shop)'
      ELSE 'Online reservation created'
    END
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
-- 6. Update book_queue_atomic (allow online+cash if tenant.allow_pay_at_shop)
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
  p_buffer_minutes integer DEFAULT 5,
  p_idempotency_key text DEFAULT NULL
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
  v_idem_key text := NULLIF(trim(COALESCE(p_idempotency_key, '')), '');
  v_add_uuids uuid[] := ARRAY[]::uuid[];
  v_canon_add_ids text[] := ARRAY[]::text[];
  v_req_fingerprint text;
  v_existing record;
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
  v_static_qris text;
  v_qris_dynamic text := NULL;
  v_db_latency_ms numeric(8, 2);
BEGIN
  IF p_booking_type NOT IN ('online', 'walk_in') THEN
    RAISE EXCEPTION 'Invalid booking_type: %', p_booking_type USING ERRCODE = '22023';
  END IF;
  IF p_payment_method NOT IN ('qris', 'cash', 'transfer_manual') THEN
    RAISE EXCEPTION 'Invalid payment_method: %', p_payment_method USING ERRCODE = '22023';
  END IF;
  IF p_queue_date IS NULL THEN
    RAISE EXCEPTION 'past_queue_date_not_allowed' USING ERRCODE = '22023';
  END IF;
  IF NOT COALESCE(p_is_smart_dispatch, false) AND p_preferred_barber_id IS NULL THEN
    RAISE EXCEPTION 'preferred_barber_id_required' USING ERRCODE = '22023';
  END IF;
  IF v_idem_key IS NOT NULL THEN
    IF p_created_by_user_id IS NULL
       OR char_length(v_idem_key) < 8
       OR char_length(v_idem_key) > 128
       OR v_idem_key !~ '^[A-Za-z0-9._:-]+$' THEN
      RAISE EXCEPTION 'invalid_idempotency_key' USING ERRCODE = '22023';
    END IF;
  END IF;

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
      IF v_add_uuid <> p_service_id AND NOT (v_add_uuid = ANY(v_add_uuids)) THEN
        v_add_uuids := array_append(v_add_uuids, v_add_uuid);
        v_canon_add_ids := array_append(v_canon_add_ids, lower(v_add_uuid::text));
      END IF;
    END LOOP;

    SELECT COALESCE(array_agg(x ORDER BY x), ARRAY[]::text[])
    INTO v_canon_add_ids
    FROM unnest(v_canon_add_ids) AS x;
  END IF;

  IF v_idem_key IS NOT NULL THEN
    v_req_fingerprint := encode(
      pg_catalog.sha256(
        convert_to(
          jsonb_build_object(
            'tenant_id', p_tenant_id,
            'customer_id', p_customer_id,
            'created_by_user_id', p_created_by_user_id,
            'service_id', p_service_id,
            'additional_service_ids', to_jsonb(v_canon_add_ids),
            'queue_date', p_queue_date::text,
            'customer_name', trim(COALESCE(p_customer_name, '')),
            'customer_phone', NULLIF(trim(COALESCE(p_customer_phone, '')), ''),
            'notes', NULLIF(trim(COALESCE(p_notes, '')), ''),
            'booking_type', p_booking_type,
            'is_smart_dispatch', COALESCE(p_is_smart_dispatch, false),
            'preferred_barber_id', CASE WHEN COALESCE(p_is_smart_dispatch, false) THEN NULL ELSE p_preferred_barber_id END,
            'allow_reserve_chair', COALESCE(p_allow_reserve_chair, false),
            'payment_method', p_payment_method
          )::text,
          'UTF8'
        )
      ),
      'hex'
    );
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  IF v_idem_key IS NOT NULL THEN
    SELECT
      q.id AS reservation_id, q.tenant_id, q.barber_id,
      COALESCE(b.name, 'Kapster') AS barber_name, b.chair_number,
      q.service_id, COALESCE(s.name, 'Layanan') AS service_name,
      q.queue_date, q.ticket_number, q.status, q.booking_type,
      q.is_smart_dispatch, q.estimated_duration, q.fuzzy_crisp_duration,
      q.estimated_start_time, q.checkin_qr_token, q.expires_at,
      q.dispatch_backlog_snapshot, q.idempotency_fingerprint,
      py.id AS payment_id, py.payment_method, py.status AS payment_status,
      py.base_amount, py.unique_code, py.amount AS expected_amount,
      py.qris_dynamic_payload
    INTO v_existing
    FROM public.queue_reservations q
    LEFT JOIN LATERAL (
      SELECT p.id, p.payment_method, p.status, p.base_amount, p.unique_code, p.amount, p.qris_dynamic_payload
      FROM public.payments p
      WHERE p.reservation_id = q.id AND p.tenant_id = q.tenant_id
      ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
      LIMIT 1
    ) py ON true
    LEFT JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    LEFT JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = p_tenant_id
      AND q.created_by_user_id = p_created_by_user_id
      AND q.idempotency_key = v_idem_key
    LIMIT 1;

    IF FOUND THEN
      IF v_existing.idempotency_fingerprint IS DISTINCT FROM v_req_fingerprint THEN
        RAISE EXCEPTION 'idempotency_key_conflict' USING ERRCODE = '23505';
      END IF;
      v_db_latency_ms := ROUND(GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_started_at)) * 1000.0)::numeric, 2);
      RETURN jsonb_build_object(
        'reservation_id', v_existing.reservation_id,
        'payment_id', v_existing.payment_id,
        'tenant_id', v_existing.tenant_id,
        'barber_id', v_existing.barber_id,
        'barber_name', v_existing.barber_name,
        'chair_number', v_existing.chair_number,
        'service_id', v_existing.service_id,
        'service_name', v_existing.service_name,
        'queue_date', v_existing.queue_date,
        'ticket_number', v_existing.ticket_number,
        'status', v_existing.status,
        'payment_status', v_existing.payment_status,
        'base_amount', v_existing.base_amount,
        'unique_code', v_existing.unique_code,
        'expected_amount', v_existing.expected_amount,
        'estimated_duration', v_existing.estimated_duration,
        'fuzzy_crisp_duration', v_existing.fuzzy_crisp_duration,
        'estimated_start_time', v_existing.estimated_start_time,
        'checkin_qr_token', v_existing.checkin_qr_token,
        'expires_at', v_existing.expires_at,
        'qris_dynamic_payload', v_existing.qris_dynamic_payload,
        'dispatch_backlog_snapshot', v_existing.dispatch_backlog_snapshot,
        'db_latency_ms', v_db_latency_ms,
        'idempotent_replay', true
      );
    END IF;
  END IF;

  IF p_queue_date < v_today_jakarta THEN
    RAISE EXCEPTION 'past_queue_date_not_allowed' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_tenant FROM public.tenants WHERE id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tenant not found or inactive' USING ERRCODE = 'P0002';
  END IF;
  IF v_tenant.subscription_status = 'suspended_readonly' THEN
    RAISE EXCEPTION 'tenant_closed' USING ERRCODE = 'P0001';
  END IF;
  IF p_booking_type = 'online' AND NOT v_tenant.is_open THEN
    RAISE EXCEPTION 'tenant_closed' USING ERRCODE = 'P0001';
  END IF;
  IF p_booking_type = 'online' AND p_payment_method = 'cash' AND NOT COALESCE(v_tenant.allow_pay_at_shop, false) THEN
    RAISE EXCEPTION 'cash_not_allowed_for_online_booking' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_service
  FROM public.services
  WHERE id = p_service_id AND tenant_id = p_tenant_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service not found or inactive for tenant' USING ERRCODE = 'P0002';
  END IF;

  v_effective_complexity := v_service.complexity_score;

  FOREACH v_add_uuid IN ARRAY v_add_uuids LOOP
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
    WHERE (p_is_smart_dispatch = true AND w.is_reserve_chair = false)
       OR (p_is_smart_dispatch = false AND w.barber_id = p_preferred_barber_id)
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
    p.barber_id, p.speed_val, p.backlog_minutes, p.max_existing_end,
    p.fuzzy_crisp, p.fuzzy_rounded,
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

  IF p_payment_method = 'qris' THEN
    SELECT NULLIF(trim(tps.qris_raw_payload), '')
    INTO v_static_qris
    FROM public.tenant_payment_secrets tps
    WHERE tps.tenant_id = p_tenant_id;

    IF v_static_qris IS NOT NULL THEN
      IF (v_res_json ->> 'expected_amount')::numeric <> trunc((v_res_json ->> 'expected_amount')::numeric) THEN
        RAISE EXCEPTION 'invalid_qris_amount: expected integer Rupiah, got %', v_res_json ->> 'expected_amount'
          USING ERRCODE = '22023';
      END IF;
      v_qris_dynamic := private.generate_dynamic_qris(
        v_static_qris,
        (v_res_json ->> 'expected_amount')::numeric::integer
      );
      UPDATE public.payments
      SET qris_dynamic_payload = v_qris_dynamic
      WHERE id = (v_res_json ->> 'payment_id')::uuid
        AND tenant_id = p_tenant_id;
    END IF;
  END IF;

  v_db_latency_ms := ROUND(GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_started_at)) * 1000.0)::numeric, 2);

  UPDATE public.queue_reservations
  SET
    booking_latency_ms = v_db_latency_ms,
    idempotency_key = v_idem_key,
    idempotency_fingerprint = v_req_fingerprint
  WHERE id = (v_res_json ->> 'reservation_id')::uuid
    AND tenant_id = p_tenant_id;

  RETURN v_res_json || jsonb_build_object(
    'qris_dynamic_payload', v_qris_dynamic,
    'dispatch_backlog_snapshot', v_snapshot,
    'db_latency_ms', v_db_latency_ms,
    'idempotent_replay', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.book_queue_atomic(
  uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer, text
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.book_queue_atomic(
  uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer, text
) TO service_role;

-- ---------------------------------------------------------------------------
-- 7. Update upsert_partner_barber (enforce subscription_readonly & seat cap)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_partner_barber(
  p_tenant_id uuid,
  p_barber_id uuid,
  p_name text,
  p_chair_number integer,
  p_speed_val numeric,
  p_age integer,
  p_is_reserve_chair boolean,
  p_annual_leave_quota integer,
  p_commission_rate numeric,
  p_avatar_url text,
  p_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_clean_name text;
  v_clean_avatar text;
  v_quota integer;
  v_commission numeric(5, 2);
  v_is_reserve boolean;
  v_sub_status text;
  v_max_barbers integer;
  v_active_count integer;
  v_id uuid;
  v_constraint text;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

  SELECT t.subscription_status, t.max_active_barbers
  INTO v_sub_status, v_max_barbers
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_sub_status = 'suspended_readonly' THEN
    RAISE EXCEPTION 'subscription_readonly' USING ERRCODE = 'P0001';
  END IF;

  v_clean_name := private.sanitize_note(p_name);
  IF v_clean_name IS NULL OR char_length(v_clean_name) > 100 THEN
    RAISE EXCEPTION 'invalid_barber_name' USING ERRCODE = '22023';
  END IF;

  IF p_chair_number IS NULL OR p_chair_number < 1 OR p_chair_number > 50 THEN
    RAISE EXCEPTION 'invalid_chair_number' USING ERRCODE = '22023';
  END IF;

  IF p_speed_val IS NULL OR p_speed_val < 15.0 OR p_speed_val > 45.0 THEN
    RAISE EXCEPTION 'invalid_speed_val' USING ERRCODE = '22023';
  END IF;

  IF p_age IS NOT NULL AND (p_age < 15 OR p_age > 85) THEN
    RAISE EXCEPTION 'invalid_age' USING ERRCODE = '22023';
  END IF;

  v_quota := COALESCE(p_annual_leave_quota, 12);
  IF v_quota < 0 OR v_quota > 365 THEN
    RAISE EXCEPTION 'invalid_leave_quota' USING ERRCODE = '22023';
  END IF;

  IF p_commission_rate IS NOT NULL AND (p_commission_rate < 0 OR p_commission_rate > 100) THEN
    RAISE EXCEPTION 'invalid_commission_rate' USING ERRCODE = '22023';
  END IF;
  v_commission := CASE WHEN p_commission_rate IS NULL THEN NULL ELSE round(p_commission_rate::numeric, 2) END;

  v_clean_avatar := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
  IF v_clean_avatar IS NOT NULL
     AND (char_length(v_clean_avatar) > 1000 OR v_clean_avatar !~* '^https://[^\s/$.?#][^\s]*$') THEN
    RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
  END IF;

  v_is_reserve := COALESCE(p_is_reserve_chair, false);

  IF p_barber_id IS NULL AND NOT v_is_reserve THEN
    SELECT COUNT(*)::integer INTO v_active_count
    FROM public.barbers b
    WHERE b.tenant_id = p_tenant_id
      AND b.is_active = true
      AND b.is_reserve_chair = false;

    IF v_active_count >= COALESCE(v_max_barbers, 10) THEN
      RAISE EXCEPTION 'barber_seat_limit_reached' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  BEGIN
    IF p_barber_id IS NULL THEN
      INSERT INTO public.barbers (
        tenant_id, user_id, name, avatar_url, chair_number, speed_val,
        is_on_duty, is_reserve_chair, is_active
      )
      VALUES (
        p_tenant_id, p_user_id, v_clean_name, v_clean_avatar, p_chair_number,
        round(p_speed_val::numeric, 1), NOT v_is_reserve, v_is_reserve, true
      )
      RETURNING id INTO v_id;
    ELSE
      UPDATE public.barbers
      SET
        user_id = p_user_id,
        name = v_clean_name,
        avatar_url = v_clean_avatar,
        chair_number = p_chair_number,
        speed_val = round(p_speed_val::numeric, 1),
        is_reserve_chair = v_is_reserve
      WHERE id = p_barber_id
        AND tenant_id = p_tenant_id
      RETURNING id INTO v_id;

      IF v_id IS NULL THEN
        RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
      END IF;
    END IF;
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
    IF v_constraint = 'uq_barbers_tenant_chair' THEN
      RAISE EXCEPTION 'chair_number_taken' USING ERRCODE = '23505';
    ELSIF v_constraint = 'barbers_user_id_key' THEN
      RAISE EXCEPTION 'barber_user_already_linked' USING ERRCODE = '23505';
    ELSE
      RAISE;
    END IF;
  END;

  INSERT INTO public.barber_hr_details (
    barber_id, tenant_id, age, annual_leave_quota, commission_rate
  )
  VALUES (v_id, p_tenant_id, p_age, v_quota, v_commission)
  ON CONFLICT (barber_id) DO UPDATE
    SET
      age = EXCLUDED.age,
      annual_leave_quota = EXCLUDED.annual_leave_quota,
      commission_rate = EXCLUDED.commission_rate;

  RETURN jsonb_build_object(
    'id', v_id,
    'tenant_id', p_tenant_id,
    'chair_number', p_chair_number
  );
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_partner_barber(uuid, uuid, text, integer, numeric, integer, boolean, integer, numeric, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_partner_barber(uuid, uuid, text, integer, numeric, integer, boolean, integer, numeric, text, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Store settings + dedicated set_partner_pay_at_shop RPC
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_tenant_settings(
  p_tenant_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant record;
  v_secret public.tenant_payment_secrets%ROWTYPE;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT
    t.id, t.slug, t.name, t.legal_name, t.owner_name, t.address,
    t.google_maps_url, t.phone, t.instagram_handle, t.social_links,
    t.facilities, t.avatar_url, t.cover_url, t.open_time, t.close_time,
    t.chairs_count, t.wash_chairs_count, t.has_cashier_desk, t.default_off_day,
    t.barber_selection_fee, t.bank_account_info, t.is_open, t.is_active,
    t.latitude, t.longitude, t.updated_at,
    t.allow_pay_at_shop, t.subscription_tier, t.subscription_status, t.max_active_barbers
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_secret
  FROM public.tenant_payment_secrets s
  WHERE s.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'id', v_tenant.id,
    'slug', v_tenant.slug,
    'name', v_tenant.name,
    'legal_name', v_tenant.legal_name,
    'owner_name', v_tenant.owner_name,
    'address', v_tenant.address,
    'google_maps_url', v_tenant.google_maps_url,
    'phone', v_tenant.phone,
    'instagram_handle', v_tenant.instagram_handle,
    'social_links', COALESCE(v_tenant.social_links, '{}'::jsonb),
    'facilities', to_jsonb(COALESCE(v_tenant.facilities, ARRAY[]::text[])),
    'avatar_url', v_tenant.avatar_url,
    'cover_url', v_tenant.cover_url,
    'open_time', v_tenant.open_time::text,
    'close_time', v_tenant.close_time::text,
    'chairs_count', v_tenant.chairs_count,
    'wash_chairs_count', v_tenant.wash_chairs_count,
    'has_cashier_desk', v_tenant.has_cashier_desk,
    'default_off_day', v_tenant.default_off_day,
    'barber_selection_fee', v_tenant.barber_selection_fee,
    'qris_raw_payload', v_secret.qris_raw_payload,
    'bank_account_info', v_tenant.bank_account_info,
    'is_open', v_tenant.is_open,
    'is_active', v_tenant.is_active,
    'latitude', v_tenant.latitude,
    'longitude', v_tenant.longitude,
    'updated_at', v_tenant.updated_at,
    'webhook_secret', v_secret.webhook_secret,
    'allowed_app_sources', to_jsonb(COALESCE(v_secret.allowed_app_sources, ARRAY[]::text[])),
    'allow_pay_at_shop', v_tenant.allow_pay_at_shop,
    'subscription_tier', v_tenant.subscription_tier,
    'subscription_status', v_tenant.subscription_status,
    'max_active_barbers', v_tenant.max_active_barbers
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_tenant_settings(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_tenant_settings(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_partner_pay_at_shop(
  p_tenant_id uuid,
  p_allow_pay_at_shop boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sub_status text;
  v_next boolean := COALESCE(p_allow_pay_at_shop, false);
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);

  SELECT t.subscription_status INTO v_sub_status
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_sub_status = 'suspended_readonly' THEN
    RAISE EXCEPTION 'subscription_readonly' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.tenants
  SET allow_pay_at_shop = v_next
  WHERE id = p_tenant_id;

  RETURN jsonb_build_object(
    'tenant_id', p_tenant_id,
    'allow_pay_at_shop', v_next
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_partner_pay_at_shop(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_partner_pay_at_shop(uuid, boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. Update get_public_tenant_queue_snapshot (append allow_pay_at_shop)
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- 10. Dashboard summary (owner-only subscription object, null for cashier)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_dashboard_summary(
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
  v_today_wib date;
  v_tenant record;
  v_verification_today integer := 0;
  v_scheduled_today integer := 0;
  v_active_today integer := 0;
  v_unpaid_today integer := 0;
  v_completed_today integer := 0;
  v_cancelled_today integer := 0;
  v_proof_submitted_total integer := 0;
  v_unmatched_count integer := 0;
  v_pending_refunds integer := 0;
  v_next_schedule jsonb;
  v_setup_checklist jsonb := NULL;
  v_subscription jsonb := NULL;
  v_active_services_count integer := 0;
  v_active_barbers_count integer := 0;
  v_non_reserve_barbers_count integer := 0;
  v_has_qris_configured boolean := false;
  v_has_any_booking boolean := false;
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
    OR (v_profile.role IN ('admin_owner', 'cashier') AND v_profile.tenant_id = p_tenant_id)
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT
    t.id, t.name, t.slug, t.is_open, t.is_active, t.open_time, t.close_time,
    t.default_off_day, t.subscription_tier, t.subscription_status,
    t.max_active_barbers, t.subscription_expires_at, t.grace_period_ends_at
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;

  SELECT
    COUNT(*) FILTER (WHERE q.status = 'waiting' AND p.status = 'proof_submitted')::integer,
    COUNT(*) FILTER (WHERE q.status IN ('checked_in', 'on_hold') OR (q.status = 'waiting' AND p.status = 'verified'))::integer,
    COUNT(*) FILTER (WHERE q.status = 'in_service')::integer,
    COUNT(*) FILTER (WHERE q.status = 'waiting' AND COALESCE(p.status, 'pending') NOT IN ('proof_submitted', 'verified'))::integer,
    COUNT(*) FILTER (WHERE q.status = 'completed')::integer,
    COUNT(*) FILTER (WHERE q.status = 'cancelled')::integer
  INTO
    v_verification_today, v_scheduled_today, v_active_today,
    v_unpaid_today, v_completed_today, v_cancelled_today
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.status FROM public.payments py
    WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id AND q.queue_date = v_today_wib;

  SELECT COUNT(*)::integer INTO v_proof_submitted_total
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.status FROM public.payments py
    WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id AND q.status = 'waiting' AND p.status = 'proof_submitted';

  SELECT COUNT(*)::integer INTO v_unmatched_count
  FROM public.unmatched_payment_notifications u
  WHERE u.tenant_id = p_tenant_id AND u.is_reconciled = false;

  SELECT COUNT(*)::integer INTO v_pending_refunds
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id AND q.status = 'cancellation_requested';

  SELECT jsonb_build_object(
    'reservation_id', q.id, 'ticket_number', q.ticket_number,
    'customer_name', q.customer_name, 'status', q.status,
    'estimated_start_time', q.estimated_start_time,
    'estimated_duration', q.estimated_duration,
    'barber_name', b.name, 'chair_number', b.chair_number,
    'service_name', s.name, 'arrived_at', q.arrived_at,
    'is_smart_dispatch', q.is_smart_dispatch
  ) INTO v_next_schedule
  FROM public.queue_reservations q
  LEFT JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
  LEFT JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
  WHERE q.tenant_id = p_tenant_id AND q.queue_date = v_today_wib
    AND q.status IN ('checked_in', 'in_service', 'on_hold')
  ORDER BY
    CASE q.status WHEN 'checked_in' THEN 0 WHEN 'in_service' THEN 1 ELSE 2 END ASC,
    q.estimated_start_time ASC, q.created_at ASC, q.id ASC
  LIMIT 1;

  IF v_profile.role IN ('admin_owner', 'super_admin') THEN
    SELECT COUNT(*)::integer INTO v_active_services_count
    FROM public.services s WHERE s.tenant_id = p_tenant_id AND s.is_active = true;

    SELECT
      COUNT(*)::integer,
      COUNT(*) FILTER (WHERE b.is_reserve_chair = false)::integer
    INTO v_active_barbers_count, v_non_reserve_barbers_count
    FROM public.barbers b
    WHERE b.tenant_id = p_tenant_id AND b.is_active = true;

    SELECT EXISTS (
      SELECT 1 FROM public.tenant_payment_secrets sec
      WHERE sec.tenant_id = p_tenant_id
        AND NULLIF(trim(COALESCE(sec.qris_raw_payload, '')), '') IS NOT NULL
    ) INTO v_has_qris_configured;

    SELECT EXISTS (
      SELECT 1 FROM public.queue_reservations qr WHERE qr.tenant_id = p_tenant_id
    ) INTO v_has_any_booking;

    v_setup_checklist := jsonb_build_object(
      'active_services_count', v_active_services_count,
      'active_barbers_count', v_active_barbers_count,
      'has_qris_configured', v_has_qris_configured,
      'has_any_booking', v_has_any_booking
    );

    v_subscription := jsonb_build_object(
      'tier', v_tenant.subscription_tier,
      'status', v_tenant.subscription_status,
      'max_active_barbers', v_tenant.max_active_barbers,
      'active_barbers_count', v_non_reserve_barbers_count,
      'expires_at', v_tenant.subscription_expires_at,
      'grace_period_ends_at', v_tenant.grace_period_ends_at
    );
  END IF;

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'tenant_name', v_tenant.name,
    'tenant_slug', v_tenant.slug,
    'is_open', v_tenant.is_open,
    'is_active', v_tenant.is_active,
    'open_time', to_char(v_tenant.open_time, 'HH24:MI'),
    'close_time', to_char(v_tenant.close_time, 'HH24:MI'),
    'default_off_day', v_tenant.default_off_day,
    'today_wib', to_char(v_today_wib, 'YYYY-MM-DD'),
    'verification_today', v_verification_today,
    'scheduled_today', v_scheduled_today,
    'active_today', v_active_today,
    'unpaid_today', v_unpaid_today,
    'completed_today', v_completed_today,
    'cancelled_today', v_cancelled_today,
    'proof_submitted_total', v_proof_submitted_total,
    'unmatched_payments_count', v_unmatched_count,
    'pending_verification_badge', v_proof_submitted_total + v_unmatched_count,
    'live_queue_badge', v_scheduled_today + v_active_today,
    'pending_refunds_badge', v_pending_refunds,
    'next_schedule', v_next_schedule,
    'setup_checklist', v_setup_checklist,
    'subscription', v_subscription
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_dashboard_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_dashboard_summary(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 11. Super Admin console subscription fields & mutation RPC
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_super_admin_console()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_kpis jsonb;
  v_applications jsonb;
  v_tenants jsonb;
BEGIN
  PERFORM private.assert_live_super_admin();

  SELECT jsonb_build_object(
    'total_tenants', (SELECT COUNT(*)::integer FROM public.tenants),
    'active_tenants', (SELECT COUNT(*)::integer FROM public.tenants WHERE is_active = true),
    'suspended_tenants', (SELECT COUNT(*)::integer FROM public.tenants WHERE is_active = false),
    'pending_applications', (SELECT COUNT(*)::integer FROM public.tenant_applications WHERE status = 'pending'),
    'approved_applications', (SELECT COUNT(*)::integer FROM public.tenant_applications WHERE status = 'approved'),
    'rejected_applications', (SELECT COUNT(*)::integer FROM public.tenant_applications WHERE status = 'rejected')
  ) INTO v_kpis;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.status_rank ASC, sub.created_at DESC, sub.id DESC),
    '[]'::jsonb
  ) INTO v_applications
  FROM (
    SELECT
      CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END AS status_rank,
      a.created_at, a.id,
      jsonb_build_object(
        'id', a.id, 'applicant_user_id', a.applicant_user_id,
        'business_name', a.business_name, 'legal_name', a.legal_name,
        'owner_name', a.owner_name, 'owner_email', a.owner_email,
        'owner_phone', a.owner_phone, 'address', a.address, 'tax_id', a.tax_id,
        'business_doc_path', a.business_doc_path, 'tax_doc_path', a.tax_doc_path,
        'package_code', a.package_code, 'package_price', a.package_price,
        'status', a.status, 'review_note', a.review_note,
        'reviewed_at', a.reviewed_at, 'approved_tenant_id', a.approved_tenant_id,
        'created_at', a.created_at
      ) AS row_obj
    FROM public.tenant_applications a
    ORDER BY CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END ASC, a.created_at DESC, a.id DESC
    LIMIT 100
  ) sub;

  SELECT COALESCE(
    jsonb_agg(t_sub.row_obj ORDER BY t_sub.is_active DESC, lower(t_sub.name) ASC, t_sub.id ASC),
    '[]'::jsonb
  ) INTO v_tenants
  FROM (
    SELECT
      t.id, t.is_active, t.name,
      jsonb_build_object(
        'id', t.id, 'slug', t.slug, 'name', t.name,
        'owner_name', t.owner_name, 'phone', t.phone, 'address', t.address,
        'open_time', to_char(t.open_time, 'HH24:MI'),
        'close_time', to_char(t.close_time, 'HH24:MI'),
        'chairs_count', t.chairs_count, 'is_open', t.is_open, 'is_active', t.is_active,
        'has_qris', (NULLIF(trim(COALESCE(tps.qris_raw_payload, '')), '') IS NOT NULL),
        'active_barbers_count', COALESCE(bc.active_barbers_count, 0),
        'staff_count', COALESCE(sc.staff_count, 0),
        'live_queue_count', COALESCE(qc.live_queue_count, 0),
        'completed_today_count', COALESCE(qc.completed_today_count, 0),
        'subscription_tier', t.subscription_tier,
        'subscription_status', t.subscription_status,
        'max_active_barbers', t.max_active_barbers,
        'subscription_expires_at', t.subscription_expires_at,
        'grace_period_ends_at', t.grace_period_ends_at,
        'allow_pay_at_shop', t.allow_pay_at_shop,
        'created_at', t.created_at
      ) AS row_obj
    FROM public.tenants t
    LEFT JOIN public.tenant_payment_secrets tps ON tps.tenant_id = t.id
    LEFT JOIN (
      SELECT tenant_id, COUNT(*) FILTER (WHERE is_active = true)::integer AS active_barbers_count
      FROM public.barbers GROUP BY tenant_id
    ) bc ON bc.tenant_id = t.id
    LEFT JOIN (
      SELECT tenant_id, COUNT(*) FILTER (WHERE is_suspended = false)::integer AS staff_count
      FROM public.profiles
      WHERE role IN ('admin_owner', 'cashier', 'barberman') AND tenant_id IS NOT NULL
      GROUP BY tenant_id
    ) sc ON sc.tenant_id = t.id
    LEFT JOIN (
      SELECT
        tenant_id,
        COUNT(*) FILTER (WHERE status IN ('in_service', 'checked_in', 'on_hold'))::integer AS live_queue_count,
        COUNT(*) FILTER (WHERE status = 'completed')::integer AS completed_today_count
      FROM public.queue_reservations WHERE queue_date = v_today_wib
      GROUP BY tenant_id
    ) qc ON qc.tenant_id = t.id
    ORDER BY t.is_active DESC, lower(t.name) ASC, t.id ASC
    LIMIT 200
  ) t_sub;

  RETURN jsonb_build_object(
    'server_now', now(),
    'today_wib', to_char(v_today_wib, 'YYYY-MM-DD'),
    'kpis', v_kpis,
    'applications', v_applications,
    'tenants', v_tenants
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_super_admin_console() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_super_admin_console() TO authenticated;

CREATE OR REPLACE FUNCTION public.set_super_admin_tenant_subscription(
  p_tenant_id uuid,
  p_subscription_tier text,
  p_subscription_status text,
  p_max_active_barbers integer DEFAULT NULL,
  p_expires_days integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tier text := lower(trim(COALESCE(p_subscription_tier, '')));
  v_status text := lower(trim(COALESCE(p_subscription_status, '')));
  v_max_seats integer;
  v_expires_at timestamptz;
  v_grace_ends_at timestamptz;
  v_updated public.tenants%ROWTYPE;
BEGIN
  PERFORM private.assert_live_super_admin();

  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_tenant_id' USING ERRCODE = '22023';
  END IF;
  IF v_tier NOT IN ('starter', 'pro', 'enterprise', 'trial_pilot') THEN
    RAISE EXCEPTION 'invalid_subscription_tier' USING ERRCODE = '22023';
  END IF;
  IF v_status NOT IN ('trial', 'active', 'grace_period', 'suspended_readonly') THEN
    RAISE EXCEPTION 'invalid_subscription_status' USING ERRCODE = '22023';
  END IF;

  v_max_seats := COALESCE(
    p_max_active_barbers,
    CASE v_tier
      WHEN 'starter' THEN 1
      WHEN 'pro' THEN 6
      WHEN 'enterprise' THEN 20
      ELSE 10
    END
  );

  IF v_max_seats < 1 OR v_max_seats > 50 THEN
    RAISE EXCEPTION 'invalid_max_active_barbers' USING ERRCODE = '22023';
  END IF;

  IF p_expires_days IS NOT NULL THEN
    IF p_expires_days < 0 OR p_expires_days > 3650 THEN
      RAISE EXCEPTION 'invalid_expires_days' USING ERRCODE = '22023';
    END IF;
    v_expires_at := now() + make_interval(days => p_expires_days);
  END IF;

  IF v_status = 'grace_period' THEN
    v_grace_ends_at := now() + interval '7 days';
  ELSIF v_status IN ('active', 'trial') THEN
    v_grace_ends_at := NULL;
  END IF;

  UPDATE public.tenants
  SET
    subscription_tier = v_tier,
    subscription_status = v_status,
    max_active_barbers = v_max_seats,
    subscription_expires_at = CASE WHEN p_expires_days IS NOT NULL THEN v_expires_at ELSE subscription_expires_at END,
    grace_period_ends_at = CASE
      WHEN v_status = 'grace_period' THEN v_grace_ends_at
      WHEN v_status IN ('active', 'trial') THEN NULL
      ELSE grace_period_ends_at
    END
  WHERE id = p_tenant_id
  RETURNING * INTO v_updated;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'tenant_id', v_updated.id,
    'subscription_tier', v_updated.subscription_tier,
    'subscription_status', v_updated.subscription_status,
    'max_active_barbers', v_updated.max_active_barbers,
    'subscription_expires_at', v_updated.subscription_expires_at,
    'grace_period_ends_at', v_updated.grace_period_ends_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_super_admin_tenant_subscription(uuid, text, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_super_admin_tenant_subscription(uuid, text, text, integer, integer) TO authenticated;
