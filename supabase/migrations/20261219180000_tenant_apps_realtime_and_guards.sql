-- Migration 12: Realtime publication for tenant_applications + integrity guard triggers
-- Strictly non-destructive (CREATE OR REPLACE trigger functions + idempotent publication registration).
-- Security notes:
--   - Authoritatively derives package_price server-side from package_code.
--   - Enforces applicant KYC document path prefix (<applicant_uid>/...) and allowed extensions.
--   - Prevents applicants from mutating submitted fields or review columns on UPDATE (cancel only).
--   - Prevents customers from mutating notification content fields (is_read toggle only).

-- ---------------------------------------------------------------------------
-- 1. Idempotent Realtime publication for public.tenant_applications
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1
      FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'tenant_applications'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.tenant_applications;
    END IF;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. private.guard_tenant_application trigger
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_tenant_application()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_doc_regex constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[a-z0-9._-]{4,120}\.(jpg|jpeg|png|webp|pdf)$';
  v_role text;
BEGIN
  IF current_user IN ('anon', 'authenticated') THEN
    v_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
    IF v_role <> 'super_admin' THEN
      IF NOT (SELECT private.is_not_suspended()) THEN
        RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
      END IF;

      -- Validate optional KYC document paths strictly.
      IF NEW.business_doc_path IS NOT NULL THEN
        NEW.business_doc_path := trim(NEW.business_doc_path);
        IF NEW.business_doc_path = ''
           OR char_length(NEW.business_doc_path) > 255
           OR strpos(NEW.business_doc_path, '..') > 0
           OR strpos(NEW.business_doc_path, E'\\') > 0
           OR left(NEW.business_doc_path, char_length(NEW.applicant_user_id::text) + 1) <> NEW.applicant_user_id::text || '/'
           OR NEW.business_doc_path !~* v_doc_regex THEN
          RAISE EXCEPTION 'invalid_kyc_doc_path' USING ERRCODE = '22023';
        END IF;
      END IF;

      IF NEW.tax_doc_path IS NOT NULL THEN
        NEW.tax_doc_path := trim(NEW.tax_doc_path);
        IF NEW.tax_doc_path = ''
           OR char_length(NEW.tax_doc_path) > 255
           OR strpos(NEW.tax_doc_path, '..') > 0
           OR strpos(NEW.tax_doc_path, E'\\') > 0
           OR left(NEW.tax_doc_path, char_length(NEW.applicant_user_id::text) + 1) <> NEW.applicant_user_id::text || '/'
           OR NEW.tax_doc_path !~* v_doc_regex THEN
          RAISE EXCEPTION 'invalid_kyc_doc_path' USING ERRCODE = '22023';
        END IF;
      END IF;

      -- Authoritative server-side package pricing (ignores caller-supplied price).
      NEW.package_price := CASE NEW.package_code
        WHEN 'free_partner' THEN 0
        WHEN 'monthly' THEN 99000
        WHEN 'yearly' THEN 990000
        ELSE NEW.package_price
      END;

      IF TG_OP = 'UPDATE' THEN
        IF OLD.status IS DISTINCT FROM 'pending' OR NEW.status IS DISTINCT FROM 'cancelled' THEN
          RAISE EXCEPTION 'application_update_forbidden' USING ERRCODE = '42501';
        END IF;

        IF NEW.applicant_user_id IS DISTINCT FROM OLD.applicant_user_id
           OR NEW.business_name IS DISTINCT FROM OLD.business_name
           OR NEW.legal_name IS DISTINCT FROM OLD.legal_name
           OR NEW.owner_name IS DISTINCT FROM OLD.owner_name
           OR NEW.owner_email IS DISTINCT FROM OLD.owner_email
           OR NEW.owner_phone IS DISTINCT FROM OLD.owner_phone
           OR NEW.address IS DISTINCT FROM OLD.address
           OR NEW.tax_id IS DISTINCT FROM OLD.tax_id
           OR NEW.business_doc_path IS DISTINCT FROM OLD.business_doc_path
           OR NEW.tax_doc_path IS DISTINCT FROM OLD.tax_doc_path
           OR NEW.package_code IS DISTINCT FROM OLD.package_code
           OR NEW.package_price IS DISTINCT FROM OLD.package_price
           OR NEW.review_note IS DISTINCT FROM OLD.review_note
           OR NEW.reviewed_by_user_id IS DISTINCT FROM OLD.reviewed_by_user_id
           OR NEW.reviewed_at IS DISTINCT FROM OLD.reviewed_at
           OR NEW.approved_tenant_id IS DISTINCT FROM OLD.approved_tenant_id THEN
          RAISE EXCEPTION 'application_fields_immutable' USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_application() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_tenant_applications_guard ON public.tenant_applications;
CREATE TRIGGER trg_tenant_applications_guard
  BEFORE INSERT OR UPDATE ON public.tenant_applications
  FOR EACH ROW EXECUTE FUNCTION private.guard_tenant_application();

-- ---------------------------------------------------------------------------
-- 3. private.guard_notification_read_only trigger
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_notification_read_only()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_role text;
BEGIN
  IF current_user IN ('anon', 'authenticated') THEN
    v_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
    IF v_role <> 'super_admin' THEN
      IF NEW.user_id IS DISTINCT FROM OLD.user_id
         OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
         OR NEW.reservation_id IS DISTINCT FROM OLD.reservation_id
         OR NEW.category IS DISTINCT FROM OLD.category
         OR NEW.title IS DISTINCT FROM OLD.title
         OR NEW.body IS DISTINCT FROM OLD.body
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'notification_fields_immutable' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_notification_read_only() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notifications_read_only_guard ON public.notifications;
CREATE TRIGGER trg_notifications_read_only_guard
  BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION private.guard_notification_read_only();
