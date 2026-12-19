-- Migration 13: Hardening KYC Storage bucket (1 MB cap, append-only), suspension guards,
-- immutable ID/email/review columns, and server-side Storage existence checks.
-- Strictly non-destructive (CREATE OR REPLACE functions, bucket cap update, policy tightening).
-- Fixes from independent QA audit (934ef94d):
--   1. HIGH #1: Use private.is_super_admin() (includes is_not_suspended()) in both triggers;
--      add private.is_not_suspended() to notifications_own_update, tenant_apps_insert/update,
--      storage_kyc_docs_insert, and storage_public_media_{insert,update,delete}.
--   2. HIGH #2: Cap kyc-documents bucket at 1048576 (1 MB); make customer KYC uploads append-only
--      (remove customer UPDATE branch); verify object existence + owner_id in storage.objects.
--   3. HIGH #3 / MEDIUM #4 / #11: Force NULL review columns & created_at=now() on INSERT,
--      compute package_price strictly on INSERT with fail-closed ELSE, lock id & created_at on UPDATE,
--      lock profiles.email/id on direct UPDATE, enforce lowercase canonical KYC regex.

-- ---------------------------------------------------------------------------
-- 1. Enforce strict 1 MB cap on kyc-documents bucket
-- ---------------------------------------------------------------------------
UPDATE storage.buckets
SET file_size_limit = 1048576
WHERE id = 'kyc-documents';

-- ---------------------------------------------------------------------------
-- 2. Storage policies: suspension guards + append-only KYC uploads
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS storage_public_media_insert ON storage.objects;
CREATE POLICY storage_public_media_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'public-media'
    AND (SELECT private.is_not_suspended())
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_update ON storage.objects;
CREATE POLICY storage_public_media_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (SELECT private.is_not_suspended())
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  )
  WITH CHECK (
    bucket_id = 'public-media'
    AND (SELECT private.is_not_suspended())
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

DROP POLICY IF EXISTS storage_public_media_delete ON storage.objects;
CREATE POLICY storage_public_media_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (SELECT private.is_not_suspended())
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

DROP POLICY IF EXISTS storage_kyc_docs_insert ON storage.objects;
CREATE POLICY storage_kyc_docs_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'kyc-documents'
    AND (SELECT private.is_not_suspended())
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  );

-- KYC uploads are append-only for applicants (only super_admin may update).
DROP POLICY IF EXISTS storage_kyc_docs_update ON storage.objects;
CREATE POLICY storage_kyc_docs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'kyc-documents'
    AND (SELECT private.is_super_admin())
  )
  WITH CHECK (
    bucket_id = 'kyc-documents'
    AND (SELECT private.is_super_admin())
  );

-- ---------------------------------------------------------------------------
-- 3. Table RLS policies: add is_not_suspended() guards
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS notifications_own_update ON public.notifications;
CREATE POLICY notifications_own_update ON public.notifications
  FOR UPDATE TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    AND (SELECT private.is_not_suspended())
  )
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND (SELECT private.is_not_suspended())
  );

DROP POLICY IF EXISTS tenant_apps_insert ON public.tenant_applications;
CREATE POLICY tenant_apps_insert ON public.tenant_applications
  FOR INSERT TO authenticated
  WITH CHECK (
    applicant_user_id = (SELECT auth.uid())
    AND (SELECT private.is_not_suspended())
    AND status = 'pending'
    AND reviewed_by_user_id IS NULL
    AND approved_tenant_id IS NULL
  );

DROP POLICY IF EXISTS tenant_apps_update ON public.tenant_applications;
CREATE POLICY tenant_apps_update ON public.tenant_applications
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_super_admin())
    OR (
      applicant_user_id = (SELECT auth.uid())
      AND (SELECT private.is_not_suspended())
      AND status = 'pending'
    )
  )
  WITH CHECK (
    (SELECT private.is_super_admin())
    OR (
      applicant_user_id = (SELECT auth.uid())
      AND (SELECT private.is_not_suspended())
      AND status IN ('pending', 'cancelled')
      AND reviewed_by_user_id IS NULL
      AND approved_tenant_id IS NULL
    )
  );

-- ---------------------------------------------------------------------------
-- 4. Harden private.prevent_profile_privilege_escalation() (lock email & id)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_super_admin()) THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.email IS DISTINCT FROM OLD.email
       OR NEW.role IS DISTINCT FROM OLD.role
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.is_suspended IS DISTINCT FROM OLD.is_suspended THEN
      RAISE EXCEPTION 'Only super_admin or service_role may modify id, email, role, tenant_id, or is_suspended'
        USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_profile_privilege_escalation() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Harden private.guard_tenant_application()
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_tenant_application()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_doc_regex constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[a-z0-9._-]{4,120}\.(jpg|jpeg|png|webp|pdf)$';
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_super_admin()) THEN
    IF NOT (SELECT private.is_not_suspended()) THEN
      RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;

    IF TG_OP = 'INSERT' THEN
      IF char_length(trim(COALESCE(NEW.owner_name, ''))) < 2
         OR char_length(trim(COALESCE(NEW.owner_email, ''))) < 5
         OR strpos(COALESCE(NEW.owner_email, ''), '@') = 0
         OR char_length(trim(COALESCE(NEW.owner_phone, ''))) < 8
         OR char_length(trim(COALESCE(NEW.address, ''))) < 6 THEN
        RAISE EXCEPTION 'invalid_application_contact' USING ERRCODE = '22023';
      END IF;

      -- Force clean server-controlled review/audit columns on creation.
      NEW.review_note := NULL;
      NEW.reviewed_at := NULL;
      NEW.reviewed_by_user_id := NULL;
      NEW.approved_tenant_id := NULL;
      NEW.created_at := now();

      -- Strict lowercase KYC doc syntax + Storage ownership check.
      IF NEW.business_doc_path IS NOT NULL THEN
        NEW.business_doc_path := trim(NEW.business_doc_path);
        IF NEW.business_doc_path = ''
           OR char_length(NEW.business_doc_path) > 255
           OR strpos(NEW.business_doc_path, '..') > 0
           OR strpos(NEW.business_doc_path, E'\\') > 0
           OR left(NEW.business_doc_path, char_length(NEW.applicant_user_id::text) + 1) <> NEW.applicant_user_id::text || '/'
           OR NEW.business_doc_path !~ v_doc_regex THEN
          RAISE EXCEPTION 'invalid_kyc_doc_path' USING ERRCODE = '22023';
        END IF;

        IF NOT EXISTS (
          SELECT 1 FROM storage.objects o
          WHERE o.bucket_id = 'kyc-documents'
            AND o.name = NEW.business_doc_path
            AND COALESCE(o.owner_id, o.owner::text) = NEW.applicant_user_id::text
        ) THEN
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
           OR NEW.tax_doc_path !~ v_doc_regex THEN
          RAISE EXCEPTION 'invalid_kyc_doc_path' USING ERRCODE = '22023';
        END IF;

        IF NOT EXISTS (
          SELECT 1 FROM storage.objects o
          WHERE o.bucket_id = 'kyc-documents'
            AND o.name = NEW.tax_doc_path
            AND COALESCE(o.owner_id, o.owner::text) = NEW.applicant_user_id::text
        ) THEN
          RAISE EXCEPTION 'invalid_kyc_doc_path' USING ERRCODE = '22023';
        END IF;
      END IF;

      -- Fail-closed authoritative server-side package pricing (INSERT only so legacy rows remain cancellable).
      NEW.package_price := CASE NEW.package_code
        WHEN 'free_partner' THEN 0
        WHEN 'monthly' THEN 99000
        WHEN 'yearly' THEN 990000
        ELSE NULL
      END;
      IF NEW.package_price IS NULL THEN
        RAISE EXCEPTION 'invalid_package_code' USING ERRCODE = '22023';
      END IF;
    END IF;

    IF TG_OP = 'UPDATE' THEN
      IF OLD.status IS DISTINCT FROM 'pending' OR NEW.status IS DISTINCT FROM 'cancelled' THEN
        RAISE EXCEPTION 'application_update_forbidden' USING ERRCODE = '42501';
      END IF;

      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.created_at IS DISTINCT FROM OLD.created_at
         OR NEW.applicant_user_id IS DISTINCT FROM OLD.applicant_user_id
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

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_application() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Harden private.guard_notification_read_only() (is_super_admin + lock id)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_notification_read_only()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_super_admin()) THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.reservation_id IS DISTINCT FROM OLD.reservation_id
       OR NEW.category IS DISTINCT FROM OLD.category
       OR NEW.title IS DISTINCT FROM OLD.title
       OR NEW.body IS DISTINCT FROM OLD.body
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'notification_fields_immutable' USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_notification_read_only() FROM PUBLIC, anon, authenticated;
