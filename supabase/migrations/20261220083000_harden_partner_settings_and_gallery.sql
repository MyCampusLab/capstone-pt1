-- Migration 25: Harden Tahap 3.5B Partner Settings, EMVCo QRIS, Webhook Secrets & Gallery
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- Fixes Independent QA Audit (0f672194): H1, H2, M1, M2, M3, M4, M10, L1, L2, L3, L4, L9.
-- Preserves SECURITY INVOKER across all RPCs (0 ERROR, 17 WARN baseline).

-- ---------------------------------------------------------------------------
-- 1. Live super_admin helper & pure safe public HTTPS URL helper
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_live_super_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_super_admin())
     AND EXISTS (
       SELECT 1
       FROM public.profiles pr
       WHERE pr.id = (SELECT auth.uid())
         AND pr.is_suspended = false
         AND pr.role = 'super_admin'
     );
$$;

REVOKE ALL ON FUNCTION private.is_live_super_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_live_super_admin() TO authenticated;

CREATE OR REPLACE FUNCTION private.is_safe_public_https_url(
  p_url text,
  p_max_len integer DEFAULT 1000
)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_clean text := trim(COALESCE(p_url, ''));
  v_authority text;
  v_host text;
  v_port text;
BEGIN
  IF v_clean = ''
     OR p_max_len IS NULL
     OR p_max_len < 16
     OR char_length(v_clean) > p_max_len
     OR octet_length(v_clean) > p_max_len * 2 THEN
    RETURN false;
  END IF;

  IF v_clean !~* '^https://'
     OR v_clean ~ '\s'
     OR v_clean ~ '[[:cntrl:]]'
     OR position('\' IN v_clean) > 0
     OR position('@' IN v_clean) > 0 THEN
    RETURN false;
  END IF;

  v_authority := substring(lower(v_clean) FROM '^https://([^/?#]+)');
  IF v_authority IS NULL OR v_authority = '' THEN
    RETURN false;
  END IF;

  -- Strip optional :port (IPv6 bracket hosts handled separately)
  IF left(v_authority, 1) = '[' THEN
    -- Block loopback, unspecified, link-local, unique-local, and IPv4-mapped IPv6 literals
    IF v_authority ~ '^\[(::|::1|::ffff:|fe[89ab]|fc|fd)' THEN
      RETURN false;
    END IF;
    v_host := substring(v_authority FROM '^(\[[0-9a-f:]+\])(?::([0-9]+))?$');
    IF v_host IS NULL THEN
      RETURN false;
    END IF;
    v_port := substring(v_authority FROM '^\[[0-9a-f:]+\]:([0-9]+)$');
  ELSE
    IF v_authority !~ '^[a-z0-9.-]+(?::[0-9]+)?$' THEN
      RETURN false;
    END IF;
    v_host := regexp_replace(v_authority, ':[0-9]+$', '');
    v_port := substring(v_authority FROM ':([0-9]+)$');
  END IF;

  IF v_port IS NOT NULL THEN
    IF char_length(v_port) > 5 OR v_port::integer < 1 OR v_port::integer > 65535 THEN
      RETURN false;
    END IF;
  END IF;

  IF v_host = ''
     OR right(v_host, 1) = '.'
     OR left(v_host, 1) = '.'
     OR position('..' IN v_host) > 0
     OR v_host = 'localhost'
     OR v_host LIKE '%.localhost'
     OR v_host = '0.0.0.0'
     OR v_host ~ '^127\.'
     OR v_host ~ '^10\.'
     OR v_host ~ '^169\.254\.'
     OR v_host ~ '^192\.168\.'
     OR v_host ~ '^172\.(1[6-9]|2[0-9]|3[01])\.' THEN
    RETURN false;
  END IF;

  -- Require at least one dot for non-IPv6 public domains
  IF left(v_host, 1) <> '[' AND position('.' IN v_host) = 0 THEN
    RETURN false;
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION private.is_safe_public_https_url(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_safe_public_https_url(text, integer) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Harden pure IMMUTABLE EMVCo helpers with byte-length caps & Tag 00 first (L1, M10)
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
  v_crc integer := 65535;
  v_i integer;
  v_bit integer;
BEGIN
  IF v_len > 2048 THEN
    RAISE EXCEPTION 'invalid_qris_payload: input exceeds 2048 UTF-8 bytes' USING ERRCODE = '22023';
  END IF;
  FOR v_i IN 0..(v_len - 1) LOOP
    v_crc := v_crc # (get_byte(v_bytes, v_i) << 8);
    FOR v_bit IN 0..7 LOOP
      IF (v_crc & 32768) <> 0 THEN
        v_crc := ((v_crc << 1) # 4129) & 65535;
      ELSE
        v_crc := (v_crc << 1) & 65535;
      END IF;
    END LOOP;
  END LOOP;
  RETURN upper(lpad(to_hex(v_crc), 4, '0'));
END;
$$;

REVOKE ALL ON FUNCTION private.crc16_ccitt_utf8(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.crc16_ccitt_utf8(text) TO authenticated, service_role;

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
  IF v_total_len > 1024 THEN
    RAISE EXCEPTION 'invalid_tenant_qris: QRIS payload exceeds 1024 UTF-8 bytes'
      USING ERRCODE = '22023';
  END IF;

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

  IF v_tags[1] <> '00' OR v_vals[1] <> '01' THEN
    RAISE EXCEPTION 'invalid_tenant_qris: tag 00 with value 01 must be first'
      USING ERRCODE = '22023';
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

REVOKE ALL ON FUNCTION private.generate_dynamic_qris(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.generate_dynamic_qris(text, integer) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Tighten RLS policies: active tenant lock & live super_admin (H1, L4)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS tps_admin_insert ON public.tenant_payment_secrets;
CREATE POLICY tps_admin_insert ON public.tenant_payment_secrets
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

DROP POLICY IF EXISTS tps_admin_update ON public.tenant_payment_secrets;
CREATE POLICY tps_admin_update ON public.tenant_payment_secrets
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

DROP POLICY IF EXISTS tps_super_admin_delete ON public.tenant_payment_secrets;
CREATE POLICY tps_super_admin_delete ON public.tenant_payment_secrets
  FOR DELETE TO authenticated
  USING ((SELECT private.is_live_super_admin()));

DROP POLICY IF EXISTS gallery_admin_insert ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_insert ON public.tenant_gallery_photos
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

DROP POLICY IF EXISTS gallery_admin_update ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_update ON public.tenant_gallery_photos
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

DROP POLICY IF EXISTS gallery_admin_delete ON public.tenant_gallery_photos;
CREATE POLICY gallery_admin_delete ON public.tenant_gallery_photos
  FOR DELETE TO authenticated
  USING (
    (SELECT private.is_live_tenant_admin(tenant_id))
    AND (
      (SELECT private.is_live_super_admin())
      OR EXISTS (
        SELECT 1 FROM public.tenants t
        WHERE t.id = tenant_id AND t.is_active = true
      )
    )
  );

-- ---------------------------------------------------------------------------
-- 4. UNIQUE (storage_path) on gallery & hardened triggers (H1, H2, M2, M3, M4, L9)
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'uq_tenant_gallery_photos_storage_path'
      AND conrelid = 'public.tenant_gallery_photos'::regclass
  ) THEN
    ALTER TABLE public.tenant_gallery_photos
      ADD CONSTRAINT uq_tenant_gallery_photos_storage_path UNIQUE (storage_path);
  END IF;
END;
$$;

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

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_payment_secrets() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_tps_guard_integrity ON public.tenant_payment_secrets;
CREATE TRIGGER trg_tps_guard_integrity
  BEFORE INSERT OR UPDATE ON public.tenant_payment_secrets
  FOR EACH ROW EXECUTE FUNCTION private.guard_tenant_payment_secrets();

CREATE OR REPLACE FUNCTION private.guard_tenant_owner_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_key text;
  v_val text;
  v_fac text;
  v_bank_name text;
  v_bank_num text;
  v_bank_digits text;
BEGIN
  IF TG_OP = 'UPDATE'
     AND current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_live_super_admin()) THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.slug IS DISTINCT FROM OLD.slug
       OR NEW.is_active IS DISTINCT FROM OLD.is_active
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'Only super_admin may modify tenant id, slug, is_active, or created_at'
        USING ERRCODE = '42501';
    END IF;

    IF NOT OLD.is_active THEN
      RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- Gate validations with IS DISTINCT FROM so legacy rows can still toggle is_open/is_active (M2).
  IF NEW.avatar_url IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.avatar_url IS DISTINCT FROM OLD.avatar_url) THEN
    NEW.avatar_url := NULLIF(trim(NEW.avatar_url), '');
    IF NEW.avatar_url IS NOT NULL AND NOT private.is_safe_public_https_url(NEW.avatar_url, 1000) THEN
      RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.cover_url IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.cover_url IS DISTINCT FROM OLD.cover_url) THEN
    NEW.cover_url := NULLIF(trim(NEW.cover_url), '');
    IF NEW.cover_url IS NOT NULL AND NOT private.is_safe_public_https_url(NEW.cover_url, 1000) THEN
      RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT'
      OR NEW.open_time IS DISTINCT FROM OLD.open_time
      OR NEW.close_time IS DISTINCT FROM OLD.close_time)
     AND NEW.open_time >= NEW.close_time THEN
    RAISE EXCEPTION 'invalid_operating_hours' USING ERRCODE = '22023';
  END IF;

  IF NEW.google_maps_url IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.google_maps_url IS DISTINCT FROM OLD.google_maps_url) THEN
    NEW.google_maps_url := NULLIF(trim(NEW.google_maps_url), '');
    IF NEW.google_maps_url IS NOT NULL
       AND (
         NOT private.is_safe_public_https_url(NEW.google_maps_url, 500)
         OR NEW.google_maps_url !~* '^https://(maps\.app\.goo\.gl/|maps\.google\.com/|goo\.gl/maps(/|$|\?|#)|(www\.)?google\.(com|co\.id)/maps(/|$|\?|#))'
       ) THEN
      RAISE EXCEPTION 'invalid_maps_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.instagram_handle IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.instagram_handle IS DISTINCT FROM OLD.instagram_handle) THEN
    NEW.instagram_handle := NULLIF(trim(NEW.instagram_handle), '');
    IF NEW.instagram_handle IS NOT NULL THEN
      NEW.instagram_handle := '@' || regexp_replace(NEW.instagram_handle, '^@+', '');
      IF NEW.instagram_handle !~ '^@[A-Za-z0-9._]{1,30}$' THEN
        RAISE EXCEPTION 'invalid_instagram_handle' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  IF NEW.social_links IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.social_links IS DISTINCT FROM OLD.social_links) THEN
    IF jsonb_typeof(NEW.social_links) <> 'object' THEN
      RAISE EXCEPTION 'invalid_social_link' USING ERRCODE = '22023';
    END IF;
    FOR v_key, v_val IN SELECT lower(trim(k)), NULLIF(trim(v #>> '{}'), '') FROM jsonb_each(NEW.social_links) AS e(k, v) LOOP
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
    END LOOP;
  END IF;

  IF NEW.facilities IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.facilities IS DISTINCT FROM OLD.facilities) THEN
    IF COALESCE(array_length(NEW.facilities, 1), 0) > 20 THEN
      RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
    END IF;
    FOREACH v_fac IN ARRAY NEW.facilities LOOP
      IF v_fac IS NOT NULL AND char_length(v_fac) > 60 THEN
        RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.chairs_count IS DISTINCT FROM OLD.chairs_count)
     AND (NEW.chairs_count IS NULL OR NEW.chairs_count < 1 OR NEW.chairs_count > 50) THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.wash_chairs_count IS DISTINCT FROM OLD.wash_chairs_count)
     AND (NEW.wash_chairs_count IS NULL OR NEW.wash_chairs_count < 0 OR NEW.wash_chairs_count > 20) THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF NEW.default_off_day IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.default_off_day IS DISTINCT FROM OLD.default_off_day) THEN
    NEW.default_off_day := NULLIF(lower(trim(NEW.default_off_day)), '');
    IF NEW.default_off_day IS NOT NULL
       AND NEW.default_off_day NOT IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday') THEN
      RAISE EXCEPTION 'invalid_weekday' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.barber_selection_fee IS DISTINCT FROM OLD.barber_selection_fee)
     AND (
       NEW.barber_selection_fee IS NULL
       OR NEW.barber_selection_fee = 'NaN'::numeric
       OR NEW.barber_selection_fee < 0
       OR NEW.barber_selection_fee > 1000000
     ) THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF NEW.bank_account_info IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.bank_account_info IS DISTINCT FROM OLD.bank_account_info) THEN
    IF jsonb_typeof(NEW.bank_account_info) <> 'object' THEN
      RAISE EXCEPTION 'invalid_bank_info' USING ERRCODE = '22023';
    END IF;
    v_bank_name := left(private.sanitize_note(NEW.bank_account_info ->> 'bank_name'), 60);
    v_bank_num := trim(COALESCE(NEW.bank_account_info ->> 'account_number', ''));
    v_bank_digits := regexp_replace(v_bank_num, '[^0-9]', '', 'g');
    IF v_bank_name IS NULL
       OR char_length(v_bank_name) < 2
       OR v_bank_num !~ '^[0-9][0-9 -]{3,31}$'
       OR char_length(v_bank_digits) < 5 THEN
      RAISE EXCEPTION 'invalid_bank_info' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.qris_raw_payload IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.qris_raw_payload IS DISTINCT FROM OLD.qris_raw_payload) THEN
    NEW.qris_raw_payload := NULLIF(trim(NEW.qris_raw_payload), '');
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

REVOKE ALL ON FUNCTION private.guard_tenant_owner_update() FROM PUBLIC, anon, authenticated;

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
     OR substring(NEW.storage_path FROM char_length(v_expected_prefix) + 1) !~* '^[A-Za-z0-9][A-Za-z0-9._-]*\.(jpg|jpeg|png|webp)$' THEN
    RAISE EXCEPTION 'invalid_gallery_path' USING ERRCODE = '22023';
  END IF;

  NEW.caption := left(private.sanitize_note(NEW.caption), 160);

  IF NEW.sort_order IS NULL OR NEW.sort_order < 0 OR NEW.sort_order > 9999 THEN
    RAISE EXCEPTION 'invalid_sort_order' USING ERRCODE = '22023';
  END IF;

  IF TG_OP = 'INSERT' OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('partner_gallery:' || NEW.tenant_id::text, 0));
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

-- ---------------------------------------------------------------------------
-- 5. Hardened RPCs: 64-bit advisory locks, safe URLs, preserve facilities on NULL (M1, M3, M10, L2, L3)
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
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_settings:' || p_tenant_id::text, 0));

  v_new_secret := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');

  INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret)
  VALUES (p_tenant_id, v_new_secret)
  ON CONFLICT (tenant_id) DO UPDATE
    SET webhook_secret = EXCLUDED.webhook_secret
  RETURNING updated_at INTO v_updated_at;

  -- Touch tenants.updated_at so other sessions refresh without broadcasting secret rows on Realtime.
  UPDATE public.tenants
  SET updated_at = now()
  WHERE id = p_tenant_id;

  RETURN jsonb_build_object(
    'tenant_id', p_tenant_id,
    'webhook_secret', v_new_secret,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rotate_partner_webhook_secret(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rotate_partner_webhook_secret(uuid) TO authenticated;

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
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_gallery:' || p_tenant_id::text, 0));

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
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_gallery:' || v_tenant_id::text, 0));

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
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_gallery:' || v_tenant_id::text, 0));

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
