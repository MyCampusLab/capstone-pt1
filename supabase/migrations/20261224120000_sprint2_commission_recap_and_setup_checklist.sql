-- Migration 37: Sprint 2 — Automated Barber Commission Payout Recap in Sales Report
-- and Owner 5-Step Activation Checklist in Partner Dashboard Summary.
-- Strictly non-destructive (ZERO DROP TABLE / DROP COLUMN / TRUNCATE).
-- Preserves SECURITY INVOKER across both RPCs and never queries tenant_payment_secrets for cashier.

-- ---------------------------------------------------------------------------
-- 1. get_partner_sales_report: additive barber_commissions + totals
-- ---------------------------------------------------------------------------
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
  v_barber_commissions jsonb;
  v_total_barber_commission numeric(14, 2) := 0;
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

  SELECT
    COALESCE(jsonb_agg(
      jsonb_build_object(
        'barber_id', c.barber_id,
        'barber_name', c.barber_name,
        'chair_number', c.chair_number,
        'is_active', c.is_active,
        'completed_count', c.completed_count,
        'gross_service_revenue', c.gross_service_revenue,
        'commission_rate', c.commission_rate,
        'commission_amount', c.commission_amount,
        'shop_share_amount', c.shop_share_amount
      ) ORDER BY c.chair_number ASC, c.barber_name ASC
    ), '[]'::jsonb),
    COALESCE(SUM(c.commission_amount), 0)::numeric(14, 2)
  INTO v_barber_commissions, v_total_barber_commission
  FROM (
    SELECT
      b.id AS barber_id,
      b.name AS barber_name,
      b.chair_number,
      b.is_active,
      COALESCE(agg.completed_count, 0)::integer AS completed_count,
      COALESCE(agg.gross_service_revenue, 0)::numeric(14, 2) AS gross_service_revenue,
      hr.commission_rate,
      CASE
        WHEN hr.commission_rate IS NULL THEN 0::numeric(14, 2)
        ELSE ROUND(COALESCE(agg.gross_service_revenue, 0) * hr.commission_rate / 100.0, 2)::numeric(14, 2)
      END AS commission_amount,
      (
        COALESCE(agg.gross_service_revenue, 0)
        - CASE
            WHEN hr.commission_rate IS NULL THEN 0::numeric(14, 2)
            ELSE ROUND(COALESCE(agg.gross_service_revenue, 0) * hr.commission_rate / 100.0, 2)::numeric(14, 2)
          END
      )::numeric(14, 2) AS shop_share_amount
    FROM public.barbers b
    LEFT JOIN public.barber_hr_details hr
      ON hr.barber_id = b.id AND hr.tenant_id = b.tenant_id
    LEFT JOIN (
      SELECT
        q.barber_id,
        COUNT(*)::integer AS completed_count,
        COALESCE(SUM(q.charged_price), 0)::numeric(14, 2) AS gross_service_revenue
      FROM public.queue_reservations q
      WHERE q.tenant_id = p_tenant_id
        AND q.status = 'completed'
        AND q.queue_date BETWEEN v_start AND v_end
      GROUP BY q.barber_id
    ) agg ON agg.barber_id = b.id
    WHERE b.tenant_id = p_tenant_id
      AND (b.is_active = true OR COALESCE(agg.completed_count, 0) > 0)
  ) c;

  v_summary := v_summary || jsonb_build_object(
    'total_barber_commission', v_total_barber_commission,
    'net_after_commission', ((v_summary ->> 'net_revenue')::numeric - v_total_barber_commission)::numeric(14, 2)
  );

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
    'expenses_truncated', v_expenses_total_count > 500,
    'barber_commissions', v_barber_commissions
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_sales_report(uuid, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_sales_report(uuid, text, date) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. get_partner_dashboard_summary: additive owner-only setup_checklist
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
  v_setup_checklist jsonb := NULL;
  v_active_services_count integer := 0;
  v_active_barbers_count integer := 0;
  v_has_qris_configured boolean := false;
  v_has_any_booking boolean := false;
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

  -- Strictly owner/super_admin only so cashier never reads tenant_payment_secrets.
  IF v_profile.role IN ('admin_owner', 'super_admin') THEN
    SELECT COUNT(*)::integer INTO v_active_services_count
    FROM public.services s
    WHERE s.tenant_id = p_tenant_id AND s.is_active = true;

    SELECT COUNT(*)::integer INTO v_active_barbers_count
    FROM public.barbers b
    WHERE b.tenant_id = p_tenant_id AND b.is_active = true;

    SELECT EXISTS (
      SELECT 1
      FROM public.tenant_payment_secrets sec
      WHERE sec.tenant_id = p_tenant_id
        AND NULLIF(trim(COALESCE(sec.qris_raw_payload, '')), '') IS NOT NULL
    ) INTO v_has_qris_configured;

    SELECT EXISTS (
      SELECT 1
      FROM public.queue_reservations qr
      WHERE qr.tenant_id = p_tenant_id
    ) INTO v_has_any_booking;

    v_setup_checklist := jsonb_build_object(
      'active_services_count', v_active_services_count,
      'active_barbers_count', v_active_barbers_count,
      'has_qris_configured', v_has_qris_configured,
      'has_any_booking', v_has_any_booking
    );
  END IF;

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
    'next_schedule', v_next_schedule,
    'setup_checklist', v_setup_checklist
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_dashboard_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_dashboard_summary(uuid) TO authenticated;
