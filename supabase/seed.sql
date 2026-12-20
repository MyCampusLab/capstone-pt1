-- Idempotent Verified 3-Mitra Seed for Geges SmartBarber v2
-- Source: docs/BLUEPRINT_VISUAL_DAN_ALUR_V2.md & build_uts_ttg.py (signed letters 18 Nov 2026)
-- ZERO hardcoded payment secrets. ZERO fabricated completed queue / MAE / MAPE rows.

-- ---------------------------------------------------------------------------
-- 1. 3 Partner Barbershops (Tenants)
-- ---------------------------------------------------------------------------
INSERT INTO public.tenants (
  id, slug, name, legal_name, owner_name, address, phone, instagram_handle,
  social_links, open_time, close_time, chairs_count, wash_chairs_count,
  has_cashier_desk, default_off_day, barber_selection_fee, is_open, is_active
)
VALUES
  (
    '11111111-1111-4111-8111-111111111101',
    'febrian-barbershop',
    'Febrian Barbershop',
    'Febrian Barbershop',
    'Hanifan Qalbin Prasetyo',
    'Jl. Pala Raya, Kademangan, Mejasem Barat, Kec. Kramat, Kab. Tegal 52181',
    '0878-9690-3760',
    '@febrianbarbershop',
    '{"instagram":"https://instagram.com/febrianbarbershop","whatsapp":"https://wa.me/6287896903760"}'::jsonb,
    '09:00',
    '21:00',
    4,
    1,
    true,
    NULL,
    0,
    true,
    true
  ),
  (
    '11111111-1111-4111-8111-111111111102',
    'rr-barber-studio',
    'RR Barber Studio',
    'RR Barber Studio',
    'Riyanto',
    'Samping Big Laundry, Jl. Projosumarto 1, Kaladawa, Kec. Talang, Kab. Tegal 52193',
    '0882-2632-3086',
    '@rrbarberstudio4',
    '{"instagram":"https://instagram.com/rrbarberstudio4","whatsapp":"https://wa.me/6288226323086"}'::jsonb,
    '10:00',
    '21:00',
    2,
    1,
    true,
    'monday',
    0,
    true,
    true
  ),
  (
    '11111111-1111-4111-8111-111111111103',
    'stupid-culture',
    'Stupid Culture Barbershop',
    'Stupid Culture Barbershop',
    'Dinar Sam Hilal',
    'Jl. Kapten Ismail No. 20, Kota Tegal (Depan SJT Custom)',
    '0857-2756-6125',
    '@stup.idculture',
    '{"instagram":"https://instagram.com/stup.idculture","whatsapp":"https://wa.me/6285727566125"}'::jsonb,
    '09:00',
    '20:30',
    2,
    1,
    false,
    NULL,
    0,
    true,
    true
  )
ON CONFLICT (slug) DO UPDATE SET
  name = EXCLUDED.name,
  owner_name = EXCLUDED.owner_name,
  address = EXCLUDED.address,
  phone = EXCLUDED.phone,
  instagram_handle = EXCLUDED.instagram_handle,
  open_time = EXCLUDED.open_time,
  close_time = EXCLUDED.close_time,
  chairs_count = EXCLUDED.chairs_count,
  wash_chairs_count = EXCLUDED.wash_chairs_count,
  has_cashier_desk = EXCLUDED.has_cashier_desk,
  default_off_day = EXCLUDED.default_off_day;

-- Dynamically generated webhook secrets (never hardcoded in Git)
INSERT INTO public.tenant_payment_secrets (tenant_id, webhook_secret)
VALUES
  ('11111111-1111-4111-8111-111111111101', encode(extensions.gen_random_bytes(24), 'hex')),
  ('11111111-1111-4111-8111-111111111102', encode(extensions.gen_random_bytes(24), 'hex')),
  ('11111111-1111-4111-8111-111111111103', encode(extensions.gen_random_bytes(24), 'hex'))
ON CONFLICT (tenant_id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 2. Barbers & Chairs (exact counts: Febrian 4 [3 active + 1 reserve],
--    RR 2 [1 active + 1 reserve], Stupid Culture 2 [1 active + 1 reserve])
--    speed_val uses initial midpoint prior pending stopwatch calibration (Tahap 4)
-- ---------------------------------------------------------------------------
INSERT INTO public.barbers (
  id, tenant_id, name, chair_number, speed_val, is_on_duty, is_reserve_chair, is_active, weekly_off_days
)
VALUES
  -- Febrian Barbershop
  ('22222222-2222-4222-8222-222222220101', '11111111-1111-4111-8111-111111111101', 'Febrian (Febri)', 1, 27.5, true,  false, true, ARRAY[]::text[]),
  ('22222222-2222-4222-8222-222222220102', '11111111-1111-4111-8111-111111111101', 'Ferdi',           2, 22.0, true,  false, true, ARRAY[]::text[]),
  ('22222222-2222-4222-8222-222222220103', '11111111-1111-4111-8111-111111111101', 'Hakim',           3, 35.0, true,  false, true, ARRAY[]::text[]),
  ('22222222-2222-4222-8222-222222220104', '11111111-1111-4111-8111-111111111101', 'Kursi Cadangan 4', 4, 27.5, false, true,  true, ARRAY[]::text[]),
  -- RR Barber Studio (routine Monday OFF)
  ('22222222-2222-4222-8222-222222220201', '11111111-1111-4111-8111-111111111102', 'Riyanto (Ryan)',  1, 27.5, true,  false, true, ARRAY['monday']::text[]),
  ('22222222-2222-4222-8222-222222220202', '11111111-1111-4111-8111-111111111102', 'Kursi Cadangan 2', 2, 27.5, false, true,  true, ARRAY['monday']::text[]),
  -- Stupid Culture Barbershop (ad-hoc OFF schedule)
  ('22222222-2222-4222-8222-222222220301', '11111111-1111-4111-8111-111111111103', 'Dinar Sam Hilal', 1, 27.5, true,  false, true, ARRAY[]::text[]),
  ('22222222-2222-4222-8222-222222220302', '11111111-1111-4111-8111-111111111103', 'Kursi Cadangan 2', 2, 27.5, false, true,  true, ARRAY[]::text[])
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  chair_number = EXCLUDED.chair_number,
  is_reserve_chair = EXCLUDED.is_reserve_chair,
  weekly_off_days = EXCLUDED.weekly_off_days;

-- Isolated barber HR rows (authoritative store since Migration 32)
INSERT INTO public.barber_hr_details (barber_id, tenant_id)
SELECT b.id, b.tenant_id
FROM public.barbers b
ON CONFLICT (barber_id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 3. Complete Official Catalog: 34 items (10 Febrian + 14 RR + 1 RR Serum + 9 Stupid Culture)
-- ---------------------------------------------------------------------------
INSERT INTO public.services (
  id, tenant_id, service_group, name, price, price_max, is_starting_price,
  complexity_score, complexity_class, base_duration_min, sort_order
)
VALUES
  -- Febrian Barbershop (10 services)
  ('33333333-3333-4333-8333-333333330101', '11111111-1111-4111-8111-111111111101', 'Haircut',   'Trim & Shav',         5000,   15000,  false, 1.2, 'ringan', 10, 1),
  ('33333333-3333-4333-8333-333333330102', '11111111-1111-4111-8111-111111111101', 'Haircut',   'Wash & Styling',      20000,  NULL,   false, 1.5, 'ringan', 15, 2),
  ('33333333-3333-4333-8333-333333330103', '11111111-1111-4111-8111-111111111101', 'Haircut',   'Cut Only',            40000,  NULL,   false, 2.5, 'ringan', 20, 3),
  ('33333333-3333-4333-8333-333333330104', '11111111-1111-4111-8111-111111111101', 'Haircut',   'Full Service',        45000,  NULL,   false, 4.5, 'sedang', 35, 4),
  ('33333333-3333-4333-8333-333333330105', '11111111-1111-4111-8111-111111111101', 'Treatment', 'Hair Mask Scalp',     50000,  NULL,   false, 5.5, 'sedang', 40, 5),
  ('33333333-3333-4333-8333-333333330106', '11111111-1111-4111-8111-111111111101', 'Coloring',  'Coloring Basic',      70000,  100000, false, 6.5, 'sedang', 55, 6),
  ('33333333-3333-4333-8333-333333330107', '11111111-1111-4111-8111-111111111101', 'Treatment', 'Downperm & Rootlift', 100000, 150000, false, 8.0, 'rumit',  60, 7),
  ('33333333-3333-4333-8333-333333330108', '11111111-1111-4111-8111-111111111101', 'Coloring',  'Fashion Color',       200000, 400000, false, 9.5, 'rumit',  110, 8),
  ('33333333-3333-4333-8333-333333330109', '11111111-1111-4111-8111-111111111101', 'Treatment', 'Chemical Perming',    230000, 300000, false, 9.0, 'rumit',  75, 9),
  ('33333333-3333-4333-8333-333333330110', '11111111-1111-4111-8111-111111111101', 'Treatment', 'Keratin',             230000, 350000, false, 9.5, 'rumit',  80, 10),

  -- RR Barber Studio (14 official items + 1 Serum archive add-on = 15)
  ('33333333-3333-4333-8333-333333330201', '11111111-1111-4111-8111-111111111102', 'Hair Cut',  'Trim',                5000,   NULL,   false, 1.0, 'ringan', 10, 1),
  ('33333333-3333-4333-8333-333333330202', '11111111-1111-4111-8111-111111111102', 'Hair Cut',  'Wash + Styling',      20000,  NULL,   false, 1.5, 'ringan', 15, 2),
  ('33333333-3333-4333-8333-333333330203', '11111111-1111-4111-8111-111111111102', 'Hair Cut',  'Reguler Haircut',     30000,  NULL,   false, 2.5, 'ringan', 20, 3),
  ('33333333-3333-4333-8333-333333330204', '11111111-1111-4111-8111-111111111102', 'Hair Cut',  'Complete Haircut',    35000,  NULL,   false, 4.5, 'sedang', 35, 4),
  ('33333333-3333-4333-8333-333333330205', '11111111-1111-4111-8111-111111111102', 'Hair Cut',  'CH + Masker',         50000,  NULL,   true,  6.0, 'sedang', 45, 5),
  ('33333333-3333-4333-8333-333333330206', '11111111-1111-4111-8111-111111111102', 'Treatment', 'Hair Mask',           30000,  NULL,   true,  5.0, 'sedang', 35, 6),
  ('33333333-3333-4333-8333-333333330207', '11111111-1111-4111-8111-111111111102', 'Treatment', 'Down Perm',           120000, NULL,   true,  8.0, 'rumit',  60, 7),
  ('33333333-3333-4333-8333-333333330208', '11111111-1111-4111-8111-111111111102', 'Treatment', 'Smoothing',           200000, NULL,   true,  9.0, 'rumit',  80, 8),
  ('33333333-3333-4333-8333-333333330209', '11111111-1111-4111-8111-111111111102', 'Treatment', 'Keratin',             220000, NULL,   true,  9.5, 'rumit',  85, 9),
  ('33333333-3333-4333-8333-333333330210', '11111111-1111-4111-8111-111111111102', 'Coloring',  'Basic Black',         55000,  NULL,   true,  6.0, 'sedang', 50, 10),
  ('33333333-3333-4333-8333-333333330211', '11111111-1111-4111-8111-111111111102', 'Coloring',  'Dark Brown',          65000,  NULL,   true,  6.5, 'sedang', 55, 11),
  ('33333333-3333-4333-8333-333333330212', '11111111-1111-4111-8111-111111111102', 'Coloring',  'Hairlight',           100000, NULL,   true,  8.5, 'rumit',  75, 12),
  ('33333333-3333-4333-8333-333333330213', '11111111-1111-4111-8111-111111111102', 'Coloring',  'Hairlight + Color',   150000, NULL,   true,  9.0, 'rumit',  90, 13),
  ('33333333-3333-4333-8333-333333330214', '11111111-1111-4111-8111-111111111102', 'Coloring',  'Full Color',          175000, NULL,   true,  9.5, 'rumit',  95, 14),
  ('33333333-3333-4333-8333-333333330215', '11111111-1111-4111-8111-111111111102', 'Add-on',    'Serum',               35000,  NULL,   false, 1.5, 'ringan', 10, 15),

  -- Stupid Culture Barbershop (9 services)
  ('33333333-3333-4333-8333-333333330301', '11111111-1111-4111-8111-111111111103', 'Anak & Pangkas',    'Hanya Cukur Anak',      25000,  NULL,   false, 2.0, 'ringan', 20, 1),
  ('33333333-3333-4333-8333-333333330302', '11111111-1111-4111-8111-111111111103', 'Anak & Pangkas',    'Hanya Cukur Dewasa',    30000,  NULL,   false, 2.5, 'ringan', 25, 2),
  ('33333333-3333-4333-8333-333333330303', '11111111-1111-4111-8111-111111111103', 'Anak & Pangkas',    'Hanya Keramas',         20000,  NULL,   false, 1.5, 'ringan', 15, 3),
  ('33333333-3333-4333-8333-333333330304', '11111111-1111-4111-8111-111111111103', 'Anak & Pangkas',    'Trim Kumis/Jenggot',    5000,   15000,  false, 1.0, 'ringan', 10, 4),
  ('33333333-3333-4333-8333-333333330305', '11111111-1111-4111-8111-111111111103', 'Anak & Pangkas',    'Cukur + Keramas',       35000,  NULL,   false, 4.5, 'sedang', 35, 5),
  ('33333333-3333-4333-8333-333333330306', '11111111-1111-4111-8111-111111111103', 'Perawatan & Semir', 'Perawatan Rambut Kusut', 50000, NULL,   false, 5.5, 'sedang', 40, 6),
  ('33333333-3333-4333-8333-333333330307', '11111111-1111-4111-8111-111111111103', 'Perawatan & Semir', 'Semir Uban Hitam',      45000,  NULL,   false, 6.0, 'sedang', 45, 7),
  ('33333333-3333-4333-8333-333333330308', '11111111-1111-4111-8111-111111111103', 'Perawatan & Semir', 'Semir Coklat/Biru Gelap', 55000, NULL,  false, 6.5, 'sedang', 50, 8),
  ('33333333-3333-4333-8333-333333330309', '11111111-1111-4111-8111-111111111103', 'Perawatan & Semir', 'Semir Highlight',       170000, 220000, false, 9.0, 'rumit',  85, 9)
ON CONFLICT (id) DO UPDATE SET
  service_group = EXCLUDED.service_group,
  name = EXCLUDED.name,
  price = EXCLUDED.price,
  price_max = EXCLUDED.price_max,
  is_starting_price = EXCLUDED.is_starting_price,
  complexity_score = EXCLUDED.complexity_score,
  complexity_class = EXCLUDED.complexity_class,
  base_duration_min = EXCLUDED.base_duration_min,
  sort_order = EXCLUDED.sort_order;

-- ---------------------------------------------------------------------------
-- 4. Per-Barber Tariff Overrides (Febrian owner tier)
-- ---------------------------------------------------------------------------
INSERT INTO public.barber_service_prices (tenant_id, barber_id, service_id, price)
VALUES
  ('11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222220101', '33333333-3333-4333-8333-333333330103', 45000),
  ('11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222220101', '33333333-3333-4333-8333-333333330104', 50000)
ON CONFLICT (tenant_id, barber_id, service_id) DO UPDATE SET
  price = EXCLUDED.price;
