-- Migration 1: Core Multi-Tenant Schema for Geges SmartBarber v2 (Postgres 17 / Supabase)
-- Strictly non-destructive (no DROP TABLE / TRUNCATE). RLS enabled on every public table.

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;

-- Reusable updated_at trigger helper (non-exposed private schema)
CREATE OR REPLACE FUNCTION private.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.set_updated_at() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. tenants (public catalog metadata ONLY — NO payment secrets here)
-- ---------------------------------------------------------------------------
CREATE TABLE public.tenants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$'),
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 2 AND 120),
  legal_name text,
  owner_name text NOT NULL CHECK (char_length(trim(owner_name)) BETWEEN 2 AND 120),
  address text NOT NULL,
  google_maps_url text,
  phone text NOT NULL,
  instagram_handle text,
  social_links jsonb NOT NULL DEFAULT '{}'::jsonb,
  facilities text[] NOT NULL DEFAULT ARRAY[]::text[],
  avatar_url text,
  cover_url text,
  open_time time NOT NULL DEFAULT '09:00',
  close_time time NOT NULL DEFAULT '21:00',
  chairs_count integer NOT NULL DEFAULT 2 CHECK (chairs_count >= 1 AND chairs_count <= 50),
  wash_chairs_count integer NOT NULL DEFAULT 1 CHECK (wash_chairs_count >= 0 AND wash_chairs_count <= 20),
  has_cashier_desk boolean NOT NULL DEFAULT false,
  default_off_day text CHECK (
    default_off_day IS NULL
    OR default_off_day IN ('monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday')
  ),
  barber_selection_fee numeric(12, 2) NOT NULL DEFAULT 0 CHECK (barber_selection_fee >= 0),
  qris_raw_payload text,
  bank_account_info jsonb,
  is_open boolean NOT NULL DEFAULT true,
  is_active boolean NOT NULL DEFAULT true,
  latitude double precision CHECK (latitude IS NULL OR (latitude BETWEEN -90 AND 90)),
  longitude double precision CHECK (longitude IS NULL OR (longitude BETWEEN -180 AND 180)),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_tenants_active_open ON public.tenants (is_active, is_open);

CREATE TRIGGER trg_tenants_updated_at
  BEFORE UPDATE ON public.tenants
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 2. tenant_payment_secrets (strictly isolated from public.tenants)
-- ---------------------------------------------------------------------------
CREATE TABLE public.tenant_payment_secrets (
  tenant_id uuid PRIMARY KEY REFERENCES public.tenants(id) ON DELETE CASCADE,
  webhook_secret text NOT NULL CHECK (char_length(webhook_secret) >= 24),
  allowed_app_sources text[] NOT NULL DEFAULT ARRAY['QRIS', 'DANA', 'OVO', 'GoPay', 'ShopeePay', 'BCA', 'BRI', 'Mandiri', 'BNI', 'BSI', 'SeaBank', 'Jago']::text[],
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_tenant_payment_secrets_updated_at
  BEFORE UPDATE ON public.tenant_payment_secrets
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 3. profiles (linked 1:1 to auth.users; role/tenant/suspended synced to app_metadata)
-- ---------------------------------------------------------------------------
CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email text,
  full_name text NOT NULL DEFAULT 'Pelanggan' CHECK (char_length(trim(full_name)) BETWEEN 1 AND 120),
  phone text,
  avatar_url text,
  role text NOT NULL DEFAULT 'customer' CHECK (role IN ('customer', 'barberman', 'cashier', 'admin_owner', 'super_admin')),
  tenant_id uuid REFERENCES public.tenants(id) ON DELETE SET NULL,
  is_suspended boolean NOT NULL DEFAULT false,
  fcm_token text,
  preferred_locale text NOT NULL DEFAULT 'id' CHECK (preferred_locale IN ('id', 'en')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_profiles_tenant_role CHECK (
    (role IN ('customer', 'super_admin') AND tenant_id IS NULL)
    OR (role IN ('barberman', 'cashier', 'admin_owner') AND tenant_id IS NOT NULL)
  )
);

CREATE INDEX idx_profiles_tenant_id ON public.profiles (tenant_id);
CREATE INDEX idx_profiles_role ON public.profiles (role);

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- Trigger: auto-create default lowest-privilege customer profile on signup.
-- Ignores user_metadata.role/tenant_id completely.
CREATE OR REPLACE FUNCTION private.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_name text;
BEGIN
  v_name := COALESCE(
    NULLIF(trim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    NULLIF(trim(NEW.raw_user_meta_data ->> 'name'), ''),
    split_part(COALESCE(NEW.email, 'Pelanggan'), '@', 1)
  );
  IF char_length(v_name) > 120 THEN
    v_name := left(v_name, 120);
  END IF;

  INSERT INTO public.profiles (id, email, full_name, role, tenant_id, is_suspended)
  VALUES (NEW.id, NEW.email, v_name, 'customer', NULL, false)
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION private.handle_new_user();

-- Defense-in-depth trigger preventing privilege escalation on profile updates.
CREATE OR REPLACE FUNCTION private.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated')
     AND COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', '') <> 'super_admin' THEN
    IF NEW.role IS DISTINCT FROM OLD.role
       OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
       OR NEW.is_suspended IS DISTINCT FROM OLD.is_suspended THEN
      RAISE EXCEPTION 'Only super_admin or service_role may modify role, tenant_id, or is_suspended'
        USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_profile_privilege_escalation() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_profiles_prevent_escalation
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION private.prevent_profile_privilege_escalation();

-- Sync authoritative authorization claims into auth.users.raw_app_meta_data.
CREATE OR REPLACE FUNCTION private.sync_profile_claims_to_auth()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
    || jsonb_build_object(
         'role', NEW.role,
         'tenant_id', NEW.tenant_id,
         'is_suspended', NEW.is_suspended
       )
  WHERE id = NEW.id;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.sync_profile_claims_to_auth() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_profiles_sync_claims
  AFTER INSERT OR UPDATE OF role, tenant_id, is_suspended ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION private.sync_profile_claims_to_auth();

-- ---------------------------------------------------------------------------
-- 4. barbers & barber_off_dates
-- ---------------------------------------------------------------------------
CREATE TABLE public.barbers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  user_id uuid UNIQUE REFERENCES public.profiles(id) ON DELETE SET NULL,
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 100),
  avatar_url text,
  age integer CHECK (age IS NULL OR (age BETWEEN 15 AND 85)),
  chair_number integer NOT NULL CHECK (chair_number >= 1 AND chair_number <= 50),
  speed_val numeric(4, 1) NOT NULL DEFAULT 27.5 CHECK (speed_val BETWEEN 15.0 AND 45.0),
  is_on_duty boolean NOT NULL DEFAULT true,
  is_reserve_chair boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  weekly_off_days text[] NOT NULL DEFAULT ARRAY[]::text[],
  annual_leave_quota integer NOT NULL DEFAULT 12 CHECK (annual_leave_quota >= 0 AND annual_leave_quota <= 365),
  commission_rate numeric(5, 2) CHECK (commission_rate IS NULL OR (commission_rate BETWEEN 0 AND 100)),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_barbers_tenant_id_id UNIQUE (tenant_id, id),
  CONSTRAINT uq_barbers_tenant_chair UNIQUE (tenant_id, chair_number)
);

CREATE INDEX idx_barbers_tenant_duty ON public.barbers (tenant_id, is_active, is_on_duty, is_reserve_chair);
CREATE INDEX idx_barbers_user_id ON public.barbers (user_id);

CREATE TRIGGER trg_barbers_updated_at
  BEFORE UPDATE ON public.barbers
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TABLE public.barber_off_dates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  barber_id uuid NOT NULL,
  off_date date NOT NULL,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_barber_off_tenant_barber
    FOREIGN KEY (tenant_id, barber_id) REFERENCES public.barbers(tenant_id, id) ON DELETE CASCADE,
  CONSTRAINT uq_barber_off_date UNIQUE (barber_id, off_date)
);

CREATE INDEX idx_barber_off_dates_tenant_date ON public.barber_off_dates (tenant_id, off_date);
CREATE INDEX idx_barber_off_dates_barber_id ON public.barber_off_dates (barber_id);

-- ---------------------------------------------------------------------------
-- 5. services & barber_service_prices (per-barber tariff overrides, e.g. Febrian)
-- ---------------------------------------------------------------------------
CREATE TABLE public.services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  service_group text NOT NULL DEFAULT 'Haircut',
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 120),
  description text,
  price numeric(12, 2) NOT NULL CHECK (price >= 0),
  price_max numeric(12, 2) CHECK (price_max IS NULL OR price_max >= price),
  is_starting_price boolean NOT NULL DEFAULT false,
  complexity_score numeric(3, 1) NOT NULL CHECK (complexity_score BETWEEN 1.0 AND 10.0),
  complexity_class text NOT NULL CHECK (complexity_class IN ('ringan', 'sedang', 'rumit')),
  base_duration_min integer NOT NULL CHECK (base_duration_min BETWEEN 5 AND 300),
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_services_tenant_id_id UNIQUE (tenant_id, id)
);

CREATE INDEX idx_services_tenant_active ON public.services (tenant_id, is_active, sort_order);

CREATE TRIGGER trg_services_updated_at
  BEFORE UPDATE ON public.services
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TABLE public.barber_service_prices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  barber_id uuid NOT NULL,
  service_id uuid NOT NULL,
  price numeric(12, 2) NOT NULL CHECK (price >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_bsp_tenant_barber
    FOREIGN KEY (tenant_id, barber_id) REFERENCES public.barbers(tenant_id, id) ON DELETE CASCADE,
  CONSTRAINT fk_bsp_tenant_service
    FOREIGN KEY (tenant_id, service_id) REFERENCES public.services(tenant_id, id) ON DELETE CASCADE,
  CONSTRAINT uq_bsp_tenant_barber_service UNIQUE (tenant_id, barber_id, service_id)
);

CREATE INDEX idx_bsp_barber_id ON public.barber_service_prices (barber_id);
CREATE INDEX idx_bsp_service_id ON public.barber_service_prices (service_id);

CREATE TRIGGER trg_barber_service_prices_updated_at
  BEFORE UPDATE ON public.barber_service_prices
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 6. queue_reservations (core operational + Bab 4 telemetry)
-- ---------------------------------------------------------------------------
CREATE TABLE public.queue_reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  customer_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  barber_id uuid NOT NULL,
  service_id uuid NOT NULL,
  additional_services jsonb NOT NULL DEFAULT '[]'::jsonb,
  queue_date date NOT NULL DEFAULT (now() AT TIME ZONE 'Asia/Jakarta')::date,
  ticket_number text NOT NULL CHECK (char_length(trim(ticket_number)) BETWEEN 2 AND 16),
  customer_name text NOT NULL CHECK (char_length(trim(customer_name)) BETWEEN 1 AND 120),
  customer_phone text,
  notes text,
  booking_type text NOT NULL CHECK (booking_type IN ('online', 'walk_in')),
  is_smart_dispatch boolean NOT NULL DEFAULT true,
  status text NOT NULL DEFAULT 'waiting' CHECK (
    status IN ('waiting', 'checked_in', 'in_service', 'completed', 'cancelled', 'on_hold', 'cancellation_requested')
  ),
  charged_price numeric(12, 2) NOT NULL CHECK (charged_price >= 0),
  barber_selection_fee numeric(12, 2) NOT NULL DEFAULT 0 CHECK (barber_selection_fee >= 0),
  complexity_score_snapshot numeric(3, 1) NOT NULL CHECK (complexity_score_snapshot BETWEEN 1.0 AND 10.0),
  barber_speed_snapshot numeric(4, 1) NOT NULL CHECK (barber_speed_snapshot BETWEEN 15.0 AND 45.0),
  fuzzy_crisp_duration numeric(5, 2) NOT NULL CHECK (fuzzy_crisp_duration > 0),
  estimated_duration integer NOT NULL CHECK (estimated_duration > 0),
  estimated_start_time timestamptz NOT NULL,
  arrived_at timestamptz,
  actual_start_time timestamptz,
  actual_end_time timestamptz,
  actual_duration_seconds integer CHECK (actual_duration_seconds IS NULL OR actual_duration_seconds >= 0),
  actual_duration numeric(6, 2) CHECK (actual_duration IS NULL OR actual_duration >= 0),
  checkin_qr_token text UNIQUE DEFAULT encode(extensions.gen_random_bytes(16), 'hex'),
  expires_at timestamptz,
  cancellation_reason text,
  refund_amount numeric(12, 2) CHECK (refund_amount IS NULL OR refund_amount >= 0),
  refund_admin_fee numeric(12, 2) CHECK (refund_admin_fee IS NULL OR refund_admin_fee >= 0),
  refund_status text CHECK (refund_status IS NULL OR refund_status IN ('requested', 'approved', 'rejected', 'completed')),
  refund_note text,
  refund_proof_path text,
  dispatch_backlog_snapshot jsonb,
  booking_latency_ms numeric(8, 2) CHECK (booking_latency_ms IS NULL OR booking_latency_ms >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_queue_tenant_id_id UNIQUE (tenant_id, id),
  CONSTRAINT uq_tenant_daily_ticket UNIQUE (tenant_id, queue_date, ticket_number),
  CONSTRAINT fk_queue_tenant_barber
    FOREIGN KEY (tenant_id, barber_id) REFERENCES public.barbers(tenant_id, id) ON DELETE RESTRICT,
  CONSTRAINT fk_queue_tenant_service
    FOREIGN KEY (tenant_id, service_id) REFERENCES public.services(tenant_id, id) ON DELETE RESTRICT
);

CREATE INDEX idx_queue_tenant_date_status ON public.queue_reservations (tenant_id, queue_date, status);
CREATE INDEX idx_queue_tenant_barber_status ON public.queue_reservations (tenant_id, barber_id, status);
CREATE INDEX idx_queue_customer_id ON public.queue_reservations (customer_id);
CREATE INDEX idx_queue_created_by_user_id ON public.queue_reservations (created_by_user_id);
CREATE INDEX idx_queue_service_id ON public.queue_reservations (service_id);
CREATE INDEX idx_queue_expires_waiting ON public.queue_reservations (expires_at)
  WHERE status = 'waiting' AND expires_at IS NOT NULL;
CREATE INDEX idx_queue_completed_telemetry ON public.queue_reservations (tenant_id, queue_date)
  WHERE status = 'completed' AND actual_duration IS NOT NULL;

CREATE TRIGGER trg_queue_reservations_updated_at
  BEFORE UPDATE ON public.queue_reservations
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 7. payments (unique active amount guard + DompetKu idempotency)
-- ---------------------------------------------------------------------------
CREATE TABLE public.payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  reservation_id uuid NOT NULL,
  payment_method text NOT NULL CHECK (payment_method IN ('qris', 'cash', 'transfer_manual')),
  base_amount numeric(12, 2) NOT NULL CHECK (base_amount >= 0),
  unique_code integer NOT NULL DEFAULT 0 CHECK (unique_code BETWEEN 0 AND 999),
  amount numeric(12, 2) NOT NULL CHECK (amount >= 0),
  qris_dynamic_payload text,
  status text NOT NULL DEFAULT 'pending' CHECK (
    status IN ('pending', 'proof_submitted', 'verified', 'rejected', 'expired', 'refunded')
  ),
  proof_storage_path text,
  proof_locked boolean NOT NULL DEFAULT false,
  rejection_reason text,
  dompetku_tx_id text,
  app_source text,
  payer_name text,
  verified_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  verified_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_payment_amount_matches CHECK (amount = base_amount + unique_code),
  CONSTRAINT fk_payments_tenant_reservation
    FOREIGN KEY (tenant_id, reservation_id) REFERENCES public.queue_reservations(tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_payments_reservation_id ON public.payments (reservation_id);
CREATE INDEX idx_payments_tenant_status_expires ON public.payments (tenant_id, status, expires_at);
CREATE INDEX idx_payments_verified_by_user_id ON public.payments (verified_by_user_id);

CREATE UNIQUE INDEX idx_unique_pending_amount_per_tenant
  ON public.payments (tenant_id, amount)
  WHERE status IN ('pending', 'proof_submitted');

CREATE UNIQUE INDEX idx_unique_dompetku_tx_per_tenant
  ON public.payments (tenant_id, dompetku_tx_id)
  WHERE dompetku_tx_id IS NOT NULL;

CREATE TRIGGER trg_payments_updated_at
  BEFORE UPDATE ON public.payments
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 8. unmatched_payment_notifications & queue_logs
-- ---------------------------------------------------------------------------
CREATE TABLE public.unmatched_payment_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  dompetku_tx_id text NOT NULL,
  amount numeric(12, 2) NOT NULL CHECK (amount > 0),
  app_source text NOT NULL,
  payer_name text,
  raw_message text,
  is_reconciled boolean NOT NULL DEFAULT false,
  reconciled_reservation_id uuid,
  reconciled_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reconciled_at timestamptz,
  received_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_unmatched_tenant_tx UNIQUE (tenant_id, dompetku_tx_id),
  CONSTRAINT fk_unmatched_tenant_reservation
    FOREIGN KEY (tenant_id, reconciled_reservation_id) REFERENCES public.queue_reservations(tenant_id, id) ON DELETE SET NULL
);

CREATE INDEX idx_unmatched_tenant_open ON public.unmatched_payment_notifications (tenant_id, is_reconciled, received_at DESC);
CREATE INDEX idx_unmatched_reconciled_res ON public.unmatched_payment_notifications (reconciled_reservation_id);
CREATE INDEX idx_unmatched_reconciled_by ON public.unmatched_payment_notifications (reconciled_by_user_id);

CREATE TABLE public.queue_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  reservation_id uuid NOT NULL,
  old_status text,
  new_status text NOT NULL,
  actor_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  actor_name text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_queue_logs_tenant_reservation
    FOREIGN KEY (tenant_id, reservation_id) REFERENCES public.queue_reservations(tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX idx_queue_logs_tenant_created ON public.queue_logs (tenant_id, created_at DESC);
CREATE INDEX idx_queue_logs_reservation_id ON public.queue_logs (reservation_id);
CREATE INDEX idx_queue_logs_actor_user_id ON public.queue_logs (actor_user_id);

-- ---------------------------------------------------------------------------
-- 9. Supporting multi-tenant app tables
-- ---------------------------------------------------------------------------
CREATE TABLE public.tenant_gallery_photos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  storage_path text NOT NULL,
  caption text,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_gallery_tenant_order ON public.tenant_gallery_photos (tenant_id, sort_order);

CREATE TABLE public.promo_banners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid REFERENCES public.tenants(id) ON DELETE CASCADE,
  title text NOT NULL,
  subtitle text,
  image_url text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_promo_banners_active_order ON public.promo_banners (is_active, sort_order);
CREATE INDEX idx_promo_banners_tenant_id ON public.promo_banners (tenant_id);

CREATE TRIGGER trg_promo_banners_updated_at
  BEFORE UPDATE ON public.promo_banners
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TABLE public.favorite_tenants (
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, tenant_id)
);

CREATE INDEX idx_favorite_tenants_tenant_id ON public.favorite_tenants (tenant_id);

CREATE TABLE public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  tenant_id uuid REFERENCES public.tenants(id) ON DELETE SET NULL,
  reservation_id uuid,
  category text NOT NULL DEFAULT 'queue' CHECK (category IN ('queue', 'payment', 'refund', 'tenant', 'system')),
  title text NOT NULL,
  body text NOT NULL,
  is_read boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_notifications_tenant_reservation
    FOREIGN KEY (tenant_id, reservation_id) REFERENCES public.queue_reservations(tenant_id, id) ON DELETE SET NULL
);

CREATE INDEX idx_notifications_user_created ON public.notifications (user_id, is_read, created_at DESC);
CREATE INDEX idx_notifications_tenant_id ON public.notifications (tenant_id);
CREATE INDEX idx_notifications_reservation_id ON public.notifications (reservation_id);

CREATE TABLE public.app_ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  tenant_id uuid REFERENCES public.tenants(id) ON DELETE SET NULL,
  reservation_id uuid,
  stars smallint NOT NULL CHECK (stars BETWEEN 1 AND 5),
  feedback text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_app_ratings_tenant_reservation
    FOREIGN KEY (tenant_id, reservation_id) REFERENCES public.queue_reservations(tenant_id, id) ON DELETE SET NULL
);

CREATE INDEX idx_app_ratings_user_id ON public.app_ratings (user_id);
CREATE INDEX idx_app_ratings_tenant_id ON public.app_ratings (tenant_id);
CREATE INDEX idx_app_ratings_reservation_id ON public.app_ratings (reservation_id);

-- NO temp_password column: Super Admin onboarding triggers password-reset / invite flow
CREATE TABLE public.tenant_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  applicant_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  business_name text NOT NULL CHECK (char_length(trim(business_name)) BETWEEN 2 AND 120),
  legal_name text,
  owner_name text NOT NULL,
  owner_email text NOT NULL,
  owner_phone text NOT NULL,
  address text NOT NULL,
  tax_id text,
  business_doc_path text,
  tax_doc_path text,
  package_code text NOT NULL CHECK (package_code IN ('free_partner', 'monthly', 'yearly')),
  package_price numeric(12, 2) NOT NULL DEFAULT 0 CHECK (package_price >= 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  review_note text,
  reviewed_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  approved_tenant_id uuid REFERENCES public.tenants(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_tenant_apps_applicant ON public.tenant_applications (applicant_user_id, created_at DESC);
CREATE INDEX idx_tenant_apps_status ON public.tenant_applications (status, created_at DESC);
CREATE INDEX idx_tenant_apps_reviewed_by ON public.tenant_applications (reviewed_by_user_id);
CREATE INDEX idx_tenant_apps_approved_tenant ON public.tenant_applications (approved_tenant_id);

CREATE TRIGGER trg_tenant_applications_updated_at
  BEFORE UPDATE ON public.tenant_applications
  FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

-- ---------------------------------------------------------------------------
-- 10. Daily cash expenses & Bab 4 academic evaluation tables
-- ---------------------------------------------------------------------------
CREATE TABLE public.daily_expenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  expense_date date NOT NULL DEFAULT (now() AT TIME ZONE 'Asia/Jakarta')::date,
  description text NOT NULL CHECK (char_length(trim(description)) BETWEEN 2 AND 200),
  amount numeric(12, 2) NOT NULL CHECK (amount > 0),
  recorded_by_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_daily_expenses_tenant_date ON public.daily_expenses (tenant_id, expense_date DESC);
CREATE INDEX idx_daily_expenses_recorded_by ON public.daily_expenses (recorded_by_user_id);

CREATE TABLE public.sus_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  respondent_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  respondent_role text NOT NULL CHECK (respondent_role IN ('customer', 'cashier', 'barberman', 'admin_owner')),
  q1 smallint NOT NULL CHECK (q1 BETWEEN 1 AND 5),
  q2 smallint NOT NULL CHECK (q2 BETWEEN 1 AND 5),
  q3 smallint NOT NULL CHECK (q3 BETWEEN 1 AND 5),
  q4 smallint NOT NULL CHECK (q4 BETWEEN 1 AND 5),
  q5 smallint NOT NULL CHECK (q5 BETWEEN 1 AND 5),
  q6 smallint NOT NULL CHECK (q6 BETWEEN 1 AND 5),
  q7 smallint NOT NULL CHECK (q7 BETWEEN 1 AND 5),
  q8 smallint NOT NULL CHECK (q8 BETWEEN 1 AND 5),
  q9 smallint NOT NULL CHECK (q9 BETWEEN 1 AND 5),
  q10 smallint NOT NULL CHECK (q10 BETWEEN 1 AND 5),
  sus_score numeric(5, 2) GENERATED ALWAYS AS (
    (((q1 - 1) + (5 - q2) + (q3 - 1) + (5 - q4) + (q5 - 1) + (5 - q6) + (q7 - 1) + (5 - q8) + (q9 - 1) + (5 - q10)) * 2.5)::numeric(5, 2)
  ) STORED,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_sus_responses_tenant_id ON public.sus_responses (tenant_id);
CREATE INDEX idx_sus_responses_user_id ON public.sus_responses (respondent_user_id);

CREATE TABLE public.iso25010_evaluations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,
  evaluator_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  evaluator_role text NOT NULL CHECK (evaluator_role IN ('expert', 'admin_owner', 'cashier', 'barberman')),
  dimension text NOT NULL CHECK (
    dimension IN (
      'functional_suitability',
      'performance_efficiency',
      'compatibility',
      'usability',
      'reliability',
      'security',
      'maintainability',
      'portability'
    )
  ),
  indicator_code text NOT NULL,
  score smallint NOT NULL CHECK (score >= 0),
  max_score smallint NOT NULL CHECK (max_score > 0 AND score <= max_score),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_iso25010_tenant_dim ON public.iso25010_evaluations (tenant_id, dimension);
CREATE INDEX idx_iso25010_evaluator_id ON public.iso25010_evaluations (evaluator_user_id);

-- ---------------------------------------------------------------------------
-- 11. Enable RLS on 100% of public tables immediately (zero unlocked tables)
-- ---------------------------------------------------------------------------
ALTER TABLE public.tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tenant_payment_secrets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.barbers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.barber_off_dates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.barber_service_prices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.queue_reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.unmatched_payment_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.queue_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tenant_gallery_photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promo_banners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.favorite_tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tenant_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sus_responses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.iso25010_evaluations ENABLE ROW LEVEL SECURITY;
