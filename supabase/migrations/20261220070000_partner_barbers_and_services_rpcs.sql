-- Migration 22: Tahap 3.5A — Partner Barbers & Services Management (SECURITY INVOKER)
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- All RPCs are SECURITY INVOKER with SET search_path = '' and live public.profiles checks
-- so zero new SECURITY DEFINER advisor warnings are introduced.

-- ---------------------------------------------------------------------------
-- 1. Live-profile admin helper & guard helper (private schema, SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_live_tenant_admin(p_tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_tenant_admin(p_tenant_id))
     AND EXISTS (
       SELECT 1
       FROM public.profiles pr
       WHERE pr.id = (SELECT auth.uid())
         AND pr.is_suspended = false
         AND (
           pr.role = 'super_admin'
           OR (pr.role = 'admin_owner' AND pr.tenant_id = p_tenant_id)
         )
     );
$$;

REVOKE ALL ON FUNCTION private.is_live_tenant_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_live_tenant_admin(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.assert_live_tenant_admin(
  p_tenant_id uuid,
  p_require_active_tenant boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_is_active boolean;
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

  IF NOT (SELECT private.is_tenant_admin(p_tenant_id))
     OR NOT (
       v_profile.role = 'super_admin'
       OR (v_profile.role = 'admin_owner' AND v_profile.tenant_id = p_tenant_id)
     ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.is_active
  INTO v_is_active
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF p_require_active_tenant AND NOT v_is_active THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.assert_live_tenant_admin(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.assert_live_tenant_admin(uuid, boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Tighten write RLS policies with live public.profiles verification
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS barbers_admin_insert ON public.barbers;
CREATE POLICY barbers_admin_insert ON public.barbers
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS barbers_admin_or_self_update ON public.barbers;
CREATE POLICY barbers_admin_or_self_update ON public.barbers
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      user_id = (SELECT auth.uid())
      AND (SELECT private.is_tenant_staff(tenant_id))
      AND EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barbers.tenant_id
      )
    )
  )
  WITH CHECK (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      user_id = (SELECT auth.uid())
      AND (SELECT private.is_tenant_staff(tenant_id))
      AND EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barbers.tenant_id
      )
    )
  );

DROP POLICY IF EXISTS barbers_admin_delete ON public.barbers;
CREATE POLICY barbers_admin_delete ON public.barbers
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS barber_off_write_admin_or_self ON public.barber_off_dates;
CREATE POLICY barber_off_write_admin_or_self ON public.barber_off_dates
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barber_off_dates.tenant_id
      )
      AND EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = barber_off_dates.barber_id
          AND b.tenant_id = barber_off_dates.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

DROP POLICY IF EXISTS barber_off_update_admin_or_self ON public.barber_off_dates;
CREATE POLICY barber_off_update_admin_or_self ON public.barber_off_dates
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barber_off_dates.tenant_id
      )
      AND EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = barber_off_dates.barber_id
          AND b.tenant_id = barber_off_dates.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  )
  WITH CHECK (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barber_off_dates.tenant_id
      )
      AND EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = barber_off_dates.barber_id
          AND b.tenant_id = barber_off_dates.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

DROP POLICY IF EXISTS barber_off_delete_admin_or_self ON public.barber_off_dates;
CREATE POLICY barber_off_delete_admin_or_self ON public.barber_off_dates
  FOR DELETE TO authenticated
  USING (
    (SELECT private.is_live_tenant_admin(tenant_id))
    OR (
      EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = barber_off_dates.tenant_id
      )
      AND EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = barber_off_dates.barber_id
          AND b.tenant_id = barber_off_dates.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

DROP POLICY IF EXISTS services_admin_insert ON public.services;
CREATE POLICY services_admin_insert ON public.services
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS services_admin_update ON public.services;
CREATE POLICY services_admin_update ON public.services
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS services_admin_delete ON public.services;
CREATE POLICY services_admin_delete ON public.services
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS bsp_admin_insert ON public.barber_service_prices;
CREATE POLICY bsp_admin_insert ON public.barber_service_prices
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS bsp_admin_update ON public.barber_service_prices;
CREATE POLICY bsp_admin_update ON public.barber_service_prices
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS bsp_admin_delete ON public.barber_service_prices;
CREATE POLICY bsp_admin_delete ON public.barber_service_prices
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

-- Tighten public-media storage write policies with live profiles & strict lowercase UUID regex
DROP POLICY IF EXISTS storage_public_media_insert ON storage.objects;
CREATE POLICY storage_public_media_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_update ON storage.objects;
CREATE POLICY storage_public_media_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  )
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_delete ON storage.objects;
CREATE POLICY storage_public_media_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        AND (SELECT private.is_live_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

-- ---------------------------------------------------------------------------
-- 3. Barber integrity trigger
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_barber_integrity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_day text;
  v_clean_days text[] := ARRAY[]::text[];
  v_norm text;
BEGIN
  -- Avatar URL check: HTTPS only, no Base64/data:/javascript:
  IF NEW.avatar_url IS NOT NULL THEN
    NEW.avatar_url := NULLIF(trim(NEW.avatar_url), '');
    IF NEW.avatar_url IS NOT NULL THEN
      IF lower(NEW.avatar_url) NOT LIKE 'https://%' OR char_length(NEW.avatar_url) > 1000 THEN
        RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  -- Weekly off days normalization & validation
  IF NEW.weekly_off_days IS NULL THEN
    NEW.weekly_off_days := ARRAY[]::text[];
  ELSE
    FOREACH v_day IN ARRAY NEW.weekly_off_days LOOP
      v_norm := lower(trim(COALESCE(v_day, '')));
      IF v_norm NOT IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday') THEN
        RAISE EXCEPTION 'invalid_weekday' USING ERRCODE = '22023';
      END IF;
      IF NOT (v_norm = ANY(v_clean_days)) THEN
        v_clean_days := array_append(v_clean_days, v_norm);
      END IF;
    END LOOP;
    NEW.weekly_off_days := v_clean_days;
  END IF;

  -- Deactivating a barber always takes them off duty.
  IF NEW.is_active = false THEN
    NEW.is_on_duty := false;
  END IF;

  -- Verify linked user_id belongs to same tenant with active barberman role.
  IF NEW.user_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.user_id IS DISTINCT FROM OLD.user_id) THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = NEW.user_id
        AND p.role = 'barberman'
        AND p.tenant_id = NEW.tenant_id
        AND p.is_suspended = false
    ) THEN
      RAISE EXCEPTION 'invalid_barber_user_link' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- Block off-duty or deactivation while actively serving a customer.
  IF TG_OP = 'UPDATE'
     AND ((OLD.is_active = true AND NEW.is_active = false)
          OR (OLD.is_on_duty = true AND NEW.is_on_duty = false)) THEN
    IF EXISTS (
      SELECT 1
      FROM public.queue_reservations q
      WHERE q.tenant_id = NEW.tenant_id
        AND q.barber_id = NEW.id
        AND q.status = 'in_service'
    ) THEN
      RAISE EXCEPTION 'barber_has_active_service' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_barber_integrity() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_barbers_guard_integrity ON public.barbers;
CREATE TRIGGER trg_barbers_guard_integrity
  BEFORE INSERT OR UPDATE ON public.barbers
  FOR EACH ROW EXECUTE FUNCTION private.guard_barber_integrity();

-- ---------------------------------------------------------------------------
-- 4. Realtime publication registration (idempotent)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_table text;
  v_tables text[] := ARRAY[
    'barber_off_dates',
    'services',
    'barber_service_prices'
  ];
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    FOREACH v_table IN ARRAY v_tables LOOP
      IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = v_table
      ) THEN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
      END IF;
    END LOOP;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. RPC: get_partner_barbers_board (SECURITY INVOKER, STABLE)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_barbers_board(
  p_tenant_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_today_wib date;
  v_month_start date;
  v_tenant_is_active boolean;
  v_barbers jsonb;
  v_services jsonb;
  v_staff_profiles jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month_start := date_trunc('month', v_today_wib::timestamp)::date;

  SELECT t.is_active INTO v_tenant_is_active
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  SELECT COALESCE(jsonb_agg(row_json ORDER BY is_active DESC, is_reserve_chair ASC, chair_number ASC), '[]'::jsonb)
  INTO v_barbers
  FROM (
    SELECT
      b.is_active,
      b.is_reserve_chair,
      b.chair_number,
      jsonb_build_object(
        'id', b.id,
        'tenant_id', b.tenant_id,
        'user_id', b.user_id,
        'name', b.name,
        'avatar_url', b.avatar_url,
        'age', b.age,
        'chair_number', b.chair_number,
        'speed_val', b.speed_val,
        'is_on_duty', b.is_on_duty,
        'is_reserve_chair', b.is_reserve_chair,
        'is_active', b.is_active,
        'weekly_off_days', to_jsonb(b.weekly_off_days),
        'annual_leave_quota', b.annual_leave_quota,
        'commission_rate', b.commission_rate,
        'updated_at', b.updated_at,
        'monthly_completed_cuts', COALESCE(stats.monthly_completed_cuts, 0),
        'avg_actual_duration_min', stats.avg_actual_duration_min,
        'active_queue_count', COALESCE(stats.active_queue_count, 0),
        'in_service_count', COALESCE(stats.in_service_count, 0),
        'upcoming_off_dates', COALESCE(offs.items, '[]'::jsonb),
        'price_overrides', COALESCE(ovr.items, '[]'::jsonb)
      ) AS row_json
    FROM public.barbers b
    LEFT JOIN LATERAL (
      SELECT
        COUNT(*) FILTER (
          WHERE q.status = 'completed'
            AND q.queue_date >= v_month_start
            AND q.queue_date <= v_today_wib
        )::integer AS monthly_completed_cuts,
        ROUND(
          AVG(q.actual_duration) FILTER (
            WHERE q.status = 'completed'
              AND q.actual_duration IS NOT NULL
              AND q.actual_duration > 0
          )::numeric,
          1
        ) AS avg_actual_duration_min,
        COUNT(*) FILTER (
          WHERE q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested')
        )::integer AS active_queue_count,
        COUNT(*) FILTER (WHERE q.status = 'in_service')::integer AS in_service_count
      FROM public.queue_reservations q
      WHERE q.tenant_id = p_tenant_id
        AND q.barber_id = b.id
    ) stats ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', bo.id,
          'off_date', bo.off_date::text,
          'reason', bo.reason
        ) ORDER BY bo.off_date ASC
      ) AS items
      FROM public.barber_off_dates bo
      WHERE bo.tenant_id = p_tenant_id
        AND bo.barber_id = b.id
        AND bo.off_date >= v_today_wib
    ) offs ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', bsp.id,
          'service_id', bsp.service_id,
          'service_name', s.name,
          'base_price', s.price,
          'price', bsp.price
        ) ORDER BY s.sort_order ASC, s.name ASC
      ) AS items
      FROM public.barber_service_prices bsp
      JOIN public.services s
        ON s.id = bsp.service_id
       AND s.tenant_id = bsp.tenant_id
      WHERE bsp.tenant_id = p_tenant_id
        AND bsp.barber_id = b.id
    ) ovr ON true
    WHERE b.tenant_id = p_tenant_id
  ) sub;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', s.id,
      'name', s.name,
      'service_group', s.service_group,
      'price', s.price,
      'is_active', s.is_active,
      'sort_order', s.sort_order
    ) ORDER BY s.sort_order ASC, s.name ASC
  ), '[]'::jsonb)
  INTO v_services
  FROM public.services s
  WHERE s.tenant_id = p_tenant_id
    AND s.is_active = true;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', pr.id,
      'full_name', pr.full_name,
      'email', pr.email,
      'is_suspended', pr.is_suspended
    ) ORDER BY pr.full_name ASC
  ), '[]'::jsonb)
  INTO v_staff_profiles
  FROM public.profiles pr
  WHERE pr.tenant_id = p_tenant_id
    AND pr.role = 'barberman';

  RETURN jsonb_build_object(
    'today_wib', v_today_wib::text,
    'tenant_is_active', COALESCE(v_tenant_is_active, false),
    'barbers', v_barbers,
    'services', v_services,
    'staff_profiles', v_staff_profiles
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_barbers_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_barbers_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. RPC: upsert_partner_barber (SECURITY INVOKER)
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
  v_is_reserve boolean;
  v_id uuid;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

  v_clean_name := trim(regexp_replace(COALESCE(p_name, ''), '[\x00-\x1F\x7F]', '', 'g'));
  IF char_length(v_clean_name) < 1 OR char_length(v_clean_name) > 100 THEN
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

  v_clean_avatar := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
  IF v_clean_avatar IS NOT NULL
     AND (lower(v_clean_avatar) NOT LIKE 'https://%' OR char_length(v_clean_avatar) > 1000) THEN
    RAISE EXCEPTION 'invalid_avatar_url' USING ERRCODE = '22023';
  END IF;

  v_is_reserve := COALESCE(p_is_reserve_chair, false);

  IF EXISTS (
    SELECT 1
    FROM public.barbers b
    WHERE b.tenant_id = p_tenant_id
      AND b.chair_number = p_chair_number
      AND (p_barber_id IS NULL OR b.id <> p_barber_id)
  ) THEN
    RAISE EXCEPTION 'chair_number_taken' USING ERRCODE = '23505';
  END IF;

  IF p_user_id IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.barbers b
    WHERE b.user_id = p_user_id
      AND (p_barber_id IS NULL OR b.id <> p_barber_id)
  ) THEN
    RAISE EXCEPTION 'barber_user_already_linked' USING ERRCODE = '23505';
  END IF;

  IF p_barber_id IS NULL THEN
    INSERT INTO public.barbers (
      tenant_id,
      user_id,
      name,
      avatar_url,
      age,
      chair_number,
      speed_val,
      is_on_duty,
      is_reserve_chair,
      is_active,
      annual_leave_quota,
      commission_rate
    )
    VALUES (
      p_tenant_id,
      p_user_id,
      v_clean_name,
      v_clean_avatar,
      p_age,
      p_chair_number,
      round(p_speed_val::numeric, 1),
      NOT v_is_reserve,
      v_is_reserve,
      true,
      v_quota,
      CASE WHEN p_commission_rate IS NULL THEN NULL ELSE round(p_commission_rate::numeric, 2) END
    )
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.barbers
    SET
      user_id = p_user_id,
      name = v_clean_name,
      avatar_url = v_clean_avatar,
      age = p_age,
      chair_number = p_chair_number,
      speed_val = round(p_speed_val::numeric, 1),
      is_reserve_chair = v_is_reserve,
      annual_leave_quota = v_quota,
      commission_rate = CASE WHEN p_commission_rate IS NULL THEN NULL ELSE round(p_commission_rate::numeric, 2) END
    WHERE id = p_barber_id
      AND tenant_id = p_tenant_id
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
      RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
    END IF;
  END IF;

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
-- 7. RPC: set_partner_barber_active (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_partner_barber_active(
  p_barber_id uuid,
  p_is_active boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant_id uuid;
BEGIN
  IF p_barber_id IS NULL OR p_is_active IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));

  UPDATE public.barbers
  SET
    is_active = p_is_active,
    is_on_duty = CASE WHEN p_is_active THEN is_on_duty ELSE false END
  WHERE id = p_barber_id
    AND tenant_id = v_tenant_id;

  RETURN jsonb_build_object(
    'id', p_barber_id,
    'tenant_id', v_tenant_id,
    'is_active', p_is_active
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_partner_barber_active(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_partner_barber_active(uuid, boolean) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. RPC: bulk_set_barbers_duty (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.bulk_set_barbers_duty(
  p_tenant_id uuid,
  p_is_on_duty boolean,
  p_barber_ids uuid[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_updated_ids uuid[] := ARRAY[]::uuid[];
  v_skipped integer := 0;
BEGIN
  IF p_is_on_duty IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

  IF p_barber_ids IS NULL THEN
    IF p_is_on_duty = false THEN
      SELECT COUNT(*)::integer INTO v_skipped
      FROM public.barbers b
      WHERE b.tenant_id = p_tenant_id
        AND b.is_active = true
        AND b.is_reserve_chair = false
        AND b.is_on_duty = true
        AND EXISTS (
          SELECT 1 FROM public.queue_reservations q
          WHERE q.tenant_id = p_tenant_id
            AND q.barber_id = b.id
            AND q.status = 'in_service'
        );

      WITH updated AS (
        UPDATE public.barbers b
        SET is_on_duty = false
        WHERE b.tenant_id = p_tenant_id
          AND b.is_active = true
          AND b.is_reserve_chair = false
          AND b.is_on_duty = true
          AND NOT EXISTS (
            SELECT 1 FROM public.queue_reservations q
            WHERE q.tenant_id = p_tenant_id
              AND q.barber_id = b.id
              AND q.status = 'in_service'
          )
        RETURNING b.id
      )
      SELECT COALESCE(array_agg(id), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
    ELSE
      WITH updated AS (
        UPDATE public.barbers b
        SET is_on_duty = true
        WHERE b.tenant_id = p_tenant_id
          AND b.is_active = true
          AND b.is_reserve_chair = false
          AND b.is_on_duty = false
        RETURNING b.id
      )
      SELECT COALESCE(array_agg(id), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
    END IF;
  ELSE
    IF COALESCE(array_length(p_barber_ids, 1), 0) = 0 THEN
      RETURN jsonb_build_object(
        'updated_ids', '[]'::jsonb,
        'updated_count', 0,
        'skipped_in_service_count', 0
      );
    END IF;

    -- Turning off explicitly targeted barbers fails loudly if any is in_service.
    IF p_is_on_duty = false AND EXISTS (
      SELECT 1
      FROM public.barbers b
      JOIN public.queue_reservations q
        ON q.tenant_id = b.tenant_id
       AND q.barber_id = b.id
      WHERE b.tenant_id = p_tenant_id
        AND b.id = ANY(p_barber_ids)
        AND b.is_active = true
        AND q.status = 'in_service'
    ) THEN
      RAISE EXCEPTION 'barber_has_active_service' USING ERRCODE = 'P0001';
    END IF;

    WITH updated AS (
      UPDATE public.barbers b
      SET is_on_duty = p_is_on_duty
      WHERE b.tenant_id = p_tenant_id
        AND b.id = ANY(p_barber_ids)
        AND b.is_active = true
        AND b.is_on_duty IS DISTINCT FROM p_is_on_duty
      RETURNING b.id
    )
    SELECT COALESCE(array_agg(id), ARRAY[]::uuid[]) INTO v_updated_ids FROM updated;
  END IF;

  RETURN jsonb_build_object(
    'updated_ids', to_jsonb(v_updated_ids),
    'updated_count', COALESCE(array_length(v_updated_ids, 1), 0),
    'skipped_in_service_count', v_skipped
  );
END;
$$;

REVOKE ALL ON FUNCTION public.bulk_set_barbers_duty(uuid, boolean, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bulk_set_barbers_duty(uuid, boolean, uuid[]) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. RPC: set_barber_schedule (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_barber_schedule(
  p_barber_id uuid,
  p_weekly_off_days text[],
  p_off_dates jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant_id uuid;
  v_today_wib date;
  v_payload jsonb;
  v_elem jsonb;
  v_raw_date text;
  v_parsed_date date;
  v_reason text;
  v_seen_dates date[] := ARRAY[]::date[];
BEGIN
  IF p_barber_id IS NULL THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_payload := COALESCE(p_off_dates, '[]'::jsonb);

  IF jsonb_typeof(v_payload) <> 'array' THEN
    RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
  END IF;

  IF jsonb_array_length(v_payload) > 120 THEN
    RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
  END IF;

  -- Validate every date entry before mutating.
  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    IF jsonb_typeof(v_elem) <> 'object' THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    v_raw_date := trim(COALESCE(v_elem ->> 'off_date', ''));
    IF v_raw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    BEGIN
      v_parsed_date := v_raw_date::date;
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END;
    IF v_parsed_date < v_today_wib THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    IF v_parsed_date = ANY(v_seen_dates) THEN
      RAISE EXCEPTION 'invalid_off_date' USING ERRCODE = '22023';
    END IF;
    v_seen_dates := array_append(v_seen_dates, v_parsed_date);
  END LOOP;

  -- Trigger normalizes & validates p_weekly_off_days.
  UPDATE public.barbers
  SET weekly_off_days = COALESCE(p_weekly_off_days, ARRAY[]::text[])
  WHERE id = p_barber_id
    AND tenant_id = v_tenant_id;

  -- Remove future dates no longer requested (preserve historical past rows).
  DELETE FROM public.barber_off_dates bo
  WHERE bo.tenant_id = v_tenant_id
    AND bo.barber_id = p_barber_id
    AND bo.off_date >= v_today_wib
    AND NOT (bo.off_date = ANY(v_seen_dates));

  -- Upsert validated future dates.
  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    v_parsed_date := (trim(v_elem ->> 'off_date'))::date;
    v_reason := NULLIF(
      left(trim(regexp_replace(COALESCE(v_elem ->> 'reason', ''), '[\x00-\x1F\x7F]', '', 'g')), 120),
      ''
    );
    INSERT INTO public.barber_off_dates (tenant_id, barber_id, off_date, reason)
    VALUES (v_tenant_id, p_barber_id, v_parsed_date, v_reason)
    ON CONFLICT (barber_id, off_date) DO UPDATE
      SET reason = EXCLUDED.reason;
  END LOOP;

  RETURN jsonb_build_object(
    'barber_id', p_barber_id,
    'tenant_id', v_tenant_id,
    'off_dates_count', COALESCE(array_length(v_seen_dates, 1), 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_barber_schedule(uuid, text[], jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_barber_schedule(uuid, text[], jsonb) TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. RPC: set_barber_price_overrides (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_barber_price_overrides(
  p_barber_id uuid,
  p_overrides jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant_id uuid;
  v_payload jsonb;
  v_elem jsonb;
  v_raw_sid text;
  v_sid uuid;
  v_raw_price text;
  v_price numeric(12, 2);
  v_seen_sids uuid[] := ARRAY[]::uuid[];
BEGIN
  IF p_barber_id IS NULL THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT b.tenant_id INTO v_tenant_id
  FROM public.barbers b
  WHERE b.id = p_barber_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'barber_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || v_tenant_id::text));

  v_payload := COALESCE(p_overrides, '[]'::jsonb);
  IF jsonb_typeof(v_payload) <> 'array' OR jsonb_array_length(v_payload) > 100 THEN
    RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
  END IF;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    IF jsonb_typeof(v_elem) <> 'object' THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_raw_sid := trim(COALESCE(v_elem ->> 'service_id', ''));
    IF v_raw_sid !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
    v_sid := v_raw_sid::uuid;
    IF v_sid = ANY(v_seen_sids) THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.services s
      WHERE s.id = v_sid AND s.tenant_id = v_tenant_id
    ) THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
    v_raw_price := trim(COALESCE(v_elem ->> 'price', ''));
    IF v_raw_price !~ '^\d+(\.\d{1,2})?$' THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_price := v_raw_price::numeric(12, 2);
    IF v_price < 0 OR v_price > 10000000 THEN
      RAISE EXCEPTION 'invalid_price_override' USING ERRCODE = '22023';
    END IF;
    v_seen_sids := array_append(v_seen_sids, v_sid);
  END LOOP;

  DELETE FROM public.barber_service_prices bsp
  WHERE bsp.tenant_id = v_tenant_id
    AND bsp.barber_id = p_barber_id
    AND NOT (bsp.service_id = ANY(v_seen_sids));

  FOR v_elem IN SELECT value FROM jsonb_array_elements(v_payload) LOOP
    v_sid := (trim(v_elem ->> 'service_id'))::uuid;
    v_price := round((trim(v_elem ->> 'price'))::numeric, 2);
    INSERT INTO public.barber_service_prices (tenant_id, barber_id, service_id, price)
    VALUES (v_tenant_id, p_barber_id, v_sid, v_price)
    ON CONFLICT (tenant_id, barber_id, service_id) DO UPDATE
      SET price = EXCLUDED.price;
  END LOOP;

  RETURN jsonb_build_object(
    'barber_id', p_barber_id,
    'tenant_id', v_tenant_id,
    'override_count', COALESCE(array_length(v_seen_sids, 1), 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_barber_price_overrides(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_barber_price_overrides(uuid, jsonb) TO authenticated;

-- ---------------------------------------------------------------------------
-- 11. RPC: get_partner_services_board (SECURITY INVOKER, STABLE)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_services_board(
  p_tenant_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant_is_active boolean;
  v_services jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT t.is_active INTO v_tenant_is_active
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  SELECT COALESCE(jsonb_agg(row_json ORDER BY is_active DESC, sort_order ASC, name ASC), '[]'::jsonb)
  INTO v_services
  FROM (
    SELECT
      s.is_active,
      s.sort_order,
      s.name,
      jsonb_build_object(
        'id', s.id,
        'tenant_id', s.tenant_id,
        'service_group', s.service_group,
        'name', s.name,
        'description', s.description,
        'price', s.price,
        'price_max', s.price_max,
        'is_starting_price', s.is_starting_price,
        'complexity_score', s.complexity_score,
        'complexity_class', s.complexity_class,
        'base_duration_min', s.base_duration_min,
        'is_active', s.is_active,
        'sort_order', s.sort_order,
        'updated_at', s.updated_at,
        'override_count', COALESCE(ovr.cnt, 0),
        'usage_count', COALESCE(usg.cnt, 0)
      ) AS row_json
    FROM public.services s
    LEFT JOIN LATERAL (
      SELECT COUNT(*)::integer AS cnt
      FROM public.barber_service_prices bsp
      WHERE bsp.tenant_id = p_tenant_id
        AND bsp.service_id = s.id
    ) ovr ON true
    LEFT JOIN LATERAL (
      SELECT COUNT(*)::integer AS cnt
      FROM public.queue_reservations q
      WHERE q.tenant_id = p_tenant_id
        AND q.service_id = s.id
    ) usg ON true
    WHERE s.tenant_id = p_tenant_id
  ) sub;

  RETURN jsonb_build_object(
    'tenant_is_active', COALESCE(v_tenant_is_active, false),
    'services', v_services
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_services_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_services_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 12. RPC: upsert_partner_service (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_partner_service(
  p_tenant_id uuid,
  p_service_id uuid,
  p_service_group text,
  p_name text,
  p_description text,
  p_price numeric,
  p_price_max numeric,
  p_is_starting_price boolean,
  p_complexity_score numeric,
  p_complexity_class text,
  p_base_duration_min integer,
  p_sort_order integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_group text;
  v_name text;
  v_desc text;
  v_class text;
  v_sort integer;
  v_id uuid;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_services:' || p_tenant_id::text));

  v_name := trim(regexp_replace(COALESCE(p_name, ''), '[\x00-\x1F\x7F]', '', 'g'));
  IF char_length(v_name) < 1 OR char_length(v_name) > 120 THEN
    RAISE EXCEPTION 'invalid_service_name' USING ERRCODE = '22023';
  END IF;

  v_group := trim(regexp_replace(COALESCE(p_service_group, ''), '[\x00-\x1F\x7F]', '', 'g'));
  IF char_length(v_group) < 1 OR char_length(v_group) > 60 THEN
    RAISE EXCEPTION 'invalid_service_group' USING ERRCODE = '22023';
  END IF;

  v_desc := NULLIF(
    left(trim(regexp_replace(COALESCE(p_description, ''), '[\x00-\x1F\x7F]', '', 'g')), 300),
    ''
  );

  IF p_price IS NULL OR p_price < 0 OR p_price > 10000000 THEN
    RAISE EXCEPTION 'invalid_price' USING ERRCODE = '22023';
  END IF;

  IF p_price_max IS NOT NULL AND (p_price_max < p_price OR p_price_max > 10000000) THEN
    RAISE EXCEPTION 'invalid_price_max' USING ERRCODE = '22023';
  END IF;

  IF p_complexity_score IS NULL OR p_complexity_score < 1.0 OR p_complexity_score > 10.0 THEN
    RAISE EXCEPTION 'invalid_complexity' USING ERRCODE = '22023';
  END IF;

  v_class := lower(trim(COALESCE(p_complexity_class, '')));
  IF v_class NOT IN ('ringan', 'sedang', 'rumit') THEN
    RAISE EXCEPTION 'invalid_complexity' USING ERRCODE = '22023';
  END IF;

  IF p_base_duration_min IS NULL OR p_base_duration_min < 5 OR p_base_duration_min > 300 THEN
    RAISE EXCEPTION 'invalid_duration' USING ERRCODE = '22023';
  END IF;

  v_sort := COALESCE(p_sort_order, 0);
  IF v_sort < 0 OR v_sort > 9999 THEN
    RAISE EXCEPTION 'invalid_sort_order' USING ERRCODE = '22023';
  END IF;

  IF p_service_id IS NULL THEN
    INSERT INTO public.services (
      tenant_id,
      service_group,
      name,
      description,
      price,
      price_max,
      is_starting_price,
      complexity_score,
      complexity_class,
      base_duration_min,
      is_active,
      sort_order
    )
    VALUES (
      p_tenant_id,
      v_group,
      v_name,
      v_desc,
      round(p_price::numeric, 2),
      CASE WHEN p_price_max IS NULL THEN NULL ELSE round(p_price_max::numeric, 2) END,
      COALESCE(p_is_starting_price, false),
      round(p_complexity_score::numeric, 1),
      v_class,
      p_base_duration_min,
      true,
      v_sort
    )
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.services
    SET
      service_group = v_group,
      name = v_name,
      description = v_desc,
      price = round(p_price::numeric, 2),
      price_max = CASE WHEN p_price_max IS NULL THEN NULL ELSE round(p_price_max::numeric, 2) END,
      is_starting_price = COALESCE(p_is_starting_price, false),
      complexity_score = round(p_complexity_score::numeric, 1),
      complexity_class = v_class,
      base_duration_min = p_base_duration_min,
      sort_order = v_sort
    WHERE id = p_service_id
      AND tenant_id = p_tenant_id
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
      RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'id', v_id,
    'tenant_id', p_tenant_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_partner_service(uuid, uuid, text, text, text, numeric, numeric, boolean, numeric, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_partner_service(uuid, uuid, text, text, text, numeric, numeric, boolean, numeric, text, integer, integer) TO authenticated;

-- ---------------------------------------------------------------------------
-- 13. RPC: set_partner_service_active (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_partner_service_active(
  p_service_id uuid,
  p_is_active boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant_id uuid;
  v_other_active integer;
BEGIN
  IF p_service_id IS NULL OR p_is_active IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  SELECT s.tenant_id INTO v_tenant_id
  FROM public.services s
  WHERE s.id = p_service_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_services:' || v_tenant_id::text));

  IF p_is_active = false THEN
    SELECT COUNT(*)::integer INTO v_other_active
    FROM public.services s
    WHERE s.tenant_id = v_tenant_id
      AND s.is_active = true
      AND s.id <> p_service_id;

    IF v_other_active = 0 THEN
      RAISE EXCEPTION 'cannot_archive_last_service' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  UPDATE public.services
  SET is_active = p_is_active
  WHERE id = p_service_id
    AND tenant_id = v_tenant_id;

  RETURN jsonb_build_object(
    'id', p_service_id,
    'tenant_id', v_tenant_id,
    'is_active', p_is_active
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_partner_service_active(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_partner_service_active(uuid, boolean) TO authenticated;
