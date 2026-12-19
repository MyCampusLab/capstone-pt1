-- Migration 8: Atomic customer payment proof submission RPC (submit_payment_proof)
-- Strictly non-destructive (CREATE OR REPLACE only; zero DROP/TRUNCATE).
-- Security notes:
--   - SECURITY DEFINER required because customers do NOT have UPDATE RLS on public.payments.
--   - Enforces auth.uid(), private.is_not_suspended(), strict reservation ownership,
--     deadlock-safe lock order (queue_reservations -> payments), canonical storage path prefix
--     matching <tenant_id>/<auth.uid()>/<payment_id>_<epoch>.<ext>, Storage existence verification,
--     and strict state-machine locking (proof_locked = true, allows resubmission when rejected).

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

  -- Locate parent reservation first so row locks follow queue_reservations -> payments order
  -- (matches expire_stale_waiting_reservations to prevent deadlocks).
  SELECT p.reservation_id, p.tenant_id
  INTO v_lookup_res_id, v_lookup_tenant_id
  FROM public.payments p
  WHERE p.id = p_payment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'payment_not_found' USING ERRCODE = 'P0002';
  END IF;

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

  -- Strict canonical path check prevents cross-tenant, cross-user, and cross-payment replay.
  v_expected_prefix := v_payment.tenant_id::text || '/' || v_caller_uid::text || '/' || v_payment.id::text || '_';
  IF left(v_clean_path, char_length(v_expected_prefix)) <> v_expected_prefix THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  v_suffix := substr(v_clean_path, char_length(v_expected_prefix) + 1);
  IF v_suffix !~* '^[0-9]{10,16}\.(jpg|jpeg|png|webp)$' OR strpos(v_suffix, '..') > 0 THEN
    RAISE EXCEPTION 'invalid_proof_path' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'payment-proofs'
      AND o.name = v_clean_path
  ) THEN
    RAISE EXCEPTION 'proof_file_not_found' USING ERRCODE = '22023';
  END IF;

  -- State-machine & expiry guards.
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

  -- Intentionally allow resubmission when status = 'rejected' as long as reservation stays 'waiting'.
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
      RAISE EXCEPTION 'payment_amount_conflict' USING ERRCODE = 'P0001';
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
