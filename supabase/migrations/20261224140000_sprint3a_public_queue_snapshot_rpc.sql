-- Sprint 3A: Zero-PII Public Barbershop Directory & Live Queue Snapshot RPCs
-- Purely additive, read-only, SECURITY DEFINER with fixed search_path.
-- Does NOT modify existing public.get_tenant_booking_availability (remains authenticated/service_role only).

CREATE OR REPLACE FUNCTION public.get_public_barbershops_directory()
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
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', t.id,
        'slug', t.slug,
        'name', t.name,
        'address', t.address,
        'google_maps_url', t.google_maps_url,
        'instagram_handle', t.instagram_handle,
        'open_time', to_char(t.open_time, 'HH24:MI'),
        'close_time', to_char(t.close_time, 'HH24:MI'),
        'default_off_day', t.default_off_day,
        'chairs_count', t.chairs_count,
        'has_cashier_desk', t.has_cashier_desk,
        'barber_selection_fee', t.barber_selection_fee,
        'is_open', t.is_open,
        'avatar_url', t.avatar_url,
        'cover_url', t.cover_url,
        'min_price', COALESCE(svc.min_price, 0),
        'services_count', COALESCE(svc.services_count, 0),
        'active_barbers_on_duty', COALESCE(brb.on_duty_count, 0),
        'waiting_today', COALESCE(qagg.waiting_count, 0),
        'in_service_today', COALESCE(qagg.in_service_count, 0)
      )
      ORDER BY t.name ASC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM public.tenants t
  LEFT JOIN LATERAL (
    SELECT
      MIN(s.price) AS min_price,
      COUNT(*)::integer AS services_count
    FROM public.services s
    WHERE s.tenant_id = t.id
      AND s.is_active = true
  ) svc ON true
  LEFT JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE b.is_on_duty = true)::integer AS on_duty_count
    FROM public.barbers b
    WHERE b.tenant_id = t.id
      AND b.is_active = true
      AND b.is_reserve_chair = false
  ) brb ON true
  LEFT JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE q.status IN ('waiting', 'checked_in', 'cancellation_requested'))::integer AS waiting_count,
      COUNT(*) FILTER (WHERE q.status = 'in_service')::integer AS in_service_count
    FROM public.queue_reservations q
    WHERE q.tenant_id = t.id
      AND q.queue_date = v_today_jakarta
      AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
  ) qagg ON true
  WHERE t.is_active = true;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_public_barbershops_directory() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_barbershops_directory() TO anon, authenticated, service_role;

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
    t.id,
    t.slug,
    t.name,
    t.address,
    t.google_maps_url,
    t.instagram_handle,
    t.open_time,
    t.close_time,
    t.default_off_day,
    t.chairs_count,
    t.has_cashier_desk,
    t.barber_selection_fee,
    t.is_open,
    t.avatar_url,
    t.cover_url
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
      SELECT COUNT(*)::integer
      FROM public.barbers b
      WHERE b.tenant_id = v_tenant.id
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND b.is_on_duty = true
    ),
    'total_waiting_count', (
      SELECT COUNT(*)::integer
      FROM public.queue_reservations q
      INNER JOIN public.barbers b
        ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id
        AND q.queue_date = v_target_date
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND q.status IN ('waiting', 'checked_in', 'cancellation_requested')
    ),
    'in_service_count', (
      SELECT COUNT(*)::integer
      FROM public.queue_reservations q
      INNER JOIN public.barbers b
        ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id
        AND q.queue_date = v_target_date
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND q.status = 'in_service'
    ),
    'total_active_queue', (
      SELECT COUNT(*)::integer
      FROM public.queue_reservations q
      INNER JOIN public.barbers b
        ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
      WHERE q.tenant_id = v_tenant.id
        AND q.queue_date = v_target_date
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
    )
  )
  INTO v_summary;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'name', b.name,
        'chair_number', b.chair_number,
        'speed_val', b.speed_val,
        'is_on_duty', b.is_on_duty,
        'weekly_off_days', COALESCE(to_jsonb(b.weekly_off_days), '[]'::jsonb),
        'off_dates', COALESCE(od.off_dates, '[]'::jsonb),
        'active_queue_count', COALESCE(qagg.active_count, 0),
        'busy_slots', COALESCE(qagg.slots, '[]'::jsonb)
      )
      ORDER BY b.chair_number ASC
    ),
    '[]'::jsonb
  )
  INTO v_barbers
  FROM public.barbers b
  LEFT JOIN LATERAL (
    SELECT jsonb_agg(to_char(bod.off_date, 'YYYY-MM-DD') ORDER BY bod.off_date ASC) AS off_dates
    FROM public.barber_off_dates bod
    WHERE bod.tenant_id = v_tenant.id
      AND bod.barber_id = b.id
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
    WHERE q.tenant_id = v_tenant.id
      AND q.barber_id = b.id
      AND q.queue_date = v_target_date
      AND q.status IN ('waiting', 'checked_in', 'in_service', 'cancellation_requested')
  ) qagg ON true
  WHERE b.tenant_id = v_tenant.id
    AND b.is_active = true
    AND b.is_reserve_chair = false;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', s.id,
        'service_group', s.service_group,
        'name', s.name,
        'description', s.description,
        'price', s.price,
        'price_max', s.price_max,
        'is_starting_price', s.is_starting_price,
        'complexity_score', s.complexity_score,
        'base_duration_min', s.base_duration_min,
        'sort_order', s.sort_order,
        'barber_overrides', COALESCE(ov.overrides, '[]'::jsonb)
      )
      ORDER BY s.sort_order ASC, s.name ASC
    ),
    '[]'::jsonb
  )
  INTO v_services
  FROM public.services s
  LEFT JOIN LATERAL (
    SELECT jsonb_agg(
      jsonb_build_object(
        'barber_id', bsp.barber_id,
        'price', bsp.price
      )
      ORDER BY bsp.price ASC
    ) AS overrides
    FROM public.barber_service_prices bsp
    INNER JOIN public.barbers b
      ON b.id = bsp.barber_id AND b.tenant_id = bsp.tenant_id
    WHERE bsp.tenant_id = v_tenant.id
      AND bsp.service_id = s.id
      AND b.is_active = true
      AND b.is_reserve_chair = false
  ) ov ON true
  WHERE s.tenant_id = v_tenant.id
    AND s.is_active = true;

  RETURN jsonb_build_object(
    'queue_date', to_char(v_target_date, 'YYYY-MM-DD'),
    'today_jakarta', to_char(v_today_jakarta, 'YYYY-MM-DD'),
    'server_now', now(),
    'tenant', jsonb_build_object(
      'id', v_tenant.id,
      'slug', v_tenant.slug,
      'name', v_tenant.name,
      'address', v_tenant.address,
      'google_maps_url', v_tenant.google_maps_url,
      'instagram_handle', v_tenant.instagram_handle,
      'open_time', to_char(v_tenant.open_time, 'HH24:MI'),
      'close_time', to_char(v_tenant.close_time, 'HH24:MI'),
      'default_off_day', v_tenant.default_off_day,
      'chairs_count', v_tenant.chairs_count,
      'has_cashier_desk', v_tenant.has_cashier_desk,
      'barber_selection_fee', v_tenant.barber_selection_fee,
      'is_open', v_tenant.is_open,
      'avatar_url', v_tenant.avatar_url,
      'cover_url', v_tenant.cover_url
    ),
    'summary', v_summary,
    'barbers', v_barbers,
    'services', v_services
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_public_tenant_queue_snapshot(text, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_tenant_queue_snapshot(text, date) TO anon, authenticated, service_role;
