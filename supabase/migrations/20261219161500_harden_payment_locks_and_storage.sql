-- Migration 9: Security and concurrency hardening for Tahap 2.4 payment flows
-- Strictly non-destructive (CREATE OR REPLACE functions + policy refinement; zero DROP TABLE/INDEX/TRUNCATE).
-- Fixes from independent QA audit (3d8a57ab):
--   1. HIGH #1: Eliminates cross-RPC deadlock between submit_payment_proof and verify_dompetku_payment_atomic
--      by unifying row lock order to queue_reservations -> payments (matching expire_stale_waiting_reservations).
--   2. HIGH #2: Makes payment-proofs immutable / append-only for customers (removes customer UPDATE overwrite).
--   3. MEDIUM #1/#2: Blocks reusing the identical rejected proof path, checks storage.objects owner_id,
--      validates active tenant on storage INSERT, and rejects cash payments in submit_payment_proof.

-- ---------------------------------------------------------------------------
-- 1. Storage policies: append-only customer uploads & active-tenant check
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS storage_payment_proofs_insert ON storage.objects;
CREATE POLICY storage_payment_proofs_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
    AND EXISTS (
      SELECT 1 FROM public.tenants t
      WHERE t.id = ((storage.foldername(name))[1])::uuid
        AND t.is_active = true
    )
    AND (
      (storage.foldername(name))[2] = (SELECT auth.uid())::text
      OR (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
    )
  );

DROP POLICY IF EXISTS storage_payment_proofs_update ON storage.objects;
CREATE POLICY storage_payment_proofs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
    AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
  )
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
    AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
  );

-- ---------------------------------------------------------------------------
-- 2. public.submit_payment_proof v2 (hardened ownership, non-reuse, cash guard)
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
  v_clean_path text;
  v_lookup_res_id uuid;
  v_lookup_tenant_id uuid;
  v_res public.queue_reservations%ROWTYPE;
  v_payment public.payments%ROWTYPE;
  v_expected_prefix text;
  v_suffix text;
  v_old_payment_status text;
  v_actor_name text;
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

  -- Strict canonical path check + disallow reusing the exact rejected object path.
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

  IF v_payment.status = 'pending'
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

  SELECT p.full_name INTO v_actor_name
  FROM public.profiles p
  WHERE p.id = v_caller_uid;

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
    COALESCE(NULLIF(trim(v_actor_name), ''), v_res.customer_name, 'Pelanggan'),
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
-- 3. public.verify_dompetku_payment_atomic (deadlock-free lock order)
--    Locks queue_reservations FIRST, then payments (re-verifies eligibility).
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

  -- Lock order loop: peek candidate without lock, lock queue_reservations FIRST, then payments.
  WHILE v_attempt < 2 AND NOT v_locked LOOP
    v_attempt := v_attempt + 1;
    SELECT p.id, p.reservation_id
    INTO v_candidate_payment_id, v_candidate_res_id
    FROM public.payments p
    WHERE p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted')
    ORDER BY p.created_at ASC
    LIMIT 1;

    IF NOT FOUND THEN
      EXIT;
    END IF;

    SELECT * INTO v_res
    FROM public.queue_reservations q
    WHERE q.id = v_candidate_res_id
      AND q.tenant_id = p_tenant_id
    FOR UPDATE;

    SELECT * INTO v_payment
    FROM public.payments p
    WHERE p.id = v_candidate_payment_id
      AND p.tenant_id = p_tenant_id
      AND p.amount = p_amount
      AND p.status IN ('pending', 'proof_submitted')
    FOR UPDATE;

    IF FOUND THEN
      v_locked := true;
    END IF;
  END LOOP;

  IF NOT v_locked THEN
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
      NULLIF(trim(COALESCE(p_payer_name, '')), ''),
      NULLIF(trim(COALESCE(p_raw_message, '')), '')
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
    dompetku_tx_id = v_tx_id,
    app_source = v_app_source,
    payer_name = NULLIF(trim(COALESCE(p_payer_name, '')), ''),
    verified_at = now()
  WHERE id = v_payment.id;

  IF v_res.id IS NOT NULL AND v_res.status = 'waiting' THEN
    UPDATE public.queue_reservations
    SET status = 'checked_in'
    WHERE id = v_res.id;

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
  END IF;

  IF v_res.customer_id IS NOT NULL THEN
    v_amount_label := trim(to_char(p_amount, 'FM999,999,999'));
    v_amount_label := replace(v_amount_label, ',', '.');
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
