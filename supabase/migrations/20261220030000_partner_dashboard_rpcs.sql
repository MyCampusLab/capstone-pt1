-- Migration 14: Partner Dashboard Summary RPC & Least-Privilege Operational Toggle
-- Strictly non-destructive (CREATE OR REPLACE FUNCTION only; zero DROP/TRUNCATE).
-- Security notes:
--   - get_partner_dashboard_summary runs SECURITY INVOKER so existing RLS enforces row isolation.
--   - set_tenant_operational_status runs SECURITY DEFINER strictly to let cashiers toggle ONLY
--     tenants.is_open without granting broad UPDATE RLS on public.tenants.

-- ---------------------------------------------------------------------------
-- 1. public.get_partner_dashboard_summary(p_tenant_id uuid)
--    Computes server-side WIB today KPIs, actionable tile badges, and next schedule
--    in one round-trip using deterministic latest-payment ordering.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_dashboard_summary(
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
  v_tenant record;
  v_verification_today integer := 0;
  v_scheduled_today integer := 0;
  v_active_today integer := 0;
  v_unpaid_today integer := 0;
  v_completed_today integer := 0;
  v_cancelled_today integer := 0;
  v_proof_submitted_total integer := 0;
  v_unmatched_count integer := 0;
  v_pending_refunds integer := 0;
  v_next_schedule jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_tenant_id' USING ERRCODE = '22023';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(p_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT
    t.id,
    t.name,
    t.slug,
    t.is_open,
    t.is_active,
    t.open_time,
    t.close_time,
    t.default_off_day
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_today_wib := (now() AT TIME ZONE 'Asia/Jakarta')::date;

  -- 6 mutually exclusive today KPIs (server-side WIB date)
  SELECT
    COUNT(*) FILTER (
      WHERE q.status = 'waiting' AND p.status = 'proof_submitted'
    )::integer,
    COUNT(*) FILTER (
      WHERE q.status IN ('checked_in', 'on_hold')
         OR (q.status = 'waiting' AND p.status = 'verified')
    )::integer,
    COUNT(*) FILTER (
      WHERE q.status = 'in_service'
    )::integer,
    COUNT(*) FILTER (
      WHERE q.status = 'waiting'
        AND COALESCE(p.status, 'pending') NOT IN ('proof_submitted', 'verified')
    )::integer,
    COUNT(*) FILTER (
      WHERE q.status = 'completed'
    )::integer,
    COUNT(*) FILTER (
      WHERE q.status = 'cancelled'
    )::integer
  INTO
    v_verification_today,
    v_scheduled_today,
    v_active_today,
    v_unpaid_today,
    v_completed_today,
    v_cancelled_today
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.status
    FROM public.payments py
    WHERE py.reservation_id = q.id
      AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = v_today_wib;

  -- Pending proofs across all dates so advance bookings stay visible in badge
  SELECT COUNT(*)::integer
  INTO v_proof_submitted_total
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.status
    FROM public.payments py
    WHERE py.reservation_id = q.id
      AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id
    AND q.status = 'waiting'
    AND p.status = 'proof_submitted';

  SELECT COUNT(*)::integer
  INTO v_unmatched_count
  FROM public.unmatched_payment_notifications u
  WHERE u.tenant_id = p_tenant_id
    AND u.is_reconciled = false;

  SELECT COUNT(*)::integer
  INTO v_pending_refunds
  FROM public.queue_reservations q
  WHERE q.tenant_id = p_tenant_id
    AND q.status = 'cancellation_requested';

  SELECT jsonb_build_object(
    'reservation_id', q.id,
    'ticket_number', q.ticket_number,
    'customer_name', q.customer_name,
    'status', q.status,
    'estimated_start_time', q.estimated_start_time,
    'estimated_duration', q.estimated_duration,
    'barber_name', b.name,
    'chair_number', b.chair_number,
    'service_name', s.name,
    'arrived_at', q.arrived_at,
    'is_smart_dispatch', q.is_smart_dispatch
  )
  INTO v_next_schedule
  FROM public.queue_reservations q
  LEFT JOIN public.barbers b
    ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
  LEFT JOIN public.services s
    ON s.id = q.service_id AND s.tenant_id = q.tenant_id
  WHERE q.tenant_id = p_tenant_id
    AND q.queue_date = v_today_wib
    AND q.status IN ('checked_in', 'in_service', 'on_hold')
  ORDER BY
    CASE q.status
      WHEN 'checked_in' THEN 0
      WHEN 'in_service' THEN 1
      ELSE 2
    END ASC,
    q.estimated_start_time ASC,
    q.created_at ASC
  LIMIT 1;

  RETURN jsonb_build_object(
    'tenant_id', v_tenant.id,
    'tenant_name', v_tenant.name,
    'tenant_slug', v_tenant.slug,
    'is_open', v_tenant.is_open,
    'is_active', v_tenant.is_active,
    'open_time', to_char(v_tenant.open_time, 'HH24:MI'),
    'close_time', to_char(v_tenant.close_time, 'HH24:MI'),
    'default_off_day', v_tenant.default_off_day,
    'today_wib', to_char(v_today_wib, 'YYYY-MM-DD'),
    'verification_today', v_verification_today,
    'scheduled_today', v_scheduled_today,
    'active_today', v_active_today,
    'unpaid_today', v_unpaid_today,
    'completed_today', v_completed_today,
    'cancelled_today', v_cancelled_today,
    'proof_submitted_total', v_proof_submitted_total,
    'unmatched_payments_count', v_unmatched_count,
    'pending_verification_badge', v_proof_submitted_total + v_unmatched_count,
    'live_queue_badge', v_scheduled_today + v_active_today,
    'pending_refunds_badge', v_pending_refunds,
    'next_schedule', v_next_schedule
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_dashboard_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_dashboard_summary(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. public.set_tenant_operational_status(p_tenant_id uuid, p_is_open boolean)
--    Narrow SECURITY DEFINER helper so cashier/admin_owner/super_admin can
--    flip ONLY tenants.is_open on an active tenant.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_tenant_operational_status(
  p_tenant_id uuid,
  p_is_open boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tenant record;
  v_updated_at timestamptz;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_tenant_id IS NULL OR p_is_open IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF NOT (SELECT private.is_tenant_cashier_or_admin(p_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  SELECT t.id, t.is_open, t.is_active, t.updated_at
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT v_tenant.is_active THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  UPDATE public.tenants
  SET is_open = p_is_open
  WHERE id = p_tenant_id
  RETURNING updated_at INTO v_updated_at;

  RETURN jsonb_build_object(
    'tenant_id', p_tenant_id,
    'is_open', p_is_open,
    'updated_at', v_updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_tenant_operational_status(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_tenant_operational_status(uuid, boolean) TO authenticated;
