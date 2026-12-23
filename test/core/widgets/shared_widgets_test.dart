import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:shimmer/shimmer.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(body: child),
    );

void main() {
  group('V2 Shared Widgets', () {
    testWidgets('AppNetworkImage handles double.infinity and empty/data URL without crashing', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              AppNetworkImage(
                url: 'https://example.invalid/image.jpg',
                width: double.infinity,
                height: 160,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
              AppNetworkImage(
                url: 'data:image/png;base64,AAAA',
                width: 80,
                height: 80,
              ),
              AppNetworkImage(
                url: '',
                width: 120,
                height: 60,
                fallback: ColoredBox(
                  color: Colors.black,
                  child: Center(child: Text('CUSTOM FALLBACK')),
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.text('CUSTOM FALLBACK'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppStatusBadge renders explicit text and optional LIVE dot', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const AppStatusBadge(
            label: 'LIVE',
            tone: AppBadgeTone.success,
            showDot: true,
          ),
        ),
      );
      expect(find.text('LIVE'), findsOneWidget);
    });

    testWidgets('AppErrorView renders without nested MaterialApp and triggers retry', (tester) async {
      var retried = false;
      await tester.pumpWidget(
        _wrap(
          AppErrorView(
            title: 'Koneksi Gagal',
            message: 'Tidak dapat memuat data.',
            onRetry: () => retried = true,
          ),
        ),
      );
      expect(find.byType(MaterialApp), findsOneWidget);
      await tester.tap(find.text('Coba Lagi'));
      expect(retried, isTrue);
    });

    testWidgets('OfflineStatusBanner shows banner while keeping child mounted and interactive', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          OfflineStatusBanner(
            isOffline: true,
            child: Center(
              child: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Tiket Aktif S-01'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Offline — Status antrean dijeda'), findsOneWidget);
      expect(find.text('Tiket Aktif S-01'), findsOneWidget);
      await tester.tap(find.text('Tiket Aktif S-01'));
      expect(tapped, isTrue);
    });

    testWidgets('AdminQueueCard safely truncates short and long IDs', (tester) async {
      expect(AdminQueueCard.safeShortId('ab12'), 'AB12');
      expect(AdminQueueCard.safeShortId('12345678-abcd-efgh'), '12345678');
      expect(AdminQueueCard.safeShortId(null), '-');

      await tester.pumpWidget(
        _wrap(
          const AdminQueueCard(
            ticketNumber: 'S-01',
            customerName: 'Budi Santoso',
            serviceSummary: 'Cut Only',
            barberName: 'Febrian (Febri)',
            statusLabel: 'MENUNGGU',
            statusTone: AppBadgeTone.warning,
            estimatedMinutes: 20,
            reservationId: 'abc',
          ),
        ),
      );
      expect(find.text('S-01'), findsOneWidget);
      expect(find.text('#ABC'), findsOneWidget);
      expect(find.text('~20 mnt'), findsOneWidget);
    });

    testWidgets('AppFileUploadCard, AppEmptyState, and GoogleMarkIcon render cleanly', (tester) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              AppFileUploadCard(
                label: 'Dokumen Usaha',
                fileName: 'siup.pdf',
                uploadProgress: 0.5,
                onTap: () {},
              ),
              const AppEmptyState(
                icon: Icons.inbox_rounded,
                title: 'Belum Ada Antrean',
                message: 'Silakan pilih barbershop favorit.',
              ),
              const GoogleMarkIcon(size: 24),
            ],
          ),
        ),
      );
      expect(find.text('siup.pdf'), findsOneWidget);
      expect(find.text('Belum Ada Antrean'), findsOneWidget);
      expect(find.byType(GoogleMarkIcon), findsOneWidget);
    });

    testWidgets('BrandLogoMark paints distinct customer and partner marks', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Row(
            children: [
              BrandLogoMark.customer(size: 72),
              BrandLogoMark.partner(size: 72),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Logo Geges SmartBarber'), findsOneWidget);
      expect(find.bySemanticsLabel('Logo SmartBarber Partner'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppModalDialog and AdminQueueCard adapt to Partner carbon-steel theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(isPartner: true),
          home: const Scaffold(
            body: Column(
              children: [
                AppModalDialog(
                  title: 'Konfirmasi',
                  content: Text('Isi dialog'),
                ),
                AdminQueueCard(
                  ticketNumber: 'W-02',
                  customerName: 'Raka',
                  serviceSummary: 'Cut Only',
                  barberName: 'Ferdi',
                  statusLabel: 'SIAP',
                  statusTone: AppBadgeTone.primary,
                ),
              ],
            ),
          ),
        ),
      );

      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(dialog.backgroundColor, AppColors.partnerSurfaceElevated);
      final shape = dialog.shape! as RoundedRectangleBorder;
      expect(shape.side.color, AppColors.partnerBorder);

      final ticketText = tester.widget<Text>(find.text('W-02'));
      expect(ticketText.style?.color, AppColors.partnerBackground);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Motion3dTilt, TactileScale, and StaggeredReveal honor reduceMotion and settle cleanly', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Column(
              children: [
                Motion3dTilt(child: Text('3D Ready')),
                TactileScale(child: Text('Tap Ready')),
                StaggeredReveal(index: 2, child: Text('Reveal Ready')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3D Ready'), findsOneWidget);
      expect(find.text('Tap Ready'), findsOneWidget);
      expect(find.text('Reveal Ready'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              Motion3dTilt(child: Text('Animated 3D')),
              TactileScale(isPartner: true, child: Text('Animated Tap')),
              StaggeredReveal(index: 1, child: Text('Animated Reveal')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Animated 3D'), findsOneWidget);
      expect(find.text('Animated Tap'), findsOneWidget);
      expect(find.text('Animated Reveal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppShimmerBox honors disableAnimations and skeleton presets render cleanly', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: AppShimmerBox(width: 120, height: 16),
          ),
        ),
      );
      final shimmer = tester.widget<Shimmer>(find.byType(Shimmer));
      expect(shimmer.enabled, isFalse);

      await tester.pumpWidget(
        _wrap(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: AppDetailSkeleton(),
          ),
        ),
      );
      expect(find.byType(AppShimmerBox), findsNWidgets(6));

      await tester.pumpWidget(
        _wrap(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: AppListCardSkeleton(itemCount: 2),
          ),
        ),
      );
      expect(find.byType(AppShimmerBox), findsNWidgets(8));
      expect(tester.takeException(), isNull);
    });
  });
}
