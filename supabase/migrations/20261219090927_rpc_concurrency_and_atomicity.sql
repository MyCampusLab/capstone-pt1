-- Migration 5: Concurrency-Safe Atomic Booking Dispatch (Pure CTE + In-DB EMVCo QRIS),
-- DompetKu Webhook RPC, Race-Free Expiry Guard, and Explicit service_role Grants.
-- Strictly non-destructive (no DROP TABLE / TRUNCATE).

-- ---------------------------------------------------------------------------
-- 1. private.calculate_fuzzy_sugeno (Exact Thesis Eq. 2.1 parity with Deno engine)
--    X1: Ringan [1.0,2.5,4.5], Sedang [2.5,5.0,7.5], Rumit [5.5,8.0,10.0]
--    X2: Cepat [15,18,25], Standar [20,27.5,35], Teliti [30,40,45]
--    Consequents: [15, 20, 25, 25, 35, 45, 40, 50, 65]
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.calculate_fuzzy_sugeno(
  p_complexity numeric,
  p_speed numeric
)
RETURNS TABLE(crisp_duration numeric, rounded_duration integer)
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_x double precision;
  v_y double precision;
  v_ringan double precision := 0;
  v_sedang double precision := 0;
  v_rumit double precision := 0;
  v_cepat double precision := 0;
  v_standar double precision := 0;
  v_teliti double precision := 0;
  v_alphas double precision[];
  v_consequents constant double precision[] := ARRAY[15, 20, 25, 25, 35, 45, 40, 50, 65];
  v_sum_alpha double precision := 0;
  v_weighted_sum double precision := 0;
  v_crisp double precision;
  v_idx integer;
BEGIN
  IF p_complexity IS NULL OR p_complexity = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Invalid complexity score: must be finite number' USING ERRCODE = '22023';
  END IF;
  IF p_speed IS NULL OR p_speed = 'NaN'::numeric THEN
    RAISE EXCEPTION 'Invalid barber speed: must be finite number' USING ERRCODE = '22023';
  END IF;

  v_x := GREATEST(1.0::double precision, LEAST(10.0::double precision, p_complexity::double precision));
  v_y := GREATEST(15.0::double precision, LEAST(45.0::double precision, p_speed::double precision));

  -- X1 memberships
  IF v_x <= 2.5 THEN
    v_ringan := 1.0;
  ELSIF v_x < 4.5 THEN
    v_ringan := (4.5 - v_x) / 2.0;
  END IF;

  IF v_x > 2.5 AND v_x <= 5.0 THEN
    v_sedang := (v_x - 2.5) / 2.5;
  ELSIF v_x > 5.0 AND v_x < 7.5 THEN
    v_sedang := (7.5 - v_x) / 2.5;
  END IF;

  IF v_x > 5.5 AND v_x < 8.0 THEN
    v_rumit := (v_x - 5.5) / 2.5;
  ELSIF v_x >= 8.0 THEN
    v_rumit := 1.0;
  END IF;

  -- X2 memberships
  IF v_y <= 18.0 THEN
    v_cepat := 1.0;
  ELSIF v_y < 25.0 THEN
    v_cepat := (25.0 - v_y) / 7.0;
  END IF;

  IF v_y > 20.0 AND v_y <= 27.5 THEN
    v_standar := (v_y - 20.0) / 7.5;
  ELSIF v_y > 27.5 AND v_y < 35.0 THEN
    v_standar := (35.0 - v_y) / 7.5;
  END IF;

  IF v_y > 30.0 AND v_y < 40.0 THEN
    v_teliti := (v_y - 30.0) / 10.0;
  ELSIF v_y >= 40.0 THEN
    v_teliti := 1.0;
  END IF;

  v_alphas := ARRAY[
    LEAST(v_ringan, v_cepat),
    LEAST(v_ringan, v_standar),
    LEAST(v_ringan, v_teliti),
    LEAST(v_sedang, v_cepat),
    LEAST(v_sedang, v_standar),
    LEAST(v_sedang, v_teliti),
    LEAST(v_rumit, v_cepat),
    LEAST(v_rumit, v_standar),
    LEAST(v_rumit, v_teliti)
  ];

  FOR v_idx IN 1..9 LOOP
    v_sum_alpha := v_sum_alpha + v_alphas[v_idx];
    v_weighted_sum := v_weighted_sum + (v_alphas[v_idx] * v_consequents[v_idx]);
  END LOOP;

  IF v_sum_alpha = 0 THEN
    v_crisp := 30.0;
  ELSE
    v_crisp := v_weighted_sum / v_sum_alpha;
  END IF;

  crisp_duration := ROUND(v_crisp::numeric, 2);
  rounded_duration := ROUND(v_crisp::numeric)::integer;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION private.calculate_fuzzy_sugeno(numeric, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.calculate_fuzzy_sugeno(numeric, numeric) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. private.crc16_ccitt_utf8 & private.generate_dynamic_qris
--    UTF-8 byte-accurate EMVCo QRIS parity with supabase/functions/_shared/emvcoQris.ts
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.crc16_ccitt_utf8(p_input text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_bytes bytea := convert_to(COALESCE(p_input, ''), 'UTF8');
  v_len integer := octet_length(v_bytes);
  v_crc integer := 65535; -- 0xFFFF
  v_i integer;
  v_bit integer;
BEGIN
  FOR v_i IN 0..(v_len - 1) LOOP
    v_crc := v_crc # (get_byte(v_bytes, v_i) << 8);
    FOR v_bit IN 0..7 LOOP
      IF (v_crc & 32768) <> 0 THEN
        v_crc := ((v_crc << 1) # 4129) & 65535; -- 0x1021
      ELSE
        v_crc := (v_crc << 1) & 65535;
      END IF;
    END LOOP;
  END LOOP;
  RETURN upper(lpad(to_hex(v_crc), 4, '0'));
END;
$$;

REVOKE ALL ON FUNCTION private.crc16_ccitt_utf8(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.crc16_ccitt_utf8(text) TO service_role;

CREATE OR REPLACE FUNCTION private.generate_dynamic_qris(
  p_static_qris text,
  p_amount integer
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_payload text := trim(COALESCE(p_static_qris, ''));
  v_bytes bytea;
  v_total_len integer;
  v_offset integer := 0;
  v_tag text;
  v_len_str text;
  v_val_len integer;
  v_val text;
  v_tags text[] := ARRAY[]::text[];
  v_vals text[] := ARRAY[]::text[];
  v_seen_singletons text[] := ARRAY[]::text[];
  v_singletons constant text[] := ARRAY['00', '01', '52', '53', '54', '58', '59', '60', '63'];
  v_count integer;
  v_i integer;
  v_prefix text;
  v_expected_crc text;
  v_has_merchant boolean := false;
  v_has_01 boolean := false;
  v_tag00 text;
  v_tag01 text;
  v_tag52 text;
  v_tag53 text;
  v_tag58 text;
  v_tag59 text;
  v_tag60 text;
  v_body text := '';
  v_wrote_poi boolean := false;
  v_wrote_amount boolean := false;
  v_amount_str text;
  v_out_byte_len integer;
BEGIN
  IF p_amount IS NULL OR p_amount < 1 OR p_amount > 10000000 THEN
    RAISE EXCEPTION 'invalid_qris_amount: expected integer 1..10000000, got %', p_amount
      USING ERRCODE = '22023';
  END IF;

  IF v_payload = '' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: QRIS payload is empty' USING ERRCODE = '22023';
  END IF;

  v_bytes := convert_to(v_payload, 'UTF8');
  v_total_len := octet_length(v_bytes);

  WHILE v_offset < v_total_len LOOP
    IF v_offset + 4 > v_total_len THEN
      RAISE EXCEPTION 'invalid_tenant_qris: truncated TLV header at byte %', v_offset
        USING ERRCODE = '22023';
    END IF;

    BEGIN
      v_tag := convert_from(substring(v_bytes FROM v_offset + 1 FOR 2), 'UTF8');
      v_len_str := convert_from(substring(v_bytes FROM v_offset + 3 FOR 2), 'UTF8');
    EXCEPTION
      WHEN character_not_in_repertoire OR invalid_parameter_value THEN
        RAISE EXCEPTION 'invalid_tenant_qris: invalid UTF-8 TLV header at byte %', v_offset
          USING ERRCODE = '22023';
    END;

    IF v_tag !~ '^\d{2}$' OR v_len_str !~ '^\d{2}$' THEN
      RAISE EXCEPTION 'invalid_tenant_qris: invalid TLV tag/length "%/%"', v_tag, v_len_str
        USING ERRCODE = '22023';
    END IF;

    v_val_len := v_len_str::integer;
    IF v_offset + 4 + v_val_len > v_total_len THEN
      RAISE EXCEPTION 'invalid_tenant_qris: truncated TLV value for tag %', v_tag
        USING ERRCODE = '22023';
    END IF;

    BEGIN
      v_val := convert_from(substring(v_bytes FROM v_offset + 5 FOR v_val_len), 'UTF8');
    EXCEPTION
      WHEN character_not_in_repertoire OR invalid_parameter_value THEN
        RAISE EXCEPTION 'invalid_tenant_qris: invalid UTF-8 value for tag %', v_tag
          USING ERRCODE = '22023';
    END;

    IF v_tag = ANY(v_singletons) THEN
      IF v_tag = ANY(v_seen_singletons) THEN
        RAISE EXCEPTION 'invalid_tenant_qris: duplicate singleton tag %', v_tag
          USING ERRCODE = '22023';
      END IF;
      v_seen_singletons := array_append(v_seen_singletons, v_tag);
    END IF;

    v_tags := array_append(v_tags, v_tag);
    v_vals := array_append(v_vals, v_val);
    v_offset := v_offset + 4 + v_val_len;
  END LOOP;

  v_count := COALESCE(array_length(v_tags, 1), 0);
  IF v_count = 0 THEN
    RAISE EXCEPTION 'invalid_tenant_qris: empty TLV payload' USING ERRCODE = '22023';
  END IF;

  IF v_tags[v_count] <> '63' OR v_vals[v_count] !~ '^[0-9A-Fa-f]{4}$' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: missing or malformed trailing CRC tag 63'
      USING ERRCODE = '22023';
  END IF;

  v_prefix := convert_from(substring(v_bytes FROM 1 FOR v_total_len - 4), 'UTF8');
  v_expected_crc := private.crc16_ccitt_utf8(v_prefix);
  IF upper(v_vals[v_count]) <> v_expected_crc THEN
    RAISE EXCEPTION 'invalid_tenant_qris: CRC mismatch (got %, expected %)', upper(v_vals[v_count]), v_expected_crc
      USING ERRCODE = '22023';
  END IF;

  FOR v_i IN 1..v_count LOOP
    v_tag := v_tags[v_i];
    v_val := v_vals[v_i];
    IF v_tag = '00' THEN v_tag00 := v_val;
    ELSIF v_tag = '01' THEN v_tag01 := v_val; v_has_01 := true;
    ELSIF v_tag = '52' THEN v_tag52 := v_val;
    ELSIF v_tag = '53' THEN v_tag53 := v_val;
    ELSIF v_tag = '54' THEN
      RAISE EXCEPTION 'invalid_tenant_qris: static QRIS must not already contain tag 54'
        USING ERRCODE = '22023';
    ELSIF v_tag = '58' THEN v_tag58 := v_val;
    ELSIF v_tag = '59' THEN v_tag59 := v_val;
    ELSIF v_tag = '60' THEN v_tag60 := v_val;
    ELSIF v_tag::integer BETWEEN 26 AND 51 AND char_length(v_val) > 0 THEN
      v_has_merchant := true;
    END IF;
  END LOOP;

  IF v_tag00 IS DISTINCT FROM '01' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: tag 00 must equal 01' USING ERRCODE = '22023';
  END IF;
  IF v_has_01 AND v_tag01 IS DISTINCT FROM '11' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: static QRIS tag 01 must be 11' USING ERRCODE = '22023';
  END IF;
  IF NOT v_has_merchant THEN
    RAISE EXCEPTION 'invalid_tenant_qris: missing merchant account info (tag 26-51)'
      USING ERRCODE = '22023';
  END IF;
  IF COALESCE(v_tag52, '') !~ '^\d{4}$' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: missing or invalid tag 52 MCC' USING ERRCODE = '22023';
  END IF;
  IF v_tag53 IS DISTINCT FROM '360' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: tag 53 must equal 360 (IDR)' USING ERRCODE = '22023';
  END IF;
  IF v_tag58 IS DISTINCT FROM 'ID' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: tag 58 must equal ID' USING ERRCODE = '22023';
  END IF;
  IF trim(COALESCE(v_tag59, '')) = '' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: missing tag 59 merchant name' USING ERRCODE = '22023';
  END IF;
  IF trim(COALESCE(v_tag60, '')) = '' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: missing tag 60 merchant city' USING ERRCODE = '22023';
  END IF;

  v_amount_str := p_amount::text;

  FOR v_i IN 1..v_count LOOP
    v_tag := v_tags[v_i];
    v_val := v_vals[v_i];
    IF v_tag = '63' THEN
      CONTINUE;
    END IF;

    IF v_tag = '01' THEN
      v_body := v_body || '010212';
      v_wrote_poi := true;
      CONTINUE;
    END IF;

    IF v_tag = '58' AND NOT v_wrote_amount THEN
      v_body := v_body || '54' || lpad(char_length(v_amount_str)::text, 2, '0') || v_amount_str;
      v_wrote_amount := true;
    END IF;

    v_out_byte_len := octet_length(convert_to(v_val, 'UTF8'));
    IF v_out_byte_len > 99 THEN
      RAISE EXCEPTION 'invalid_tenant_qris: tag % exceeds 99 UTF-8 bytes', v_tag
        USING ERRCODE = '22023';
    END IF;
    v_body := v_body || v_tag || lpad(v_out_byte_len::text, 2, '0') || v_val;

    IF v_tag = '00' AND NOT v_has_01 THEN
      v_body := v_body || '010212';
      v_wrote_poi := true;
    END IF;

    IF v_tag = '53' AND NOT v_wrote_amount THEN
      v_body := v_body || '54' || lpad(char_length(v_amount_str)::text, 2, '0') || v_amount_str;
      v_wrote_amount := true;
    END IF;
  END LOOP;

  IF NOT v_wrote_poi THEN
    RAISE EXCEPTION 'invalid_tenant_qris: unable to encode tag 01' USING ERRCODE = '22023';
  END IF;
  IF NOT v_wrote_amount THEN
    v_body := v_body || '54' || lpad(char_length(v_amount_str)::text, 2, '0') || v_amount_str;
  END IF;

  v_body := v_body || '6304';
  RETURN v_body || private.crc16_ccitt_utf8(v_body);
END;
$$;

REVOKE ALL ON FUNCTION private.generate_dynamic_qris(text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.generate_dynamic_qris(text, integer) TO service_role;

-- ---------------------------------------------------------------------------
-- 3. public.book_queue_atomic (service_role ONLY)
--    Single-roundtrip ACID booking: advisory lock BEFORE reads, pure CTE
--    Fuzzy Sugeno + Smart Dispatch (zero temp tables), create_reservation_atomic,
--    AND atomic dynamic EMVCo QRIS validation/storage inside the same transaction.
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

  -- Serialize dispatch read + allocation + ticket/unique_code/QRIS write per tenant & queue_date
  PERFORM pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':' || p_queue_date::text, 0));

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

  -- Pure in-memory CTE dispatch evaluation (zero temp table / pg_class churn)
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
    CROSS JOIN LATERAL private.calculate_fuzzy_sugeno(v_service.complexity_score, b.speed_val) f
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
    p_complexity_score_snapshot := v_service.complexity_score,
    p_barber_speed_snapshot := v_dispatch_row.speed_val,
    p_fuzzy_crisp_duration := v_dispatch_row.fuzzy_crisp,
    p_estimated_duration := v_dispatch_row.fuzzy_rounded,
    p_estimated_start_time := v_estimated_start_time,
    p_dispatch_backlog_snapshot := v_snapshot,
    p_booking_latency_ms := NULL,
    p_qris_dynamic_payload := NULL,
    p_expires_minutes := p_expires_minutes
  );

  -- Atomic dynamic EMVCo QRIS generation inside the same transaction (rolls back on invalid static QRIS)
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

-- ---------------------------------------------------------------------------
-- 4. public.verify_dompetku_payment_atomic (service_role ONLY)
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
  v_payment public.payments%ROWTYPE;
  v_res public.queue_reservations%ROWTYPE;
  v_amount_label text;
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

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.tenant_id = p_tenant_id
    AND p.amount = p_amount
    AND p.status IN ('pending', 'proof_submitted')
  ORDER BY p.created_at ASC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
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
      NULLIF(trim(COALESCE(p_payer_name, '')), ''),
      NULLIF(trim(COALESCE(p_raw_message, '')), '')
    )
    ON CONFLICT (tenant_id, dompetku_tx_id) DO NOTHING;

    RETURN jsonb_build_object(
      'status', 'recorded_unmatched',
      'dompetku_tx_id', v_tx_id
    );
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_payment.reservation_id
    AND q.tenant_id = p_tenant_id
  FOR UPDATE;

  UPDATE public.payments
  SET
    status = 'verified',
    dompetku_tx_id = v_tx_id,
    app_source = v_app_source,
    payer_name = NULLIF(trim(COALESCE(p_payer_name, '')), ''),
    verified_at = now()
  WHERE id = v_payment.id;

  IF v_res.id IS NOT NULL AND v_res.status = 'waiting' THEN
    UPDATE public.queue_reservations
    SET status = 'checked_in'
    WHERE id = v_res.id;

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
      'waiting',
      'checked_in',
      'dompetku_webhook',
      'Pembayaran QRIS terverifikasi otomatis (' || v_app_source || ', TX ' || v_tx_id || ')'
    );
  END IF;

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := trim(to_char(p_amount, 'FM999,999,999'));
    v_amount_label := replace(v_amount_label, ',', '.');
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
-- 5. Race-free expire_stale_waiting_reservations()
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
      AND status = 'pending';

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
  WHERE status = 'pending'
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
-- 6. Explicit service_role grants (required when auto_expose_new_tables = false)
-- ---------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public, private TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO service_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role;
