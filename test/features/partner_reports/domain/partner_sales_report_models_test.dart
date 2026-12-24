import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/partner_reports/data/partner_sales_report_repository.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _exp1Id = '33333333-3333-4333-8333-333333330001';

PartnerSalesReportData _sampleData() => PartnerSalesReportData.fromMap(const {
      'tenant_id': _tenantId,
      'tenant_name': 'Febrian Barbershop',
      'tenant_slug': 'febrian-tegal',
      'tenant_is_active': true,
      'period': 'weekly',
      'anchor_date': '2026-12-20',
      'today_wib': '2026-12-20',
      'start_date': '2026-12-14',
      'end_date': '2026-12-20',
      'summary': {
        'completed_count': 12,
        'gross_service_revenue': '480000.00',
        'refund_fee_revenue': 10000,
        'cash_total': 200000,
        'qris_total': 180000,
        'transfer_manual_total': 100000,
        'total_expenses': 75000,
        'net_revenue': 415000,
        'unreconciled_notifications': 2,
      },
      'daily_rows': [
        {
          'queue_date': '2026-12-20',
          'completed_count': 5,
          'gross_service_revenue': 200000,
          'refund_fee_revenue': 0,
          'cash_total': 100000,
          'qris_total': 100000,
          'transfer_manual_total': 0,
          'total_expenses': 25000,
          'net_revenue': 175000,
          'unreconciled_notifications': 1,
        },
      ],
      'expenses': [
        {
          'id': _exp1Id,
          'tenant_id': _tenantId,
          'expense_date': '2026-12-20',
          'description': '=CMD|calc sampo',
          'amount': '25000.00',
          'recorded_by_user_id': 'owner-1',
          'recorded_by_name': 'Hanifan',
          'created_at': '2026-12-20T05:00:00Z',
        },
      ],
    });

void main() {
  group('PartnerSalesReportData.fromMap', () {
    test('parses summary, daily_rows, expenses, and step guard accurately', () {
      final data = _sampleData();
      expect(data.tenantName, 'Febrian Barbershop');
      expect(data.period, SalesReportPeriod.weekly);
      expect(data.summary.completedCount, 12);
      expect(data.summary.grossTotalWithFees, 490000);
      expect(data.summary.netRevenue, 415000);
      expect(data.summary.unreconciledNotifications, 2);
      expect(data.dailyRows.length, 1);
      expect(data.expenses.single.recordedByName, 'Hanifan');
      expect(data.canStepNext, isFalse);
    });

    test('disables canStepNext when anchorDate < todayWib but endDate >= todayWib (M11)', () {
      final currentMonth = PartnerSalesReportData.fromMap(const {
        'tenant_id': _tenantId,
        'period': 'monthly',
        'anchor_date': '2026-12-01',
        'today_wib': '2026-12-20',
        'start_date': '2026-12-01',
        'end_date': '2026-12-31',
        'expenses_truncated': true,
      });
      expect(currentMonth.canStepNext, isFalse);
      expect(currentMonth.expensesTruncated, isTrue);

      final prevMonth = PartnerSalesReportData.fromMap(const {
        'tenant_id': _tenantId,
        'period': 'monthly',
        'anchor_date': '2026-11-01',
        'today_wib': '2026-12-20',
        'start_date': '2026-11-01',
        'end_date': '2026-11-30',
      });
      expect(prevMonth.canStepNext, isTrue);
    });

    test('handles NaN/Infinity numbers and null recorder gracefully', () {
      final data = PartnerSalesReportData.fromMap(const {
        'tenant_id': _tenantId,
        'summary': {'net_revenue': double.nan, 'total_expenses': double.infinity},
        'expenses': [
          {
            'id': _exp1Id,
            'tenant_id': _tenantId,
            'expense_date': '2026-12-20',
            'description': 'Air Galon',
            'amount': '15000',
            'recorded_by_user_id': null,
          },
        ],
      });
      expect(data.summary.netRevenue, 0);
      expect(data.summary.totalExpenses, 0);
      expect(data.expenses.single.recordedByName, 'Staf');
    });
  });

  group('DeviceSalesReportExportService.sanitizeCsvFileName', () {
    test('strips traversal, leading dots, forces .csv, and caps length', () {
      expect(DeviceSalesReportExportService.sanitizeCsvFileName('../evil..name'), 'evil_name.csv');
      expect(DeviceSalesReportExportService.sanitizeCsvFileName('.hidden'), 'hidden.csv');
      final longName = DeviceSalesReportExportService.sanitizeCsvFileName('a' * 200);
      expect(longName.length, lessThanOrEqualTo(120));
      expect(longName.endsWith('.csv'), isTrue);
    });
  });

  group('buildSalesReportCsv & summary', () {
    test('neutralizes formula injection in expense descriptions and keeps numeric columns numeric', () {
      final csv = buildSalesReportCsv(_sampleData());
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains("'=CMD|calc sampo"));
      expect(csv, contains('25000.00'));
      expect(csv, contains('RINGKASAN'));
      expect(csv, contains('REKAP_HARIAN'));
      expect(csv, contains('PENGELUARAN'));
    });

    test('builds readable plain-text summary including method split and unreconciled notice', () {
      final text = buildSalesReportPlainSummary(_sampleData());
      expect(text, contains('Laporan Kas Febrian Barbershop'));
      expect(text, contains('Tunai:'));
      expect(text, contains('QRIS:'));
      expect(text, contains('Transfer Manual:'));
      expect(text, contains('Notifikasi QRIS Belum Cocok: 2'));
    });
  });

  group('PartnerSalesReportFailure.fromError', () {
    test('maps expected SQL and Auth errors accurately', () {
      for (final entry in const [
        ('account_suspended', true),
        ('unauthenticated', true),
        ('forbidden_tenant_access', true),
        ('tenant_inactive', false),
        ('tenant_not_found', false),
        ('invalid_period', false),
        ('invalid_expense_description', false),
        ('invalid_expense_amount', false),
        ('invalid_expense_date', false),
        ('expense_not_found', false),
      ]) {
        final f = PartnerSalesReportFailure.fromError(PostgrestException(message: entry.$1));
        expect(f.code, entry.$1);
        expect(f.isAuthBlocked, entry.$2);
      }

      final rls = PartnerSalesReportFailure.fromError(
        const PostgrestException(message: 'denied', code: '42501'),
      );
      expect(rls.isAuthBlocked, isTrue);
      expect(PartnerSalesReportFailure.fromError(const AuthException('expired')).isAuthBlocked, isTrue);
      expect(PartnerSalesReportFailure.fromError(StateError('timeout')).code, 'sales_report_failed');
    });
  });

  group('BarberCommissionItem & CSV/Summary', () {
    test('parses barber_commissions, totals, neutralizes CSV formulas, and appends summary lines', () {
      final data = PartnerSalesReportData.fromMap(const {
        'tenant_id': _tenantId,
        'tenant_name': 'Febrian Barbershop',
        'period': 'weekly',
        'anchor_date': '2026-12-20',
        'today_wib': '2026-12-20',
        'start_date': '2026-12-14',
        'end_date': '2026-12-20',
        'summary': {
          'completed_count': 4,
          'gross_service_revenue': 200000,
          'refund_fee_revenue': 0,
          'cash_total': 200000,
          'qris_total': 0,
          'transfer_manual_total': 0,
          'total_expenses': 20000,
          'net_revenue': 180000,
          'total_barber_commission': 60000,
          'net_after_commission': 120000,
        },
        'barber_commissions': [
          {
            'barber_id': 'b-1',
            'barber_name': '=SUM(A1)',
            'chair_number': 1,
            'is_active': true,
            'completed_count': 3,
            'gross_service_revenue': 150000,
            'commission_rate': 40,
            'commission_amount': 60000,
            'shop_share_amount': 90000,
          },
          {
            'barber_id': 'b-2',
            'barber_name': 'Hakim',
            'chair_number': 2,
            'is_active': true,
            'completed_count': 1,
            'gross_service_revenue': 50000,
            'commission_rate': null,
            'commission_amount': 0,
            'shop_share_amount': 50000,
          },
        ],
      });

      expect(data.summary.totalBarberCommission, 60000);
      expect(data.summary.netAfterCommission, 120000);
      expect(data.barberCommissions.length, 2);
      expect(data.barberCommissions[0].commissionRate, 40);
      expect(data.barberCommissions[1].commissionRate, isNull);

      final csv = buildSalesReportCsv(data);
      expect(csv, contains('KOMISI_KAPSTER'));
      expect(csv, contains("'=SUM(A1) (40%)"));
      expect(csv, contains('Hakim (komisi belum diatur)'));
      expect(csv, contains('60000.00'));
      expect(csv, contains('90000.00'));

      final text = buildSalesReportPlainSummary(data);
      expect(text, contains('Total Komisi Kapster:'));
      expect(text, contains('Sisa Kas Setelah Komisi:'));
      expect(text, contains('komisi belum diatur'));
    });
  });
}
