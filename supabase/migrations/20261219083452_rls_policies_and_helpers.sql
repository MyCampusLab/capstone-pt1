-- Migration 2: Pure JWT Helpers, Explicit Least-Privilege GRANTs & Multi-Tenant RLS Policies
-- Security rules:
--   - Read ONLY app_metadata from auth.jwt() (NEVER user_metadata)
--   - Explicit TO anon / TO authenticated (NEVER deprecated auth.role())
--   - Wrap auth.uid()/auth.jwt() in (SELECT ...) for initPlan caching
--   - Every UPDATE policy carries BOTH USING and WITH CHECK

-- ---------------------------------------------------------------------------
-- 1. Pure read-only SECURITY INVOKER JWT helpers inside non-exposed private schema
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.jwt_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
$$;

CREATE OR REPLACE FUNCTION private.jwt_tenant_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT NULLIF((SELECT auth.jwt()) -> 'app_metadata' ->> 'tenant_id', '')::uuid;
$$;

CREATE OR REPLACE FUNCTION private.is_not_suspended()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT COALESCE(((SELECT auth.jwt()) -> 'app_metadata' ->> 'is_suspended')::boolean, false) = false;
$$;

CREATE OR REPLACE FUNCTION private.is_super_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.jwt_role()) = 'super_admin'
     AND (SELECT private.is_not_suspended());
$$;

CREATE OR REPLACE FUNCTION private.is_tenant_admin(p_tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_not_suspended())
     AND (
       (SELECT private.jwt_role()) = 'super_admin'
       OR (
         (SELECT private.jwt_role()) = 'admin_owner'
         AND (SELECT private.jwt_tenant_id()) = p_tenant_id
       )
     );
$$;

CREATE OR REPLACE FUNCTION private.is_tenant_cashier_or_admin(p_tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_not_suspended())
     AND (
       (SELECT private.jwt_role()) = 'super_admin'
       OR (
         (SELECT private.jwt_role()) IN ('admin_owner', 'cashier')
         AND (SELECT private.jwt_tenant_id()) = p_tenant_id
       )
     );
$$;

CREATE OR REPLACE FUNCTION private.is_tenant_staff(p_tenant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT (SELECT private.is_not_suspended())
     AND (
       (SELECT private.jwt_role()) = 'super_admin'
       OR (
         (SELECT private.jwt_role()) IN ('admin_owner', 'cashier', 'barberman')
         AND (SELECT private.jwt_tenant_id()) = p_tenant_id
       )
     );
$$;

GRANT USAGE ON SCHEMA private TO anon, authenticated;
REVOKE ALL ON FUNCTION private.jwt_role() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.jwt_tenant_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_not_suspended() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_super_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_tenant_admin(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_tenant_cashier_or_admin(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_tenant_staff(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION private.jwt_role() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION private.jwt_tenant_id() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION private.is_not_suspended() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION private.is_super_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_tenant_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_tenant_cashier_or_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_tenant_staff(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Explicit Least-Privilege GRANTs (works with auto_expose_new_tables = false)
-- ---------------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;

-- Public read-only catalog tables (safe fields only; no secrets exist here)
GRANT SELECT ON public.tenants TO anon, authenticated;
GRANT SELECT ON public.barbers TO anon, authenticated;
GRANT SELECT ON public.barber_off_dates TO anon, authenticated;
GRANT SELECT ON public.services TO anon, authenticated;
GRANT SELECT ON public.barber_service_prices TO anon, authenticated;
GRANT SELECT ON public.tenant_gallery_photos TO anon, authenticated;
GRANT SELECT ON public.promo_banners TO anon, authenticated;

-- Write grants for authenticated users (guarded strictly by RLS below)
GRANT INSERT, UPDATE, DELETE ON public.tenants TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.tenant_payment_secrets TO authenticated;
GRANT SELECT, UPDATE ON public.profiles TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.barbers TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.barber_off_dates TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.services TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.barber_service_prices TO authenticated;
-- Customers cannot directly INSERT/DELETE queue_reservations or payments (atomic RPC/Edge only)
GRANT SELECT, UPDATE ON public.queue_reservations TO authenticated;
GRANT SELECT, UPDATE ON public.payments TO authenticated;
GRANT SELECT, UPDATE ON public.unmatched_payment_notifications TO authenticated;
GRANT SELECT ON public.queue_logs TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.tenant_gallery_photos TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.promo_banners TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.favorite_tenants TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.notifications TO authenticated;
GRANT SELECT, INSERT ON public.app_ratings TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.tenant_applications TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.daily_expenses TO authenticated;
GRANT SELECT, INSERT ON public.sus_responses TO authenticated;
GRANT SELECT, INSERT ON public.iso25010_evaluations TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. tenants
-- ---------------------------------------------------------------------------
CREATE POLICY tenants_public_read_active ON public.tenants
  FOR SELECT TO anon
  USING (is_active = true);

CREATE POLICY tenants_auth_read ON public.tenants
  FOR SELECT TO authenticated
  USING (
    is_active = true
    OR (SELECT private.is_tenant_staff(id))
    OR (SELECT private.is_super_admin())
  );

CREATE POLICY tenants_super_admin_insert ON public.tenants
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_super_admin()));

CREATE POLICY tenants_owner_update ON public.tenants
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(id)))
  WITH CHECK ((SELECT private.is_tenant_admin(id)));

CREATE POLICY tenants_super_admin_delete ON public.tenants
  FOR DELETE TO authenticated
  USING ((SELECT private.is_super_admin()));

-- ---------------------------------------------------------------------------
-- 4. tenant_payment_secrets (ZERO anon, ZERO customer, ZERO barberman, ZERO cashier)
-- ---------------------------------------------------------------------------
CREATE POLICY tps_admin_select ON public.tenant_payment_secrets
  FOR SELECT TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY tps_admin_insert ON public.tenant_payment_secrets
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY tps_admin_update ON public.tenant_payment_secrets
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY tps_super_admin_delete ON public.tenant_payment_secrets
  FOR DELETE TO authenticated
  USING ((SELECT private.is_super_admin()));

-- ---------------------------------------------------------------------------
-- 5. profiles (ZERO anon dump; strict self/tenant/super_admin scoping)
-- ---------------------------------------------------------------------------
CREATE POLICY profiles_self_or_admin_select ON public.profiles
  FOR SELECT TO authenticated
  USING (
    id = (SELECT auth.uid())
    OR (SELECT private.is_super_admin())
    OR (
      tenant_id IS NOT NULL
      AND (SELECT private.is_tenant_admin(tenant_id))
    )
  );

CREATE POLICY profiles_self_or_super_update ON public.profiles
  FOR UPDATE TO authenticated
  USING (
    (id = (SELECT auth.uid()) AND (SELECT private.is_not_suspended()))
    OR (SELECT private.is_super_admin())
  )
  WITH CHECK (
    (id = (SELECT auth.uid()) AND (SELECT private.is_not_suspended()))
    OR (SELECT private.is_super_admin())
  );

-- ---------------------------------------------------------------------------
-- 6. barbers & barber_off_dates
-- ---------------------------------------------------------------------------
CREATE POLICY barbers_anon_read ON public.barbers
  FOR SELECT TO anon
  USING (
    is_active = true
    AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barbers.tenant_id AND t.is_active = true)
  );

CREATE POLICY barbers_auth_read ON public.barbers
  FOR SELECT TO authenticated
  USING (
    (
      is_active = true
      AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barbers.tenant_id AND t.is_active = true)
    )
    OR (SELECT private.is_tenant_staff(tenant_id))
  );

CREATE POLICY barbers_admin_insert ON public.barbers
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY barbers_admin_or_self_update ON public.barbers
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_tenant_admin(tenant_id))
    OR (user_id = (SELECT auth.uid()) AND (SELECT private.is_tenant_staff(tenant_id)))
  )
  WITH CHECK (
    (SELECT private.is_tenant_admin(tenant_id))
    OR (user_id = (SELECT auth.uid()) AND (SELECT private.is_tenant_staff(tenant_id)))
  );

CREATE POLICY barbers_admin_delete ON public.barbers
  FOR DELETE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY barber_off_anon_read ON public.barber_off_dates
  FOR SELECT TO anon
  USING (
    EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barber_off_dates.tenant_id AND t.is_active = true)
  );

CREATE POLICY barber_off_auth_read ON public.barber_off_dates
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barber_off_dates.tenant_id AND t.is_active = true)
    OR (SELECT private.is_tenant_staff(tenant_id))
  );

CREATE POLICY barber_off_write_admin_or_self ON public.barber_off_dates
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT private.is_tenant_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.barbers b
      WHERE b.id = barber_off_dates.barber_id
        AND b.tenant_id = barber_off_dates.tenant_id
        AND b.user_id = (SELECT auth.uid())
    )
  );

CREATE POLICY barber_off_update_admin_or_self ON public.barber_off_dates
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_tenant_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.barbers b
      WHERE b.id = barber_off_dates.barber_id
        AND b.tenant_id = barber_off_dates.tenant_id
        AND b.user_id = (SELECT auth.uid())
    )
  )
  WITH CHECK (
    (SELECT private.is_tenant_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.barbers b
      WHERE b.id = barber_off_dates.barber_id
        AND b.tenant_id = barber_off_dates.tenant_id
        AND b.user_id = (SELECT auth.uid())
    )
  );

CREATE POLICY barber_off_delete_admin_or_self ON public.barber_off_dates
  FOR DELETE TO authenticated
  USING (
    (SELECT private.is_tenant_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.barbers b
      WHERE b.id = barber_off_dates.barber_id
        AND b.tenant_id = barber_off_dates.tenant_id
        AND b.user_id = (SELECT auth.uid())
    )
  );

-- ---------------------------------------------------------------------------
-- 7. services & barber_service_prices
-- ---------------------------------------------------------------------------
CREATE POLICY services_anon_read ON public.services
  FOR SELECT TO anon
  USING (
    is_active = true
    AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = services.tenant_id AND t.is_active = true)
  );

CREATE POLICY services_auth_read ON public.services
  FOR SELECT TO authenticated
  USING (
    (
      is_active = true
      AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = services.tenant_id AND t.is_active = true)
    )
    OR (SELECT private.is_tenant_staff(tenant_id))
  );

CREATE POLICY services_admin_insert ON public.services
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY services_admin_update ON public.services
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY services_admin_delete ON public.services
  FOR DELETE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY bsp_anon_read ON public.barber_service_prices
  FOR SELECT TO anon
  USING (
    EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barber_service_prices.tenant_id AND t.is_active = true)
  );

CREATE POLICY bsp_auth_read ON public.barber_service_prices
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = barber_service_prices.tenant_id AND t.is_active = true)
    OR (SELECT private.is_tenant_staff(tenant_id))
  );

CREATE POLICY bsp_admin_insert ON public.barber_service_prices
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY bsp_admin_update ON public.barber_service_prices
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY bsp_admin_delete ON public.barber_service_prices
  FOR DELETE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

-- ---------------------------------------------------------------------------
-- 8. queue_reservations (customer=own, barberman=own chair, cashier/owner=own tenant, super_admin=all)
-- ---------------------------------------------------------------------------
CREATE POLICY queues_select ON public.queue_reservations
  FOR SELECT TO authenticated
  USING (
    customer_id = (SELECT auth.uid())
    OR (SELECT private.is_tenant_cashier_or_admin(tenant_id))
    OR (
      (SELECT private.jwt_role()) = 'barberman'
      AND (SELECT private.jwt_tenant_id()) = tenant_id
      AND EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = queue_reservations.barber_id
          AND b.tenant_id = queue_reservations.tenant_id
          AND b.user_id = (SELECT auth.uid())
      )
    )
  );

-- Updates limited strictly to cashier/admin/super_admin (customers & barbers use atomic RPCs)
CREATE POLICY queues_cashier_admin_update ON public.queue_reservations
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_cashier_or_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

-- ---------------------------------------------------------------------------
-- 9. payments (barberman intentionally EXCLUDED from payment data)
-- ---------------------------------------------------------------------------
CREATE POLICY payments_select ON public.payments
  FOR SELECT TO authenticated
  USING (
    (SELECT private.is_tenant_cashier_or_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.id = payments.reservation_id
        AND q.tenant_id = payments.tenant_id
        AND q.customer_id = (SELECT auth.uid())
    )
  );

CREATE POLICY payments_cashier_admin_update ON public.payments
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_cashier_or_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

-- ---------------------------------------------------------------------------
-- 10. unmatched_payment_notifications & queue_logs
-- ---------------------------------------------------------------------------
CREATE POLICY unmatched_cashier_admin_select ON public.unmatched_payment_notifications
  FOR SELECT TO authenticated
  USING ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

CREATE POLICY unmatched_cashier_admin_update ON public.unmatched_payment_notifications
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_cashier_or_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

CREATE POLICY queue_logs_select ON public.queue_logs
  FOR SELECT TO authenticated
  USING (
    (SELECT private.is_tenant_cashier_or_admin(tenant_id))
    OR EXISTS (
      SELECT 1 FROM public.queue_reservations q
      WHERE q.id = queue_logs.reservation_id
        AND q.tenant_id = queue_logs.tenant_id
        AND (
          q.customer_id = (SELECT auth.uid())
          OR (
            (SELECT private.jwt_role()) = 'barberman'
            AND EXISTS (
              SELECT 1 FROM public.barbers b
              WHERE b.id = q.barber_id AND b.user_id = (SELECT auth.uid())
            )
          )
        )
    )
  );

-- ---------------------------------------------------------------------------
-- 11. Gallery, promo banners, favorites, notifications, ratings
-- ---------------------------------------------------------------------------
CREATE POLICY gallery_anon_read ON public.tenant_gallery_photos
  FOR SELECT TO anon
  USING (EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = tenant_gallery_photos.tenant_id AND t.is_active = true));

CREATE POLICY gallery_auth_read ON public.tenant_gallery_photos
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = tenant_gallery_photos.tenant_id AND t.is_active = true)
    OR (SELECT private.is_tenant_staff(tenant_id))
  );

CREATE POLICY gallery_admin_insert ON public.tenant_gallery_photos
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY gallery_admin_update ON public.tenant_gallery_photos
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY gallery_admin_delete ON public.tenant_gallery_photos
  FOR DELETE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY promo_anon_read ON public.promo_banners
  FOR SELECT TO anon
  USING (is_active = true);

CREATE POLICY promo_auth_read ON public.promo_banners
  FOR SELECT TO authenticated
  USING (is_active = true OR (SELECT private.is_super_admin()));

CREATE POLICY promo_super_insert ON public.promo_banners
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_super_admin()));

CREATE POLICY promo_super_update ON public.promo_banners
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_super_admin()))
  WITH CHECK ((SELECT private.is_super_admin()));

CREATE POLICY promo_super_delete ON public.promo_banners
  FOR DELETE TO authenticated
  USING ((SELECT private.is_super_admin()));

CREATE POLICY favorites_own_select ON public.favorite_tenants
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

CREATE POLICY favorites_own_insert ON public.favorite_tenants
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE POLICY favorites_own_delete ON public.favorite_tenants
  FOR DELETE TO authenticated
  USING (user_id = (SELECT auth.uid()));

CREATE POLICY notifications_select ON public.notifications
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_super_admin()));

CREATE POLICY notifications_super_insert ON public.notifications
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_super_admin()));

CREATE POLICY notifications_own_update ON public.notifications
  FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE POLICY ratings_select ON public.app_ratings
  FOR SELECT TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_super_admin())
    OR (tenant_id IS NOT NULL AND (SELECT private.is_tenant_admin(tenant_id)))
  );

CREATE POLICY ratings_own_insert ON public.app_ratings
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

-- ---------------------------------------------------------------------------
-- 12. tenant_applications
-- ---------------------------------------------------------------------------
CREATE POLICY tenant_apps_select ON public.tenant_applications
  FOR SELECT TO authenticated
  USING (applicant_user_id = (SELECT auth.uid()) OR (SELECT private.is_super_admin()));

CREATE POLICY tenant_apps_insert ON public.tenant_applications
  FOR INSERT TO authenticated
  WITH CHECK (
    applicant_user_id = (SELECT auth.uid())
    AND status = 'pending'
    AND reviewed_by_user_id IS NULL
    AND approved_tenant_id IS NULL
  );

CREATE POLICY tenant_apps_update ON public.tenant_applications
  FOR UPDATE TO authenticated
  USING (
    (SELECT private.is_super_admin())
    OR (applicant_user_id = (SELECT auth.uid()) AND status = 'pending')
  )
  WITH CHECK (
    (SELECT private.is_super_admin())
    OR (
      applicant_user_id = (SELECT auth.uid())
      AND status IN ('pending', 'cancelled')
      AND reviewed_by_user_id IS NULL
      AND approved_tenant_id IS NULL
    )
  );

-- ---------------------------------------------------------------------------
-- 13. daily_expenses & Bab 4 academic tables
-- ---------------------------------------------------------------------------
CREATE POLICY expenses_admin_cashier_select ON public.daily_expenses
  FOR SELECT TO authenticated
  USING ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

CREATE POLICY expenses_admin_cashier_insert ON public.daily_expenses
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_tenant_cashier_or_admin(tenant_id)));

CREATE POLICY expenses_admin_update ON public.daily_expenses
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)))
  WITH CHECK ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY expenses_admin_delete ON public.daily_expenses
  FOR DELETE TO authenticated
  USING ((SELECT private.is_tenant_admin(tenant_id)));

CREATE POLICY sus_select ON public.sus_responses
  FOR SELECT TO authenticated
  USING (
    (SELECT private.is_super_admin())
    OR (SELECT private.is_tenant_admin(tenant_id))
    OR respondent_user_id = (SELECT auth.uid())
  );

CREATE POLICY sus_insert ON public.sus_responses
  FOR INSERT TO authenticated
  WITH CHECK (respondent_user_id = (SELECT auth.uid()));

CREATE POLICY iso_select ON public.iso25010_evaluations
  FOR SELECT TO authenticated
  USING (
    (SELECT private.is_super_admin())
    OR (SELECT private.is_tenant_admin(tenant_id))
    OR evaluator_user_id = (SELECT auth.uid())
  );

CREATE POLICY iso_insert ON public.iso25010_evaluations
  FOR INSERT TO authenticated
  WITH CHECK (
    evaluator_user_id = (SELECT auth.uid())
    AND (
      (SELECT private.is_super_admin())
      OR (SELECT private.is_tenant_admin(tenant_id))
      OR (SELECT private.is_tenant_staff(tenant_id))
    )
  );
