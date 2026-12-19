-- Migration 17: Harden Payment Verification RPCs, Revoke Direct Client UPDATE Bypasses,
-- Align DompetKu Webhook & Expiry Cron, and Enforce Live Profile / Storage Security.
-- Strictly non-destructive (ADD COLUMN IF NOT EXISTS, policy/grant tightening, CREATE OR REPLACE;
-- zero DROP TABLE / TRUNCATE).
-- Fixes Independent QA Audit (3ca40c1c): H1, H2, M1, M4, M5, M6, M7, M8, L1, L2, L3, L4, L5.

-- ---------------------------------------------------------------------------
-- 1. Schema & Helper (M1, M6, L2)
-- ---------------------------------------------------------------------------
ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS received_amount numeric(12, 2)
  CHECK (received_amount IS NULL OR received_amount >= 0);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'chk_unmatched_reconciliation_note_len'
      AND conrelid = 'public.unmatched_payment_notifications'::regclass
  ) THEN
    ALTER TABLE public.unmatched_payment_notifications
      ADD CONSTRAINT chk_unmatched_reconciliation_note_len
      CHECK (reconciliation_note IS NULL OR char_length(reconciliation_note) <= 400);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.sanitize_note(p_raw text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT NULLIF(
    trim(
      regexp_replace(
        regexp_replace(
          COALESCE(p_raw, ''),
          '[[:cntrl:]]|' || E'[\u202A-\u202E\u2066-\u2069]',
          '',
          'g'
        ),
        '[[:space:]]+',
        ' ',
        'g'
      )
    ),
    ''
  );
$$;

REVOKE ALL ON FUNCTION private.sanitize_note(text) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. H2: Revoke direct client UPDATE on payments, unmatched_payment_notifications,
--    and queue_reservations (all mutations go strictly through atomic RPCs).
--    Harden storage_payment_proofs_* with strict UUID regex + live profiles check.
-- ---------------------------------------------------------------------------
REVOKE UPDATE ON public.payments FROM authenticated;
DROP POLICY IF EXISTS payments_cashier_admin_update ON public.payments;

REVOKE UPDATE ON public.unmatched_payment_notifications FROM authenticated;
DROP POLICY IF EXISTS unmatched_cashier_admin_update ON public.unmatched_payment_notifications;

REVOKE UPDATE ON public.queue_reservations FROM authenticated;
DROP POLICY IF EXISTS queues_cashier_admin_update ON public.queue_reservations;

DROP POLICY IF EXISTS storage_payment_proofs_select ON storage.objects;
CREATE POLICY storage_payment_proofs_select ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      (
        (storage.foldername(name))[2] = (SELECT auth.uid())::text
        AND (SELECT private.is_not_suspended())
        AND EXISTS (
          SELECT 1 FROM public.profiles pr
          WHERE pr.id = (SELECT auth.uid())
            AND pr.is_suspended = false
        )
      )
      OR EXISTS (
        SELECT 1 FROM public.profiles pr
        WHERE pr.id = (SELECT auth.uid())
          AND pr.is_suspended = false
          AND (
            pr.role = 'super_admin'
            OR (
              pr.role IN ('admin_owner', 'cashier')
              AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
            )
          )
      )
    )
  );

DROP POLICY IF EXISTS storage_payment_proofs_insert ON storage.objects;
CREATE POLICY storage_payment_proofs_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (SELECT private.is_not_suspended())
    AND EXISTS (
      SELECT 1 FROM public.tenants t
      WHERE t.id = ((storage.foldername(name))[1])::uuid
        AND t.is_active = true
    )
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          (storage.foldername(name))[2] = (SELECT auth.uid())::text
          OR pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
  );

DROP POLICY IF EXISTS storage_payment_proofs_update ON storage.objects;
CREATE POLICY storage_payment_proofs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
  )
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.profiles pr
      WHERE pr.id = (SELECT auth.uid())
        AND pr.is_suspended = false
        AND (
          pr.role = 'super_admin'
          OR (
            pr.role IN ('admin_owner', 'cashier')
            AND pr.tenant_id = ((storage.foldername(name))[1])::uuid
          )
        )
    )
  );

-- ---------------------------------------------------------------------------
-- 3. H1: Harden verify_dompetku_payment_atomic (service_role ONLY)
--    Includes 'rejected' grace-window payments and requires waiting reservation.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.verify_dompetku_payment_atomic(
  p_tenant_id uuid,
  p_dompetku_tx_id text,
  p_amount numeric,
  p_app_source text,
  p_payer_name text DEFAULT NULL,
  p_raw_message text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tx_id text := trim(COALESCE(p_dompetku_tx_id, ''));
  v_app_source text := trim(COALESCE(p_app_source, ''));
  v_existing_payment_id uuid;
  v_candidate_payment_id uuid;
  v_candidate_res_id uuid;
  v_payment public.payments%ROWTYPE;
  v_res public.queue_reservations%ROWTYPE;
  v_amount_label text;
  v_attempt integer := 0;
  v_locked boolean := false;
BEGIN
  IF v_tx_id = '' THEN
    RAISE EXCEPTION 'Missing dompetku_tx_id' USING ERRCODE = '22023';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> trunc(p_amount) THEN
    RAISE EXCEPTION 'Amount must be a positive integer' USING ERRCODE = '22023';
  END IF;
  IF v_app_source = '' THEN
    RAISE EXCEPTION 'Missing app_source' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('dompetku:' || p_tenant_id::text, 0));

  SELECT p.id INTO v_existing_payment_id
  FROM public.payments p
  WHERE p.tenant_id = p_tenant_id
    AND p.dompetku_tx_id = v_tx_id
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'status', 'duplicate_ignored',
      'payment_id', v_existing_payment_id
    );
  END IF;

  -- Lock order loop: peek waiting candidate without lock, lock queue_reservations FIRST, then payments.
  WHILE v_attempt < 2 AND NOT v_locked LOOP
    v_attempt := v_attempt + 1;
    SELECT p.id, p.reservation_id
    INTO v_candidate_payment_id, v_candidate_res_id
    FROM public.payments p
    JOIN public.queue_reservations q
      ON q.id = p.reservation_id
     AND q.tenant_id = p.tenant_id
    WHERE p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted', 'rejected')
      AND q.status = 'waiting'
    ORDER BY p.created_at ASC, p.id ASC
    LIMIT 1;

    IF NOT FOUND THEN
      EXIT;
    END IF;

    SELECT * INTO v_res
    FROM public.queue_reservations q
    WHERE q.id = v_candidate_res_id
      AND q.tenant_id = p_tenant_id
      AND q.status = 'waiting'
    FOR UPDATE;

    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_payment
    FROM public.payments p
    WHERE p.id = v_candidate_payment_id
      AND p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted', 'rejected')
    FOR UPDATE;

    IF FOUND THEN
      v_locked := true;
    END IF;
  END LOOP;

  IF NOT v_locked OR v_res.status <> 'waiting' THEN
    INSERT INTO public.unmatched_payment_notifications (
      tenant_id,
      dompetku_tx_id,
      amount,
      app_source,
      payer_name,
      raw_message
    )
    VALUES (
      p_tenant_id,
      v_tx_id,
      p_amount,
      v_app_source,
      private.sanitize_note(p_payer_name),
      private.sanitize_note(p_raw_message)
    )
    ON CONFLICT (tenant_id, dompetku_tx_id) DO NOTHING;

    RETURN jsonb_build_object(
      'status', 'recorded_unmatched',
      'dompetku_tx_id', v_tx_id
    );
  END IF;

  UPDATE public.payments
  SET
    status = 'verified',
    proof_locked = true,
    rejection_reason = NULL,
    received_amount = p_amount,
    dompetku_tx_id = v_tx_id,
    app_source = v_app_source,
    payer_name = COALESCE(private.sanitize_note(p_payer_name), payer_name),
    verified_at = now()
  WHERE id = v_payment.id;

  UPDATE public.queue_reservations
  SET status = 'checked_in'
  WHERE id = v_res.id
    AND status = 'waiting';

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_name,
    note
  )
  VALUES (
    p_tenant_id,
    v_res.id,
    'waiting',
    'checked_in',
    'dompetku_webhook',
    'Pembayaran QRIS terverifikasi otomatis (' || v_app_source || ', TX ' || v_tx_id || ')'
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(p_amount), 'FM999,999,999,999')), ',', '.');
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body
    )
    VALUES (
      v_res.customer_id,
      p_tenant_id,
      v_res.id,
      'payment',
      'Pembayaran ' || v_res.ticket_number || ' Lunas',
      'Pembayaran Rp' || v_amount_label || ' via ' || v_app_source || ' berhasil diverifikasi. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'status', 'matched',
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'ticket_number', v_res.ticket_number
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_dompetku_payment_atomic(uuid, text, numeric, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_dompetku_payment_atomic(uuid, text, numeric, text, text, text)
  TO service_role;

-- ---------------------------------------------------------------------------
-- 4. M4: Harden expire_stale_waiting_reservations (service_role ONLY)
--    Protects proof_locked pending payments and active walk-in statuses.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.expire_stale_waiting_reservations()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count integer := 0;
  v_row record;
  v_has_protected_payment boolean;
BEGIN
  FOR v_row IN
    SELECT q.id AS reservation_id, q.tenant_id, q.status AS old_status
    FROM public.queue_reservations q
    WHERE q.status = 'waiting'
      AND q.expires_at IS NOT NULL
      AND q.expires_at < now()
      AND NOT EXISTS (
        SELECT 1 FROM public.payments p
        WHERE p.reservation_id = q.id
          AND p.tenant_id = q.tenant_id
          AND (
            p.status IN ('verified', 'proof_submitted')
            OR (p.status = 'pending' AND p.proof_locked = true)
          )
      )
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM 1
      FROM public.payments p
      WHERE p.reservation_id = v_row.reservation_id
        AND p.tenant_id = v_row.tenant_id
      FOR UPDATE NOWAIT;
    EXCEPTION
      WHEN lock_not_available THEN
        CONTINUE;
    END;

    SELECT EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.reservation_id = v_row.reservation_id
        AND p.tenant_id = v_row.tenant_id
        AND (
          p.status IN ('verified', 'proof_submitted')
          OR (p.status = 'pending' AND p.proof_locked = true)
        )
    ) INTO v_has_protected_payment;

    IF v_has_protected_payment THEN
      CONTINUE;
    END IF;

    UPDATE public.payments
    SET status = 'expired'
    WHERE reservation_id = v_row.reservation_id
      AND tenant_id = v_row.tenant_id
      AND status IN ('pending', 'rejected');

    UPDATE public.queue_reservations
    SET
      status = 'cancelled',
      cancellation_reason = 'Batas waktu pembayaran QRIS 15 menit habis'
    WHERE id = v_row.reservation_id
      AND status = 'waiting';

    IF FOUND THEN
      INSERT INTO public.queue_logs (
        tenant_id,
        reservation_id,
        old_status,
        new_status,
        actor_name,
        note
      )
      VALUES (
        v_row.tenant_id,
        v_row.reservation_id,
        v_row.old_status,
        'cancelled',
        'system_expiry',
        'Auto-expired after 15-minute payment window'
      );

      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- Orphan sweep skips locked proofs and active walk-in/in-progress reservations.
  WITH expired_candidates AS (
    SELECT p.id
    FROM public.payments p
    WHERE p.status IN ('pending', 'rejected')
      AND p.proof_locked = false
      AND p.expires_at IS NOT NULL
      AND p.expires_at < now()
      AND NOT EXISTS (
        SELECT 1 FROM public.queue_reservations q
        WHERE q.id = p.reservation_id
          AND q.tenant_id = p.tenant_id
          AND q.status IN ('checked_in', 'on_hold', 'in_service', 'completed', 'cancellation_requested')
      )
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.payments p
  SET status = 'expired'
  FROM expired_candidates c
  WHERE p.id = c.id;

  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_waiting_reservations() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_stale_waiting_reservations() TO service_role;

-- ---------------------------------------------------------------------------
-- 5. M4: Harden submit_payment_proof with live profiles & active-tenant checks
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_payment_proof(
  p_payment_id uuid,
  p_proof_storage_path text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_uid uuid;
  v_profile record;
  v_clean_path text;
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_expected_prefix text;
  v_suffix text;
  v_old_payment_status text;
  v_log_note text;
  v_constraint text;
BEGIN
  v_caller_uid := (SELECT auth.uid());
  IF v_caller_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.is_suspended, pr.full_name
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_caller_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '42501';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  v_clean_path := trim(COALESCE(p_proof_storage_path, ''));
  IF v_clean_path = ''
     OR char_length(v_clean_path) > 255
     OR strpos(v_clean_path, '..') > 0
     OR strpos(v_clean_path, E'\\') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  -- Lock order: queue_reservations -> payments (prevents deadlock with webhook & expiry cron).
  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_res_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_res.customer_id IS DISTINCT FROM v_caller_uid THEN
    RAISE EXCEPTION 'forbidden_payment_access' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  v_expected_prefix := v_payment.tenant_id::text || '/' || v_caller_uid::text || '/' || v_payment.id::text || '_';
  IF left(v_clean_path, char_length(v_expected_prefix)) <> v_expected_prefix THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  v_suffix := substr(v_clean_path, char_length(v_expected_prefix) + 1);
  IF v_suffix !~* '^[0-9]{10,16}\.(jpg|jpeg|png|webp)$' OR strpos(v_suffix, '..') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF v_payment.proof_storage_path IS NOT NULL AND v_clean_path = v_payment.proof_storage_path THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'payment-proofs'
      AND o.name = v_clean_path
      AND COALESCE(o.owner_id, o.owner::text) = v_caller_uid::text
  ) THEN
    RAISE EXCEPTION 'proof_file_not_found' USING ERRCODE = '22023';
  END IF;

  IF v_payment.payment_method = 'cash' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status = 'proof_submitted'
     OR (v_payment.status = 'pending' AND v_payment.proof_locked = true) THEN
    RAISE EXCEPTION 'proof_already_submitted' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status IN ('expired', 'refunded') THEN
    RAISE EXCEPTION 'payment_expired' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status IN ('pending', 'rejected')
     AND (
       (v_payment.expires_at IS NOT NULL AND v_payment.expires_at <= now())
       OR (v_res.expires_at IS NOT NULL AND v_res.expires_at <= now())
     ) THEN
    RAISE EXCEPTION 'payment_expired' USING ERRCODE = 'P0001';
  END IF;

  v_old_payment_status := v_payment.status;

  BEGIN
    UPDATE public.payments
    SET
      proof_storage_path = v_clean_path,
      status = 'proof_submitted',
      proof_locked = true,
      rejection_reason = NULL
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'idx_unique_pending_amount_per_tenant' THEN
        RAISE EXCEPTION 'payment_amount_conflict' USING ERRCODE = 'P0001';
      END IF;
      RAISE;
  END;

  UPDATE public.queue_reservations
  SET updated_at = now()
  WHERE id = v_res.id;

  v_log_note := CASE
    WHEN v_old_payment_status = 'rejected' THEN 'Pelanggan mengunggah ulang bukti pembayaran setelah penolakan'
    ELSE 'Pelanggan mengunggah bukti pembayaran'
  END;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    v_res.status,
    v_caller_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), v_res.customer_name, 'Pelanggan'),
    v_log_note
  );

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_payment.reservation_id,
    'tenant_id', v_payment.tenant_id,
    'status', v_payment.status,
    'proof_storage_path', v_payment.proof_storage_path,
    'proof_locked', v_payment.proof_locked,
    'updated_at', v_payment.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_payment_proof(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_payment_proof(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 6. L1: transition_queue_status expires pending/rejected payments when
--    cancelling a waiting reservation so unique payment codes are freed.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.transition_queue_status(
  p_reservation_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_res public.queue_reservations%ROWTYPE;
  v_caller_uid uuid;
  v_jwt_role text;
  v_caller_role text;
  v_caller_tenant uuid;
  v_is_suspended boolean;
  v_is_own_barber boolean := false;
  v_allowed boolean := false;
  v_actual_secs integer;
  v_actual_mins numeric(6, 2);
  v_actor_name text;
BEGIN
  IF p_new_status NOT IN ('waiting', 'checked_in', 'in_service', 'completed', 'cancelled', 'on_hold', 'cancellation_requested') THEN
    RAISE EXCEPTION 'Invalid target status: %', p_new_status USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations
  WHERE id = p_reservation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found' USING ERRCODE = 'P0002';
  END IF;

  v_caller_uid := (SELECT auth.uid());
  v_jwt_role := COALESCE((SELECT auth.jwt()) ->> 'role', '');

  IF v_jwt_role <> 'service_role' THEN
    IF v_caller_uid IS NULL THEN
      RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_caller_role := COALESCE((SELECT auth.jwt()) -> 'app_metadata' ->> 'role', 'customer');
    v_caller_tenant := NULLIF((SELECT auth.jwt()) -> 'app_metadata' ->> 'tenant_id', '')::uuid;
    v_is_suspended := COALESCE(((SELECT auth.jwt()) -> 'app_metadata' ->> 'is_suspended')::boolean, false);

    IF v_is_suspended THEN
      RAISE EXCEPTION 'Account is suspended' USING ERRCODE = '42501';
    END IF;

    IF v_caller_role = 'super_admin' THEN
      NULL;
    ELSIF v_caller_role IN ('admin_owner', 'cashier') AND v_caller_tenant = v_res.tenant_id THEN
      NULL;
    ELSIF v_caller_role = 'barberman' AND v_caller_tenant = v_res.tenant_id THEN
      SELECT EXISTS (
        SELECT 1 FROM public.barbers b
        WHERE b.id = v_res.barber_id
          AND b.tenant_id = v_res.tenant_id
          AND b.user_id = v_caller_uid
      ) INTO v_is_own_barber;

      IF NOT v_is_own_barber OR p_new_status NOT IN ('in_service', 'completed', 'on_hold') THEN
        RAISE EXCEPTION 'Barberman may only start, hold, or finish their own chair queue'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      RAISE EXCEPTION 'Forbidden to transition this reservation' USING ERRCODE = '42501';
    END IF;
  END IF;

  v_allowed := CASE v_res.status
    WHEN 'waiting' THEN p_new_status IN ('checked_in', 'cancelled')
    WHEN 'checked_in' THEN p_new_status IN ('in_service', 'on_hold', 'cancelled', 'cancellation_requested')
    WHEN 'on_hold' THEN p_new_status IN ('checked_in', 'in_service', 'cancelled')
    WHEN 'in_service' THEN p_new_status = 'completed'
    WHEN 'cancellation_requested' THEN p_new_status IN ('cancelled', 'checked_in')
    ELSE false
  END;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Invalid status transition: % -> %', v_res.status, p_new_status
      USING ERRCODE = '22023';
  END IF;

  IF p_new_status = 'completed' THEN
    v_actual_secs := GREATEST(0, EXTRACT(EPOCH FROM (now() - COALESCE(v_res.actual_start_time, now())))::integer);
    v_actual_mins := ROUND((v_actual_secs / 60.0)::numeric, 2);
  END IF;

  UPDATE public.queue_reservations
  SET
    status = p_new_status,
    actual_start_time = CASE WHEN p_new_status = 'in_service' THEN COALESCE(actual_start_time, now()) ELSE actual_start_time END,
    actual_end_time = CASE WHEN p_new_status = 'completed' THEN now() ELSE actual_end_time END,
    actual_duration_seconds = CASE WHEN p_new_status = 'completed' THEN v_actual_secs ELSE actual_duration_seconds END,
    actual_duration = CASE WHEN p_new_status = 'completed' THEN v_actual_mins ELSE actual_duration END
  WHERE id = v_res.id;

  IF v_res.status = 'waiting' AND p_new_status = 'cancelled' THEN
    UPDATE public.payments
    SET status = 'expired'
    WHERE reservation_id = v_res.id
      AND tenant_id = v_res.tenant_id
      AND status IN ('pending', 'rejected');
  END IF;

  SELECT full_name INTO v_actor_name FROM public.profiles WHERE id = v_caller_uid;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    p_new_status,
    v_caller_uid,
    COALESCE(v_actor_name, 'system'),
    private.sanitize_note(p_note)
  );

  RETURN jsonb_build_object(
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'old_status', v_res.status,
    'new_status', p_new_status,
    'actual_duration_seconds', v_actual_secs,
    'actual_duration', v_actual_mins
  );
END;
$$;

REVOKE ALL ON FUNCTION public.transition_queue_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transition_queue_status(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. M8 + L5: Board RPC adds authoritative total counts & aggregate ORDER BY
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_partner_payment_verification_board(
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
  v_active_qris jsonb;
  v_unmatched jsonb;
  v_manual_proofs jsonb;
  v_active_qris_total integer := 0;
  v_unmatched_total integer := 0;
  v_manual_proofs_total integer := 0;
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

  SELECT COUNT(*)::integer
  INTO v_active_qris_total
  FROM public.queue_reservations q
  JOIN LATERAL (
    SELECT py.status
    FROM public.payments py
    WHERE py.reservation_id = q.id
      AND py.tenant_id = q.tenant_id
    ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
    LIMIT 1
  ) p ON true
  WHERE q.tenant_id = p_tenant_id
    AND q.status = 'waiting'
    AND p.status IN ('pending', 'rejected');

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.queue_date ASC, sub.estimated_start_time ASC, sub.created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_active_qris
  FROM (
    SELECT
      q.queue_date,
      q.estimated_start_time,
      q.created_at,
      q.id AS res_id,
      jsonb_build_object(
        'payment_id', p.id,
        'reservation_id', q.id,
        'tenant_id', q.tenant_id,
        'ticket_number', q.ticket_number,
        'customer_name', q.customer_name,
        'customer_phone', q.customer_phone,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'estimated_start_time', q.estimated_start_time,
        'estimated_duration', q.estimated_duration,
        'barber_name', b.name,
        'chair_number', b.chair_number,
        'service_name', s.name,
        'payment_method', p.payment_method,
        'payment_status', p.status,
        'base_amount', p.base_amount,
        'unique_code', p.unique_code,
        'amount', p.amount,
        'proof_storage_path', p.proof_storage_path,
        'proof_locked', p.proof_locked,
        'rejection_reason', p.rejection_reason,
        'expires_at', COALESCE(p.expires_at, q.expires_at),
        'created_at', p.created_at,
        'updated_at', p.updated_at
      ) AS row_obj
    FROM public.queue_reservations q
    JOIN LATERAL (
      SELECT py.*
      FROM public.payments py
      WHERE py.reservation_id = q.id
        AND py.tenant_id = q.tenant_id
      ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
      LIMIT 1
    ) p ON true
    LEFT JOIN public.barbers b
      ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = p_tenant_id
      AND q.status = 'waiting'
      AND p.status IN ('pending', 'rejected')
    ORDER BY q.queue_date ASC, q.estimated_start_time ASC, q.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  SELECT COUNT(*)::integer
  INTO v_unmatched_total
  FROM public.unmatched_payment_notifications u
  WHERE u.tenant_id = p_tenant_id
    AND u.is_reconciled = false;

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.received_at DESC, sub.unm_id DESC),
    '[]'::jsonb
  )
  INTO v_unmatched
  FROM (
    SELECT
      u.received_at,
      u.id AS unm_id,
      jsonb_build_object(
        'id', u.id,
        'tenant_id', u.tenant_id,
        'dompetku_tx_id', u.dompetku_tx_id,
        'amount', u.amount,
        'app_source', u.app_source,
        'payer_name', u.payer_name,
        'raw_message', u.raw_message,
        'received_at', u.received_at
      ) AS row_obj
    FROM public.unmatched_payment_notifications u
    WHERE u.tenant_id = p_tenant_id
      AND u.is_reconciled = false
    ORDER BY u.received_at DESC, u.id DESC
    LIMIT 100
  ) sub;

  SELECT COUNT(*)::integer
  INTO v_manual_proofs_total
  FROM public.queue_reservations q
  JOIN LATERAL (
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

  SELECT COALESCE(
    jsonb_agg(sub.row_obj ORDER BY sub.pay_updated_at ASC, sub.pay_created_at ASC, sub.res_id ASC),
    '[]'::jsonb
  )
  INTO v_manual_proofs
  FROM (
    SELECT
      p.updated_at AS pay_updated_at,
      p.created_at AS pay_created_at,
      q.id AS res_id,
      jsonb_build_object(
        'payment_id', p.id,
        'reservation_id', q.id,
        'tenant_id', q.tenant_id,
        'ticket_number', q.ticket_number,
        'customer_name', q.customer_name,
        'customer_phone', q.customer_phone,
        'queue_date', to_char(q.queue_date, 'YYYY-MM-DD'),
        'estimated_start_time', q.estimated_start_time,
        'estimated_duration', q.estimated_duration,
        'barber_name', b.name,
        'chair_number', b.chair_number,
        'service_name', s.name,
        'payment_method', p.payment_method,
        'payment_status', p.status,
        'base_amount', p.base_amount,
        'unique_code', p.unique_code,
        'amount', p.amount,
        'proof_storage_path', p.proof_storage_path,
        'proof_locked', p.proof_locked,
        'rejection_reason', p.rejection_reason,
        'expires_at', COALESCE(p.expires_at, q.expires_at),
        'created_at', p.created_at,
        'updated_at', p.updated_at
      ) AS row_obj
    FROM public.queue_reservations q
    JOIN LATERAL (
      SELECT py.*
      FROM public.payments py
      WHERE py.reservation_id = q.id
        AND py.tenant_id = q.tenant_id
      ORDER BY (py.status = 'verified') DESC, py.created_at DESC, py.id DESC
      LIMIT 1
    ) p ON true
    LEFT JOIN public.barbers b
      ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
    LEFT JOIN public.services s
      ON s.id = q.service_id AND s.tenant_id = q.tenant_id
    WHERE q.tenant_id = p_tenant_id
      AND q.status = 'waiting'
      AND p.status = 'proof_submitted'
    ORDER BY p.updated_at ASC, p.created_at ASC, q.id ASC
    LIMIT 100
  ) sub;

  RETURN jsonb_build_object(
    'active_qris', v_active_qris,
    'active_qris_total', v_active_qris_total,
    'unmatched_notifications', v_unmatched,
    'unmatched_total', v_unmatched_total,
    'manual_proofs', v_manual_proofs,
    'manual_proofs_total', v_manual_proofs_total
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_partner_payment_verification_board(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_partner_payment_verification_board(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 8. M5 + M6 + L3 + L4: Hardened verify_payment_manual
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.verify_payment_manual(
  p_payment_id uuid,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_clean_note text := private.sanitize_note(p_note);
  v_amount_label text;
BEGIN
  -- Authorize caller BEFORE target UUID lookup (prevents cross-tenant existence oracle).
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.full_name
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_note' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND (v_profile.role = 'super_admin' OR p.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_res_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_payment.payment_method = 'cash' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_payment.status = 'verified' OR EXISTS (
    SELECT 1 FROM public.payments other_p
    WHERE other_p.reservation_id = v_res.id
      AND other_p.tenant_id = v_res.tenant_id
      AND other_p.status = 'verified'
  ) THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.payments
  SET
    status = 'verified',
    proof_locked = true,
    rejection_reason = NULL,
    received_amount = v_payment.amount,
    verified_by_user_id = v_uid,
    verified_at = now()
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  UPDATE public.queue_reservations
  SET status = 'checked_in'
  WHERE id = v_res.id;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    'checked_in',
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    COALESCE(v_clean_note, 'Pembayaran diverifikasi manual oleh staf mitra')
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(v_payment.amount), 'FM999,999,999,999')), ',', '.');
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body
    )
    VALUES (
      v_res.customer_id,
      v_res.tenant_id,
      v_res.id,
      'payment',
      'Pembayaran ' || v_res.ticket_number || ' Lunas',
      'Pembayaran Rp' || v_amount_label || ' sudah diverifikasi oleh kasir. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'reservation_status', 'checked_in',
    'verified_at', v_payment.verified_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_payment_manual(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_payment_manual(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. M5 + M6 + M7: Hardened reject_payment_proof (24h max grace cap)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reject_payment_proof(
  p_payment_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_reason text := COALESCE(private.sanitize_note(p_reason), '');
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_max_grace timestamptz;
  v_grace_expires timestamptz;
  v_grace_mins integer;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.full_name
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_payment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_payment_id' USING ERRCODE = '22023';
  END IF;

  IF char_length(v_reason) < 5 OR char_length(v_reason) > 300 THEN
    RAISE EXCEPTION 'invalid_rejection_reason' USING ERRCODE = '22023';
  END IF;

  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND (v_profile.role = 'super_admin' OR p.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = v_lookup_res_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.id = p_payment_id
    AND p.reservation_id = v_res.id
    AND p.tenant_id = v_res.tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_payment.status = 'verified' THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status <> 'proof_submitted' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  -- Cap repeated rejection grace extensions at 24 hours from reservation creation.
  v_max_grace := v_res.created_at + interval '24 hours';
  IF now() >= v_max_grace THEN
    RAISE EXCEPTION 'payment_expired' USING ERRCODE = 'P0001';
  END IF;

  v_grace_expires := LEAST(
    v_max_grace,
    GREATEST(COALESCE(v_res.expires_at, now()), now() + interval '15 minutes')
  );
  v_grace_mins := GREATEST(1, CEIL(EXTRACT(EPOCH FROM (v_grace_expires - now())) / 60.0)::integer);

  UPDATE public.payments
  SET
    status = 'rejected',
    proof_locked = false,
    rejection_reason = v_reason,
    expires_at = v_grace_expires
  WHERE id = v_payment.id
  RETURNING * INTO v_payment;

  UPDATE public.queue_reservations
  SET
    expires_at = v_grace_expires,
    updated_at = now()
  WHERE id = v_res.id;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    v_res.status,
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    'Bukti transfer ditolak: ' || v_reason
  );

  IF v_res.customer_id IS NOT NULL THEN
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body
    )
    VALUES (
      v_res.customer_id,
      v_res.tenant_id,
      v_res.id,
      'payment',
      'Bukti Pembayaran ' || v_res.ticket_number || ' Ditolak',
      'Alasan: ' || v_reason || '. Silakan unggah ulang bukti dalam ' || v_grace_mins || ' menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'rejection_reason', v_payment.rejection_reason,
    'expires_at', v_grace_expires
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reject_payment_proof(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_payment_proof(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. M1 + M5 + M6 + L3 + L4: Hardened reconcile_unmatched_payment
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reconcile_unmatched_payment(
  p_unmatched_id uuid,
  p_reservation_id uuid,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_unmatched public.unmatched_payment_notifications%ROWTYPE;
  v_clean_note text := private.sanitize_note(p_note);
  v_final_note text;
  v_delta numeric(12, 2);
  v_constraint text;
  v_amount_label text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended, pr.full_name
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_unmatched_id IS NULL OR p_reservation_id IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF v_clean_note IS NOT NULL AND char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_reconciliation_note' USING ERRCODE = '22023';
  END IF;

  SELECT u.tenant_id INTO v_lookup_tenant_id
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND (v_profile.role = 'super_admin' OR u.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  -- Unified lock order: queue_reservations -> payments -> unmatched_payment_notifications
  SELECT * INTO v_res
  FROM public.queue_reservations q
  WHERE q.id = p_reservation_id
    AND q.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reservation_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_payment
  FROM public.payments p
  WHERE p.reservation_id = v_res.id
    AND p.tenant_id = v_lookup_tenant_id
  ORDER BY (p.status = 'verified') DESC, p.created_at DESC, p.id DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_unmatched
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND u.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_unmatched.is_reconciled THEN
    RAISE EXCEPTION 'already_reconciled' USING ERRCODE = 'P0001';
  END IF;

  IF v_res.status <> 'waiting' THEN
    RAISE EXCEPTION 'reservation_not_waiting' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.payment_method = 'cash' THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  IF v_payment.status = 'verified' OR EXISTS (
    SELECT 1 FROM public.payments other_p
    WHERE other_p.reservation_id = v_res.id
      AND other_p.tenant_id = v_res.tenant_id
      AND other_p.status = 'verified'
  ) THEN
    RAISE EXCEPTION 'payment_already_verified' USING ERRCODE = 'P0001';
  END IF;

  IF v_payment.status NOT IN ('pending', 'proof_submitted', 'rejected') THEN
    RAISE EXCEPTION 'invalid_payment_state' USING ERRCODE = '22023';
  END IF;

  v_delta := v_unmatched.amount - v_payment.amount;
  v_final_note := COALESCE(v_clean_note, 'Dicocokkan manual dengan notifikasi DompetKu');
  IF v_delta <> 0 THEN
    v_final_note := v_final_note || ' (Selisih nominal: Rp ' || round(v_delta)::bigint::text || ')';
  END IF;

  BEGIN
    UPDATE public.payments
    SET
      status = 'verified',
      proof_locked = true,
      rejection_reason = NULL,
      received_amount = v_unmatched.amount,
      dompetku_tx_id = v_unmatched.dompetku_tx_id,
      app_source = v_unmatched.app_source,
      payer_name = COALESCE(private.sanitize_note(v_unmatched.payer_name), payer_name),
      verified_by_user_id = v_uid,
      verified_at = now()
    WHERE id = v_payment.id
    RETURNING * INTO v_payment;
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'idx_unique_dompetku_tx_per_tenant' THEN
        RAISE EXCEPTION 'dompetku_tx_already_used' USING ERRCODE = 'P0001';
      END IF;
      RAISE;
  END;

  UPDATE public.queue_reservations
  SET status = 'checked_in'
  WHERE id = v_res.id;

  UPDATE public.unmatched_payment_notifications
  SET
    is_reconciled = true,
    reconciled_reservation_id = v_res.id,
    reconciled_by_user_id = v_uid,
    reconciled_at = now(),
    reconciliation_note = left(v_final_note, 380)
  WHERE id = v_unmatched.id;

  INSERT INTO public.queue_logs (
    tenant_id,
    reservation_id,
    old_status,
    new_status,
    actor_user_id,
    actor_name,
    note
  )
  VALUES (
    v_res.tenant_id,
    v_res.id,
    v_res.status,
    'checked_in',
    v_uid,
    COALESCE(NULLIF(trim(v_profile.full_name), ''), 'Kasir'),
    v_final_note || ' [TX ' || v_unmatched.dompetku_tx_id || ']'
  );

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := replace(trim(to_char(round(v_unmatched.amount), 'FM999,999,999,999')), ',', '.');
    INSERT INTO public.notifications (
      user_id,
      tenant_id,
      reservation_id,
      category,
      title,
      body
    )
    VALUES (
      v_res.customer_id,
      v_res.tenant_id,
      v_res.id,
      'payment',
      'Pembayaran ' || v_res.ticket_number || ' Lunas',
      'Mutasi Rp' || v_amount_label || ' via ' || v_unmatched.app_source || ' sudah dicocokkan oleh kasir. Silakan tiba minimal H-10 menit.'
    );
  END IF;

  RETURN jsonb_build_object(
    'unmatched_id', v_unmatched.id,
    'payment_id', v_payment.id,
    'reservation_id', v_res.id,
    'tenant_id', v_res.tenant_id,
    'payment_status', v_payment.status,
    'reservation_status', 'checked_in',
    'received_amount', v_unmatched.amount,
    'amount_delta', v_delta
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconcile_unmatched_payment(uuid, uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 11. M5 + M6: Hardened dismiss_unmatched_payment
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.dismiss_unmatched_payment(
  p_unmatched_id uuid,
  p_note text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_profile record;
  v_clean_note text := COALESCE(private.sanitize_note(p_note), '');
  v_lookup_tenant_id uuid;
  v_tenant_active boolean;
  v_unmatched public.unmatched_payment_notifications%ROWTYPE;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF NOT (SELECT private.is_not_suspended()) THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  SELECT pr.role, pr.tenant_id, pr.is_suspended
  INTO v_profile
  FROM public.profiles pr
  WHERE pr.id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unauthenticated' USING ERRCODE = '28000';
  END IF;

  IF v_profile.is_suspended THEN
    RAISE EXCEPTION 'account_suspended' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role NOT IN ('super_admin', 'admin_owner', 'cashier') THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF v_profile.role <> 'super_admin'
     AND (v_profile.tenant_id IS NULL OR NOT (SELECT private.is_tenant_cashier_or_admin(v_profile.tenant_id))) THEN
    RAISE EXCEPTION 'forbidden_tenant_access' USING ERRCODE = '42501';
  END IF;

  IF p_unmatched_id IS NULL THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = '22023';
  END IF;

  IF char_length(v_clean_note) < 3 OR char_length(v_clean_note) > 300 THEN
    RAISE EXCEPTION 'invalid_reconciliation_note' USING ERRCODE = '22023';
  END IF;

  SELECT u.tenant_id INTO v_lookup_tenant_id
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND (v_profile.role = 'super_admin' OR u.tenant_id = v_profile.tenant_id);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  SELECT t.is_active INTO v_tenant_active
  FROM public.tenants t
  WHERE t.id = v_lookup_tenant_id;

  IF NOT COALESCE(v_tenant_active, false) THEN
    RAISE EXCEPTION 'tenant_inactive' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_unmatched
  FROM public.unmatched_payment_notifications u
  WHERE u.id = p_unmatched_id
    AND u.tenant_id = v_lookup_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'unmatched_not_found' USING ERRCODE = 'P0002';
  END IF;

  IF v_unmatched.is_reconciled THEN
    RAISE EXCEPTION 'already_reconciled' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.unmatched_payment_notifications
  SET
    is_reconciled = true,
    reconciled_reservation_id = NULL,
    reconciled_by_user_id = v_uid,
    reconciled_at = now(),
    reconciliation_note = v_clean_note
  WHERE id = v_unmatched.id
  RETURNING * INTO v_unmatched;

  RETURN jsonb_build_object(
    'unmatched_id', v_unmatched.id,
    'tenant_id', v_unmatched.tenant_id,
    'is_reconciled', v_unmatched.is_reconciled,
    'reconciled_at', v_unmatched.reconciled_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.dismiss_unmatched_payment(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dismiss_unmatched_payment(uuid, text) TO authenticated;
