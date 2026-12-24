import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/data/partner_sales_report_repository.dart';
import 'package:geges_smartbarber/features/partner_reports/domain/partner_sales_report_models.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/providers/partner_sales_report_providers.dart';
import 'package:geges_smartbarber/features/partner_reports/presentation/views/sales_report_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _MockSalesRepo extends Mock implements PartnerSalesReportRepository {}

class _MockExportService extends Mock implements SalesReportExportService {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _exp1Id = '33333333-3333-4333-8333-333333330001';

const AuthUser _owner = AuthUser(
  id: 'owner-1',
  email: 'owner@febrian.test',
  fullName: 'Hanifan Owner',
  role: UserRole.adminOwner,
  tenantId: _tenantId,
  isSuspended: false,
);

const AuthUser _cashier = AuthUser(
  id: 'cashier-1',
  email: 'kasir@febrian.test',
  fullName: 'Irma Kasir',
  role: UserRole.cashier,
  tenantId: _tenantId,
  isSuspended: false,
);

PartnerSalesReportData _sampleReport({
  SalesReportPeriod period = SalesReportPeriod.daily,
  bool tenantIsActive = true,
  bool isRealtimeConnected = true,
  int unreconciled = 1,
  String anchorDate = '2026-12-20',
  List<PartnerDailyExpenseItem>? expenses,
}) =>
    PartnerSalesReportData(
      tenantId: _tenantId,
      tenantName: 'Febrian Barbershop',
      tenantSlug: 'febrian-tegal',
      tenantIsActive: tenantIsActive,
      period: period,
      anchorDate: anchorDate,
      todayWib: '2026-12-20',
      startDate: period == SalesReportPeriod.monthly ? '2026-12-01' : anchorDate,
      endDate: anchorDate,
      isRealtimeConnected: isRealtimeConnected,
      summary: SalesReportSummary(
        completedCount: 6,
        grossServiceRevenue: 240000,
        refundFeeRevenue: 5000,
        cashTotal: 100000,
        qrisTotal: 90000,
        transferManualTotal: 50000,
        totalExpenses: 35000,
        netRevenue: 210000,
        unreconciledNotifications: unreconciled,
      ),
      dailyRows: [
        SalesReportDailyRow(
          queueDate: anchorDate,
          completedCount: 6,
          grossServiceRevenue: 240000,
          refundFeeRevenue: 5000,
          cashTotal: 100000,
          qrisTotal: 90000,
          transferManualTotal: 50000,
          totalExpenses: 35000,
          netRevenue: 210000,
          unreconciledNotifications: unreconciled,
        ),
      ],
      expenses: expenses ??
          const [
            PartnerDailyExpenseItem(
              id: _exp1Id,
              tenantId: _tenantId,
              expenseDate: '2026-12-20',
              description: 'Token Listrik',
              amount: 35000,
              recordedByName: 'Hanifan',
            ),
          ],
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _scrollToKey(WidgetTester tester, Key key, {double delta = 250}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  tester.binding.focusedEditable = null;
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(key),
    delta,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 120,
  );
  await Scrollable.ensureVisible(tester.element(find.byKey(key)), alignment: 0.5);
  await tester.pump();
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required _MockSalesRepo repo,
  _MockExportService? exportService,
  AuthUser user = _owner,
  double textScale = 1,
  Size viewport = const Size(390, 844),
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        authUserProvider.overrideWith((ref) => Stream.value(user)),
        partnerSalesReportRepositoryProvider.overrideWithValue(repo),
        if (exportService != null) salesReportExportServiceProvider.overrideWithValue(exportService),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const SalesReportScreen(),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(() {
    registerFallbackValue(SalesReportPeriod.daily);
  });

  testWidgets('blocks non-owner cashier with Keluar button', (tester) async {
    final repo = _MockSalesRepo();
    await _pumpScreen(tester, repo: repo, user: _cashier);

    expect(find.text('Gagal Memuat Laporan Kas'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    verifyNever(
      () => repo.watchSalesReport(
        tenantId: any(named: 'tenantId'),
        period: any(named: 'period'),
        anchorDate: any(named: 'anchorDate'),
      ),
    );
  });

  testWidgets('renders net revenue, payment method split, TERJEDA pill, and unreconciled warning', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
        anchorDate: any(named: 'anchorDate'),
      ),
    ).thenAnswer((_) => Stream.value(_sampleReport(isRealtimeConnected: false)));

    await _pumpScreen(tester, repo: repo);

    expect(find.text('TERJEDA'), findsOneWidget);
    expect(find.byKey(const Key('sr_net_revenue_text')), findsOneWidget);
    expect(find.byKey(const Key('sr_unreconciled_banner')), findsOneWidget);
    expect(find.text('Tunai'), findsOneWidget);
    expect(find.text('QRIS'), findsOneWidget);
    expect(find.text('Transfer Manual'), findsOneWidget);
    // Next date button disabled at todayWib.
    expect(tester.widget<IconButton>(find.byKey(const Key('sr_next_date_btn'))).onPressed, isNull);
  });

  testWidgets('switches period chips and steps date backward', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: any(named: 'period'),
        anchorDate: any(named: 'anchorDate'),
      ),
    ).thenAnswer((invocation) {
      final period = invocation.namedArguments[#period] as SalesReportPeriod;
      final anchor = invocation.namedArguments[#anchorDate] as String?;
      return Stream.value(_sampleReport(period: period, anchorDate: anchor ?? '2026-12-20'));
    });

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('sr_period_weekly')));
    await _settle(tester);

    verify(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.weekly,
      ),
    ).called(1);

    await tester.tap(find.byKey(const Key('sr_prev_date_btn')));
    await _settle(tester);

    verify(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.weekly,
        anchorDate: '2026-12-13',
      ),
    ).called(1);
    expect(find.byKey(const Key('sr_today_btn')), findsOneWidget);
  });

  testWidgets('adds expense with validation, suppresses behind-sheet snackbar on error, edits and deletes expense', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
      ),
    ).thenAnswer((_) => Stream.value(_sampleReport()));

    var addAttempts = 0;
    when(
      () => repo.createExpense(
        tenantId: _tenantId,
        expenseDate: '2026-12-20',
        description: 'Beli Sampo',
        amount: 20000,
      ),
    ).thenAnswer((_) async {
      addAttempts++;
      if (addAttempts == 1) {
        throw const PostgrestException(message: 'tenant_inactive');
      }
      return const PartnerDailyExpenseItem(
        id: '33333333-3333-4333-8333-333333330002',
        tenantId: _tenantId,
        expenseDate: '2026-12-20',
        description: 'Beli Sampo',
        amount: 20000,
      );
    });

    when(
      () => repo.updateExpense(
        expenseId: _exp1Id,
        expenseDate: '2026-12-20',
        description: 'Listrik Utama',
        amount: 40000,
      ),
    ).thenAnswer(
      (_) async => const PartnerDailyExpenseItem(
        id: _exp1Id,
        tenantId: _tenantId,
        expenseDate: '2026-12-20',
        description: 'Listrik Utama',
        amount: 40000,
      ),
    );
    when(() => repo.deleteExpense(_exp1Id)).thenAnswer((_) async {});

    await _pumpScreen(tester, repo: repo);
    await tester.tap(find.byKey(const Key('sr_add_expense_btn')));
    await _settle(tester);

    // Local validation check.
    await tester.enterText(find.byKey(const Key('sr_expense_desc_field')), 'A');
    await tester.tap(find.byKey(const Key('sr_expense_save_btn')));
    await tester.pump();
    expect(find.byKey(const Key('sr_expense_inline_error')), findsOneWidget);

    // Server error shows inline banner without behind-sheet SnackBar.
    await tester.enterText(find.byKey(const Key('sr_expense_desc_field')), 'Beli Sampo');
    await tester.enterText(find.byKey(const Key('sr_expense_amount_field')), '20000');
    await tester.tap(find.byKey(const Key('sr_expense_save_btn')));
    await _settle(tester);
    expect(find.byKey(const Key('sr_expense_inline_error')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    // Retry succeeds and closes sheet.
    await tester.tap(find.byKey(const Key('sr_expense_save_btn')));
    await _settle(tester);
    expect(find.byKey(const Key('sr_expense_save_btn')), findsNothing);

    // Edit existing expense.
    await _scrollToKey(tester, const Key('sr_edit_expense_$_exp1Id'));
    await tester.tap(find.byKey(const Key('sr_edit_expense_$_exp1Id')));
    await _settle(tester);
    await tester.enterText(find.byKey(const Key('sr_expense_desc_field')), 'Listrik Utama');
    await tester.enterText(find.byKey(const Key('sr_expense_amount_field')), '40000');
    await tester.tap(find.byKey(const Key('sr_expense_save_btn')));
    await _settle(tester);
    verify(
      () => repo.updateExpense(
        expenseId: _exp1Id,
        expenseDate: '2026-12-20',
        description: 'Listrik Utama',
        amount: 40000,
      ),
    ).called(1);

    // Delete cancel then confirm.
    await _scrollToKey(tester, const Key('sr_delete_expense_$_exp1Id'));
    await tester.tap(find.byKey(const Key('sr_delete_expense_$_exp1Id')));
    await _settle(tester);
    await tester.tap(find.text('Batal'));
    await _settle(tester);
    verifyNever(() => repo.deleteExpense(_exp1Id));

    await tester.tap(find.byKey(const Key('sr_delete_expense_$_exp1Id')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sr_confirm_delete_expense_btn')));
    await _settle(tester);
    verify(() => repo.deleteExpense(_exp1Id)).called(1);
    // H2 regression: delete SnackBar MUST appear after dialog closes.
    expect(find.text('Catatan pengeluaran berhasil dihapus.'), findsOneWidget);
  });

  testWidgets('exports formula-safe CSV and copies plain summary from export sheet', (tester) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final repo = _MockSalesRepo();
    final exporter = _MockExportService();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
      ),
    ).thenAnswer(
      (_) => Stream.value(
        _sampleReport(
          expenses: const [
            PartnerDailyExpenseItem(
              id: _exp1Id,
              tenantId: _tenantId,
              expenseDate: '2026-12-20',
              description: '=1+1',
              amount: 35000,
            ),
          ],
        ),
      ),
    );
    when(
      () => exporter.saveCsv(
        fileName: any(named: 'fileName'),
        csvContent: any(named: 'csvContent'),
      ),
    ).thenAnswer((_) async => '/tmp/laporan.csv');

    await _pumpScreen(tester, repo: repo, exportService: exporter);
    await tester.tap(find.byKey(const Key('sr_export_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sr_export_csv_tile')));
    await _settle(tester);

    final captured = verify(
      () => exporter.saveCsv(
        fileName: captureAny(named: 'fileName'),
        csvContent: captureAny(named: 'csvContent'),
      ),
    ).captured;
    expect(captured[0], 'laporan_kas_febrian-tegal_daily_2026-12-20_2026-12-20.csv');
    expect(captured[1] as String, contains("'=1+1"));
    // H2 regression: CSV export SnackBar MUST appear after export sheet closes.
    expect(find.text('File CSV laporan kas berhasil disimpan.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sr_export_btn')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sr_copy_summary_tile')));
    await _settle(tester);
    expect(copiedText, contains('Laporan Kas Febrian Barbershop'));
  });

  testWidgets('locks mutations when tenant is inactive while keeping export available', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
      ),
    ).thenAnswer((_) => Stream.value(_sampleReport(tenantIsActive: false)));

    await _pumpScreen(tester, repo: repo);
    expect(find.byKey(const Key('sr_inactive_tenant_banner')), findsOneWidget);
    expect(find.byKey(const Key('sr_add_expense_btn')), findsNothing);
    expect(tester.widget<IconButton>(find.byKey(const Key('sr_export_btn'))).onPressed, isNotNull);

    await _scrollToKey(tester, const Key('sr_edit_expense_$_exp1Id'));
    expect(
      tester.widget<IconButton>(find.byKey(const Key('sr_edit_expense_$_exp1Id'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<IconButton>(find.byKey(const Key('sr_delete_expense_$_exp1Id'))).onPressed,
      isNull,
    );
  });

  testWidgets('renders cleanly without overflow at 1.4x textScale with large negative net revenue', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
      ),
    ).thenAnswer(
      (_) => Stream.value(
        const PartnerSalesReportData(
          tenantId: _tenantId,
          tenantName: 'Febrian Barbershop',
          tenantSlug: 'febrian-tegal',
          tenantIsActive: true,
          period: SalesReportPeriod.monthly,
          anchorDate: '2026-12-01',
          todayWib: '2026-12-20',
          startDate: '2026-12-01',
          endDate: '2026-12-31',
          summary: SalesReportSummary(
            completedCount: 150,
            grossServiceRevenue: 15000000,
            refundFeeRevenue: 25000,
            cashTotal: 5000000,
            qrisTotal: 7500000,
            transferManualTotal: 2500000,
            totalExpenses: 115025000,
            netRevenue: -100000000,
            unreconciledNotifications: 1,
          ),
          dailyRows: [
            SalesReportDailyRow(
              queueDate: '2026-12-20',
              completedCount: 10,
              grossServiceRevenue: 400000,
              refundFeeRevenue: 0,
              cashTotal: 200000,
              qrisTotal: 200000,
              transferManualTotal: 0,
              totalExpenses: 100400000,
              netRevenue: -100000000,
              unreconciledNotifications: 0,
            ),
          ],
          expenses: [
            PartnerDailyExpenseItem(
              id: _exp1Id,
              tenantId: _tenantId,
              expenseDate: '2026-12-20',
              description: 'Renovasi Interior Tahunan Lengkap',
              amount: 100000000,
              recordedByName: 'Hanifan',
            ),
          ],
          expensesTruncated: true,
        ),
      ),
    );

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    expect(tester.takeException(), isNull);
    expect(tester.widget<IconButton>(find.byKey(const Key('sr_next_date_btn'))).onPressed, isNull);

    await _scrollToKey(tester, const Key('sr_edit_expense_$_exp1Id'), delta: 300);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('sr_add_expense_btn')));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders barber commission recap and unset rate button at 1.4x without overflow', (tester) async {
    final repo = _MockSalesRepo();
    when(
      () => repo.watchSalesReport(
        tenantId: _tenantId,
        period: SalesReportPeriod.daily,
      ),
    ).thenAnswer(
      (_) => Stream.value(
        const PartnerSalesReportData(
          tenantId: _tenantId,
          tenantName: 'Febrian Barbershop',
          tenantSlug: 'febrian-tegal',
          tenantIsActive: true,
          period: SalesReportPeriod.weekly,
          anchorDate: '2026-12-20',
          todayWib: '2026-12-20',
          startDate: '2026-12-14',
          endDate: '2026-12-20',
          summary: SalesReportSummary(
            completedCount: 5,
            grossServiceRevenue: 200000,
            refundFeeRevenue: 0,
            cashTotal: 200000,
            qrisTotal: 0,
            transferManualTotal: 0,
            totalExpenses: 20000,
            netRevenue: 180000,
            unreconciledNotifications: 0,
            totalBarberCommission: 60000,
            netAfterCommission: 120000,
          ),
          dailyRows: [],
          expenses: [],
          barberCommissions: [
            BarberCommissionItem(
              barberId: 'b-1',
              barberName: 'Ferdi',
              chairNumber: 2,
              isActive: true,
              completedCount: 4,
              grossServiceRevenue: 150000,
              commissionRate: 40,
              commissionAmount: 60000,
              shopShareAmount: 90000,
            ),
            BarberCommissionItem(
              barberId: 'b-2',
              barberName: 'Hakim',
              chairNumber: 3,
              isActive: true,
              completedCount: 1,
              grossServiceRevenue: 50000,
              commissionAmount: 0,
              shopShareAmount: 50000,
            ),
          ],
        ),
      ),
    );

    await _pumpScreen(tester, repo: repo, textScale: 1.4);
    await _scrollToKey(tester, const Key('sr_commission_card'));

    expect(find.text('Rekap Komisi Kapster'), findsOneWidget);
    expect(find.text('Ferdi'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('Hakim'), findsOneWidget);
    expect(find.text('Komisi belum diatur'), findsOneWidget);
    expect(find.byKey(const Key('sr_manage_barbers_commission_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
