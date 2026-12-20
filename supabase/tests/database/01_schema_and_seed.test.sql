BEGIN;
SELECT plan(14);

-- 1. Zero public tables without RLS enabled
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relrowsecurity = false
  ),
  0,
  'All public tables have Row Level Security enabled'
);

-- 2. Expected 21 public base tables exist (includes barber_hr_details from Migration 32)
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
  ),
  21,
  'Exactly 21 public tables exist'
);

-- 3. All 8 public views exist with security_invoker = true (includes v_customer_bookings from Migration 10)
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'v'
      AND 'security_invoker=true' = ANY(COALESCE(c.reloptions, ARRAY[]::text[]))
  ),
  8,
  'All 8 public views enforce security_invoker=true'
);

-- 4. tenants table does NOT expose webhook_secret column
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'tenants'
      AND column_name = 'webhook_secret'
  ),
  0,
  'public.tenants contains no webhook_secret column'
);

-- 5. tenant_applications table does NOT store plaintext temp_password
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'tenant_applications'
      AND column_name = 'temp_password'
  ),
  0,
  'public.tenant_applications contains no temp_password column'
);

-- 6. Seeded exactly 3 partner tenants
SELECT is((SELECT COUNT(*)::integer FROM public.tenants), 3, 'Seeded 3 partner tenants');

-- 7. Seeded 34 total catalog services (10 Febrian + 15 RR + 9 Stupid Culture)
SELECT is((SELECT COUNT(*)::integer FROM public.services), 34, 'Seeded 34 total catalog services');
SELECT is((SELECT COUNT(*)::integer FROM public.services WHERE tenant_id = '11111111-1111-4111-8111-111111111101'), 10, 'Febrian has 10 services');
SELECT is((SELECT COUNT(*)::integer FROM public.services WHERE tenant_id = '11111111-1111-4111-8111-111111111102'), 15, 'RR Barber Studio has 14 official + 1 Serum add-on services');
SELECT is((SELECT COUNT(*)::integer FROM public.services WHERE tenant_id = '11111111-1111-4111-8111-111111111103'), 9, 'Stupid Culture has 9 services');

-- 8. Febrian owner tariff overrides seeded accurately
SELECT is(
  (SELECT price FROM public.barber_service_prices WHERE barber_id = '22222222-2222-4222-8222-222222220101' AND service_id = '33333333-3333-4333-8333-333333330103'),
  45000.00::numeric,
  'Febrian Cut Only override is Rp 45.000'
);
SELECT is(
  (SELECT price FROM public.barber_service_prices WHERE barber_id = '22222222-2222-4222-8222-222222220101' AND service_id = '33333333-3333-4333-8333-333333330104'),
  50000.00::numeric,
  'Febrian Full Service override is Rp 50.000'
);

-- 9. Seeded 8 barber_hr_details rows (1:1 with seeded barbers)
SELECT is(
  (SELECT COUNT(*)::integer FROM public.barber_hr_details),
  8,
  'Seeded 8 barber_hr_details rows matching seeded barbers'
);

-- 10. L1 cleanup invariant: legacy HR columns cleared on public.barbers
SELECT is(
  (
    SELECT COUNT(*)::integer
    FROM public.barbers
    WHERE age IS NOT NULL
       OR commission_rate IS NOT NULL
       OR annual_leave_quota <> 12
  ),
  0,
  'Legacy HR columns cleared on public.barbers (L1 invariant)'
);

SELECT * FROM finish();
ROLLBACK;
