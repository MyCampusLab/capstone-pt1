BEGIN;
SELECT plan(20);

INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'm5_cust@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Tamu Uji"}'::jsonb, now(), now()),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'm5_staff@test.local', 'x', now(), '{}'::jsonb, '{"full_name":"Kasir Uji"}'::jsonb, now(), now());

UPDATE public.profiles SET role = 'cashier', tenant_id = '11111111-1111-4111-8111-111111111101'
WHERE id = 'cccccccc-cccc-4ccc-8ccc-cccccccc0002';

-- 1. Fuzzy Sugeno Golden Vector parity in Postgres (6.5, 32.0 -> 46.67, 47)
SELECT is(
  (SELECT crisp_duration FROM private.calculate_fuzzy_sugeno(6.5, 32.0)),
  46.67::numeric,
  'SQL Fuzzy Sugeno crisp duration matches Golden Vector 46.67'
);
SELECT is(
  (SELECT rounded_duration FROM private.calculate_fuzzy_sugeno(6.5, 32.0)),
  47,
  'SQL Fuzzy Sugeno rounded duration matches Golden Vector 47'
);
SELECT throws_ok(
  $$SELECT * FROM private.calculate_fuzzy_sugeno('NaN'::numeric, 27.5)$$,
  '22023',
  NULL,
  'SQL Fuzzy Sugeno rejects NaN complexity'
);

-- 2. In-DB EMVCo QRIS CRC-16 UTF-8 parity & malformed rejection
SELECT is(
  private.crc16_ccitt_utf8('123456789'),
  '29B1',
  'SQL CRC-16/CCITT-FALSE matches standard vector 123456789 -> 29B1'
);

-- Build valid static QRIS with multi-byte UTF-8 merchant name "Café Barber ★" (16 UTF-8 bytes)
SELECT set_config(
  'app.utf8_qris_body',
  '00020101021126440014ID.CO.QRIS.WWW0115ID10203040506070203UMI5204723053033605802ID5916Café Barber ★6005TEGAL6304',
  true
);
SELECT set_config(
  'app.utf8_qris_static',
  current_setting('app.utf8_qris_body') || private.crc16_ccitt_utf8(current_setting('app.utf8_qris_body')),
  true
);
SELECT ok(
  private.generate_dynamic_qris(current_setting('app.utf8_qris_static'), 45001) LIKE '%010212%540545001%6304____',
  'SQL generate_dynamic_qris handles UTF-8 multi-byte merchant name and injects 01=12 + Tag 54'
);
SELECT throws_ok(
  $$SELECT private.generate_dynamic_qris('BROKEN_QRIS', 45001)$$,
  '22023',
  NULL,
  'SQL generate_dynamic_qris rejects malformed static QRIS'
);

-- 3. tenant_payment_secrets trigger rejects malformed QRIS; book_queue_atomic also rolls back corrupted stored secret
SELECT throws_ok(
  $$UPDATE public.tenant_payment_secrets SET qris_raw_payload = 'BROKEN_QRIS' WHERE tenant_id = '11111111-1111-4111-8111-111111111101'$$,
  '22023',
  NULL,
  'trg_tps_guard_integrity rejects malformed static QRIS at write time'
);
SET LOCAL session_replication_role = replica;
UPDATE public.tenant_payment_secrets SET qris_raw_payload = 'BROKEN_QRIS' WHERE tenant_id = '11111111-1111-4111-8111-111111111101';
SET LOCAL session_replication_role = origin;
SELECT throws_ok(
  $$SELECT public.book_queue_atomic(
    '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
    'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
    '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu Bad QRIS', NULL, NULL,
    'online', true, NULL, false, 'qris'
  )$$,
  '22023',
  NULL,
  'book_queue_atomic rolls back cleanly when tenant static QRIS is malformed'
);
SELECT is(
  (SELECT COUNT(*)::integer FROM public.queue_reservations WHERE tenant_id = '11111111-1111-4111-8111-111111111101'),
  0,
  'Zero orphan reservations left after malformed QRIS rollback'
);
UPDATE public.tenant_payment_secrets SET qris_raw_payload = current_setting('app.utf8_qris_static') WHERE tenant_id = '11111111-1111-4111-8111-111111111101';

-- 4. book_queue_atomic rejects past date and online+cash
SELECT throws_ok(
  $$SELECT public.book_queue_atomic(
    '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
    'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
    '[]'::jsonb, ((now() AT TIME ZONE 'Asia/Jakarta')::date - 1), 'Tamu', NULL, NULL,
    'online', true, NULL, false, 'qris'
  )$$,
  '22023',
  NULL,
  'book_queue_atomic rejects past queue_date'
);

SELECT throws_ok(
  $$SELECT public.book_queue_atomic(
    '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
    'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
    '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu', NULL, NULL,
    'online', true, NULL, false, 'cash'
  )$$,
  '22023',
  NULL,
  'book_queue_atomic rejects online + cash'
);

-- 5. book_queue_atomic rejects customer manually choosing reserve chair (even if on duty)
UPDATE public.barbers SET is_on_duty = true WHERE id = '22222222-2222-4222-8222-222222220104';
SELECT throws_ok(
  $$SELECT public.book_queue_atomic(
    '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
    'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
    '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu', NULL, NULL,
    'online', false, '22222222-2222-4222-8222-222222220104', false, 'qris'
  )$$,
  'P0001',
  NULL,
  'book_queue_atomic blocks reserve chair when p_allow_reserve_chair=false'
);
UPDATE public.barbers SET is_on_duty = false WHERE id = '22222222-2222-4222-8222-222222220104';

-- 6. Smart Dispatch balances 3 consecutive bookings across Febrian's 3 active chairs & writes dynamic QRIS
SELECT set_config('app.m5_b1', (public.book_queue_atomic(
  '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
  'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
  '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu 1', NULL, NULL,
  'online', true, NULL, false, 'qris'
))::text, true);

SELECT set_config('app.m5_b2', (public.book_queue_atomic(
  '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
  'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
  '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu 2', NULL, NULL,
  'online', true, NULL, false, 'qris'
))::text, true);

SELECT set_config('app.m5_b3', (public.book_queue_atomic(
  '11111111-1111-4111-8111-111111111101', 'cccccccc-cccc-4ccc-8ccc-cccccccc0001',
  'cccccccc-cccc-4ccc-8ccc-cccccccc0001', '33333333-3333-4333-8333-333333330103',
  '[]'::jsonb, (now() AT TIME ZONE 'Asia/Jakarta')::date, 'Tamu 3', NULL, NULL,
  'online', true, NULL, false, 'qris'
))::text, true);

SELECT is(
  (SELECT COUNT(DISTINCT barber_id)::integer FROM public.queue_reservations WHERE tenant_id = '11111111-1111-4111-8111-111111111101'),
  3,
  'Three consecutive Smart Dispatch bookings distribute across all 3 active barbers'
);

SELECT ok(
  (SELECT qris_dynamic_payload IS NOT NULL AND qris_dynamic_payload LIKE '%010212%5405%'
   FROM public.payments WHERE id = (((current_setting('app.m5_b1')::jsonb) ->> 'payment_id')::uuid)),
  'book_queue_atomic stores dynamic QRIS atomically in public.payments'
);

-- 7. verify_dompetku_payment_atomic: matched -> checked_in + notification + duplicate + unmatched
SELECT is(
  (public.verify_dompetku_payment_atomic(
    '11111111-1111-4111-8111-111111111101',
    'DK-M5-001',
    ((current_setting('app.m5_b1')::jsonb) ->> 'expected_amount')::numeric,
    'QRIS',
    'Pembayar Uji'
  ) ->> 'status'),
  'matched',
  'verify_dompetku_payment_atomic matches pending payment'
);

SELECT is(
  (SELECT status FROM public.queue_reservations WHERE id = (((current_setting('app.m5_b1')::jsonb) ->> 'reservation_id')::uuid)),
  'checked_in',
  'Matched payment transitions waiting reservation to checked_in atomically'
);

SELECT is(
  (public.verify_dompetku_payment_atomic(
    '11111111-1111-4111-8111-111111111101',
    'DK-M5-001',
    ((current_setting('app.m5_b1')::jsonb) ->> 'expected_amount')::numeric,
    'QRIS'
  ) ->> 'status'),
  'duplicate_ignored',
  'Duplicate dompetku_tx_id returns duplicate_ignored'
);

SELECT is(
  (public.verify_dompetku_payment_atomic(
    '11111111-1111-4111-8111-111111111101',
    'DK-M5-UNMATCH',
    987654,
    'DANA'
  ) ->> 'status'),
  'recorded_unmatched',
  'Unknown payment amount records into unmatched_payment_notifications'
);

-- 8. CRITICAL regression test: expire_stale_waiting_reservations skips verified & proof_submitted
UPDATE public.queue_reservations
SET expires_at = now() - interval '5 minutes'
WHERE id = (((current_setting('app.m5_b2')::jsonb) ->> 'reservation_id')::uuid);
UPDATE public.payments
SET status = 'verified', expires_at = now() - interval '5 minutes'
WHERE id = (((current_setting('app.m5_b2')::jsonb) ->> 'payment_id')::uuid);

UPDATE public.queue_reservations
SET expires_at = now() - interval '5 minutes'
WHERE id = (((current_setting('app.m5_b3')::jsonb) ->> 'reservation_id')::uuid);
UPDATE public.payments
SET status = 'proof_submitted', expires_at = now() - interval '5 minutes'
WHERE id = (((current_setting('app.m5_b3')::jsonb) ->> 'payment_id')::uuid);

SELECT is(
  public.expire_stale_waiting_reservations(),
  0,
  'expire_stale_waiting_reservations skips verified and proof_submitted waiting reservations'
);

SELECT is(
  (SELECT COUNT(*)::integer FROM public.queue_reservations WHERE status = 'waiting' AND tenant_id = '11111111-1111-4111-8111-111111111101'),
  2,
  'Both protected waiting reservations remain untouched'
);

SELECT * FROM finish();
ROLLBACK;
