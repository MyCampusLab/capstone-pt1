-- Migration 15: Harden tenants owner update guard, live profile auth check,
-- advisory-locked operational switch, partial pending-action index, and deterministic next_schedule.
-- Strictly non-destructive (CREATE OR REPLACE, CREATE INDEX IF NOT EXISTS, zero DROP TABLE / TRUNCATE).
-- Fixes Independent QA Audit (37bc3be0): H1, M1, M2, M3, L2.

-- ---------------------------------------------------------------------------
-- 1. H1: Defense-in-depth trigger preventing non-super_admin mutation of
--    immutable / platform-governed columns on public.tenants.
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

    IF NOT OLD.is_active AND NEW.is_open IS DISTINCT FROM OLD.is_open THEN
      RAISE EXCEPTION 'tenant_inactive'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tenant_owner_update() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_tenants_guard_owner_update ON public.tenants;
CREATE TRIGGER trg_tenants_guard_owner_update
  BEFORE UPDATE ON public.tenants
  FOR EACH ROW EXECUTE FUNCTION private.guard_tenant_owner_update();

-- ---------------------------------------------------------------------------
-- 2. M3: Partial index for cross-date waiting / cancellation_requested badges
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_queue_tenant_pending_actions
  ON public.queue_reservations (tenant_id, status)
  WHERE status IN ('waiting', 'cancellation_requested');

-- ---------------------------------------------------------------------------
-- 3. M1 + L2: Harden get_partner_dashboard_summary with live profile check
--    and deterministic q.id ASC tie-breaker on next_schedule.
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
  v_uid uuid;
  v_profile record;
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

  IF NOT (SELECT private.is_tenant_cashier_or_admin(p_tenant_id)) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  -- Live profile verification closes JWT app_metadata staleness window on demotion/suspension.
  SELECT p.role, p.tenant_id, p.is_suspended
  INTO v_profile
  FROM public.profiles p
  WHERE p.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = p_tenant_id
    )
  ) THEN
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
    q.created_at ASC,
    q.id ASC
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
-- 4. M1 + M2: Harden set_tenant_operational_status with live profile check,
--    tenant_booking advisory lock alignment, FOR NO KEY UPDATE, and no-op skip.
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
  v_uid uuid;
  v_profile record;
  v_tenant record;
  v_updated_at timestamptz;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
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

  -- Live profile verification closes JWT app_metadata staleness window on demotion/suspension.
  SELECT p.role, p.tenant_id, p.is_suspended
  INTO v_profile
  FROM public.profiles p
  WHERE p.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF NOT (
    v_profile.role = 'super_admin'
    OR (
      v_profile.role IN ('admin_owner', 'cashier')
      AND v_profile.tenant_id = p_tenant_id
    )
  ) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  -- Matches global booking lock order so concurrent bookings serialize cleanly with store closure.
  PERFORM pg_advisory_xact_lock(hashtextextended('tenant_booking:' || p_tenant_id::text, 0));

  -- FOR NO KEY UPDATE avoids blocking child FK FOR KEY SHARE checks.
  SELECT t.id, t.is_open, t.is_active, t.updated_at
  INTO v_tenant
  FROM public.tenants t
  WHERE t.id = p_tenant_id
  FOR NO KEY UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT v_tenant.is_active THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  IF v_tenant.is_open = p_is_open THEN
    RETURN jsonb_build_object(
      'tenant_id', p_tenant_id,
      'is_open', p_is_open,
      'updated_at', v_tenant.updated_at
    );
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
