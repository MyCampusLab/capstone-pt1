BEGIN;
SELECT plan(20);

-- Seed isolated test users inside rolled-back transaction
INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cust_a@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Cust A","role":"super_admin"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cust_b@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Cust B"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin_f@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Admin Febrian"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin_rr@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Admin RR"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cashier_f@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Kasir Irma"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'ferdi@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Ferdi"}'::jsonb, now(), now()),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'super@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Super Admin"}'::jsonb, now(), now());

-- 1. Signup trigger ignores malicious user_metadata.role = 'super_admin'
SELECT is(
  (SELECT role FROM public.profiles WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001'),
  'customer',
  'handle_new_user ignores user_metadata.role and assigns customer'
);

-- Assign authoritative staff roles as postgres
UPDATE public.profiles SET role = 'admin_owner', tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003';
UPDATE public.profiles SET role = 'admin_owner', tenant_id = '11111111-1111-4111-8111-111111111102' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004';
UPDATE public.profiles SET role = 'cashier',     tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005';
UPDATE public.profiles SET role = 'barberman',   tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006';
UPDATE public.profiles SET role = 'super_admin', tenant_id = NULL                                   WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007';

-- Link Ferdi barberman account to Ferdi chair
UPDATE public.barbers SET user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006' WHERE id = '22222222-2222-4222-8222-222222220102';

-- Seed reservations across tenants and chairs using atomic RPC
SELECT public.create_reservation_atomic(
  '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001',
  '22222222-2222-4222-8222-222222220102', '33333333-3333-4333-8333-333333330103', '[]'::jsonb,
  current_date, 'Cust A', '08111', NULL, 'online', true, 'qris', 2.5, 22.0, 17.00, 17, now(), NULL, 12.5
);
SELECT public.create_reservation_atomic(
  '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002',
  '22222222-2222-4222-8222-222222220103', '33333333-3333-4333-8333-333333330103', '[]'::jsonb,
  current_date, 'Cust B', '08222', NULL, 'online', false, 'qris', 2.5, 35.0, 22.50, 23, now(), NULL, 14.0
);
SELECT public.create_reservation_atomic(
  '11111111-1111-4111-8111-111111111102', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002',
  '22222222-2222-4222-8222-222222220201', '33333333-3333-4333-8333-333333330203', '[]'::jsonb,
  current_date, 'Cust B RR', '08222', NULL, 'online', true, 'qris', 2.5, 27.5, 20.00, 20, now(), NULL, 15.0
);

-- --- Test ANON ---
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true);
SELECT is((SELECT COUNT(*)::integer FROM public.tenants), 3, 'anon sees 3 active tenants');
SELECT is((SELECT COUNT(*)::integer FROM public.services), 34, 'anon sees 34 active services');
SELECT throws_ok('SELECT * FROM public.profiles', '42501', NULL, 'anon blocked from profiles');
SELECT throws_ok('SELECT * FROM public.queue_reservations', '42501', NULL, 'anon blocked from queue_reservations');
SELECT throws_ok('SELECT * FROM public.tenant_payment_secrets', '42501', NULL, 'anon blocked from tenant_payment_secrets');
SELECT throws_ok('SELECT * FROM public.v_skripsi_export_csv', '42501', NULL, 'anon blocked from v_skripsi_export_csv');
RESET ROLE;

-- --- Test CUSTOMER A ---
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001","role":"authenticated","app_metadata":{"role":"customer","tenant_id":null,"is_suspended":false}}', true);

SELECT is((SELECT COUNT(*)::integer FROM public.profiles), 1, 'customer A sees only own profile');
SELECT is((SELECT COUNT(*)::integer FROM public.queue_reservations), 1, 'customer A sees only own reservation');
SELECT is((SELECT COUNT(*)::integer FROM public.payments), 1, 'customer A sees only own payment');
SELECT is((SELECT COUNT(*)::integer FROM public.tenant_payment_secrets), 0, 'customer A cannot read payment secrets');
SELECT throws_ok(
  $$UPDATE public.profiles SET role = 'super_admin' WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001'$$,
  '42501', NULL,
  'customer A blocked from self-escalating to super_admin'
);
SELECT throws_ok(
  $$INSERT INTO public.queue_reservations (tenant_id, barber_id, service_id, ticket_number, customer_name, booking_type, charged_price, complexity_score_snapshot, barber_speed_snapshot, fuzzy_crisp_duration, estimated_duration, estimated_start_time)
    VALUES ('11111111-1111-4111-8111-111111111101','22222222-2222-4222-8222-222222220102','33333333-3333-4333-8333-333333330103','S-99','Hacker','online',0,2.5,22.0,17,17,now())$$,
  '42501', NULL,
  'customer A blocked from direct INSERT into queue_reservations'
);
RESET ROLE;

-- --- Test ADMIN FEBRIAN ---
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003","role":"authenticated","app_metadata":{"role":"admin_owner","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);

SELECT is((SELECT COUNT(*)::integer FROM public.queue_reservations), 2, 'admin Febrian sees only Febrian queues (2), not RR');
SELECT is((SELECT COUNT(*)::integer FROM public.tenant_payment_secrets), 1, 'admin Febrian sees only own payment secret');
RESET ROLE;

-- --- Test BARBERMAN FERDI (own chair only, zero payment data, cannot edit speed_val) ---
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006","role":"authenticated","app_metadata":{"role":"barberman","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);

SELECT is((SELECT COUNT(*)::integer FROM public.queue_reservations), 1, 'barberman Ferdi sees only own chair queue');
SELECT is((SELECT COUNT(*)::integer FROM public.payments), 0, 'barberman Ferdi cannot see payments');
SELECT is((SELECT COUNT(*)::integer FROM public.tenant_payment_secrets), 0, 'barberman Ferdi cannot see payment secrets');
SELECT throws_ok(
  $$UPDATE public.barbers SET speed_val = 15.0 WHERE id = '22222222-2222-4222-8222-222222220102'$$,
  '42501', NULL,
  'barberman Ferdi blocked from tampering with own speed_val'
);
RESET ROLE;

-- --- Test SUPER ADMIN ---
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007","role":"authenticated","app_metadata":{"role":"super_admin","tenant_id":null,"is_suspended":false}}', true);

SELECT is((SELECT COUNT(*)::integer FROM public.queue_reservations), 3, 'super_admin sees all 3 queues across tenants');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
