-- Migration 40: Exclude reserve chairs from Super Admin active_barbers_count
-- Aligns Super Admin Tenant Health counts with Customer Discovery & Smart Dispatch.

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
  ) INTO v_kpis;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.status_rank ASC, sub.created_at DESC, sub.id DESC),
    '[]'::jsonb
  ) INTO v_applications
  FROM (
    SELECT
      CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END AS status_rank,
      a.created_at, a.id,
      jsonb_build_object(
        'id', a.id, 'applicant_user_id', a.applicant_user_id,
        'business_name', a.business_name, 'legal_name', a.legal_name,
        'owner_name', a.owner_name, 'owner_email', a.owner_email,
        'owner_phone', a.owner_phone, 'address', a.address, 'tax_id', a.tax_id,
        'business_doc_path', a.business_doc_path, 'tax_doc_path', a.tax_doc_path,
        'package_code', a.package_code, 'package_price', a.package_price,
        'status', a.status, 'review_note', a.review_note,
        'reviewed_at', a.reviewed_at, 'approved_tenant_id', a.approved_tenant_id,
        'created_at', a.created_at
      ) AS row_obj
    FROM public.tenant_applications a
    ORDER BY CASE WHEN a.status = 'pending' THEN 0 ELSE 1 END ASC, a.created_at DESC, a.id DESC
    LIMIT 100
  ) sub;

  SELECT COALESCE(
    jsonb_agg(t_sub.row_obj ORDER BY t_sub.is_active DESC, lower(t_sub.name) ASC, t_sub.id ASC),
    '[]'::jsonb
  ) INTO v_tenants
  FROM (
    SELECT
      t.id, t.is_active, t.name,
      jsonb_build_object(
        'id', t.id, 'slug', t.slug, 'name', t.name,
        'owner_name', t.owner_name, 'phone', t.phone, 'address', t.address,
        'open_time', to_char(t.open_time, 'HH24:MI'),
        'close_time', to_char(t.close_time, 'HH24:MI'),
        'chairs_count', t.chairs_count, 'is_open', t.is_open, 'is_active', t.is_active,
        'has_qris', (NULLIF(trim(COALESCE(tps.qris_raw_payload, '')), '') IS NOT NULL),
        'active_barbers_count', COALESCE(bc.active_barbers_count, 0),
        'staff_count', COALESCE(sc.staff_count, 0),
        'live_queue_count', COALESCE(qc.live_queue_count, 0),
        'completed_today_count', COALESCE(qc.completed_today_count, 0),
        'subscription_tier', t.subscription_tier,
        'subscription_status', t.subscription_status,
        'max_active_barbers', t.max_active_barbers,
        'subscription_expires_at', t.subscription_expires_at,
        'grace_period_ends_at', t.grace_period_ends_at,
        'allow_pay_at_shop', t.allow_pay_at_shop,
        'created_at', t.created_at
      ) AS row_obj
    FROM public.tenants t
    LEFT JOIN public.tenant_payment_secrets tps ON tps.tenant_id = t.id
    LEFT JOIN (
      SELECT
        tenant_id,
        COUNT(*) FILTER (WHERE is_active = true AND is_reserve_chair = false)::integer AS active_barbers_count
      FROM public.barbers GROUP BY tenant_id
    ) bc ON bc.tenant_id = t.id
    LEFT JOIN (
      SELECT tenant_id, COUNT(*) FILTER (WHERE is_suspended = false)::integer AS staff_count
      FROM public.profiles
      WHERE role IN ('admin_owner', 'cashier', 'barberman') AND tenant_id IS NOT NULL
      GROUP BY tenant_id
    ) sc ON sc.tenant_id = t.id
    LEFT JOIN (
      SELECT
        tenant_id,
        COUNT(*) FILTER (WHERE status IN ('in_service', 'checked_in', 'on_hold'))::integer AS live_queue_count,
        COUNT(*) FILTER (WHERE status = 'completed')::integer AS completed_today_count
      FROM public.queue_reservations WHERE queue_date = v_today_wib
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
