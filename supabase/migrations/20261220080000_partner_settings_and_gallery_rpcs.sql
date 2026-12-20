-- Migration 24: Tahap 3.5B — Partner Store Settings, EMVCo QRIS, Webhook Secrets & Gallery RPCs
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- All RPCs are SECURITY INVOKER with SET search_path = '' and live public.profiles checks
-- so zero new SECURITY DEFINER advisor warnings are introduced.

-- ---------------------------------------------------------------------------
-- 1. Grant pure IMMUTABLE helpers in private schema to authenticated
--    (required for SECURITY INVOKER RPCs in Migrations 23 & 24; zero DB access).
-- ---------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION private.sanitize_note(text) TO authenticated;
GRANT EXECUTE ON FUNCTION private.crc16_ccitt_utf8(text) TO authenticated;
GRANT EXECUTE ON FUNCTION private.generate_dynamic_qris(text, integer) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Tighten RLS with live public.profiles checks & register gallery Realtime
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS tenants_owner_update ON public.tenants;
CREATE POLICY tenants_owner_update ON public.tenants
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(id)));

DROP POLICY IF EXISTS tps_admin_select ON public.tenant_payment_secrets;
CREATE POLICY tps_admin_select ON public.tenant_payment_secrets
  FOR SELECT TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS tps_admin_insert ON public.tenant_payment_secrets;
CREATE POLICY tps_admin_insert ON public.tenant_payment_secrets
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS tps_admin_update ON public.tenant_payment_secrets;
CREATE POLICY tps_admin_update ON public.tenant_payment_secrets
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS gallery_admin_insert ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_insert ON public.tenant_gallery_photos
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS gallery_admin_update ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_update ON public.tenant_gallery_photos
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS gallery_admin_delete ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_delete ON public.tenant_gallery_photos
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (
       SELECT 1
       FROM pg_publication_tables
       WHERE pubname = 'supabase_realtime'
         AND schemaname = 'public'
         AND tablename = 'tenant_gallery_photos'
     ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.tenant_gallery_photos;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Harden private.guard_tenant_owner_update() defense-in-depth trigger
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_tenant_owner_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_super_admin()) THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.slug IS DISTINCT FROM OLD.slug
       OR NEW.is_active IS DISTINCT FROM OLD.is_active
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'Only super_admin may modify tenant id, slug, is_active, or created_at'
        USING ERRCODE = '42501';
    END IF;

    IF NOT OLD.is_active THEN
      RAISE EXCEPTION 'tenant_inactive'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NEW.avatar_url IS NOT NULL THEN
    NEW.avatar_url := NULLIF(trim(NEW.avatar_url), '');
    IF NEW.avatar_url IS NOT NULL
       AND (char_length(NEW.avatar_url) > 1000 OR NEW.avatar_url !~* '^https://[^\s/$.?#][^\s]*$') THEN
      RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.cover_url IS NOT NULL THEN
    NEW.cover_url := NULLIF(trim(NEW.cover_url), '');
    IF NEW.cover_url IS NOT NULL
       AND (char_length(NEW.cover_url) > 1000 OR NEW.cover_url !~* '^https://[^\s/$.?#][^\s]*$') THEN
      RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.open_time >= NEW.close_time THEN
    RAISE EXCEPTION 'invalid_operating_hours' USING ERRCODE = '22023';
  END IF;

  IF NEW.qris_raw_payload IS NOT NULL THEN
    NEW.qris_raw_payload := NULLIF(trim(NEW.qris_raw_payload), '');
    IF NEW.qris_raw_payload IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.qris_raw_payload IS DISTINCT FROM OLD.qris_raw_payload) THEN
      IF char_length(NEW.qris_raw_payload) > 1024 THEN
        RAISE EXCEPTION 'invalid_tenant_qris' USING ERRCODE = '22023';
      END IF;
      PERFORM private.generate_dynamic_qris(NEW.qris_raw_payload, 10000);
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_owner_update() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Gallery integrity trigger (zero Base64, tenant-scoped path, max 30 photos)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_gallery_photo_integrity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_expected_prefix text;
  v_existing_count integer;
BEGIN
  NEW.storage_path := trim(COALESCE(NEW.storage_path, ''));
  v_expected_prefix := lower(NEW.tenant_id::text) || '/gallery/';

  IF char_length(NEW.storage_path) = 0
     OR char_length(NEW.storage_path) > 255
     OR position('..' IN NEW.storage_path) > 0
     OR position('\' IN NEW.storage_path) > 0
     OR NEW.storage_path NOT LIKE (v_expected_prefix || '%')
     OR substring(NEW.storage_path FROM char_length(v_expected_prefix) + 1) !~* '^[A-Za-z0-9._-]+\.(jpg|jpeg|png|webp)$' THEN
    RAISE EXCEPTION 'invalid_gallery_path' USING ERRCODE = '22023';
  END IF;

  NEW.caption := left(private.sanitize_note(NEW.caption), 160);

  IF NEW.sort_order IS NULL OR NEW.sort_order < 0 OR NEW.sort_order > 9999 THEN
    RAISE EXCEPTION 'invalid_sort_order' USING ERRCODE = '22023';
  END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT COUNT(*)::integer INTO v_existing_count
    FROM public.tenant_gallery_photos g
    WHERE g.tenant_id = NEW.tenant_id;

    IF v_existing_count >= 30 THEN
      RAISE EXCEPTION 'gallery_limit_reached' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_gallery_photo_integrity() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_gallery_guard_integrity ON public.tenant_gallery_photos;
CREATE TRIGGER trg_gallery_guard_integrity
  BEFORE INSERT OR UPDATE ON public.tenant_gallery_photos
  FOR EACH ROW EXECUTE FUNCTION private.guard_gallery_photo_integrity();

-- ---------------------------------------------------------------------------
-- 5. RPC: get_partner_tenant_settings (SECURITY INVOKER, STABLE)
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
  v_tenant public.tenants%ROWTYPE;
  v_secret public.tenant_payment_secrets%ROWTYPE;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT * INTO v_tenant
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
    'qris_raw_payload', v_tenant.qris_raw_payload,
    'bank_account_info', v_tenant.bank_account_info,
    'is_open', v_tenant.is_open,
    'is_active', v_tenant.is_active,
    'latitude', v_tenant.latitude,
    'longitude', v_tenant.longitude,
    'updated_at', v_tenant.updated_at,
    'webhook_secret', v_secret.webhook_secret,
    'allowed_app_sources', to_jsonb(COALESCE(v_secret.allowed_app_sources, ARRAY[]::text[]))
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_tenant_settings(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_tenant_settings(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. RPC: update_partner_tenant_settings (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.update_partner_tenant_settings(
  p_tenant_id uuid,
  p_name text,
  p_owner_name text,
  p_address text,
  p_phone text,
  p_google_maps_url text,
  p_instagram_handle text,
  p_social_links jsonb,
  p_facilities text[],
  p_avatar_url text,
  p_cover_url text,
  p_open_time text,
  p_close_time text,
  p_chairs_count integer,
  p_wash_chairs_count integer,
  p_has_cashier_desk boolean,
  p_default_off_day text,
  p_barber_selection_fee numeric,
  p_qris_raw_payload text,
  p_bank_account_info jsonb,
  p_allowed_app_sources text[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_name text;
  v_owner_name text;
  v_address text;
  v_phone text;
  v_maps_url text;
  v_ig_handle text;
  v_social_in jsonb;
  v_social_clean jsonb := '{}'::jsonb;
  v_key text;
  v_val text;
  v_raw_fac text;
  v_clean_fac text;
  v_fac_seen text[] := ARRAY[]::text[];
  v_fac_out text[] := ARRAY[]::text[];
  v_avatar text;
  v_cover text;
  v_open_str text;
  v_close_str text;
  v_open_time time;
  v_close_time time;
  v_off_day text;
  v_qris text;
  v_bank_out jsonb := NULL;
  v_bank_name text;
  v_bank_num text;
  v_bank_holder text;
  v_src_raw text;
  v_src_clean text;
  v_src_seen text[] := ARRAY[]::text[];
  v_src_out text[] := ARRAY[]::text[];
  v_updated_at timestamptz;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_settings:' || p_tenant_id::text));

  v_name := private.sanitize_note(p_name);
  IF v_name IS NULL OR char_length(v_name) < 2 OR char_length(v_name) > 120 THEN
    RAISE EXCEPTION 'invalid_tenant_name' USING ERRCODE = '22023';
  END IF;

  v_owner_name := private.sanitize_note(p_owner_name);
  IF v_owner_name IS NULL OR char_length(v_owner_name) < 2 OR char_length(v_owner_name) > 120 THEN
    RAISE EXCEPTION 'invalid_owner_name' USING ERRCODE = '22023';
  END IF;

  v_address := private.sanitize_note(p_address);
  IF v_address IS NULL OR char_length(v_address) < 5 OR char_length(v_address) > 300 THEN
    RAISE EXCEPTION 'invalid_address' USING ERRCODE = '22023';
  END IF;

  v_phone := private.sanitize_note(p_phone);
  IF v_phone IS NULL OR char_length(v_phone) < 6 OR char_length(v_phone) > 32 THEN
    RAISE EXCEPTION 'invalid_phone' USING ERRCODE = '22023';
  END IF;

  v_maps_url := NULLIF(trim(COALESCE(p_google_maps_url, '')), '');
  IF v_maps_url IS NOT NULL THEN
    IF char_length(v_maps_url) > 500
       OR v_maps_url !~* '^https://(maps\.app\.goo\.gl/|maps\.google\.com/|goo\.gl/maps|(www\.)?google\.(com|co\.id)/maps)[^\s]*$' THEN
      RAISE EXCEPTION 'invalid_maps_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  v_ig_handle := NULLIF(trim(COALESCE(p_instagram_handle, '')), '');
  IF v_ig_handle IS NOT NULL THEN
    v_ig_handle := '@' || regexp_replace(v_ig_handle, '^@+', '');
    IF v_ig_handle !~ '^@[A-Za-z0-9._]{1,30}$' THEN
      RAISE EXCEPTION 'invalid_instagram_handle' USING ERRCODE = '22023';
    END IF;
  END IF;

  v_social_in := COALESCE(p_social_links, '{}'::jsonb);
  IF jsonb_typeof(v_social_in) <> 'object' THEN
    RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
  END IF;

  FOR v_key, v_val IN SELECT lower(trim(k)), NULLIF(trim(v #>> '{}'), '') FROM jsonb_each(v_social_in) AS e(k, v) LOOP
    IF v_val IS NULL THEN
      CONTINUE;
    END IF;
    IF char_length(v_val) > 500 OR v_val ~ '\s' OR v_val ~* '^https://[^/]*@' THEN
      RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
    END IF;
    IF v_key = 'whatsapp' THEN
      IF v_val !~* '^https://(wa\.me|api\.whatsapp\.com)/[^\s]+$' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key = 'instagram' THEN
      IF v_val !~* '^https://(www\.)?instagram\.com/[^\s]+$' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key = 'tiktok' THEN
      IF v_val !~* '^https://(www\.)?tiktok\.com/[^\s]+$' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key = 'website' THEN
      IF v_val !~* '^https://[^\s/$.?#][^\s]*$' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
    END IF;
    v_social_clean := v_social_clean || jsonb_build_object(v_key, v_val);
  END LOOP;

  IF p_facilities IS NOT NULL THEN
    IF COALESCE(array_length(p_facilities, 1), 0) > 20 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    FOREACH v_raw_fac IN ARRAY p_facilities LOOP
      v_clean_fac := left(private.sanitize_note(v_raw_fac), 60);
      IF v_clean_fac IS NOT NULL AND NOT (lower(v_clean_fac) = ANY(v_fac_seen)) THEN
        v_fac_seen := array_append(v_fac_seen, lower(v_clean_fac));
        v_fac_out := array_append(v_fac_out, v_clean_fac);
      END IF;
    END LOOP;
  END IF;

  v_avatar := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
  IF v_avatar IS NOT NULL AND (char_length(v_avatar) > 1000 OR v_avatar !~* '^https://[^\s/$.?#][^\s]*$') THEN
    RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
  END IF;

  v_cover := NULLIF(trim(COALESCE(p_cover_url, '')), '');
  IF v_cover IS NOT NULL AND (char_length(v_cover) > 1000 OR v_cover !~* '^https://[^\s/$.?#][^\s]*$') THEN
    RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
  END IF;

  v_open_str := trim(COALESCE(p_open_time, ''));
  v_close_str := trim(COALESCE(p_close_time, ''));
  IF v_open_str !~ '^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$'
     OR v_close_str !~ '^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$' THEN
    RAISE EXCEPTION 'invalid_operating_hours' USING ERRCODE = '22023';
  END IF;
  v_open_time := v_open_str::time;
  v_close_time := v_close_str::time;
  IF v_open_time >= v_close_time THEN
    RAISE EXCEPTION 'invalid_operating_hours' USING ERRCODE = '22023';
  END IF;

  IF p_chairs_count IS NULL OR p_chairs_count < 1 OR p_chairs_count > 50 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF p_wash_chairs_count IS NULL OR p_wash_chairs_count < 0 OR p_wash_chairs_count > 20 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  v_off_day := NULLIF(lower(trim(COALESCE(p_default_off_day, ''))), '');
  IF v_off_day IS NOT NULL
     AND v_off_day NOT IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday') THEN
    RAISE EXCEPTION 'invalid_weekday' USING ERRCODE = '22023';
  END IF;

  IF p_barber_selection_fee IS NULL OR p_barber_selection_fee < 0 OR p_barber_selection_fee > 1000000 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  v_qris := NULLIF(trim(COALESCE(p_qris_raw_payload, '')), '');
  IF v_qris IS NOT NULL THEN
    IF char_length(v_qris) > 1024 THEN
      RAISE EXCEPTION 'invalid_tenant_qris' USING ERRCODE = '22023';
    END IF;
    PERFORM private.generate_dynamic_qris(v_qris, 10000);
  END IF;

  IF p_bank_account_info IS NOT NULL AND jsonb_typeof(p_bank_account_info) <> 'null' THEN
    IF jsonb_typeof(p_bank_account_info) <> 'object' THEN
      RAISE EXCEPTION 'invalid_bank_info' USING ERRCODE = '22023';
    END IF;
    v_bank_name := left(private.sanitize_note(p_bank_account_info ->> 'bank_name'), 60);
    v_bank_num := trim(COALESCE(p_bank_account_info ->> 'account_number', ''));
    v_bank_holder := left(private.sanitize_note(p_bank_account_info ->> 'account_holder'), 100);
    IF v_bank_name IS NOT NULL OR v_bank_num <> '' OR v_bank_holder IS NOT NULL THEN
      IF v_bank_name IS NULL OR char_length(v_bank_name) < 2
         OR v_bank_num !~ '^[0-9][0-9 -]{3,31}$' THEN
        RAISE EXCEPTION 'invalid_bank_info' USING ERRCODE = '22023';
      END IF;
      v_bank_out := jsonb_build_object(
        'bank_name', v_bank_name,
        'account_number', v_bank_num,
        'account_holder', COALESCE(v_bank_holder, '')
      );
    END IF;
  END IF;

  UPDATE public.tenants
  SET
    name = v_name,
    owner_name = v_owner_name,
    address = v_address,
    phone = v_phone,
    google_maps_url = v_maps_url,
    instagram_handle = v_ig_handle,
    social_links = v_social_clean,
    facilities = v_fac_out,
    avatar_url = v_avatar,
    cover_url = v_cover,
    open_time = v_open_time,
    close_time = v_close_time,
    chairs_count = p_chairs_count,
    wash_chairs_count = p_wash_chairs_count,
    has_cashier_desk = COALESCE(p_has_cashier_desk, false),
    default_off_day = v_off_day,
    barber_selection_fee = round(p_barber_selection_fee::numeric, 2),
    qris_raw_payload = v_qris,
    bank_account_info = v_bank_out
  WHERE id = p_tenant_id
  RETURNING updated_at INTO v_updated_at;

  IF p_allowed_app_sources IS NOT NULL THEN
    IF COALESCE(array_length(p_allowed_app_sources, 1), 0) > 20 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    FOREACH v_src_raw IN ARRAY p_allowed_app_sources LOOP
      v_src_clean := left(private.sanitize_note(v_src_raw), 40);
      IF v_src_clean IS NOT NULL AND NOT (lower(v_src_clean) = ANY(v_src_seen)) THEN
        v_src_seen := array_append(v_src_seen, lower(v_src_clean));
        v_src_out := array_append(v_src_out, v_src_clean);
      END IF;
    END LOOP;
    IF COALESCE(array_length(v_src_out, 1), 0) = 0 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret, allowed_app_sources)
    VALUES (
      p_tenant_id,
      replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
      v_src_out
    )
    ON CONFLICT (tenant_id) DO UPDATE
      SET allowed_app_sources = EXCLUDED.allowed_app_sources;
  END IF;

  RETURN jsonb_build_object(
    'id', p_tenant_id,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_partner_tenant_settings(
  uuid, text, text, text, text, text, text, jsonb, text[], text, text, text, text, integer, integer, boolean, text, numeric, text, jsonb, text[]
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_partner_tenant_settings(
  uuid, text, text, text, text, text, text, jsonb, text[], text, text, text, text, integer, integer, boolean, text, numeric, text, jsonb, text[]
) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. RPC: rotate_partner_webhook_secret (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rotate_partner_webhook_secret(
  p_tenant_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_new_secret text;
  v_updated_at timestamptz;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_settings:' || p_tenant_id::text));

  v_new_secret := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');

  INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret)
  VALUES (p_tenant_id, v_new_secret)
  ON CONFLICT (tenant_id) DO UPDATE
    SET webhook_secret = EXCLUDED.webhook_secret
  RETURNING updated_at INTO v_updated_at;

  RETURN jsonb_build_object(
    'tenant_id', p_tenant_id,
    'webhook_secret', v_new_secret,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rotate_partner_webhook_secret(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rotate_partner_webhook_secret(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. Gallery RPCs (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_gallery_board(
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
  v_photos jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT t.is_active INTO v_tenant_is_active
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', g.id,
      'tenant_id', g.tenant_id,
      'storage_path', g.storage_path,
      'caption', g.caption,
      'sort_order', g.sort_order,
      'created_at', g.created_at
    ) ORDER BY g.sort_order ASC, g.created_at DESC
  ), '[]'::jsonb)
  INTO v_photos
  FROM public.tenant_gallery_photos g
  WHERE g.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'tenant_is_active', COALESCE(v_tenant_is_active, false),
    'max_photos', 30,
    'photos', v_photos
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_gallery_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_gallery_board(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.add_partner_gallery_photo(
  p_tenant_id uuid,
  p_storage_path text,
  p_caption text DEFAULT NULL,
  p_sort_order integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_sort integer;
  v_row public.tenant_gallery_photos%ROWTYPE;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_gallery:' || p_tenant_id::text));

  IF p_sort_order IS NULL THEN
    SELECT LEAST(9999, COALESCE(MAX(g.sort_order), 0) + 1) INTO v_sort
    FROM public.tenant_gallery_photos g
    WHERE g.tenant_id = p_tenant_id;
  ELSE
    v_sort := p_sort_order;
  END IF;

  INSERT INTO public.tenant_gallery_photos (tenant_id, storage_path, caption, sort_order)
  VALUES (p_tenant_id, p_storage_path, p_caption, v_sort)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'storage_path', v_row.storage_path,
    'caption', v_row.caption,
    'sort_order', v_row.sort_order,
    'created_at', v_row.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.add_partner_gallery_photo(uuid, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_partner_gallery_photo(uuid, text, text, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_partner_gallery_photo(
  p_photo_id uuid,
  p_caption text,
  p_sort_order integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_row public.tenant_gallery_photos%ROWTYPE;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_photo_id IS NULL THEN
    RAISE EXCEPTION 'gallery_photo_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT g.tenant_id INTO v_tenant_id
  FROM public.tenant_gallery_photos g
  WHERE g.id = p_photo_id
    AND (v_scope.role = 'super_admin' OR g.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'gallery_photo_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_gallery:' || v_tenant_id::text));

  UPDATE public.tenant_gallery_photos
  SET
    caption = p_caption,
    sort_order = p_sort_order
  WHERE id = p_photo_id
    AND tenant_id = v_tenant_id
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'storage_path', v_row.storage_path,
    'caption', v_row.caption,
    'sort_order', v_row.sort_order,
    'created_at', v_row.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_partner_gallery_photo(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_partner_gallery_photo(uuid, text, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_partner_gallery_photo(
  p_photo_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_path text;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_photo_id IS NULL THEN
    RAISE EXCEPTION 'gallery_photo_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT g.tenant_id, g.storage_path INTO v_tenant_id, v_path
  FROM public.tenant_gallery_photos g
  WHERE g.id = p_photo_id
    AND (v_scope.role = 'super_admin' OR g.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'gallery_photo_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_gallery:' || v_tenant_id::text));

  DELETE FROM public.tenant_gallery_photos
  WHERE id = p_photo_id
    AND tenant_id = v_tenant_id;

  RETURN jsonb_build_object(
    'id', p_photo_id,
    'tenant_id', v_tenant_id,
    'storage_path', v_path
  );
END;
$$;

REVOKE ALL ON FUNCTION public.delete_partner_gallery_photo(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_partner_gallery_photo(uuid) TO authenticated;
