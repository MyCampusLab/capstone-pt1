-- Migration 26: Tahap 3.5C — Partner Sales Report, Daily Expenses & Account Management RPCs
-- Strictly non-destructive (zero DROP TABLE / TRUNCATE).
-- All RPCs are SECURITY INVOKER with SET search_path = '' and live public.profiles checks
-- so zero new SECURITY DEFINER advisor warnings are introduced (0 ERROR, 17 WARN baseline).

-- ---------------------------------------------------------------------------
-- 1. Live cashier-or-admin helper (private schema, SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_live_tenant_cashier_or_admin(p_tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_tenant_cashier_or_admin(p_tenant_id))
     AND EXISTS (
       SELECT 1
       FROM public.profiles pr
       WHERE pr.id = (SELECT auth.uid())
         AND pr.is_suspended = false
         AND (
           pr.role = 'super_admin'
           OR (pr.role IN ('admin_owner', 'cashier') AND pr.tenant_id = p_tenant_id)
         )
     );
$$;

REVOKE ALL ON FUNCTION private.is_live_tenant_cashier_or_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_live_tenant_cashier_or_admin(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Tighten public.daily_expenses RLS & register Realtime idempotently
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS expenses_admin_cashier_select ON public.daily_expenses;
CREATE POLICY expenses_admin_cashier_select ON public.daily_expenses
  FOR SELECT TO authenticated
  USING ((SELECT private.is_live_tenant_cashier_or_admin(tenant_id)));

DROP POLICY IF EXISTS expenses_admin_cashier_insert ON public.daily_expenses;
CREATE POLICY expenses_admin_cashier_insert ON public.daily_expenses
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT private.is_live_tenant_cashier_or_admin(tenant_id))
    AND recorded_by_user_id = (SELECT auth.uid())
    AND (
      (SELECT private.is_live_super_admin())
      OR EXISTS (
        SELECT 1 FROM public.tenants t
        WHERE t.id = tenant_id AND t.is_active = true
      )
    )
  );

DROP POLICY IF EXISTS expenses_admin_update ON public.daily_expenses;
CREATE POLICY expenses_admin_update ON public.daily_expenses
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

DROP POLICY IF EXISTS expenses_admin_delete ON public.daily_expenses;
CREATE POLICY expenses_admin_delete ON public.daily_expenses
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

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (
       SELECT 1
       FROM pg_publication_tables
       WHERE pubname = 'supabase_realtime'
         AND schemaname = 'public'
         AND tablename = 'daily_expenses'
     ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.daily_expenses;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Trigger: guard daily_expenses integrity
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_daily_expense_integrity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_today_wib date := (now() AT TIME ZONE 'Asia/Jakarta')::date;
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

  IF TG_OP = 'UPDATE' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'immutable_expense_fields' USING ERRCODE = '42501';
    END IF;
    NEW.recorded_by_user_id := OLD.recorded_by_user_id;
  ELSIF current_user = 'authenticated' AND NOT (SELECT private.is_live_super_admin()) THEN
    NEW.recorded_by_user_id := (SELECT auth.uid());
  END IF;

  NEW.description := private.sanitize_note(NEW.description);
  IF NEW.description IS NULL
     OR char_length(NEW.description) < 2
     OR char_length(NEW.description) > 200 THEN
    RAISE EXCEPTION 'invalid_expense_description' USING ERRCODE = '22023';
  END IF;

  IF NEW.amount IS NULL
     OR NEW.amount = 'NaN'::numeric
     OR NEW.amount <= 0
     OR NEW.amount > 100000000 THEN
    RAISE EXCEPTION 'invalid_expense_amount' USING ERRCODE = '22023';
  END IF;
  NEW.amount := round(NEW.amount::numeric, 2);

  IF NEW.expense_date IS NULL
     OR NEW.expense_date < DATE '2020-01-01'
     OR NEW.expense_date > (v_today_wib + 1) THEN
    RAISE EXCEPTION 'invalid_expense_date' USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_daily_expense_integrity() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_daily_expenses_guard_integrity ON public.daily_expenses;
CREATE TRIGGER trg_daily_expenses_guard_integrity
  BEFORE INSERT OR UPDATE ON public.daily_expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_daily_expense_integrity();

-- ---------------------------------------------------------------------------
-- 4. Harden profiles_self_or_super_update & privilege escalation trigger
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS profiles_self_or_super_update ON public.profiles;
CREATE POLICY profiles_self_or_super_update ON public.profiles
  FOR UPDATE TO authenticated
  USING (
    (id = (SELECT auth.uid()) AND (SELECT private.is_not_suspended()) AND is_suspended = false)
    OR (SELECT private.is_live_super_admin())
  )
  WITH CHECK (
    (id = (SELECT auth.uid()) AND (SELECT private.is_not_suspended()) AND is_suspended = false)
    OR (SELECT private.is_live_super_admin())
  );

CREATE OR REPLACE FUNCTION private.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND NOT (SELECT private.is_live_super_admin()) THEN
    IF OLD.is_suspended THEN
      RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.email IS DISTINCT FROM OLD.email
       OR NEW.created_at IS DISTINCT FROM OLD.created_at
       OR NEW.role IS DISTINCT FROM OLD.role
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.is_suspended IS DISTINCT FROM OLD.is_suspended THEN
      RAISE EXCEPTION 'Only super_admin or service_role may modify id, email, created_at, role, tenant_id, or is_suspended'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NEW.full_name IS DISTINCT FROM OLD.full_name THEN
    NEW.full_name := private.sanitize_note(NEW.full_name);
    IF NEW.full_name IS NULL
       OR char_length(NEW.full_name) < 2
       OR char_length(NEW.full_name) > 120 THEN
      RAISE EXCEPTION 'invalid_full_name' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.phone IS DISTINCT FROM OLD.phone THEN
    NEW.phone := NULLIF(private.sanitize_note(NEW.phone), '');
    IF NEW.phone IS NOT NULL AND char_length(NEW.phone) > 32 THEN
      RAISE EXCEPTION 'invalid_phone' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF NEW.avatar_url IS DISTINCT FROM OLD.avatar_url THEN
    NEW.avatar_url := NULLIF(trim(COALESCE(NEW.avatar_url, '')), '');
    IF NEW.avatar_url IS NOT NULL
       AND NOT private.is_safe_public_https_url(NEW.avatar_url, 1000) THEN
      RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_profile_privilege_escalation() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. RPCs: Partner Sales Report & Daily Expenses (SECURITY INVOKER)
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
  v_tenant public.tenants%ROWTYPE;
  v_summary jsonb;
  v_daily_rows jsonb;
  v_expenses jsonb;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, false);

  SELECT * INTO v_tenant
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

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', e.id,
      'tenant_id', e.tenant_id,
      'expense_date', e.expense_date::text,
      'description', e.description,
      'amount', e.amount,
      'recorded_by_user_id', e.recorded_by_user_id,
      'recorded_by_name', COALESCE(pr.full_name, 'Staf'),
      'created_at', e.created_at
    ) ORDER BY e.expense_date DESC, e.created_at DESC
  ), '[]'::jsonb)
  INTO v_expenses
  FROM public.daily_expenses e
  LEFT JOIN public.profiles pr ON pr.id = e.recorded_by_user_id
  WHERE e.tenant_id = p_tenant_id
    AND e.expense_date BETWEEN v_start AND v_end;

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
    'expenses', v_expenses
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_sales_report(uuid, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_sales_report(uuid, text, date) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_partner_daily_expense(
  p_tenant_id uuid,
  p_expense_date date,
  p_description text,
  p_amount numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_row public.daily_expenses%ROWTYPE;
BEGIN
  PERFORM private.assert_live_tenant_admin(p_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_expenses:' || p_tenant_id::text, 0));

  INSERT INTO public.daily_expenses (
    tenant_id,
    expense_date,
    description,
    amount,
    recorded_by_user_id
  )
  VALUES (
    p_tenant_id,
    p_expense_date,
    p_description,
    p_amount,
    (SELECT auth.uid())
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'expense_date', v_row.expense_date::text,
    'description', v_row.description,
    'amount', v_row.amount,
    'recorded_by_user_id', v_row.recorded_by_user_id,
    'created_at', v_row.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_partner_daily_expense(uuid, date, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_partner_daily_expense(uuid, date, text, numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_partner_daily_expense(
  p_expense_id uuid,
  p_expense_date date,
  p_description text,
  p_amount numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
  v_row public.daily_expenses%ROWTYPE;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_expense_id IS NULL THEN
    RAISE EXCEPTION 'expense_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT e.tenant_id INTO v_tenant_id
  FROM public.daily_expenses e
  WHERE e.id = p_expense_id
    AND (v_scope.role = 'super_admin' OR e.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'expense_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_expenses:' || v_tenant_id::text, 0));

  UPDATE public.daily_expenses
  SET
    expense_date = p_expense_date,
    description = p_description,
    amount = p_amount
  WHERE id = p_expense_id
    AND tenant_id = v_tenant_id
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'expense_date', v_row.expense_date::text,
    'description', v_row.description,
    'amount', v_row.amount,
    'recorded_by_user_id', v_row.recorded_by_user_id,
    'created_at', v_row.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_partner_daily_expense(uuid, date, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_partner_daily_expense(uuid, date, text, numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_partner_daily_expense(
  p_expense_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_scope record;
  v_tenant_id uuid;
BEGIN
  SELECT * INTO v_scope FROM private.get_live_admin_scope();

  IF p_expense_id IS NULL THEN
    RAISE EXCEPTION 'expense_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT e.tenant_id INTO v_tenant_id
  FROM public.daily_expenses e
  WHERE e.id = p_expense_id
    AND (v_scope.role = 'super_admin' OR e.tenant_id = v_scope.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'expense_not_found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM private.assert_live_tenant_admin(v_tenant_id, true);
  PERFORM pg_advisory_xact_lock(hashtextextended('partner_expenses:' || v_tenant_id::text, 0));

  DELETE FROM public.daily_expenses
  WHERE id = p_expense_id
    AND tenant_id = v_tenant_id;

  RETURN jsonb_build_object(
    'id', p_expense_id,
    'tenant_id', v_tenant_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.delete_partner_daily_expense(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_partner_daily_expense(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. RPCs: Account Profile Self-Management (SECURITY INVOKER)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_my_account_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT
    pr.id,
    pr.email,
    pr.full_name,
    pr.phone,
    pr.avatar_url,
    pr.role,
    pr.tenant_id,
    pr.is_suspended,
    pr.updated_at,
    t.name AS tenant_name,
    t.slug AS tenant_slug,
    t.is_active AS tenant_is_active
  INTO v_row
  FROM public.profiles pr
  LEFT JOIN public.tenants t ON t.id = pr.tenant_id
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_row.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'email', v_row.email,
    'full_name', v_row.full_name,
    'phone', v_row.phone,
    'avatar_url', v_row.avatar_url,
    'role', v_row.role,
    'tenant_id', v_row.tenant_id,
    'tenant_name', v_row.tenant_name,
    'tenant_slug', v_row.tenant_slug,
    'tenant_is_active', v_row.tenant_is_active,
    'updated_at', v_row.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_account_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_account_profile() TO authenticated;

CREATE OR REPLACE FUNCTION public.update_my_account_profile(
  p_full_name text,
  p_phone text,
  p_avatar_url text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_is_suspended boolean;
  v_name text;
  v_phone text;
  v_avatar text;
  v_row public.profiles%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('account_profile:' || v_uid::text, 0));

  SELECT pr.is_suspended INTO v_is_suspended
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  v_name := private.sanitize_note(p_full_name);
  IF v_name IS NULL OR char_length(v_name) < 2 OR char_length(v_name) > 120 THEN
    RAISE EXCEPTION 'invalid_full_name' USING ERRCODE = '22023';
  END IF;

  v_phone := NULLIF(private.sanitize_note(p_phone), '');
  IF v_phone IS NOT NULL AND char_length(v_phone) > 32 THEN
    RAISE EXCEPTION 'invalid_phone' USING ERRCODE = '22023';
  END IF;

  v_avatar := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
  IF v_avatar IS NOT NULL AND NOT private.is_safe_public_https_url(v_avatar, 1000) THEN
    RAISE EXCEPTION 'invalid_media_url' USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
  SET
    full_name = v_name,
    phone = v_phone,
    avatar_url = v_avatar
  WHERE id = v_uid
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'email', v_row.email,
    'full_name', v_row.full_name,
    'phone', v_row.phone,
    'avatar_url', v_row.avatar_url,
    'role', v_row.role,
    'tenant_id', v_row.tenant_id,
    'updated_at', v_row.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_my_account_profile(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_account_profile(text, text, text) TO authenticated;
