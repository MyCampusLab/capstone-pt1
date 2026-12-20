-- Migration 31: Harden Tahap 3.7 SuperAdminConsoleScreen (QA Audit 9ff02b99 fixes)
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE; zero new SECURITY DEFINER RPCs).
-- Fixes: H1, H2, M1, M2, M3, M4, M5, L3, L4, L7, L8.
-- Preserves supabase db advisors strictly at 0 ERROR, 18 WARN.

-- ---------------------------------------------------------------------------
-- 1. M5: Restore REPLICA IDENTITY DEFAULT on public.tenants so Realtime does
--    not broadcast old qris_raw_payload/bank_account_info tuples unnecessarily.
-- ---------------------------------------------------------------------------
ALTER TABLE public.tenants REPLICA IDENTITY DEFAULT;

-- ---------------------------------------------------------------------------
-- 2. H2, L7 & L8: Replace pure-JWT is_super_admin() with live-profile
--    private.is_live_super_admin() across read/storage policies and triggers.
--    Note: profiles_self_or_admin_select stays pure-JWT to prevent RLS recursion.
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS storage_kyc_docs_select ON storage.objects;
CREATE POLICY storage_kyc_docs_select ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'kyc-documents'
    AND (
      (storage.foldername(name))[1] = (SELECT auth.uid())::text
      OR (SELECT private.is_live_super_admin())
    )
  );

DROP POLICY IF EXISTS storage_kyc_docs_update ON storage.objects;
CREATE POLICY storage_kyc_docs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'kyc-documents'
    AND (SELECT private.is_live_super_admin())
  )
  WITH CHECK (
    bucket_id = 'kyc-documents'
    AND (SELECT private.is_live_super_admin())
  );

DROP POLICY IF EXISTS tenant_apps_select ON public.tenant_applications;
CREATE POLICY tenant_apps_select ON public.tenant_applications
  FOR SELECT TO authenticated
  USING (
    applicant_user_id = (SELECT auth.uid())
    OR (SELECT private.is_live_super_admin())
  );

DROP POLICY IF EXISTS tenant_apps_update ON public.tenant_applications;
CREATE POLICY tenant_apps_update ON public.tenant_applications
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_live_super_admin())
    OR (
      applicant_user_id = (SELECT auth.uid())
      AND (SELECT private.is_not_suspended())
      AND status = 'pending'
    )
  )
  WITH CHECK (
    (SELECT private.is_live_super_admin())
    OR (
      applicant_user_id = (SELECT auth.uid())
      AND (SELECT private.is_not_suspended())
      AND status IN ('pending', 'cancelled')
      AND reviewed_by_user_id IS NULL
      AND reviewed_at IS NULL
      AND review_note IS NULL
      AND approved_tenant_id IS NULL
    )
  );

DROP POLICY IF EXISTS tenants_auth_read ON public.tenants;
CREATE POLICY tenants_auth_read ON public.tenants
  FOR SELECT TO authenticated
  USING (
    is_active = true
    OR (SELECT private.is_tenant_staff(id))
    OR (SELECT private.is_live_super_admin())
  );

DROP POLICY IF EXISTS notifications_select ON public.notifications;
CREATE POLICY notifications_select ON public.notifications
  FOR SELECT TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_live_super_admin())
  );

DROP POLICY IF EXISTS queues_select ON public.queue_reservations;
CREATE POLICY queues_select ON public.queue_reservations
  FOR SELECT TO authenticated
  USING (
    customer_id = (SELECT auth.uid())
    OR (SELECT private.is_live_super_admin())
    OR (
      (SELECT private.is_not_suspended())
      AND (SELECT private.jwt_role()) IN ('admin_owner', 'cashier')
      AND (SELECT private.jwt_tenant_id()) = tenant_id
    )
    OR (
      (SELECT private.is_not_suspended())
      AND (SELECT private.jwt_role()) = 'barberman'
      AND (SELECT private.jwt_tenant_id()) = tenant_id
      AND EXISTS (
        SELECT 1
        FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND pr.role = 'barberman'
          AND pr.tenant_id = queue_reservations.tenant_id
      )
      AND EXISTS (
        SELECT 1
        FROM public.barbers b
        WHERE b.id = queue_reservations.barber_id
          AND b.tenant_id = queue_reservations.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

CREATE OR REPLACE FUNCTION private.guard_tenant_application()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_doc_regex constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[a-z0-9._-]{4,120}\.(jpg|jpeg|png|webp|pdf)$';
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_live_super_admin()) THEN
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

      NEW.review_note := NULL;
      NEW.reviewed_at := NULL;
      NEW.reviewed_by_user_id := NULL;
      NEW.approved_tenant_id := NULL;
      NEW.created_at := now();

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

CREATE OR REPLACE FUNCTION private.guard_notification_read_only()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_live_super_admin()) THEN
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

-- ---------------------------------------------------------------------------
-- 3. L3: Active-only staff_count & explicit LIMIT on tenants in get_super_admin_console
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
        'has_qris', (NULLIF(trim(COALESCE(t.qris_raw_payload, '')), '') IS NOT NULL),
        'active_barbers_count', COALESCE(bc.active_barbers_count, 0),
        'staff_count', COALESCE(sc.staff_count, 0),
        'live_queue_count', COALESCE(qc.live_queue_count, 0),
        'completed_today_count', COALESCE(qc.completed_today_count, 0),
        'created_at', t.created_at
      ) AS row_obj
    FROM public.tenants t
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

-- ---------------------------------------------------------------------------
-- 4. M3: Pad short auto-slug & catch unique_violation cleanly on approve_tenant_application
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.approve_tenant_application(
  p_application_id uuid,
  p_slug text DEFAULT NULL,
  p_review_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_admin_uid uuid;
  v_app public.tenant_applications%ROWTYPE;
  v_applicant public.profiles%ROWTYPE;
  v_clean_note text := NULLIF(private.sanitize_note(p_review_note), '');
  v_slug text;
  v_tenant_id uuid;
  v_webhook_secret text;
  v_constraint text;
BEGIN
  v_admin_uid := private.assert_live_super_admin();

  IF p_application_id IS NULL THEN
    RAISE EXCEPTION 'invalid_application_id' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 500 THEN
    RAISE EXCEPTION 'invalid_review_note' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_app:' || p_application_id::text, 0));

  SELECT *
  INTO v_app
  FROM public.tenant_applications a
  WHERE a.id = p_application_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'application_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_app.status <> 'pending' THEN
    RAISE EXCEPTION 'application_not_pending' USING ERRCODE = 'P0001';
  END IF;

  SELECT *
  INTO v_applicant
  FROM public.profiles p
  WHERE p.id = v_app.applicant_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'applicant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_applicant.is_suspended THEN
    RAISE EXCEPTION 'applicant_suspended' USING ERRCODE = 'P0001';
  END IF;

  IF v_applicant.role <> 'customer' OR v_applicant.tenant_id IS NOT NULL THEN
    RAISE EXCEPTION 'applicant_already_partner' USING ERRCODE = 'P0001';
  END IF;

  v_slug := lower(trim(COALESCE(p_slug, '')));
  IF v_slug = '' THEN
    v_slug := lower(regexp_replace(trim(v_app.business_name), '[^a-zA-Z0-9]+', '-', 'g'));
    v_slug := regexp_replace(v_slug, '^-+|-+$', '', 'g');
    v_slug := left(v_slug, 64);
    v_slug := regexp_replace(v_slug, '-+$', '');
    IF char_length(v_slug) < 3 THEN
      v_slug := replace(v_slug, '-', '') || 'barber';
    END IF;
  END IF;

  IF v_slug !~ '^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$' THEN
    RAISE EXCEPTION 'invalid_tenant_slug' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (SELECT 1 FROM public.tenants t WHERE t.slug = v_slug) THEN
    RAISE EXCEPTION 'tenant_slug_taken' USING ERRCODE = '23505';
  END IF;

  BEGIN
    INSERT INTO public.tenants (
      slug,
      name,
      legal_name,
      owner_name,
      address,
      phone,
      is_open,
      is_active
    )
    VALUES (
      v_slug,
      left(trim(v_app.business_name), 120),
      NULLIF(trim(COALESCE(v_app.legal_name, '')), ''),
      left(trim(v_app.owner_name), 120),
      trim(v_app.address),
      trim(v_app.owner_phone),
      true,
      true
    )
    RETURNING id INTO v_tenant_id;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'tenants_slug_key' THEN
        RAISE EXCEPTION 'tenant_slug_taken' USING ERRCODE = '23505';
      END IF;
      RAISE;
  END;

  v_webhook_secret := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret)
  VALUES (v_tenant_id, v_webhook_secret);

  UPDATE public.profiles
  SET
    role = 'admin_owner',
    tenant_id = v_tenant_id
  WHERE id = v_applicant.id;

  UPDATE public.tenant_applications
  SET
    status = 'approved',
    review_note = v_clean_note,
    reviewed_by_user_id = v_admin_uid,
    reviewed_at = now(),
    approved_tenant_id = v_tenant_id
  WHERE id = v_app.id;

  INSERT INTO public.notifications (
    user_id,
    tenant_id,
    category,
    title,
    body
  )
  VALUES (
    v_applicant.id,
    v_tenant_id,
    'tenant',
    'Kemitraan Disetujui',
    'Selamat, toko ' || left(trim(v_app.business_name), 80)
      || ' telah aktif. Silakan masuk ulang di aplikasi Mitra dengan akun ini.'
  );

  RETURN jsonb_build_object(
    'application_id', v_app.id,
    'tenant_id', v_tenant_id,
    'tenant_slug', v_slug,
    'applicant_user_id', v_applicant.id,
    'status', 'approved'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.approve_tenant_application(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_tenant_application(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. M2: Broadcast total_matching/truncated + 60s duplicate-title cooldown
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.send_super_admin_broadcast(
  p_target_scope text,
  p_title text,
  p_body text,
  p_tenant_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_clean_scope text := lower(trim(COALESCE(p_target_scope, '')));
  v_clean_title text := NULLIF(private.sanitize_note(p_title), '');
  v_clean_body text := NULLIF(private.sanitize_note(p_body), '');
  v_sent_at timestamptz := now();
  v_total_matching integer := 0;
  v_count integer := 0;
BEGIN
  PERFORM private.assert_live_super_admin();

  IF v_clean_scope NOT IN ('all_partners', 'tenant_staff', 'all_customers', 'all_users') THEN
    RAISE EXCEPTION 'invalid_broadcast_scope' USING ERRCODE = '22023';
  END IF;

  IF v_clean_title IS NULL
     OR char_length(v_clean_title) < 3
     OR char_length(v_clean_title) > 100
     OR v_clean_body IS NULL
     OR char_length(v_clean_body) < 5
     OR char_length(v_clean_body) > 400 THEN
    RAISE EXCEPTION 'invalid_broadcast_content' USING ERRCODE = '22023';
  END IF;

  IF v_clean_scope = 'tenant_staff' THEN
    IF p_tenant_id IS NULL THEN
      RAISE EXCEPTION 'invalid_tenant_id' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = p_tenant_id) THEN
      RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('sa_broadcast:' || v_clean_scope, 0));

  IF EXISTS (
    SELECT 1
    FROM public.notifications n
    WHERE n.category = 'system'
      AND n.title = v_clean_title
      AND n.created_at > (v_sent_at - interval '60 seconds')
  ) THEN
    RAISE EXCEPTION 'broadcast_cooldown_active' USING ERRCODE = 'P0001';
  END IF;

  SELECT COUNT(*)::integer
  INTO v_total_matching
  FROM public.profiles pr
  WHERE pr.is_suspended = false
    AND (
      (v_clean_scope = 'all_partners' AND pr.role IN ('admin_owner', 'cashier', 'barberman'))
      OR (v_clean_scope = 'tenant_staff' AND pr.tenant_id = p_tenant_id AND pr.role IN ('admin_owner', 'cashier', 'barberman'))
      OR (v_clean_scope = 'all_customers' AND pr.role = 'customer')
      OR (v_clean_scope = 'all_users' AND pr.role IN ('customer', 'admin_owner', 'cashier', 'barberman'))
    );

  WITH recipients AS (
    SELECT pr.id AS user_id, pr.tenant_id
    FROM public.profiles pr
    WHERE pr.is_suspended = false
      AND (
        (v_clean_scope = 'all_partners' AND pr.role IN ('admin_owner', 'cashier', 'barberman'))
        OR (v_clean_scope = 'tenant_staff' AND pr.tenant_id = p_tenant_id AND pr.role IN ('admin_owner', 'cashier', 'barberman'))
        OR (v_clean_scope = 'all_customers' AND pr.role = 'customer')
        OR (v_clean_scope = 'all_users' AND pr.role IN ('customer', 'admin_owner', 'cashier', 'barberman'))
      )
    ORDER BY pr.created_at ASC, pr.id ASC
    LIMIT 500
  ),
  inserted AS (
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      category,
      title,
      body,
      created_at
    )
    SELECT
      r.user_id,
      CASE WHEN v_clean_scope = 'tenant_staff' THEN p_tenant_id ELSE r.tenant_id END,
      'system',
      v_clean_title,
      v_clean_body,
      v_sent_at
    FROM recipients r
    RETURNING 1
  )
  SELECT COUNT(*)::integer INTO v_count FROM inserted;

  RETURN jsonb_build_object(
    'recipients_count', v_count,
    'total_matching', v_total_matching,
    'truncated', (v_total_matching > 500),
    'target_scope', v_clean_scope,
    'sent_at', v_sent_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.send_super_admin_broadcast(text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_super_admin_broadcast(text, text, text, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. H1, M1 & L4: Daily per-tenant variance grouping + inner ORDER BY before LIMIT 50
--    + tenant_summaries honoring p_tenant_id
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_super_admin_thesis_lab(
  p_tenant_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_accuracy jsonb;
  v_latency jsonb;
  v_smart jsonb;
  v_manual jsonb;
  v_overall_var numeric(12, 2) := 0;
  v_overall_std numeric(12, 2) := 0;
  v_barber_workloads jsonb;
  v_tenant_summaries jsonb;
BEGIN
  PERFORM private.assert_live_super_admin();

  IF p_tenant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.tenants t WHERE t.id = p_tenant_id
  ) THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT jsonb_build_object(
    'sample_count', COUNT(q.id)::integer,
    'mae_minutes_rounded', ROUND(AVG(ABS(q.actual_duration - q.estimated_duration))::numeric, 2),
    'mae_minutes_crisp', ROUND(AVG(ABS(q.actual_duration - q.fuzzy_crisp_duration))::numeric, 2),
    'mape_percentage', ROUND(
      AVG(ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0)::numeric,
      2
    ),
    'meets_mae_target', (
      COUNT(q.id) > 0
      AND AVG(ABS(q.actual_duration - q.estimated_duration)) < 4.0
    ),
    'meets_mape_target', (
      COUNT(q.id) > 0
      AND AVG(ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0) < 15.0
    ),
    'passes_thesis_target', (
      COUNT(q.id) > 0
      AND AVG(ABS(q.actual_duration - q.estimated_duration)) < 4.0
      AND AVG(ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0) < 15.0
    )
  )
  INTO v_accuracy
  FROM public.queue_reservations q
  WHERE q.status = 'completed'
    AND q.actual_duration IS NOT NULL
    AND q.actual_duration > 0
    AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id);

  SELECT jsonb_build_object(
    'sample_count', COUNT(q.booking_latency_ms)::integer,
    'avg_latency_ms', ROUND(AVG(q.booking_latency_ms)::numeric, 2),
    'p50_latency_ms', ROUND(
      PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric,
      2
    ),
    'p95_latency_ms', ROUND(
      PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric,
      2
    ),
    'p99_latency_ms', ROUND(
      PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric,
      2
    ),
    'max_latency_ms', ROUND(MAX(q.booking_latency_ms)::numeric, 2),
    'pct_under_50ms', ROUND(
      (
        COUNT(*) FILTER (WHERE q.booking_latency_ms < 50.0)::numeric
        / NULLIF(COUNT(q.booking_latency_ms), 0)
      ) * 100.0,
      2
    ),
    'meets_latency_target', (
      COUNT(q.booking_latency_ms) > 0
      AND PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY q.booking_latency_ms) < 50.0
    )
  )
  INTO v_latency
  FROM public.queue_reservations q
  WHERE q.booking_latency_ms IS NOT NULL
    AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id);

  -- H1: Align variance calculation with v_skripsi_workload_variance (per tenant + queue_date + barber).
  WITH daily_smart AS (
    SELECT
      q.tenant_id,
      q.queue_date,
      q.barber_id,
      COUNT(q.id)::integer AS cuts,
      COALESCE(SUM(q.actual_duration), 0)::numeric(12, 2) AS total_min
    FROM public.queue_reservations q
    WHERE q.status = 'completed'
      AND q.actual_duration IS NOT NULL
      AND q.actual_duration > 0
      AND q.is_smart_dispatch = true
      AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id)
    GROUP BY q.tenant_id, q.queue_date, q.barber_id
  ),
  per_day_smart AS (
    SELECT
      tenant_id,
      queue_date,
      COUNT(barber_id)::integer AS active_barbers,
      SUM(cuts)::integer AS total_cuts,
      AVG(total_min) AS avg_min,
      COALESCE(VAR_POP(total_min), 0) AS var_min,
      COALESCE(STDDEV_POP(total_min), 0) AS std_min,
      MIN(total_min) AS min_min,
      MAX(total_min) AS max_min
    FROM daily_smart
    GROUP BY tenant_id, queue_date
  )
  SELECT jsonb_build_object(
    'active_barbers', COALESCE((SELECT COUNT(DISTINCT barber_id)::integer FROM daily_smart), 0),
    'total_cuts', COALESCE(SUM(total_cuts), 0)::integer,
    'avg_minutes_per_barber', ROUND(COALESCE(AVG(avg_min), 0)::numeric, 2),
    'variance_minutes_sq', ROUND(COALESCE(AVG(var_min), 0)::numeric, 2),
    'stddev_minutes', ROUND(COALESCE(AVG(std_min), 0)::numeric, 2),
    'min_minutes', ROUND(COALESCE(MIN(min_min), 0)::numeric, 2),
    'max_minutes', ROUND(COALESCE(MAX(max_min), 0)::numeric, 2)
  )
  INTO v_smart
  FROM per_day_smart;

  WITH daily_manual AS (
    SELECT
      q.tenant_id,
      q.queue_date,
      q.barber_id,
      COUNT(q.id)::integer AS cuts,
      COALESCE(SUM(q.actual_duration), 0)::numeric(12, 2) AS total_min
    FROM public.queue_reservations q
    WHERE q.status = 'completed'
      AND q.actual_duration IS NOT NULL
      AND q.actual_duration > 0
      AND q.is_smart_dispatch = false
      AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id)
    GROUP BY q.tenant_id, q.queue_date, q.barber_id
  ),
  per_day_manual AS (
    SELECT
      tenant_id,
      queue_date,
      COUNT(barber_id)::integer AS active_barbers,
      SUM(cuts)::integer AS total_cuts,
      AVG(total_min) AS avg_min,
      COALESCE(VAR_POP(total_min), 0) AS var_min,
      COALESCE(STDDEV_POP(total_min), 0) AS std_min,
      MIN(total_min) AS min_min,
      MAX(total_min) AS max_min
    FROM daily_manual
    GROUP BY tenant_id, queue_date
  )
  SELECT jsonb_build_object(
    'active_barbers', COALESCE((SELECT COUNT(DISTINCT barber_id)::integer FROM daily_manual), 0),
    'total_cuts', COALESCE(SUM(total_cuts), 0)::integer,
    'avg_minutes_per_barber', ROUND(COALESCE(AVG(avg_min), 0)::numeric, 2),
    'variance_minutes_sq', ROUND(COALESCE(AVG(var_min), 0)::numeric, 2),
    'stddev_minutes', ROUND(COALESCE(AVG(std_min), 0)::numeric, 2),
    'min_minutes', ROUND(COALESCE(MIN(min_min), 0)::numeric, 2),
    'max_minutes', ROUND(COALESCE(MAX(max_min), 0)::numeric, 2)
  )
  INTO v_manual
  FROM per_day_manual;

  WITH daily_all AS (
    SELECT
      q.tenant_id,
      q.queue_date,
      q.barber_id,
      COALESCE(SUM(q.actual_duration), 0)::numeric(12, 2) AS total_min
    FROM public.queue_reservations q
    WHERE q.status = 'completed'
      AND q.actual_duration IS NOT NULL
      AND q.actual_duration > 0
      AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id)
    GROUP BY q.tenant_id, q.queue_date, q.barber_id
  ),
  per_day_all AS (
    SELECT
      COALESCE(VAR_POP(total_min), 0) AS var_min,
      COALESCE(STDDEV_POP(total_min), 0) AS std_min
    FROM daily_all
    GROUP BY tenant_id, queue_date
  )
  SELECT
    ROUND(COALESCE(AVG(var_min), 0)::numeric, 2),
    ROUND(COALESCE(AVG(std_min), 0)::numeric, 2)
  INTO v_overall_var, v_overall_std
  FROM per_day_all;

  -- M1: Sort inside subquery before LIMIT 50.
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'barber_id', bw.barber_id,
        'barber_name', bw.barber_name,
        'tenant_name', bw.tenant_name,
        'chair_number', bw.chair_number,
        'completed_cuts', bw.completed_cuts,
        'total_minutes_worked', bw.total_minutes_worked,
        'smart_dispatch_cuts', bw.smart_dispatch_cuts,
        'manual_cuts', bw.manual_cuts
      )
      ORDER BY bw.total_minutes_worked DESC, bw.completed_cuts DESC, bw.barber_name ASC, bw.barber_id ASC
    ),
    '[]'::jsonb
  )
  INTO v_barber_workloads
  FROM (
    SELECT
      q.barber_id,
      COALESCE(b.name, 'Kapster') AS barber_name,
      t.name AS tenant_name,
      COALESCE(b.chair_number, 0) AS chair_number,
      COUNT(q.id)::integer AS completed_cuts,
      ROUND(COALESCE(SUM(q.actual_duration), 0)::numeric, 2) AS total_minutes_worked,
      COUNT(*) FILTER (WHERE q.is_smart_dispatch = true)::integer AS smart_dispatch_cuts,
      COUNT(*) FILTER (WHERE q.is_smart_dispatch = false)::integer AS manual_cuts
    FROM public.queue_reservations q
    JOIN public.tenants t ON t.id = q.tenant_id
    LEFT JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    WHERE q.status = 'completed'
      AND q.actual_duration IS NOT NULL
      AND q.actual_duration > 0
      AND (p_tenant_id IS NULL OR q.tenant_id = p_tenant_id)
    GROUP BY q.barber_id, b.name, t.name, b.chair_number
    ORDER BY
      ROUND(COALESCE(SUM(q.actual_duration), 0)::numeric, 2) DESC,
      COUNT(q.id)::integer DESC,
      COALESCE(b.name, 'Kapster') ASC,
      q.barber_id ASC
    LIMIT 50
  ) bw;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'tenant_id', m.tenant_id,
        'tenant_slug', m.tenant_slug,
        'tenant_name', m.tenant_name,
        'sample_count', m.sample_count,
        'mae_minutes_rounded', m.mae_minutes_rounded,
        'mape_percentage', m.mape_percentage,
        'avg_latency_ms', l.avg_latency_ms
      )
      ORDER BY lower(m.tenant_name) ASC, m.tenant_id ASC
    ),
    '[]'::jsonb
  )
  INTO v_tenant_summaries
  FROM public.v_skripsi_mae_mape m
  LEFT JOIN public.v_skripsi_latency_stats l ON l.tenant_id = m.tenant_id
  WHERE (p_tenant_id IS NULL OR m.tenant_id = p_tenant_id);

  RETURN jsonb_build_object(
    'tenant_id', p_tenant_id,
    'generated_at', now(),
    'accuracy', v_accuracy,
    'latency', v_latency,
    'workload_variance', jsonb_build_object(
      'smart_dispatch', v_smart,
      'manual_dispatch', v_manual,
      'overall_variance_minutes_sq', v_overall_var,
      'overall_stddev_minutes', v_overall_std
    ),
    'barber_workloads', v_barber_workloads,
    'tenant_summaries', v_tenant_summaries
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_super_admin_thesis_lab(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_super_admin_thesis_lab(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. M4: Single-query COUNT(*) OVER() + UU PDP customer_name pseudonymization
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_super_admin_thesis_export_rows(
  p_tenant_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_total_count integer := 0;
  v_rows jsonb;
BEGIN
  PERFORM private.assert_live_super_admin();

  IF p_tenant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.tenants t WHERE t.id = p_tenant_id
  ) THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT
    COALESCE(MAX(sub.total_cnt), 0)::integer,
    COALESCE(
      jsonb_agg(sub.row_obj ORDER BY sub.queue_date ASC, sub.actual_start_time ASC NULLS LAST, sub.reservation_id ASC),
      '[]'::jsonb
    )
  INTO v_total_count, v_rows
  FROM (
    SELECT
      COUNT(*) OVER()::integer AS total_cnt,
      e.queue_date,
      e.actual_start_time,
      e.reservation_id,
      jsonb_build_object(
        'reservation_id', e.reservation_id,
        'tenant_slug', e.tenant_slug,
        'tenant_name', e.tenant_name,
        'queue_date', to_char(e.queue_date, 'YYYY-MM-DD'),
        'ticket_number', e.ticket_number,
        'customer_name', 'Tamu-' || left(e.reservation_id::text, 8),
        'barber_name', e.barber_name,
        'chair_number', e.chair_number,
        'service_name', e.service_name,
        'x1_complexity', e.x1_complexity,
        'x2_barber_speed', e.x2_barber_speed,
        'z_crisp_min', e.z_crisp_min,
        'est_duration_min', e.est_duration_min,
        'actual_duration_min', e.actual_duration_min,
        'actual_duration_seconds', e.actual_duration_seconds,
        'abs_error_min', e.abs_error_min,
        'pct_error', e.pct_error,
        'is_smart_dispatch', e.is_smart_dispatch,
        'booking_type', e.booking_type,
        'booking_latency_ms', e.booking_latency_ms,
        'actual_start_time', e.actual_start_time,
        'actual_end_time', e.actual_end_time
      ) AS row_obj
    FROM public.v_skripsi_export_csv e
    WHERE (p_tenant_id IS NULL OR e.tenant_id = p_tenant_id)
    ORDER BY e.queue_date ASC, e.actual_start_time ASC NULLS LAST, e.reservation_id ASC
    LIMIT 5000
  ) sub;

  RETURN jsonb_build_object(
    'total_count', v_total_count,
    'truncated', (v_total_count > 5000),
    'rows', v_rows
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_super_admin_thesis_export_rows(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_super_admin_thesis_export_rows(uuid) TO authenticated;
