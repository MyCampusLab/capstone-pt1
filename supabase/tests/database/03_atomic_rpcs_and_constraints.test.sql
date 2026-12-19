BEGIN;
SELECT plan(14);

INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rpc_cashier_f@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Kasir Irma"}'::jsonb, now(), now()),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rpc_cashier_rr@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Kasir RR"}'::jsonb, now(), now()),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0003', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rpc_hakim@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Hakim"}'::jsonb, now(), now());

UPDATE public.profiles SET role = 'cashier',   tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001';
UPDATE public.profiles SET role = 'cashier',   tenant_id = '11111111-1111-4111-8111-111111111102' WHERE id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0002';
UPDATE public.profiles SET role = 'barberman', tenant_id = '11111111-1111-4111-8111-111111111101' WHERE id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0003';
UPDATE public.barbers  SET user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0003' WHERE id = '22222222-2222-4222-8222-222222220103';

-- 1. create_reservation_atomic resolves Febrian Rp45.000 override vs Ferdi Rp40.000 base
SELECT is(
  (
    SELECT (public.create_reservation_atomic(
      '11111111-1111-4111-8111-111111111101', NULL, 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001',
      '22222222-2222-4222-8222-222222220101', '33333333-3333-4333-8333-333333330103', '[]'::jsonb,
      current_date, 'Tamu Febrian', '08111', NULL, 'online', false, 'qris', 2.5, 27.5, 20.0, 20, now()
    ) ->> 'base_amount')::numeric
  ),
  45000.00::numeric,
  'Febrian Cut Only uses per-barber override price Rp 45.000'
);

SELECT is(
  (
    SELECT (public.create_reservation_atomic(
      '11111111-1111-4111-8111-111111111101', NULL, 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001',
      '22222222-2222-4222-8222-222222220102', '33333333-3333-4333-8333-333333330103', '[]'::jsonb,
      current_date, 'Tamu Ferdi', '08222', NULL, 'online', true, 'qris', 2.5, 22.0, 17.0, 17, now()
    ) ->> 'ticket_number')
  ),
  'S-02',
  'Second online booking receives sequential daily ticket S-02'
);

SELECT is(
  (SELECT base_amount FROM public.payments p JOIN public.queue_reservations q ON q.id = p.reservation_id WHERE q.ticket_number = 'S-02' AND q.tenant_id = '11111111-1111-4111-8111-111111111101'),
  40000.00::numeric,
  'Ferdi Cut Only uses base tariff Rp 40.000'
);

-- 3rd booking with same base price 40000 gets distinct unique_code (no collision)
SELECT ok(
  (
    SELECT (
      public.create_reservation_atomic(
        '11111111-1111-4111-8111-111111111101', NULL, 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001',
        '22222222-2222-4222-8222-222222220102', '33333333-3333-4333-8333-333333330103', '[]'::jsonb,
        current_date, 'Tamu Ferdi 2', '08333', NULL, 'online', true, 'qris', 2.5, 22.0, 17.0, 17, now()
      ) ->> 'unique_code'
    )::integer
    <>
    (SELECT unique_code FROM public.payments p JOIN public.queue_reservations q ON q.id = p.reservation_id WHERE q.ticket_number = 'S-02' AND q.tenant_id = '11111111-1111-4111-8111-111111111101')
  ),
  'Parallel online bookings with same base price receive distinct unique_code'
);

-- Stash S-02 id & QR token in transaction-local GUCs so restricted-role tests pass real values
SELECT set_config('app.test_s02_id', (SELECT id::text FROM public.queue_reservations WHERE ticket_number = 'S-02' AND tenant_id = '11111111-1111-4111-8111-111111111101'), true);
SELECT set_config('app.test_s02_qr', (SELECT checkin_qr_token FROM public.queue_reservations WHERE ticket_number = 'S-02' AND tenant_id = '11111111-1111-4111-8111-111111111101'), true);

-- 2. Invalid state jump waiting -> completed is rejected (tested as authorized Febrian cashier)
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001","role":"authenticated","app_metadata":{"role":"cashier","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);

SELECT throws_ok(
  format('SELECT public.transition_queue_status(%L::uuid, %L)', current_setting('app.test_s02_id'), 'completed'),
  '22023',
  NULL,
  'State machine rejects waiting -> completed jump'
);

-- 3. Valid lifecycle transition as Febrian cashier: waiting -> checked_in
SELECT is(
  (SELECT (public.transition_queue_status(
    current_setting('app.test_s02_id')::uuid,
    'checked_in',
    'Verified payment'
  ) ->> 'new_status')),
  'checked_in',
  'Febrian cashier can transition S-02 from waiting to checked_in'
);

-- Physical H-10 QR check-in by Febrian cashier succeeds
SELECT ok(
  (SELECT (public.record_physical_checkin(current_setting('app.test_s02_qr')) ->> 'arrived_at') IS NOT NULL),
  'record_physical_checkin sets arrived_at for matching tenant cashier'
);
RESET ROLE;

-- 4. Cross-tenant cashier RR blocked from check-in on Febrian QR token
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0002","role":"authenticated","app_metadata":{"role":"cashier","tenant_id":"11111111-1111-4111-8111-111111111102","is_suspended":false}}', true);

SELECT throws_ok(
  format('SELECT public.record_physical_checkin(%L)', current_setting('app.test_s02_qr')),
  '42501',
  NULL,
  'Cross-tenant cashier RR blocked from checking in Febrian QR token'
);
RESET ROLE;

-- 5. Barberman Hakim cannot transition Ferdi chair ticket S-02
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0003","role":"authenticated","app_metadata":{"role":"barberman","tenant_id":"11111111-1111-4111-8111-111111111101","is_suspended":false}}', true);

SELECT throws_ok(
  format('SELECT public.transition_queue_status(%L::uuid, %L)', current_setting('app.test_s02_id'), 'in_service'),
  '42501',
  NULL,
  'Barberman Hakim blocked from transitioning Ferdi chair ticket'
);
RESET ROLE;

-- 6. Complete S-02 via service_role JWT -> logs actual_duration_seconds & populates queue_logs
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
SELECT public.transition_queue_status(
  current_setting('app.test_s02_id')::uuid,
  'in_service',
  'Start cut'
);
UPDATE public.queue_reservations
SET actual_start_time = now() - interval '20 minutes'
WHERE id = current_setting('app.test_s02_id')::uuid;

SELECT ok(
  (SELECT (public.transition_queue_status(
    current_setting('app.test_s02_id')::uuid,
    'completed',
    'Done cut'
  ) ->> 'actual_duration_seconds')::integer >= 1190),
  'Completed transition records accurate stopwatch seconds'
);

SELECT is(
  (SELECT COUNT(*)::integer FROM public.queue_logs WHERE reservation_id = current_setting('app.test_s02_id')::uuid),
  5,
  'Audit queue_logs captures created + checked_in + physical_checkin + in_service + completed'
);

-- 7. expire_stale_waiting_reservations expires payment AND cancels waiting reservation
UPDATE public.queue_reservations
SET expires_at = now() - interval '1 minute'
WHERE ticket_number = 'S-01' AND tenant_id = '11111111-1111-4111-8111-111111111101';
UPDATE public.payments
SET expires_at = now() - interval '1 minute'
WHERE reservation_id = (SELECT id FROM public.queue_reservations WHERE ticket_number = 'S-01' AND tenant_id = '11111111-1111-4111-8111-111111111101');

SELECT is(public.expire_stale_waiting_reservations(), 1, 'expire_stale_waiting_reservations cancels 1 overdue booking');

-- 8. SUS generated column math check
INSERT INTO public.sus_responses (tenant_id, respondent_role, q1, q2, q3, q4, q5, q6, q7, q8, q9, q10)
VALUES
  ('11111111-1111-4111-8111-111111111101', 'customer', 5, 1, 5, 1, 5, 1, 5, 1, 5, 1),
  ('11111111-1111-4111-8111-111111111101', 'customer', 3, 3, 3, 3, 3, 3, 3, 3, 3, 3);

SELECT is(
  (SELECT sus_score FROM public.sus_responses WHERE q1 = 5 AND q2 = 1 LIMIT 1),
  100.00::numeric,
  'SUS generated score matches formula for perfect answers (100.00)'
);
SELECT is(
  (SELECT sus_score FROM public.sus_responses WHERE q1 = 3 AND q2 = 3 LIMIT 1),
  50.00::numeric,
  'SUS generated score matches formula for neutral answers (50.00)'
);

SELECT * FROM finish();
ROLLBACK;
