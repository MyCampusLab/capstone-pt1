import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/super_admin/domain/super_admin_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('suggestTenantSlug & isValidTenantSlug', () {
    test('normalizes business names into canonical slugs', () {
      expect(suggestTenantSlug('Febrian Barbershop!'), 'febrian-barbershop');
      expect(suggestTenantSlug('  RR Barber & Studio #1  '), 'rr-barber-studio-1');
      expect(suggestTenantSlug('AB'), 'abbarber');
      expect(isValidTenantSlug('febrian-barbershop'), isTrue);
      expect(isValidTenantSlug('-bad'), isFalse);
      expect(isValidTenantSlug('ab'), isFalse);
    });
  });

  group('isSafeKycDocPath & isPdfDocPath', () {
    test('accepts strict lowercase applicant path and rejects traversal', () {
      expect(
        isSafeKycDocPath('11111111-1111-4111-8111-111111111101/doc_ktp.jpg'),
        isTrue,
      );
      expect(
        isSafeKycDocPath('11111111-1111-4111-8111-111111111101/npwp.pdf'),
        isTrue,
      );
      expect(
        isSafeKycDocPath('11111111-1111-4111-8111-111111111101/../secret.jpg'),
        isFalse,
      );
      expect(
        isSafeKycDocPath('11111111-1111-4111-8111-111111111101/UPPER.JPG'),
        isFalse,
      );
      expect(isPdfDocPath('abc/npwp.pdf'), isTrue);
      expect(isPdfDocPath('abc/npwp.png'), isFalse);
      expect(isSafeExternalDocUri('https://tnatlrsagnsebdbljxoy.supabase.co/storage/v1/object/sign/kyc/doc.pdf'), isTrue);
      expect(isSafeExternalDocUri('https://evil.example.com/doc.pdf'), isFalse);
      expect(isSafeExternalDocUri('http://tnatlrsagnsebdbljxoy.supabase.co/doc.pdf'), isFalse);
    });
  });

  group('buildThesisLabCsv', () {
    test('neutralizes OWASP formula-injection payloads and keeps strict numeric cells', () {
      final bundle = ThesisExportBundle(
        totalCount: 1,
        truncated: false,
        rows: [
          ThesisExportRow(
            reservationId: 'res-1',
            tenantSlug: 'febrian-barbershop',
            tenantName: '=CMD|" /C calc"!A0',
            queueDate: '2026-12-20',
            ticketNumber: 'S-01',
            customerName: '+SUM(1,2)',
            barberName: '@evil',
            chairNumber: 1,
            serviceName: '\t=HYPERLINK("http://x")',
            x1Complexity: 2.5,
            x2BarberSpeed: 27.5,
            zCrispMin: 26.4,
            estDurationMin: 26,
            actualDurationMin: 25.5,
            actualDurationSeconds: 1530,
            absErrorMin: 0.5,
            pctError: 1.96,
            isSmartDispatch: true,
            bookingType: 'online',
            bookingLatencyMs: 18.4,
            actualStartTime: DateTime.utc(2026, 12, 20, 4),
            actualEndTime: DateTime.utc(2026, 12, 20, 4, 25),
          ),
        ],
      );

      final csv = buildThesisLabCsv(bundle);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains("'=CMD|\"\" /C calc\"\"!A0"));
      expect(csv, contains("'+SUM(1,2)"));
      expect(csv, contains("'@evil"));
      expect(csv, contains("'\t=HYPERLINK"));
      expect(csv, contains(',2.50,27.50,26.40,26,25.50,1530,0.50,1.96,true,online,18.40,'));
    });
  });

  group('SuperAdminConsoleData.fromMap & ThesisLabData.fromMap', () {
    test('parses nested payloads accurately', () {
      final console = SuperAdminConsoleData.fromMap(
        const <String, dynamic>{
          'server_now': '2026-12-20T09:00:00Z',
          'today_wib': '2026-12-20',
          'kpis': <String, dynamic>{
            'total_tenants': 3,
            'active_tenants': 2,
            'suspended_tenants': 1,
            'pending_applications': 1,
            'approved_applications': 3,
            'rejected_applications': 0,
          },
          'applications': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'app-1',
              'applicant_user_id': 'u-1',
              'business_name': 'Kopi Barber',
              'owner_name': 'Adi',
              'owner_email': 'adi@test.id',
              'owner_phone': '08123456789',
              'address': 'Jl. Sudirman 10',
              'package_code': 'free_partner',
              'package_price': 0,
              'status': 'pending',
              'business_doc_path': 'u-1/ktp.jpg',
            },
          ],
          'tenants': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 't-1',
              'slug': 'febrian-barbershop',
              'name': 'Febrian Barbershop',
              'owner_name': 'Hanifan',
              'phone': '0878',
              'address': 'Tegal',
              'open_time': '09:00',
              'close_time': '21:00',
              'chairs_count': 4,
              'is_open': true,
              'is_active': true,
              'has_qris': true,
              'active_barbers_count': 3,
              'staff_count': 4,
              'live_queue_count': 2,
              'completed_today_count': 5,
            },
          ],
        },
        isRealtimeConnected: true,
      );

      expect(console.isRealtimeConnected, isTrue);
      expect(console.kpis.totalTenants, 3);
      expect(console.applications.single.packageLabel, 'Mitra Riset (Rp 0)');
      expect(console.tenants.single.hasQris, isTrue);

      final lab = ThesisLabData.fromMap(
        const <String, dynamic>{
          'tenant_id': null,
          'generated_at': '2026-12-20T09:00:00Z',
          'accuracy': <String, dynamic>{
            'sample_count': 10,
            'mae_minutes_rounded': 2.1,
            'mae_minutes_crisp': 1.9,
            'mape_percentage': 8.4,
            'meets_mae_target': true,
            'meets_mape_target': true,
            'passes_thesis_target': true,
          },
          'latency': <String, dynamic>{
            'sample_count': 10,
            'avg_latency_ms': 14.2,
            'p95_latency_ms': 28.0,
            'max_latency_ms': 41.0,
            'pct_under_50ms': 100.0,
            'meets_latency_target': true,
          },
          'workload_variance': <String, dynamic>{
            'smart_dispatch': <String, dynamic>{
              'active_barbers': 3,
              'total_cuts': 6,
              'avg_minutes_per_barber': 60,
              'variance_minutes_sq': 12.5,
              'stddev_minutes': 3.5,
              'min_minutes': 55,
              'max_minutes': 64,
            },
            'manual_dispatch': <String, dynamic>{
              'active_barbers': 2,
              'total_cuts': 4,
              'avg_minutes_per_barber': 50,
              'variance_minutes_sq': 144.0,
              'stddev_minutes': 12.0,
              'min_minutes': 38,
              'max_minutes': 62,
            },
            'overall_variance_minutes_sq': 20.0,
            'overall_stddev_minutes': 4.47,
          },
          'barber_workloads': <Map<String, dynamic>>[
            <String, dynamic>{
              'barber_id': 'b-1',
              'barber_name': 'Febrian',
              'tenant_name': 'Febrian Barbershop',
              'chair_number': 1,
              'completed_cuts': 5,
              'total_minutes_worked': 130,
              'smart_dispatch_cuts': 4,
              'manual_cuts': 1,
            },
          ],
          'tenant_summaries': <Map<String, dynamic>>[
            <String, dynamic>{
              'tenant_id': 't-1',
              'tenant_slug': 'febrian-barbershop',
              'tenant_name': 'Febrian Barbershop',
              'sample_count': 10,
              'mae_minutes_rounded': 2.1,
              'mape_percentage': 8.4,
              'avg_latency_ms': 14.2,
            },
          ],
        },
      );

      expect(lab.accuracy.passesThesisTarget, isTrue);
      expect(lab.latency.meetsLatencyTarget, isTrue);
      expect(lab.workloadVariance.smartDispatch.varianceMinutesSq, 12.5);
      expect(lab.barberWorkloads.single.barberName, 'Febrian');
    });
  });

  group('SuperAdminFailure.fromError', () {
    test('maps all RPC error codes cleanly', () {
      expect(
        SuperAdminFailure.fromError(const AuthException('expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'forbidden_super_admin_access', code: '42501'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'account_suspended', code: '42501'),
        ).code,
        'account_suspended',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'application_not_pending', code: 'P0001'),
        ).code,
        'application_not_pending',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'applicant_already_partner', code: 'P0001'),
        ).code,
        'applicant_already_partner',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'tenant_slug_taken', code: '23505'),
        ).code,
        'tenant_slug_taken',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'rejection_note_required', code: '22023'),
        ).code,
        'rejection_note_required',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'cannot_suspend_super_admin', code: '42501'),
        ).code,
        'cannot_suspend_super_admin',
      );
      expect(
        SuperAdminFailure.fromError(
          const PostgrestException(message: 'broadcast_cooldown_active', code: 'P0001'),
        ).code,
        'broadcast_cooldown_active',
      );
      final b = BroadcastResult.fromMap(
        const <String, dynamic>{
          'recipients_count': 500,
          'total_matching': 620,
          'truncated': true,
          'target_scope': 'all_users',
          'sent_at': '2026-12-20T09:00:00Z',
        },
      );
      expect(b.truncated, isTrue);
      expect(b.totalMatching, 620);
    });
  });
}
