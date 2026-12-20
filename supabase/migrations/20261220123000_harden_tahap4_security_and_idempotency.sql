-- Migration 33: Harden Tahap 4.1 Security & Idempotency (QA Audit 09acda5a fixes)
-- Strictly non-destructive (ZERO DROP TABLE / TRUNCATE).
-- Fixes: H1 (complete SHA-256 idempotency fingerprint), M1 (barber_hr_details RLS),
--        M2 (midnight-rollover replay order), L3 (tenant_id predicate),
--        L4 (no-op notification guards), L5 (32-byte secret & dedup QRIS check).
-- All client-facing RPCs remain SECURITY INVOKER so advisor stays 0 ERROR, 18 WARN.

-- ---------------------------------------------------------------------------
-- 1. H1: Add idempotency_fingerprint column on public.queue_reservations
-- ---------------------------------------------------------------------------
ALTER TABLE public.queue_reservations
  ADD COLUMN IF NOT EXISTS idempotency_fingerprint text;

-- ---------------------------------------------------------------------------
-- 2. M1: Tighten public.barber_hr_details RLS (active tenant writes, super_admin delete)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS barber_hr_admin_insert ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_insert ON public.barber_hr_details
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT private.is_live_tenant_admin(tenant_id))
    AND (
      (SELECT private.is_live_super_admin())
      OR EXISTS (
        SELECT 1 FROM public.tenants t
        WHERE t.id = tenant_id AND t.is_active = true
      )
    )
  );

DROP POLICY IF EXISTS barber_hr_admin_update ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_update ON public.barber_hr_details
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_live_tenant_admin(tenant_id))
    AND (
      (SELECT private.is_live_super_admin())
      OR EXISTS (
        SELECT 1 FROM public.tenants t
        WHERE t.id = tenant_id AND t.is_active = true
      )
    )
  )
  WITH CHECK (
    (SELECT private.is_live_tenant_admin(tenant_id))
    AND (
      (SELECT private.is_live_super_admin())
      OR EXISTS (
        SELECT 1 FROM public.tenants t
        WHERE t.id = tenant_id AND t.is_active = true
      )
    )
  );

DROP POLICY IF EXISTS barber_hr_admin_delete ON public.barber_hr_details;
CREATE POLICY barber_hr_admin_delete ON public.barber_hr_details
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_super_admin()));

-- ---------------------------------------------------------------------------
-- 3. L5: Deduplicate QRIS validation & align placeholder webhook_secret to 32 bytes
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
  IF v_qris IS NOT NULL AND octet_length(convert_to(v_qris, 'UTF8')) > 1024 THEN
    RAISE EXCEPTION 'invalid_tenant_qris' USING ERRCODE = '22023';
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

  -- EMVCo dynamic QRIS validation is executed by trg_tps_guard_integrity (single call per tx).
  INSERT INTO public.tenant_payment_secrets (
    tenant_id,
    webhook_secret,
    qris_raw_payload,
    allowed_app_sources
  )
  VALUES (
    p_tenant_id,
    encode(extensions.gen_random_bytes(32), 'hex'),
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

-- ---------------------------------------------------------------------------
-- 4. L4: Guard duplicate notifications on no-op suspend/reactivate calls
-- ---------------------------------------------------------------------------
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

  SELECT t.id, t.name, t.is_active, t.is_open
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

  IF v_tenant.is_active IS DISTINCT FROM p_is_active THEN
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
  END IF;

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

  IF v_target.is_suspended IS DISTINCT FROM p_is_suspended THEN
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
  END IF;

  RETURN jsonb_build_object(
    'user_id', v_target.id,
    'is_suspended', p_is_suspended,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_super_admin_user_suspended(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_super_admin_user_suspended(uuid, boolean, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. H1 + M2 + L3: Harden book_queue_atomic (full SHA-256 fingerprint,
--    midnight-rollover replay before past-date rejection, tenant_id predicate)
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
  IF p_booking_type = 'online' AND p_payment_method = 'cash' THEN
    RAISE EXCEPTION 'cash_not_allowed_for_online_booking' USING ERRCODE = '22023';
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

  -- Validate & canonicalize additional_services format before fingerprinting/replay.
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

  -- Tenant-scoped advisory lock prevents cross-date unique_code collisions & duplicate idempotency races.
  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  -- Check idempotent replay BEFORE past-date, tenant_closed, or no_available_barber checks (M2 midnight rollover).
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
      q.idempotency_fingerprint,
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
      IF v_existing.idempotency_fingerprint IS DISTINCT FROM v_req_fingerprint THEN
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

  IF p_queue_date < v_today_jakarta THEN
    RAISE EXCEPTION 'past_queue_date_not_allowed' USING ERRCODE = '22023';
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
