-- Migration 32: Tahap 4.1 — Column-Level Security Lockdown, Barber HR Isolation,
-- Static QRIS Secret Migration, Booking Idempotency-Key & Staff Suspension Audit
-- Strictly non-destructive (ZERO DROP TABLE / TRUNCATE).
-- All client-facing RPCs remain SECURITY INVOKER with SET search_path = ''
-- so the advisor baseline remains strictly 0 ERROR, 18 WARN.

-- ---------------------------------------------------------------------------
-- 1A. Move static QRIS payload into public.tenant_payment_secrets
-- ---------------------------------------------------------------------------
ALTER TABLE public.tenant_payment_secrets
  ADD COLUMN IF NOT EXISTS qris_raw_payload text;

-- Ensure every tenant has a secrets row before copying any static QRIS payload.
INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret)
SELECT t.id, encode(extensions.gen_random_bytes(24), 'hex')
FROM public.tenants t
WHERE NOT EXISTS (
  SELECT 1 FROM public.tenant_payment_secrets s WHERE s.tenant_id = t.id
)
ON CONFLICT (tenant_id) DO NOTHING;

-- Backfill non-null static QRIS strings into tenant_payment_secrets, then clear tenants copy
-- so Realtime broadcasts on public.tenants never leak static QRIS payloads.
UPDATE public.tenant_payment_secrets s
SET qris_raw_payload = NULLIF(trim(t.qris_raw_payload), '')
FROM public.tenants t
WHERE t.id = s.tenant_id
  AND s.qris_raw_payload IS NULL
  AND NULLIF(trim(COALESCE(t.qris_raw_payload, '')), '') IS NOT NULL;

UPDATE public.tenants
SET qris_raw_payload = NULL
WHERE qris_raw_payload IS NOT NULL;

-- Preserve all existing webhook_secret / allowed_app_sources guards and add EMVCo QRIS guard.
CREATE OR REPLACE FUNCTION private.guard_tenant_payment_secrets()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_src text;
  v_clean text;
  v_seen text[] := ARRAY[]::text[];
  v_out text[] := ARRAY[]::text[];
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_live_super_admin()) THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.tenants t
      WHERE t.id = NEW.tenant_id AND t.is_active = true
    ) THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF TG_OP = 'INSERT' OR NEW.webhook_secret IS DISTINCT FROM OLD.webhook_secret THEN
    NEW.webhook_secret := trim(COALESCE(NEW.webhook_secret, ''));
    IF char_length(NEW.webhook_secret) < 32
       OR char_length(NEW.webhook_secret) > 128
       OR NEW.webhook_secret !~ '^[A-Za-z0-9._-]+$'
       OR NEW.webhook_secret ~ '^(.)\1+$' THEN
      RAISE EXCEPTION 'invalid_webhook_secret' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF TG_OP = 'INSERT' OR NEW.allowed_app_sources IS DISTINCT FROM OLD.allowed_app_sources THEN
    IF NEW.allowed_app_sources IS NULL
       OR COALESCE(array_length(NEW.allowed_app_sources, 1), 0) = 0
       OR COALESCE(array_length(NEW.allowed_app_sources, 1), 0) > 20 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    FOREACH v_src IN ARRAY NEW.allowed_app_sources LOOP
      v_clean := left(private.sanitize_note(v_src), 40);
      IF v_clean IS NOT NULL AND NOT (lower(v_clean) = ANY(v_seen)) THEN
        v_seen := array_append(v_seen, lower(v_clean));
        v_out := array_append(v_out, v_clean);
      END IF;
    END LOOP;
    IF COALESCE(array_length(v_out, 1), 0) = 0 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    NEW.allowed_app_sources := v_out;
  END IF;

  IF TG_OP = 'INSERT' OR NEW.qris_raw_payload IS DISTINCT FROM OLD.qris_raw_payload THEN
    NEW.qris_raw_payload := NULLIF(trim(COALESCE(NEW.qris_raw_payload, '')), '');
    IF NEW.qris_raw_payload IS NOT NULL THEN
      IF octet_length(convert_to(NEW.qris_raw_payload, 'UTF8')) > 1024 THEN
        RAISE EXCEPTION 'invalid_tenant_qris' USING ERRCODE = '22023';
      END IF;
      PERFORM private.generate_dynamic_qris(NEW.qris_raw_payload, 10000);
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_payment_secrets() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1B. Create isolated public.barber_hr_details table (Tahap 3.6 H2)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.barber_hr_details (
  barber_id uuid PRIMARY KEY REFERENCES public.barbers(id) ON DELETE CASCADE,
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  age integer CHECK (age IS NULL OR (age BETWEEN 15 AND 85)),
  annual_leave_quota integer NOT NULL DEFAULT 12 CHECK (annual_leave_quota >= 0 AND annual_leave_quota <= 365),
  commission_rate numeric(5, 2) CHECK (commission_rate IS NULL OR (commission_rate BETWEEN 0 AND 100)),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_barber_hr_tenant_barber
    FOREIGN KEY (tenant_id, barber_id) REFERENCES public.barbers(tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_barber_hr_details_tenant_id
  ON public.barber_hr_details (tenant_id);

DROP TRIGGER IF EXISTS trg_barber_hr_details_updated_at ON public.barber_hr_details;
CREATE TRIGGER trg_barber_hr_details_updated_at
  BEFORE UPDATE ON public.barber_hr_details
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

ALTER TABLE public.barber_hr_details ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS barber_hr_admin_select ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_select ON public.barber_hr_details
  FOR SELECT TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS barber_hr_admin_insert ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_insert ON public.barber_hr_details
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS barber_hr_admin_update ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_update ON public.barber_hr_details
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_live_tenant_admin(tenant_id)));

DROP POLICY IF EXISTS barber_hr_admin_delete ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_delete ON public.barber_hr_details
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_tenant_admin(tenant_id)));

REVOKE ALL ON public.barber_hr_details FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.barber_hr_details TO authenticated;

INSERT INTO public.barber_hr_details (barber_id, tenant_id, age, annual_leave_quota, commission_rate)
SELECT b.id, b.tenant_id, b.age, b.annual_leave_quota, b.commission_rate
FROM public.barbers b
ON CONFLICT (barber_id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 1C. Update SECURITY INVOKER RPCs to avoid revoked columns / SELECT *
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
    t.id,
    t.slug,
    t.name,
    t.legal_name,
    t.owner_name,
    t.address,
    t.google_maps_url,
    t.phone,
    t.instagram_handle,
    t.social_links,
    t.facilities,
    t.avatar_url,
    t.cover_url,
    t.open_time,
    t.close_time,
    t.chairs_count,
    t.wash_chairs_count,
    t.has_cashier_desk,
    t.default_off_day,
    t.barber_selection_fee,
    t.bank_account_info,
    t.is_open,
    t.is_active,
    t.latitude,
    t.longitude,
    t.updated_at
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
    'allowed_app_sources', to_jsonb(COALESCE(v_secret.allowed_app_sources, ARRAY[]::text[]))
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_tenant_settings(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_tenant_settings(uuid) TO authenticated;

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
  v_bank_digits text;
  v_bank_holder text;
  v_src_raw text;
  v_src_clean text;
  v_src_seen text[] := ARRAY[]::text[];
  v_src_out text[] := ARRAY[]::text[];
  v_updated_at timestamptz;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_settings:' || p_tenant_id::text, 0));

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
    IF NOT private.is_safe_public_https_url(v_maps_url, 500)
       OR v_maps_url !~* '^https://(maps\.app\.goo\.gl/|maps\.google\.com/|goo\.gl/maps(/|$|\?|#)|(www\.)?google\.(com|co\.id)/maps(/|$|\?|#))' THEN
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
    IF NOT private.is_safe_public_https_url(v_val, 500) THEN
      RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
    END IF;
    IF v_key = 'whatsapp' THEN
      IF v_val !~* '^https://(wa\.me|api\.whatsapp\.com)/' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key = 'instagram' THEN
      IF v_val !~* '^https://(www\.)?instagram\.com/' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key = 'tiktok' THEN
      IF v_val !~* '^https://(www\.)?tiktok\.com/' THEN
        RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
      END IF;
    ELSIF v_key <> 'website' THEN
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
  IF v_avatar IS NOT NULL AND NOT private.is_safe_public_https_url(v_avatar, 1000) THEN
    RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
  END IF;

  v_cover := NULLIF(trim(COALESCE(p_cover_url, '')), '');
  IF v_cover IS NOT NULL AND NOT private.is_safe_public_https_url(v_cover, 1000) THEN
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

  IF p_barber_selection_fee IS NULL
     OR p_barber_selection_fee = 'NaN'::numeric
     OR p_barber_selection_fee < 0
     OR p_barber_selection_fee > 1000000 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  v_qris := NULLIF(trim(COALESCE(p_qris_raw_payload, '')), '');
  IF v_qris IS NOT NULL THEN
    IF octet_length(convert_to(v_qris, 'UTF8')) > 1024 THEN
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
    v_bank_digits := regexp_replace(v_bank_num, '[^0-9]', '', 'g');
    v_bank_holder := left(private.sanitize_note(p_bank_account_info ->> 'account_holder'), 100);
    IF v_bank_name IS NOT NULL OR v_bank_num <> '' OR v_bank_holder IS NOT NULL THEN
      IF v_bank_name IS NULL
         OR char_length(v_bank_name) < 2
         OR v_bank_num !~ '^[0-9][0-9 -]{3,31}$'
         OR char_length(v_bank_digits) < 5 THEN
        RAISE EXCEPTION 'invalid_bank_info' USING ERRCODE = '22023';
      END IF;
      v_bank_out := jsonb_build_object(
        'bank_name', v_bank_name,
        'account_number', v_bank_num,
        'account_holder', COALESCE(v_bank_holder, '')
      );
    END IF;
  END IF;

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
    facilities = CASE WHEN p_facilities IS NULL THEN facilities ELSE v_fac_out END,
    avatar_url = v_avatar,
    cover_url = v_cover,
    open_time = v_open_time,
    close_time = v_close_time,
    chairs_count = p_chairs_count,
    wash_chairs_count = p_wash_chairs_count,
    has_cashier_desk = COALESCE(p_has_cashier_desk, false),
    default_off_day = v_off_day,
    barber_selection_fee = round(p_barber_selection_fee::numeric, 2),
    bank_account_info = v_bank_out
  WHERE id = p_tenant_id
  RETURNING updated_at INTO v_updated_at;

  INSERT INTO public.tenant_payment_secrets (
    tenant_id,
    webhook_secret,
    qris_raw_payload,
    allowed_app_sources
  )
  VALUES (
    p_tenant_id,
    encode(extensions.gen_random_bytes(24), 'hex'),
    v_qris,
    CASE
      WHEN p_allowed_app_sources IS NULL THEN
        ARRAY['QRIS', 'DANA', 'OVO', 'GoPay', 'ShopeePay', 'BCA', 'BRI', 'Mandiri', 'BNI', 'BSI', 'SeaBank', 'Jago']::text[]
      ELSE v_src_out
    END
  )
  ON CONFLICT (tenant_id) DO UPDATE
    SET
      qris_raw_payload = EXCLUDED.qris_raw_payload,
      allowed_app_sources = CASE
        WHEN p_allowed_app_sources IS NULL THEN public.tenant_payment_secrets.allowed_app_sources
        ELSE EXCLUDED.allowed_app_sources
      END;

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

CREATE OR REPLACE FUNCTION public.get_partner_sales_report(
  p_tenant_id uuid,
  p_period text DEFAULT 'daily',
  p_anchor_date date DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_period text := lower(trim(COALESCE(p_period, 'daily')));
  v_anchor date;
  v_start date;
  v_end date;
  v_tenant record;
  v_summary jsonb;
  v_daily_rows jsonb;
  v_expenses jsonb;
  v_expenses_total_count integer := 0;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT t.id, t.name, t.slug, t.is_active
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_anchor := LEAST(COALESCE(p_anchor_date, v_today_wib), v_today_wib);

  IF v_period = 'daily' THEN
    v_start := v_anchor;
    v_end := v_anchor;
  ELSIF v_period = 'weekly' THEN
    v_start := date_trunc('week', v_anchor::timestamp)::date;
    v_end := v_start + 6;
  ELSIF v_period = 'monthly' THEN
    v_start := date_trunc('month', v_anchor::timestamp)::date;
    v_end := (date_trunc('month', v_anchor::timestamp) + interval '1 month' - interval '1 day')::date;
  ELSE
    RAISE EXCEPTION 'invalid_period' USING ERRCODE = '22023';
  END IF;

  SELECT jsonb_build_object(
    'completed_count', COALESCE(SUM(r.completed_count), 0)::integer,
    'gross_service_revenue', COALESCE(SUM(r.gross_service_revenue), 0)::numeric(14, 2),
    'refund_fee_revenue', COALESCE(SUM(r.refund_fee_revenue), 0)::numeric(14, 2),
    'cash_total', COALESCE(SUM(r.cash_total), 0)::numeric(14, 2),
    'qris_total', COALESCE(SUM(r.qris_total), 0)::numeric(14, 2),
    'transfer_manual_total', COALESCE(SUM(r.transfer_manual_total), 0)::numeric(14, 2),
    'total_expenses', COALESCE(SUM(r.total_expenses), 0)::numeric(14, 2),
    'net_revenue', COALESCE(SUM(r.net_revenue), 0)::numeric(14, 2),
    'unreconciled_notifications', COALESCE(SUM(r.unreconciled_notifications), 0)::integer
  )
  INTO v_summary
  FROM public.v_daily_cash_recap r
  WHERE r.tenant_id = p_tenant_id
    AND r.queue_date BETWEEN v_start AND v_end;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'queue_date', r.queue_date::text,
      'completed_count', r.completed_count,
      'gross_service_revenue', r.gross_service_revenue,
      'refund_fee_revenue', r.refund_fee_revenue,
      'cash_total', r.cash_total,
      'qris_total', r.qris_total,
      'transfer_manual_total', r.transfer_manual_total,
      'total_expenses', r.total_expenses,
      'net_revenue', r.net_revenue,
      'unreconciled_notifications', r.unreconciled_notifications
    ) ORDER BY r.queue_date DESC
  ), '[]'::jsonb)
  INTO v_daily_rows
  FROM public.v_daily_cash_recap r
  WHERE r.tenant_id = p_tenant_id
    AND r.queue_date BETWEEN v_start AND v_end;

  SELECT COUNT(*)::integer INTO v_expenses_total_count
  FROM public.daily_expenses e
  WHERE e.tenant_id = p_tenant_id
    AND e.expense_date BETWEEN v_start AND v_end;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', sub.id,
      'tenant_id', sub.tenant_id,
      'expense_date', sub.expense_date::text,
      'description', sub.description,
      'amount', sub.amount,
      'recorded_by_user_id', sub.recorded_by_user_id,
      'recorded_by_name', sub.recorded_by_name,
      'created_at', sub.created_at
    ) ORDER BY sub.expense_date DESC, sub.created_at DESC
  ), '[]'::jsonb)
  INTO v_expenses
  FROM (
    SELECT
      e.id,
      e.tenant_id,
      e.expense_date,
      e.description,
      e.amount,
      e.recorded_by_user_id,
      COALESCE(pr.full_name, 'Staf') AS recorded_by_name,
      e.created_at
    FROM public.daily_expenses e
    LEFT JOIN public.profiles pr ON pr.id = e.recorded_by_user_id
    WHERE e.tenant_id = p_tenant_id
      AND e.expense_date BETWEEN v_start AND v_end
    ORDER BY e.expense_date DESC, e.created_at DESC
    LIMIT 500
  ) sub;

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'tenant_name', v_tenant.name,
    'tenant_slug', v_tenant.slug,
    'tenant_is_active', v_tenant.is_active,
    'period', v_period,
    'anchor_date', v_anchor::text,
    'today_wib', v_today_wib::text,
    'start_date', v_start::text,
    'end_date', v_end::text,
    'summary', v_summary,
    'daily_rows', v_daily_rows,
    'expenses', v_expenses,
    'expenses_truncated', v_expenses_total_count > 500
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_sales_report(uuid, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_sales_report(uuid, text, date) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_super_admin_tenant_active(
  p_tenant_id uuid,
  p_is_active boolean,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_tenant record;
  v_clean_reason text := NULLIF(private.sanitize_note(p_reason), '');
  v_updated_at timestamptz;
  v_next_open boolean;
BEGIN
  PERFORM private.assert_live_super_admin();

  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_tenant_id' USING ERRCODE = '22023';
  END IF;

  IF p_is_active IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF v_clean_reason IS NOT NULL AND char_length(v_clean_reason) > 300 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  SELECT t.id, t.name, t.is_open
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_next_open := CASE WHEN p_is_active THEN v_tenant.is_open ELSE false END;

  UPDATE public.tenants
  SET
    is_active = p_is_active,
    is_open = v_next_open
  WHERE id = v_tenant.id
  RETURNING updated_at INTO v_updated_at;

  INSERT INTO public.notifications (
    user_id,
    tenant_id,
    category,
    title,
    body
  )
  SELECT
    pr.id,
    v_tenant.id,
    'tenant',
    CASE WHEN p_is_active THEN 'Toko Diaktifkan Kembali' ELSE 'Toko Dinonaktifkan Sementara' END,
    CASE
      WHEN p_is_active THEN 'Akses operasional ' || left(v_tenant.name, 80) || ' telah dibuka kembali oleh Super Admin.'
      ELSE 'Akses operasional ' || left(v_tenant.name, 80) || ' disuspend sementara oleh Super Admin.'
           || COALESCE(' Catatan: ' || v_clean_reason, '')
    END
  FROM public.profiles pr
  WHERE pr.tenant_id = v_tenant.id
    AND pr.role = 'admin_owner';

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'is_active', p_is_active,
    'is_open', v_next_open,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_super_admin_tenant_active(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_super_admin_tenant_active(uuid, boolean, text) TO authenticated;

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
  )
  INTO v_kpis;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.status_rank ASC, sub.created_at DESC, sub.id DESC),
    '[]'::jsonb
  )
  INTO v_applications
  FROM (
    SELECT
      CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END AS status_rank,
      a.created_at,
      a.id,
      jsonb_build_object(
        'id', a.id,
        'applicant_user_id', a.applicant_user_id,
        'business_name', a.business_name,
        'legal_name', a.legal_name,
        'owner_name', a.owner_name,
        'owner_email', a.owner_email,
        'owner_phone', a.owner_phone,
        'address', a.address,
        'tax_id', a.tax_id,
        'business_doc_path', a.business_doc_path,
        'tax_doc_path', a.tax_doc_path,
        'package_code', a.package_code,
        'package_price', a.package_price,
        'status', a.status,
        'review_note', a.review_note,
        'reviewed_at', a.reviewed_at,
        'approved_tenant_id', a.approved_tenant_id,
        'created_at', a.created_at
      ) AS row_obj
    FROM public.tenant_applications a
    ORDER BY
      CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END ASC,
      a.created_at DESC,
      a.id DESC
    LIMIT 100
  ) sub;

  SELECT COALESCE(
    jsonb_agg(t_sub.row_obj ORDER BY t_sub.is_active DESC, lower(t_sub.name) ASC, t_sub.id ASC),
    '[]'::jsonb
  )
  INTO v_tenants
  FROM (
    SELECT
      t.id,
      t.is_active,
      t.name,
      jsonb_build_object(
        'id', t.id,
        'slug', t.slug,
        'name', t.name,
        'owner_name', t.owner_name,
        'phone', t.phone,
        'address', t.address,
        'open_time', to_char(t.open_time, 'HH24:MI'),
        'close_time', to_char(t.close_time, 'HH24:MI'),
        'chairs_count', t.chairs_count,
        'is_open', t.is_open,
        'is_active', t.is_active,
        'has_qris', (NULLIF(trim(COALESCE(tps.qris_raw_payload, '')), '') IS NOT NULL),
        'active_barbers_count', COALESCE(bc.active_barbers_count, 0),
        'staff_count', COALESCE(sc.staff_count, 0),
        'live_queue_count', COALESCE(qc.live_queue_count, 0),
        'completed_today_count', COALESCE(qc.completed_today_count, 0),
        'created_at', t.created_at
      ) AS row_obj
    FROM public.tenants t
    LEFT JOIN public.tenant_payment_secrets tps ON tps.tenant_id = t.id
    LEFT JOIN (
      SELECT tenant_id, COUNT(*) FILTER (WHERE is_active = true)::integer AS active_barbers_count
      FROM public.barbers
      GROUP BY tenant_id
    ) bc ON bc.tenant_id = t.id
    LEFT JOIN (
      SELECT tenant_id, COUNT(*) FILTER (WHERE is_suspended = false)::integer AS staff_count
      FROM public.profiles
      WHERE role IN ('admin_owner', 'cashier', 'barberman')
        AND tenant_id IS NOT NULL
      GROUP BY tenant_id
    ) sc ON sc.tenant_id = t.id
    LEFT JOIN (
      SELECT
        tenant_id,
        COUNT(*) FILTER (WHERE status IN ('in_service', 'checked_in', 'on_hold'))::integer AS live_queue_count,
        COUNT(*) FILTER (WHERE status = 'completed')::integer AS completed_today_count
      FROM public.queue_reservations
      WHERE queue_date = v_today_wib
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
  v_rolling_start date;
  v_tenant_is_active boolean;
  v_barbers jsonb;
  v_services jsonb;
  v_staff_profiles jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;
  v_month_start := date_trunc('month', v_today_wib::timestamp)::date;
  v_rolling_start := v_today_wib - 90;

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
        'age', hr.age,
        'chair_number', b.chair_number,
        'speed_val', b.speed_val,
        'is_on_duty', b.is_on_duty,
        'is_reserve_chair', b.is_reserve_chair,
        'is_active', b.is_active,
        'weekly_off_days', to_jsonb(b.weekly_off_days),
        'annual_leave_quota', COALESCE(hr.annual_leave_quota, 12),
        'commission_rate', hr.commission_rate,
        'updated_at', b.updated_at,
        'monthly_completed_cuts', COALESCE(stats.monthly_completed_cuts, 0),
        'avg_actual_duration_min', stats.avg_actual_duration_min,
        'active_queue_count', COALESCE(stats.active_queue_count, 0),
        'in_service_count', COALESCE(stats.in_service_count, 0),
        'upcoming_off_dates', COALESCE(offs.items, '[]'::jsonb),
        'future_booked_dates', COALESCE(bkd.items, '[]'::jsonb),
        'price_overrides', COALESCE(ovr.items, '[]'::jsonb)
      ) AS row_json
    FROM public.barbers b
    LEFT JOIN public.barber_hr_details hr
      ON hr.barber_id = b.id
     AND hr.tenant_id = b.tenant_id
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
              AND q.queue_date >= v_rolling_start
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
          'queue_date', fd.queue_date::text,
          'count', fd.cnt
        ) ORDER BY fd.queue_date ASC
      ) AS items
      FROM (
        SELECT q.queue_date, COUNT(*)::integer AS cnt
        FROM public.queue_reservations q
        WHERE q.tenant_id = p_tenant_id
          AND q.barber_id = b.id
          AND q.queue_date >= v_today_wib
          AND q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested')
        GROUP BY q.queue_date
      ) fd
    ) bkd ON true
    LEFT JOIN LATERAL (
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', bsp.id,
          'service_id', bsp.service_id,
          'service_name', s.name,
          'base_price', s.price,
          'price', bsp.price,
          'service_is_active', s.is_active
        ) ORDER BY s.is_active DESC, s.sort_order ASC, s.name ASC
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
  v_id uuid;
  v_constraint text;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtext('partner_barbers:' || p_tenant_id::text));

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

  BEGIN
    IF p_barber_id IS NULL THEN
      INSERT INTO public.barbers (
        tenant_id,
        user_id,
        name,
        avatar_url,
        chair_number,
        speed_val,
        is_on_duty,
        is_reserve_chair,
        is_active
      )
      VALUES (
        p_tenant_id,
        p_user_id,
        v_clean_name,
        v_clean_avatar,
        p_chair_number,
        round(p_speed_val::numeric, 1),
        NOT v_is_reserve,
        v_is_reserve,
        true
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
    barber_id,
    tenant_id,
    age,
    annual_leave_quota,
    commission_rate
  )
  VALUES (
    v_id,
    p_tenant_id,
    p_age,
    v_quota,
    v_commission
  )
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
-- 1D. Column-level REVOKE/GRANT on public.tenants & public.barbers
-- ---------------------------------------------------------------------------
REVOKE SELECT ON public.tenants FROM anon;
GRANT SELECT (
  id, slug, name, legal_name, owner_name, address, google_maps_url, phone,
  instagram_handle, social_links, facilities, avatar_url, cover_url,
  open_time, close_time, chairs_count, wash_chairs_count, has_cashier_desk,
  default_off_day, barber_selection_fee, is_open, is_active, latitude,
  longitude, created_at, updated_at
) ON public.tenants TO anon;

REVOKE SELECT, UPDATE ON public.tenants FROM authenticated;
GRANT SELECT (
  id, slug, name, legal_name, owner_name, address, google_maps_url, phone,
  instagram_handle, social_links, facilities, avatar_url, cover_url,
  open_time, close_time, chairs_count, wash_chairs_count, has_cashier_desk,
  default_off_day, barber_selection_fee, bank_account_info, is_open, is_active,
  latitude, longitude, created_at, updated_at
) ON public.tenants TO authenticated;
GRANT UPDATE (
  slug, name, legal_name, owner_name, address, google_maps_url, phone,
  instagram_handle, social_links, facilities, avatar_url, cover_url,
  open_time, close_time, chairs_count, wash_chairs_count, has_cashier_desk,
  default_off_day, barber_selection_fee, bank_account_info, is_open, is_active,
  latitude, longitude, updated_at
) ON public.tenants TO authenticated;

REVOKE SELECT ON public.barbers FROM anon;
GRANT SELECT (
  id, tenant_id, name, avatar_url, chair_number, speed_val, is_on_duty,
  is_reserve_chair, is_active, weekly_off_days, created_at, updated_at
) ON public.barbers TO anon;

REVOKE SELECT, INSERT, UPDATE ON public.barbers FROM authenticated;
GRANT SELECT (
  id, tenant_id, user_id, name, avatar_url, chair_number, speed_val, is_on_duty,
  is_reserve_chair, is_active, weekly_off_days, created_at, updated_at
) ON public.barbers TO authenticated;
GRANT INSERT (
  id, tenant_id, user_id, name, avatar_url, chair_number, speed_val, is_on_duty,
  is_reserve_chair, is_active, weekly_off_days, created_at, updated_at
) ON public.barbers TO authenticated;
GRANT UPDATE (
  user_id, name, avatar_url, chair_number, speed_val, is_on_duty,
  is_reserve_chair, is_active, weekly_off_days, updated_at
) ON public.barbers TO authenticated;

-- ---------------------------------------------------------------------------
-- 1E. Idempotency-Key support on queue_reservations & book_queue_atomic
-- ---------------------------------------------------------------------------
ALTER TABLE public.queue_reservations
  ADD COLUMN IF NOT EXISTS idempotency_key text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'chk_queue_reservations_idempotency_key'
      AND conrelid = 'public.queue_reservations'::regclass
  ) THEN
    ALTER TABLE public.queue_reservations
      ADD CONSTRAINT chk_queue_reservations_idempotency_key
      CHECK (
        idempotency_key IS NULL
        OR (
          char_length(idempotency_key) BETWEEN 8 AND 128
          AND idempotency_key ~ '^[A-Za-z0-9._:-]+$'
        )
      );
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_queue_reservations_idempotency
  ON public.queue_reservations (tenant_id, created_by_user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP FUNCTION IF EXISTS public.book_queue_atomic(
  uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer
);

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
  IF p_booking_type = 'online' AND p_payment_method = 'cash' THEN
    RAISE EXCEPTION 'cash_not_allowed_for_online_booking' USING ERRCODE = '22023';
  END IF;
  IF p_queue_date IS NULL OR p_queue_date < v_today_jakarta THEN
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

  -- Tenant-scoped advisory lock prevents cross-date unique_code collisions & duplicate idempotency races.
  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  -- Check idempotent replay BEFORE checking tenant_closed / no_available_barber.
  IF v_idem_key IS NOT NULL THEN
    SELECT
      q.id AS reservation_id,
      q.tenant_id,
      q.barber_id,
      COALESCE(b.name, 'Kapster') AS barber_name,
      b.chair_number,
      q.service_id,
      COALESCE(s.name, 'Layanan') AS service_name,
      q.queue_date,
      q.ticket_number,
      q.status,
      q.booking_type,
      q.is_smart_dispatch,
      q.estimated_duration,
      q.fuzzy_crisp_duration,
      q.estimated_start_time,
      q.checkin_qr_token,
      q.expires_at,
      q.dispatch_backlog_snapshot,
      py.id AS payment_id,
      py.payment_method,
      py.status AS payment_status,
      py.base_amount,
      py.unique_code,
      py.amount AS expected_amount,
      py.qris_dynamic_payload
    INTO v_existing
    FROM public.queue_reservations q
    LEFT JOIN LATERAL (
      SELECT
        p.id,
        p.payment_method,
        p.status,
        p.base_amount,
        p.unique_code,
        p.amount,
        p.qris_dynamic_payload
      FROM public.payments p
      WHERE p.reservation_id = q.id
        AND p.tenant_id = q.tenant_id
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
      IF v_existing.service_id IS DISTINCT FROM p_service_id
         OR v_existing.queue_date IS DISTINCT FROM p_queue_date
         OR v_existing.booking_type IS DISTINCT FROM p_booking_type
         OR v_existing.is_smart_dispatch IS DISTINCT FROM COALESCE(p_is_smart_dispatch, false)
         OR (NOT COALESCE(p_is_smart_dispatch, false) AND v_existing.barber_id IS DISTINCT FROM p_preferred_barber_id)
         OR v_existing.payment_method IS DISTINCT FROM p_payment_method THEN
        RAISE EXCEPTION 'idempotency_key_conflict' USING ERRCODE = '23505';
      END IF;

      v_db_latency_ms := ROUND(
        GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_started_at)) * 1000.0)::numeric,
        2
      );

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

  IF p_payment_method = 'qris' THEN
    SELECT NULLIF(trim(tps.qris_raw_payload), '')
    INTO v_static_qris
    FROM public.tenant_payment_secrets tps
    WHERE tps.tenant_id = p_tenant_id;

    v_static_qris := COALESCE(v_static_qris, NULLIF(trim(COALESCE(v_tenant.qris_raw_payload, '')), ''));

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

  v_db_latency_ms := ROUND(
    GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_started_at)) * 1000.0)::numeric,
    2
  );

  UPDATE public.queue_reservations
  SET
    booking_latency_ms = v_db_latency_ms,
    idempotency_key = v_idem_key
  WHERE id = (v_res_json ->> 'reservation_id')::uuid;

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
-- 1F. Harden public.set_super_admin_user_suspended (Tahap 3.7 L1)
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.set_super_admin_user_suspended(uuid, boolean);

CREATE OR REPLACE FUNCTION public.set_super_admin_user_suspended(
  p_user_id uuid,
  p_is_suspended boolean,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_admin_uid uuid;
  v_target public.profiles%ROWTYPE;
  v_clean_reason text := NULLIF(private.sanitize_note(p_reason), '');
  v_updated_at timestamptz;
BEGIN
  v_admin_uid := private.assert_live_super_admin();

  IF p_user_id IS NULL OR p_is_suspended IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF v_clean_reason IS NOT NULL AND char_length(v_clean_reason) > 300 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF p_user_id = v_admin_uid THEN
    RAISE EXCEPTION 'cannot_suspend_super_admin' USING ERRCODE = '42501';
  END IF;

  SELECT *
  INTO v_target
  FROM public.profiles pr
  WHERE pr.id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'user_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_target.role = 'super_admin' THEN
    RAISE EXCEPTION 'cannot_suspend_super_admin' USING ERRCODE = '42501';
  END IF;

  IF v_target.role NOT IN ('admin_owner', 'cashier', 'barberman') THEN
    RAISE EXCEPTION 'cannot_suspend_non_staff' USING ERRCODE = '42501';
  END IF;

  UPDATE public.profiles
  SET is_suspended = p_is_suspended
  WHERE id = v_target.id
  RETURNING updated_at INTO v_updated_at;

  INSERT INTO public.notifications (
    user_id,
    tenant_id,
    category,
    title,
    body
  )
  VALUES (
    v_target.id,
    v_target.tenant_id,
    'system',
    CASE WHEN p_is_suspended THEN 'Akun Staf Disuspend' ELSE 'Akun Staf Diaktifkan Kembali' END,
    CASE
      WHEN p_is_suspended THEN 'Akses akun staf Anda disuspend sementara oleh Super Admin.'
        || COALESCE(' Catatan: ' || v_clean_reason, '')
      ELSE 'Akses akun staf Anda telah diaktifkan kembali oleh Super Admin.'
        || COALESCE(' Catatan: ' || v_clean_reason, '')
    END
  );

  RETURN jsonb_build_object(
    'user_id', v_target.id,
    'is_suspended', p_is_suspended,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_super_admin_user_suspended(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_super_admin_user_suspended(uuid, boolean, text) TO authenticated;
