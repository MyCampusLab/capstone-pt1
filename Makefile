.PHONY: help supabase-up supabase-down supabase-test deno-test flutter-l10n flutter-analyze flutter-test run-customer run-partner build-customer build-partner

help:
	@echo "================================================================="
	@echo "  GEGES SMARTBARBER V2 (SUPABASE + FLUTTER RIVERPOD/GO_ROUTER)"
	@echo "================================================================="
	@echo "  make supabase-up    - Nyalakan Supabase lokal minimal"
	@echo "  make supabase-down  - Hentikan Supabase lokal (hemat RAM)"
	@echo "  make supabase-test  - Jalankan pgTAP suites + DB advisors"
	@echo "  make deno-test      - Jalankan deno test, lint, dan typecheck"
	@echo "  make flutter-l10n   - Regenerasi lokalisasi ID/EN"
	@echo "  make flutter-analyze - Analisis statis very_good_analysis"
	@echo "  make flutter-test   - Jalankan seluruh unit/widget test Flutter"
	@echo "  make run-customer   - Jalankan APK Pelanggan (flavor customer)"
	@echo "  make run-partner    - Jalankan APK Mitra (flavor partner)"
	@echo "  make build-customer - Kompilasi APK rilis Pelanggan"
	@echo "  make build-partner  - Kompilasi APK rilis Mitra"
	@echo "================================================================="

supabase-up:
	supabase start --exclude studio,mailpit,realtime,storage-api,imgproxy,postgres-meta

supabase-down:
	supabase stop

supabase-test:
	supabase test db && supabase db advisors

deno-test:
	deno test --config supabase/functions/deno.json --allow-env supabase/functions/
	deno lint --config supabase/functions/deno.json supabase/functions/
	deno check --config supabase/functions/deno.json supabase/functions/*/index.ts

flutter-l10n:
	flutter gen-l10n

flutter-analyze:
	flutter analyze

flutter-test:
	flutter test

run-customer:
	flutter run --flavor customer -t lib/main_customer.dart

run-partner:
	flutter run --flavor partner -t lib/main_partner.dart

build-customer:
	flutter build apk --release --flavor customer -t lib/main_customer.dart

build-partner:
	flutter build apk --release --flavor partner -t lib/main_partner.dart
