BEGIN;
SELECT plan(72);

-- Isolated test users inside rolled-back transaction
INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_cust1@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Cust Satu"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_cust2@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Cust Dua"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0003', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_admin_f@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Admin Febrian"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0004', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_admin_rr@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Admin RR"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0005', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_cashier_f@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Kasir Febrian"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0006', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_ferdi@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Ferdi Kapster"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0007', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_super@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Super Admin"}'::jsonb, now(), now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddd0008', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'p5_demoted@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Ex Admin"}'::jsonb, now(), now());

UPDATE public.profiles SET role = 'admin_owner', tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0003';
UPDATE public.profiles SET role = 'admin_owner', tenant_id = '11111111-1111-4111-8111-111111111102' WHERE id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0004';
UPDATE public.profiles SET role = 'cashier',     tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0005';
UPDATE public.profiles SET role = 'barberman',   tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0006';
UPDATE public.profiles SET role = 'super_admin', tenant_id = NULL                                   WHERE id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0007';
-- Leave dddddddd-...-0008 as live 'customer' to simulate demoted stale JWTs.
UPDATE public.barbers SET user_id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0006' WHERE id = '22222222-2222-4222-8222-222222220102';

-- Build valid static EMVCo QRIS payload (UTF-8 multi-byte safe)
SELECT set_config(
  'app.p5_qris_body',
  '00020101021126440014ID.CO.QRIS.WWW0115ID10203040506070203UMI5204723053033605802ID5910FEBRIAN HQ6005TEGAL6304',
  true
);
SELECT set_config(
  'app.p5_qris_static',
  current_setting('app.p5_qris_body') || private.crc16_ccitt_utf8(current_setting('app.p5_qris_body')),
  true
);
SELECT set_config('app.p5_today', ((now() AT TIME ZONE 'Asia/Jakarta')::date)::text, true);
SELECT set_config('app.p5_yesterday', (((now() AT TIME ZONE 'Asia/Jakarta')::date - 1))::text, true);

-- ===========================================================================
-- 1. Privilege & Column Lockdown (Migrations 32–34, L14)
-- ===========================================================================
SELECT is(
  has_function_privilege('authenticated', 'extensions.gen_random_bytes(integer)', 'EXECUTE'),
  true,
  'authenticated can execute extensions.gen_random_bytes(integer) (L14)'
);
SELECT is(
  has_function_privilege(
    'authenticated',
    'public.book_queue_atomic(uuid, uuid, uuid, uuid, jsonb, date, text, text, text, text, boolean, uuid, boolean, text, integer, integer, text)',
    'EXECUTE'
  ),
  false,
  'authenticated cannot execute public.book_queue_atomic directly'
);

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{}', true);
SELECT throws_ok('SELECT qris_raw_payload FROM public.tenants LIMIT 1', '42501', NULL, 'anon blocked from tenants.qris_raw_payload');
SELECT throws_ok('SELECT bank_account_info FROM public.tenants LIMIT 1', '42501', NULL, 'anon blocked from tenants.bank_account_info');
SELECT throws_ok('SELECT commission_rate FROM public.barbers LIMIT 1', '42501', NULL, 'anon blocked from barbers.commission_rate');
SELECT throws_ok('SELECT age FROM public.barbers LIMIT 1', '42501', NULL, 'anon blocked from barbers.age');
SELECT throws_ok('SELECT annual_leave_quota FROM public.barbers LIMIT 1', '42501', NULL, 'anon blocked from barbers.annual_leave_quota');
SELECT throws_ok('SELECT user_id FROM public.barbers LIMIT 1', '42501', NULL, 'anon blocked from barbers.user_id');
SELECT throws_ok('SELECT commission_rate FROM public.barber_hr_details LIMIT 1', '42501', NULL, 'anon blocked from barber_hr_details');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0001","role":"authenticated","app_metadata":{"role":"customer","tenant_id":null,"is_suspended":false}}', true);
SELECT throws_ok('SELECT qris_raw_payload FROM public.tenants LIMIT 1', '42501', NULL, 'authenticated blocked from SELECT tenants.qris_raw_payload');
SELECT throws_ok($$UPDATE public.tenants SET qris_raw_payload = NULL WHERE id = '11111111-1111-4111-8111-111111111101'$$, '42501', NULL, 'authenticated blocked from UPDATE tenants.qris_raw_payload');
SELECT throws_ok('SELECT commission_rate FROM public.barbers LIMIT 1', '42501', NULL, 'authenticated blocked from barbers.commission_rate');
SELECT throws_ok('SELECT age FROM public.barbers LIMIT 1', '42501', NULL, 'authenticated blocked from barbers.age');
SELECT throws_ok('SELECT annual_leave_quota FROM public.barbers LIMIT 1', '42501', NULL, 'authenticated blocked from barbers.annual_leave_quota');
SELECT is((SELECT COUNT(*)::integer FROM public.barber_hr_details), 0, 'customer reads 0 rows from barber_hr_details');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0006","role":"authenticated","app_metadata":{"role":"barberman","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
SELECT is((SELECT COUNT(*)::integer FROM public.barber_hr_details), 0, 'barberman reads 0 rows from barber_hr_details');
RESET ROLE;

-- ===========================================================================
-- 2. Booking Idempotency-Key, SHA-256 Fingerprint, Midnight Rollover & L2
-- ===========================================================================
-- L2: Populate legacy tenants.qris_raw_payload while keeping tenant_payment_secrets.qris_raw_payload NULL
UPDATE public.tenants SET qris_raw_payload = current_setting('app.p5_qris_static') WHERE id = '11111111-1111-4111-8111-111111111101';
UPDATE public.tenant_payment_secrets SET qris_raw_payload = NULL WHERE tenant_id = '11111111-1111-4111-8111-111111111101';

SELECT set_config('app.p5_l2', (public.book_queue_atomic(
  '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
  'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
  '[]'::jsonb, current_setting('app.p5_today')::date, 'Tamu L2', '08111000', 'Catat L2',
  'online', false, '22222222-2222-4222-8222-222222220102', false, 'qris',
  15, 5, 'pgtap-idem-0001'
))::text, true);

SELECT is((current_setting('app.p5_l2')::jsonb ->> 'idempotent_replay')::boolean, false, 'Fresh booking returns idempotent_replay=false');
SELECT is((current_setting('app.p5_l2')::jsonb ->> 'qris_dynamic_payload'), NULL, 'L2: book_queue_atomic ignores legacy tenants.qris_raw_payload when secret is NULL');
SELECT is(
  (SELECT qris_dynamic_payload FROM public.payments WHERE reservation_id = (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid),
  NULL,
  'L2: persisted payments.qris_dynamic_payload is NULL when secret is NULL'
);
SELECT ok(
  (SELECT idempotency_key = 'pgtap-idem-0001' AND char_length(idempotency_fingerprint) = 64
   FROM public.queue_reservations
   WHERE id = (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid),
  'Fresh idempotent booking stores key and 64-hex SHA-256 fingerprint'
);

-- Replay succeeds even when tenant is closed
UPDATE public.tenants SET is_open = false WHERE id = '11111111-1111-4111-8111-111111111101';
SELECT set_config('app.p5_replay', (public.book_queue_atomic(
  '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
  'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
  '[]'::jsonb, current_setting('app.p5_today')::date, 'Tamu L2', '08111000', 'Catat L2',
  'online', false, '22222222-2222-4222-8222-222222220102', false, 'qris',
  15, 5, 'pgtap-idem-0001'
))::text, true);
UPDATE public.tenants SET is_open = true, qris_raw_payload = NULL WHERE id = '11111111-1111-4111-8111-111111111101';

SELECT is((current_setting('app.p5_replay')::jsonb ->> 'idempotent_replay')::boolean, true, 'Replay while tenant closed returns idempotent_replay=true');
SELECT is(
  current_setting('app.p5_replay')::jsonb ->> 'reservation_id',
  current_setting('app.p5_l2')::jsonb ->> 'reservation_id',
  'Replay returns identical reservation_id'
);
SELECT is(
  current_setting('app.p5_replay')::jsonb ->> 'expected_amount',
  current_setting('app.p5_l2')::jsonb ->> 'expected_amount',
  'Replay returns identical expected_amount'
);

-- Fingerprint mismatch conflicts (additional_services & notes)
SELECT throws_ok(
  format(
    $$SELECT public.book_queue_atomic(
      '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
      'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
      '["33333333-3333-4333-8333-333333330101"]'::jsonb, %L::date, 'Tamu L2', '08111000', 'Catat L2',
      'online', false, '22222222-2222-4222-8222-222222220102', false, 'qris',
      15, 5, 'pgtap-idem-0001'
    )$$,
    current_setting('app.p5_today')
  ),
  '23505',
  'idempotency_key_conflict',
  'Reusing Idempotency-Key with different additional_services raises 23505 conflict'
);
SELECT throws_ok(
  format(
    $$SELECT public.book_queue_atomic(
      '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
      'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
      '[]'::jsonb, %L::date, 'Tamu L2', '08111000', 'Catatan BERBEDA',
      'online', false, '22222222-2222-4222-8222-222222220102', false, 'qris',
      15, 5, 'pgtap-idem-0001'
    )$$,
    current_setting('app.p5_today')
  ),
  '23505',
  'idempotency_key_conflict',
  'Reusing Idempotency-Key with different notes raises 23505 conflict'
);

-- Short key & unused key with past date rejected
SELECT throws_ok(
  format(
    $$SELECT public.book_queue_atomic(
      '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
      'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
      '[]'::jsonb, %L::date, 'Tamu Bad', NULL, NULL,
      'online', true, NULL, false, 'qris', 15, 5, 'bad'
    )$$,
    current_setting('app.p5_today')
  ),
  '22023',
  'invalid_idempotency_key',
  'Short Idempotency-Key rejected with 22023'
);
SELECT throws_ok(
  format(
    $$SELECT public.book_queue_atomic(
      '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
      'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
      '[]'::jsonb, %L::date, 'Tamu Past', NULL, NULL,
      'online', true, NULL, false, 'qris', 15, 5, 'pgtap-unused-past'
    )$$,
    current_setting('app.p5_yesterday')
  ),
  '22023',
  'past_queue_date_not_allowed',
  'Unused Idempotency-Key with past queue_date rejected with 22023'
);

-- Midnight-rollover replay: backdate booking + matching fingerprint to yesterday
INSERT INTO public.queue_reservations (
  id, tenant_id, customer_id, created_by_user_id, barber_id, service_id, queue_date,
  ticket_number, customer_name, notes, booking_type, is_smart_dispatch, status,
  charged_price, complexity_score_snapshot, barber_speed_snapshot,
  fuzzy_crisp_duration, estimated_duration, estimated_start_time,
  idempotency_key, idempotency_fingerprint
) VALUES (
  'eeeeeeee-eeee-4eee-8eee-eeeeeeee0001',
  '11111111-1111-4111-8111-111111111101',
  'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
  'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
  '22222222-2222-4222-8222-222222220102',
  '33333333-3333-4333-8333-333333330103',
  current_setting('app.p5_yesterday')::date,
  'S-91', 'Tamu Tengah Malam', NULL, 'online', true, 'waiting',
  40000, 2.5, 22.0, 17.0, 17, now(),
  'pgtap-midnight-01',
  encode(pg_catalog.sha256(convert_to(jsonb_build_object(
    'tenant_id', '11111111-1111-4111-8111-111111111101'::uuid,
    'customer_id', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001'::uuid,
    'created_by_user_id', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001'::uuid,
    'service_id', '33333333-3333-4333-8333-333333330103'::uuid,
    'additional_service_ids', '[]'::jsonb,
    'queue_date', current_setting('app.p5_yesterday'),
    'customer_name', 'Tamu Tengah Malam',
    'customer_phone', NULL,
    'notes', NULL,
    'booking_type', 'online',
    'is_smart_dispatch', true,
    'preferred_barber_id', NULL,
    'allow_reserve_chair', false,
    'payment_method', 'qris'
  )::text, 'UTF8')), 'hex')
);
INSERT INTO public.payments (tenant_id, reservation_id, payment_method, base_amount, unique_code, amount, status)
VALUES ('11111111-1111-4111-8111-111111111101', 'eeeeeeee-eeee-4eee-8eee-eeeeeeee0001', 'qris', 40000, 91, 40091, 'pending');

SELECT is(
  (public.book_queue_atomic(
    '11111111-1111-4111-8111-111111111101', 'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
    'dddddddd-dddd-4ddd-8ddd-dddddddd0001', '33333333-3333-4333-8333-333333330103',
    '[]'::jsonb, current_setting('app.p5_yesterday')::date, 'Tamu Tengah Malam', NULL, NULL,
    'online', true, NULL, false, 'qris', 15, 5, 'pgtap-midnight-01'
  ) ->> 'idempotent_replay')::boolean,
  true,
  'Midnight-rollover replay succeeds for existing reservation on yesterday date'
);

-- Move Ferdi reservation to checked_in for barberman console test later
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
SELECT lives_ok(
  format(
    $$SELECT public.transition_queue_status(%L::uuid, 'checked_in', 'Verified for barberman test')$$,
    current_setting('app.p5_l2')::jsonb ->> 'reservation_id'
  ),
  'service_role transitions booking from waiting to checked_in'
);
SELECT is(
  (SELECT actor_name FROM public.queue_logs
   WHERE reservation_id = (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid
     AND new_status = 'checked_in'
   ORDER BY created_at DESC LIMIT 1),
  'system',
  'service_role transition records actor_name=system in queue_logs'
);

-- ===========================================================================
-- 3. Customer & Partner Operational RPCs (Migrations 6–27)
-- ===========================================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0001","role":"authenticated","app_metadata":{"role":"customer","tenant_id":null,"is_suspended":false}}', true);
SELECT is(
  EXISTS (
    SELECT 1
    FROM jsonb_array_elements(public.get_tenant_booking_availability('11111111-1111-4111-8111-111111111101', current_setting('app.p5_today')::date)) AS elem
    WHERE elem ->> 'barber_id' = '22222222-2222-4222-8222-222222220104'
  ),
  false,
  'Customer get_tenant_booking_availability excludes reserve chair'
);
SELECT is((SELECT COUNT(*)::integer FROM public.v_customer_bookings), 2, 'cust1 sees only own 2 rows in v_customer_bookings');
SELECT is((public.get_my_account_profile() ->> 'role'), 'customer', 'get_my_account_profile returns only caller own customer profile');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0002","role":"authenticated","app_metadata":{"role":"customer","tenant_id":null,"is_suspended":false}}', true);
SELECT is((SELECT COUNT(*)::integer FROM public.v_customer_bookings), 0, 'cust2 sees 0 rows in v_customer_bookings');
RESET ROLE;

-- Admin Febrian: HR read, no direct delete, dashboard, settings+QRIS, sales report, barber HR upsert, account
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0003","role":"authenticated","app_metadata":{"role":"admin_owner","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
SELECT is((SELECT COUNT(*)::integer FROM public.barber_hr_details), 4, 'admin Febrian reads 4 own barber_hr_details rows');
DELETE FROM public.barber_hr_details WHERE barber_id = '22222222-2222-4222-8222-222222220102';
SELECT is((SELECT COUNT(*)::integer FROM public.barber_hr_details WHERE barber_id = '22222222-2222-4222-8222-222222220102'), 1, 'admin_owner DELETE blocked by RLS policy on barber_hr_details (M1)');
SELECT lives_ok($$SELECT public.get_partner_dashboard_summary('11111111-1111-4111-8111-111111111101')$$, 'admin Febrian accesses dashboard summary');
SELECT lives_ok(
  format($$SELECT public.update_partner_tenant_settings(
    '11111111-1111-4111-8111-111111111101', 'Febrian Barbershop', 'Hanifan Qalbin Prasetyo',
    'Jl. Pala Raya, Mejasem Barat, Tegal', '0878-9690-3760', NULL, '@febrianbarbershop',
    '{}'::jsonb, NULL, NULL, NULL, '09:00', '21:00', 4, 1, true, NULL, 0, %L, NULL, NULL
  )$$, current_setting('app.p5_qris_static')),
  'update_partner_tenant_settings stores static QRIS into tenant_payment_secrets without column error'
);
SELECT is(
  public.get_partner_tenant_settings('11111111-1111-4111-8111-111111111101') ->> 'qris_raw_payload',
  current_setting('app.p5_qris_static'),
  'get_partner_tenant_settings round-trips qris_raw_payload from tenant_payment_secrets'
);
SELECT lives_ok($$SELECT public.get_partner_sales_report('11111111-1111-4111-8111-111111111101', 'daily', NULL)$$, 'get_partner_sales_report succeeds without SELECT * on tenants');
SELECT lives_ok($$SELECT public.upsert_partner_barber(
  '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222220102', 'Ferdi',
  2, 22.0, 29, false, 15, 37.50, NULL, 'dddddddd-dddd-4ddd-8ddd-dddddddd0006'
)$$, 'upsert_partner_barber writes HR fields cleanly into barber_hr_details');
SELECT is(
  (SELECT jsonb_build_object(
     'age', (elem ->> 'age')::integer,
     'annual_leave_quota', (elem ->> 'annual_leave_quota')::integer,
     'commission_rate', (elem ->> 'commission_rate')::numeric
   )
   FROM jsonb_array_elements(public.get_partner_barbers_board('11111111-1111-4111-8111-111111111101') -> 'barbers') AS elem
   WHERE elem ->> 'id' = '22222222-2222-4222-8222-222222220102'),
  '{"age":29,"annual_leave_quota":15,"commission_rate":37.50}'::jsonb,
  'get_partner_barbers_board round-trips age, annual_leave_quota, and commission_rate from barber_hr_details'
);
SELECT is(
  (public.get_my_account_profile() ->> 'role'),
  'admin_owner',
  'get_my_account_profile returns admin_owner profile'
);
SELECT is(
  (public.update_my_account_profile('Admin Febrian Baru', '08123456789', NULL) ->> 'full_name'),
  'Admin Febrian Baru',
  'update_my_account_profile updates allowed profile fields'
);
RESET ROLE;

SELECT is(
  (SELECT age IS NULL AND commission_rate IS NULL AND annual_leave_quota = 12
   FROM public.barbers
   WHERE id = '22222222-2222-4222-8222-222222220102'),
  true,
  'upsert_partner_barber keeps legacy public.barbers HR columns cleared (L1)'
);

-- Cross-tenant admin RR & barberman blocked from Febrian dashboard; demoted stale JWT blocked
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0004","role":"authenticated","app_metadata":{"role":"admin_owner","tenant_id":"11111111-1111-4111-8111-111111111102","is_suspended":false}}', true);
SELECT throws_ok($$SELECT public.get_partner_dashboard_summary('11111111-1111-4111-8111-111111111101')$$, '42501', NULL, 'Cross-tenant admin RR blocked from Febrian dashboard');
SELECT is((SELECT COUNT(*)::integer FROM public.barber_hr_details WHERE tenant_id = '11111111-1111-4111-8111-111111111101'), 0, 'Cross-tenant admin RR reads 0 Febrian barber_hr_details rows');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0008","role":"authenticated","app_metadata":{"role":"admin_owner","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
SELECT throws_ok($$SELECT public.get_partner_dashboard_summary('11111111-1111-4111-8111-111111111101')$$, '42501', NULL, 'Demoted profile blocked from dashboard despite stale admin_owner JWT');
RESET ROLE;

-- ===========================================================================
-- 4. Barberman Chair Console RPCs (Migrations 28–29)
-- ===========================================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0006","role":"authenticated","app_metadata":{"role":"barberman","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
SELECT set_config('app.p5_bc', public.get_barberman_chair_console()::text, true);
SELECT is(
  (SELECT COUNT(*)::integer FROM jsonb_array_elements(current_setting('app.p5_bc')::jsonb -> 'upcoming_queue')),
  1,
  'get_barberman_chair_console returns Ferdi checked_in ticket'
);
SELECT ok(
  NOT ((current_setting('app.p5_bc')::jsonb -> 'upcoming_queue' -> 0) ? 'customer_phone')
  AND NOT ((current_setting('app.p5_bc')::jsonb -> 'upcoming_queue' -> 0) ? 'checkin_qr_token')
  AND NOT ((current_setting('app.p5_bc')::jsonb -> 'upcoming_queue' -> 0) ? 'charged_price')
  AND NOT ((current_setting('app.p5_bc')::jsonb -> 'upcoming_queue' -> 0) ? 'payment_id')
  AND NOT ((current_setting('app.p5_bc')::jsonb -> 'upcoming_queue' -> 0) ? 'commission_rate'),
  'get_barberman_chair_console omits sensitive PII, QR, price, payment, and commission fields'
);
SELECT is(
  (public.toggle_barberman_duty_status(false) ->> 'is_on_duty')::boolean,
  false,
  'toggle_barberman_duty_status sets is_on_duty=false'
);
SELECT is(
  (public.toggle_barberman_duty_status(true) ->> 'is_on_duty')::boolean,
  true,
  'toggle_barberman_duty_status restores is_on_duty=true'
);
SELECT lives_ok(
  format($$SELECT public.call_barberman_queue_customer(%L::uuid)$$, current_setting('app.p5_l2')::jsonb ->> 'reservation_id'),
  'call_barberman_queue_customer succeeds for Ferdi own ticket'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0005","role":"authenticated","app_metadata":{"role":"cashier","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
SELECT throws_ok($$SELECT public.get_barberman_chair_console()$$, '42501', NULL, 'cashier blocked from get_barberman_chair_console');
SELECT throws_ok($$SELECT public.get_partner_dashboard_summary('11111111-1111-4111-8111-111111111102')$$, '42501', NULL, 'cashier blocked from cross-tenant dashboard');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0001","role":"authenticated","app_metadata":{"role":"customer","tenant_id":null,"is_suspended":false}}', true);
SELECT throws_ok($$SELECT public.get_barberman_chair_console()$$, '42501', NULL, 'customer blocked from get_barberman_chair_console');
RESET ROLE;

-- service_role regression checks for record_physical_checkin (Migration 36) and
-- completing a booking so v_skripsi_export_csv is non-empty for pseudonymization test.
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
SELECT is(
  (public.record_physical_checkin(
     (SELECT checkin_qr_token FROM public.queue_reservations WHERE id = (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid)
   ) ->> 'status'),
  'checked_in',
  'service_role executes record_physical_checkin without unassigned-record error'
);
SELECT is(
  (public.transition_queue_status(
     (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid,
     'in_service',
     'Service role start'
   ) ->> 'new_status'),
  'in_service',
  'service_role transitions booking from checked_in to in_service'
);
UPDATE public.queue_reservations
SET actual_start_time = now() - interval '15 minutes'
WHERE id = (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid;
SELECT is(
  (public.transition_queue_status(
     (current_setting('app.p5_l2')::jsonb ->> 'reservation_id')::uuid,
     'completed',
     'Service role finish'
   ) ->> 'new_status'),
  'completed',
  'service_role transitions booking from in_service to completed'
);

-- ===========================================================================
-- 5. Super Admin Console RPCs & Hardening (Migrations 30–33)
-- ===========================================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0008","role":"authenticated","app_metadata":{"role":"super_admin","tenant_id":null,"is_suspended":false}}', true);
SELECT throws_ok($$SELECT public.get_super_admin_console()$$, '42501', NULL, 'Demoted profile blocked from get_super_admin_console despite stale super_admin JWT');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0007","role":"authenticated","app_metadata":{"role":"super_admin","tenant_id":null,"is_suspended":false}}', true);
SELECT is(
  (SELECT (elem ->> 'has_qris')::boolean
   FROM jsonb_array_elements(public.get_super_admin_console() -> 'tenants') AS elem
   WHERE elem ->> 'id' = '11111111-1111-4111-8111-111111111101'),
  true,
  'get_super_admin_console derives has_qris from tenant_payment_secrets'
);
SELECT throws_ok(
  $$SELECT public.set_super_admin_user_suspended('dddddddd-dddd-4ddd-8ddd-dddddddd0001', true, 'test')$$,
  '42501',
  'cannot_suspend_non_staff',
  'set_super_admin_user_suspended rejects suspending customer accounts'
);
SELECT throws_ok(
  $$SELECT public.set_super_admin_user_suspended('dddddddd-dddd-4ddd-8ddd-dddddddd0007', true, 'self')$$,
  '42501',
  'cannot_suspend_super_admin',
  'set_super_admin_user_suspended rejects suspending self'
);

-- Suspend staff once -> 1 notification; repeat no-op -> 0 extra notifications (L4)
SELECT public.set_super_admin_user_suspended('dddddddd-dddd-4ddd-8ddd-dddddddd0005', true, 'Evaluasi SOP');
SELECT public.set_super_admin_user_suspended('dddddddd-dddd-4ddd-8ddd-dddddddd0005', true, 'Evaluasi ulang');
SELECT is(
  (SELECT COUNT(*)::integer FROM public.notifications WHERE user_id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0005' AND category = 'system'),
  1,
  'L4: no-op repeat set_super_admin_user_suspended sends zero duplicate notifications'
);

-- Suspend tenant once -> is_open=false + 1 notification; repeat no-op -> 0 extra notifications (L4)
SELECT is(
  (public.set_super_admin_tenant_active('11111111-1111-4111-8111-111111111101', false, 'Audit') ->> 'is_open')::boolean,
  false,
  'set_super_admin_tenant_active closes tenant when suspending'
);
SELECT public.set_super_admin_tenant_active('11111111-1111-4111-8111-111111111101', false, 'Audit ulang');
SELECT is(
  (SELECT COUNT(*)::integer FROM public.notifications WHERE user_id = 'dddddddd-dddd-4ddd-8ddd-dddddddd0003' AND category = 'tenant'),
  1,
  'L4: no-op repeat set_super_admin_tenant_active sends zero duplicate notifications'
);

-- Broadcast cooldown (M2)
SELECT lives_ok(
  $$SELECT public.send_super_admin_broadcast('all_partners', 'Info Maintenance', 'Jadwal pemeliharaan malam pukul 23:00 WIB.', NULL)$$,
  'First super admin broadcast succeeds'
);
SELECT ok(
  (SELECT COUNT(*)::integer FROM public.notifications WHERE title = 'Info Maintenance') >= 1,
  'First super admin broadcast inserts notification rows'
);
SELECT throws_ok(
  $$SELECT public.send_super_admin_broadcast('all_partners', 'Info Maintenance', 'Pesan duplikat dalam cooldown 60 detik.', NULL)$$,
  'P0001',
  'broadcast_cooldown_active',
  'Duplicate broadcast title within 60s raises broadcast_cooldown_active'
);

-- Thesis Lab & non-vacuous pseudonymized CSV export
SELECT lives_ok($$SELECT public.get_super_admin_thesis_lab(NULL)$$, 'get_super_admin_thesis_lab succeeds');
SELECT set_config('app.p5_export', public.get_super_admin_thesis_export_rows(NULL)::text, true);
SELECT ok(
  jsonb_array_length(current_setting('app.p5_export')::jsonb -> 'rows') >= 1
  AND (current_setting('app.p5_export')::jsonb -> 'rows' -> 0 ->> 'customer_name') LIKE 'Tamu-%',
  'get_super_admin_thesis_export_rows returns >= 1 completed row and pseudonymizes customer_name as Tamu-<prefix>'
);
RESET ROLE;

-- Suspended tenant admin blocked from updating barber_hr_details (M1)
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddd0003","role":"authenticated","app_metadata":{"role":"admin_owner","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);
UPDATE public.barber_hr_details SET commission_rate = 50.0 WHERE barber_id = '22222222-2222-4222-8222-222222220102';
RESET ROLE;

SELECT is(
  (SELECT commission_rate FROM public.barber_hr_details WHERE barber_id = '22222222-2222-4222-8222-222222220102'),
  37.50::numeric,
  'M1: suspended tenant admin_owner cannot update barber_hr_details'
);

SELECT * FROM finish();
ROLLBACK;
