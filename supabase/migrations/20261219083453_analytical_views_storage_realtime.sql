-- Migration 3: Bab 4 Analytical Views (security_invoker = true), Storage Buckets/Policies & Realtime

-- ---------------------------------------------------------------------------
-- 1. Operational & Bab 4 Thesis Analytical Views (ALL security_invoker = true)
-- ---------------------------------------------------------------------------

-- 1a. Active Queue Board
CREATE OR REPLACE VIEW public.v_active_queue_board
WITH (security_invoker = true) AS
SELECT
  q.id,
  q.tenant_id,
  t.slug AS tenant_slug,
  t.name AS tenant_name,
  q.queue_date,
  q.ticket_number,
  q.customer_name,
  q.booking_type,
  q.is_smart_dispatch,
  q.status,
  b.id AS barber_id,
  b.name AS barber_name,
  b.chair_number,
  s.id AS service_id,
  s.name AS service_name,
  q.charged_price,
  q.estimated_duration,
  q.fuzzy_crisp_duration,
  q.estimated_start_time,
  q.arrived_at,
  q.actual_start_time,
  q.expires_at,
  p.status AS payment_status,
  p.amount AS expected_amount,
  p.unique_code
FROM public.queue_reservations q
JOIN public.tenants t ON t.id = q.tenant_id
JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
LEFT JOIN LATERAL (
  SELECT py.status, py.amount, py.unique_code
  FROM public.payments py
  WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
  ORDER BY py.created_at DESC
  LIMIT 1
) p ON true
WHERE q.status IN ('waiting', 'checked_in', 'on_hold', 'in_service', 'cancellation_requested');

-- 1b. Bab 4 MAE & MAPE Evaluation (target: MAE < 4.0 min, MAPE < 15.0%)
CREATE OR REPLACE VIEW public.v_skripsi_mae_mape
WITH (security_invoker = true) AS
SELECT
  t.id AS tenant_id,
  t.slug AS tenant_slug,
  t.name AS tenant_name,
  COUNT(q.id)::integer AS sample_count,
  ROUND(AVG(ABS(q.actual_duration - q.estimated_duration))::numeric, 2) AS mae_minutes_rounded,
  ROUND(AVG(ABS(q.actual_duration - q.fuzzy_crisp_duration))::numeric, 2) AS mae_minutes_crisp,
  ROUND(AVG(ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0)::numeric, 2) AS mape_percentage,
  (COUNT(q.id) > 0 AND AVG(ABS(q.actual_duration - q.estimated_duration)) < 4.0) AS meets_mae_target,
  (COUNT(q.id) > 0 AND AVG(ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0) < 15.0) AS meets_mape_target
FROM public.tenants t
LEFT JOIN public.queue_reservations q
  ON q.tenant_id = t.id
 AND q.status = 'completed'
 AND q.actual_duration IS NOT NULL
 AND q.actual_duration > 0
GROUP BY t.id, t.slug, t.name;

-- 1c. Bab 4 Workload Variance (Smart Dispatch vs manual/specific barber)
CREATE OR REPLACE VIEW public.v_skripsi_workload_variance
WITH (security_invoker = true) AS
WITH barber_daily AS (
  SELECT
    q.tenant_id,
    q.queue_date,
    q.is_smart_dispatch,
    q.barber_id,
    COUNT(q.id)::integer AS completed_cuts,
    COALESCE(SUM(q.actual_duration), 0)::numeric(10, 2) AS total_minutes_worked
  FROM public.queue_reservations q
  WHERE q.status = 'completed'
    AND q.actual_duration IS NOT NULL
    AND q.actual_duration > 0
  GROUP BY q.tenant_id, q.queue_date, q.is_smart_dispatch, q.barber_id
)
SELECT
  bd.tenant_id,
  t.slug AS tenant_slug,
  bd.queue_date,
  bd.is_smart_dispatch,
  COUNT(bd.barber_id)::integer AS active_barbers,
  SUM(bd.completed_cuts)::integer AS total_cuts,
  ROUND(AVG(bd.total_minutes_worked)::numeric, 2) AS avg_minutes_per_barber,
  ROUND(COALESCE(VAR_POP(bd.total_minutes_worked), 0)::numeric, 2) AS variance_minutes_sq,
  ROUND(COALESCE(STDDEV_POP(bd.total_minutes_worked), 0)::numeric, 2) AS stddev_minutes,
  MIN(bd.total_minutes_worked) AS min_minutes,
  MAX(bd.total_minutes_worked) AS max_minutes
FROM barber_daily bd
JOIN public.tenants t ON t.id = bd.tenant_id
GROUP BY bd.tenant_id, t.slug, bd.queue_date, bd.is_smart_dispatch;

-- 1d. Bab 4 Booking Endpoint Latency Stats (target: < 50 ms)
CREATE OR REPLACE VIEW public.v_skripsi_latency_stats
WITH (security_invoker = true) AS
SELECT
  t.id AS tenant_id,
  t.slug AS tenant_slug,
  COUNT(q.booking_latency_ms)::integer AS sample_count,
  ROUND(AVG(q.booking_latency_ms)::numeric, 2) AS avg_latency_ms,
  ROUND(PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric, 2) AS p50_latency_ms,
  ROUND(PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric, 2) AS p95_latency_ms,
  ROUND(PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY q.booking_latency_ms)::numeric, 2) AS p99_latency_ms,
  MAX(q.booking_latency_ms) AS max_latency_ms,
  ROUND(
    (COUNT(*) FILTER (WHERE q.booking_latency_ms < 50.0)::numeric / NULLIF(COUNT(q.booking_latency_ms), 0)) * 100.0,
    2
  ) AS pct_under_50ms
FROM public.tenants t
LEFT JOIN public.queue_reservations q
  ON q.tenant_id = t.id
 AND q.booking_latency_ms IS NOT NULL
GROUP BY t.id, t.slug;

-- 1e. Bab 4 Flat CSV Export View
CREATE OR REPLACE VIEW public.v_skripsi_export_csv
WITH (security_invoker = true) AS
SELECT
  q.id AS reservation_id,
  q.tenant_id,
  t.slug AS tenant_slug,
  t.name AS tenant_name,
  q.queue_date,
  q.ticket_number,
  q.customer_name,
  b.name AS barber_name,
  b.chair_number,
  s.name AS service_name,
  q.complexity_score_snapshot AS x1_complexity,
  q.barber_speed_snapshot AS x2_barber_speed,
  q.fuzzy_crisp_duration AS z_crisp_min,
  q.estimated_duration AS est_duration_min,
  q.actual_duration AS actual_duration_min,
  q.actual_duration_seconds,
  ROUND(ABS(q.actual_duration - q.estimated_duration)::numeric, 2) AS abs_error_min,
  ROUND((ABS(q.actual_duration - q.estimated_duration) / NULLIF(q.actual_duration, 0) * 100.0)::numeric, 2) AS pct_error,
  q.is_smart_dispatch,
  q.booking_type,
  q.booking_latency_ms,
  q.actual_start_time,
  q.actual_end_time
FROM public.queue_reservations q
JOIN public.tenants t ON t.id = q.tenant_id
JOIN public.barbers b ON b.id = q.barber_id AND b.tenant_id = q.tenant_id
JOIN public.services s ON s.id = q.service_id AND s.tenant_id = q.tenant_id
WHERE q.status = 'completed'
  AND q.actual_duration IS NOT NULL
  AND q.actual_duration > 0;

-- 1f. Daily Cash Recap View (gross revenue, method split, expenses, net cash)
CREATE OR REPLACE VIEW public.v_daily_cash_recap
WITH (security_invoker = true) AS
WITH rev AS (
  SELECT
    q.tenant_id,
    q.queue_date,
    COUNT(*) FILTER (WHERE q.status = 'completed')::integer AS completed_count,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed'), 0)::numeric(14, 2) AS gross_service_revenue,
    COALESCE(SUM(q.refund_admin_fee) FILTER (WHERE q.refund_status = 'completed'), 0)::numeric(14, 2) AS refund_fee_revenue,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'cash'), 0)::numeric(14, 2) AS cash_total,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'qris'), 0)::numeric(14, 2) AS qris_total,
    COALESCE(SUM(q.charged_price) FILTER (WHERE q.status = 'completed' AND p.payment_method = 'transfer_manual'), 0)::numeric(14, 2) AS transfer_manual_total
  FROM public.queue_reservations q
  LEFT JOIN LATERAL (
    SELECT py.payment_method
    FROM public.payments py
    WHERE py.reservation_id = q.id AND py.tenant_id = q.tenant_id
    ORDER BY py.created_at DESC
    LIMIT 1
  ) p ON true
  GROUP BY q.tenant_id, q.queue_date
),
exp AS (
  SELECT
    e.tenant_id,
    e.expense_date AS queue_date,
    COALESCE(SUM(e.amount), 0)::numeric(14, 2) AS total_expenses
  FROM public.daily_expenses e
  GROUP BY e.tenant_id, e.expense_date
),
unm AS (
  SELECT
    u.tenant_id,
    (u.received_at AT TIME ZONE 'Asia/Jakarta')::date AS queue_date,
    COUNT(*) FILTER (WHERE u.is_reconciled = false)::integer AS unreconciled_count
  FROM public.unmatched_payment_notifications u
  GROUP BY u.tenant_id, (u.received_at AT TIME ZONE 'Asia/Jakarta')::date
)
SELECT
  COALESCE(rev.tenant_id, exp.tenant_id, unm.tenant_id) AS tenant_id,
  COALESCE(rev.queue_date, exp.queue_date, unm.queue_date) AS queue_date,
  COALESCE(rev.completed_count, 0) AS completed_count,
  COALESCE(rev.gross_service_revenue, 0) AS gross_service_revenue,
  COALESCE(rev.refund_fee_revenue, 0) AS refund_fee_revenue,
  COALESCE(rev.cash_total, 0) AS cash_total,
  COALESCE(rev.qris_total, 0) AS qris_total,
  COALESCE(rev.transfer_manual_total, 0) AS transfer_manual_total,
  COALESCE(exp.total_expenses, 0) AS total_expenses,
  (COALESCE(rev.gross_service_revenue, 0) + COALESCE(rev.refund_fee_revenue, 0) - COALESCE(exp.total_expenses, 0))::numeric(14, 2) AS net_revenue,
  COALESCE(unm.unreconciled_count, 0) AS unreconciled_notifications
FROM rev
FULL OUTER JOIN exp ON exp.tenant_id = rev.tenant_id AND exp.queue_date = rev.queue_date
FULL OUTER JOIN unm ON unm.tenant_id = COALESCE(rev.tenant_id, exp.tenant_id)
                   AND unm.queue_date = COALESCE(rev.queue_date, exp.queue_date);

-- 1g. Bab 4 SUS Summary View (target: mean >= 70 on n >= 30)
CREATE OR REPLACE VIEW public.v_skripsi_sus_summary
WITH (security_invoker = true) AS
SELECT
  t.id AS tenant_id,
  t.slug AS tenant_slug,
  COUNT(s.id)::integer AS respondent_count,
  ROUND(AVG(s.sus_score)::numeric, 2) AS mean_sus_score,
  MIN(s.sus_score) AS min_sus_score,
  MAX(s.sus_score) AS max_sus_score,
  (COUNT(s.id) > 0 AND AVG(s.sus_score) >= 70.0) AS meets_sus_target
FROM public.tenants t
LEFT JOIN public.sus_responses s ON s.tenant_id = t.id
GROUP BY t.id, t.slug;

-- Explicit least-privilege view grants (authenticated only; RLS enforces rows)
REVOKE ALL ON public.v_active_queue_board FROM anon;
REVOKE ALL ON public.v_skripsi_mae_mape FROM anon;
REVOKE ALL ON public.v_skripsi_workload_variance FROM anon;
REVOKE ALL ON public.v_skripsi_latency_stats FROM anon;
REVOKE ALL ON public.v_skripsi_export_csv FROM anon;
REVOKE ALL ON public.v_daily_cash_recap FROM anon;
REVOKE ALL ON public.v_skripsi_sus_summary FROM anon;

GRANT SELECT ON public.v_active_queue_board TO authenticated;
GRANT SELECT ON public.v_skripsi_mae_mape TO authenticated;
GRANT SELECT ON public.v_skripsi_workload_variance TO authenticated;
GRANT SELECT ON public.v_skripsi_latency_stats TO authenticated;
GRANT SELECT ON public.v_skripsi_export_csv TO authenticated;
GRANT SELECT ON public.v_daily_cash_recap TO authenticated;
GRANT SELECT ON public.v_skripsi_sus_summary TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Storage Buckets (2 MB limit; zero Base64 in database) & Strict Policies
-- ---------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('public-media', 'public-media', true, 2097152, ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('payment-proofs', 'payment-proofs', false, 2097152, ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('kyc-documents', 'kyc-documents', false, 2097152, ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- public-media: anyone reads; tenant admin writes under <tenant_id>/, user writes under avatars/<uid>/
CREATE POLICY storage_public_media_select ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'public-media');

CREATE POLICY storage_public_media_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

CREATE POLICY storage_public_media_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  )
  WITH CHECK (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

CREATE POLICY storage_public_media_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'public-media'
    AND (
      (
        (storage.foldername(name))[1] = 'avatars'
        AND (storage.foldername(name))[2] = (SELECT auth.uid())::text
      )
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

-- payment-proofs: private; path <tenant_id>/<owner_uid_or_walkin>/filename
CREATE POLICY storage_payment_proofs_select ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (
      (storage.foldername(name))[2] = (SELECT auth.uid())::text
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

CREATE POLICY storage_payment_proofs_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (
      (storage.foldername(name))[2] = (SELECT auth.uid())::text
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

CREATE POLICY storage_payment_proofs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'payment-proofs'
    AND (
      (storage.foldername(name))[2] = (SELECT auth.uid())::text
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  )
  WITH CHECK (
    bucket_id = 'payment-proofs'
    AND (
      (storage.foldername(name))[2] = (SELECT auth.uid())::text
      OR (
        (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
        AND (SELECT private.is_tenant_cashier_or_admin(((storage.foldername(name))[1])::uuid))
      )
    )
  );

-- kyc-documents: private; path <applicant_uid>/filename
CREATE POLICY storage_kyc_docs_select ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'kyc-documents'
    AND (
      (storage.foldername(name))[1] = (SELECT auth.uid())::text
      OR (SELECT private.is_super_admin())
    )
  );

CREATE POLICY storage_kyc_docs_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'kyc-documents'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  );

CREATE POLICY storage_kyc_docs_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'kyc-documents'
    AND (
      (storage.foldername(name))[1] = (SELECT auth.uid())::text
      OR (SELECT private.is_super_admin())
    )
  )
  WITH CHECK (
    bucket_id = 'kyc-documents'
    AND (
      (storage.foldername(name))[1] = (SELECT auth.uid())::text
      OR (SELECT private.is_super_admin())
    )
  );

-- ---------------------------------------------------------------------------
-- 3. Realtime Publication (idempotent registration)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_table text;
  v_tables text[] := ARRAY[
    'queue_reservations',
    'payments',
    'unmatched_payment_notifications',
    'barbers',
    'tenants',
    'notifications'
  ];
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    FOREACH v_table IN ARRAY v_tables LOOP
      IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = v_table
      ) THEN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
      END IF;
    END LOOP;
  END IF;
END;
$$;
