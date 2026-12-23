import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/barbershop_card.dart';
import 'package:go_router/go_router.dart';

class BarbershopDetailScreen extends ConsumerWidget {
  const BarbershopDetailScreen({
    required this.tenantId,
    super.key,
  });

  final String tenantId;

  Future<void> _launchUri(
    BuildContext context,
    WidgetRef ref,
    Uri uri,
  ) async {
    final launched = await ref.read(externalUrlLauncherProvider)(uri);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tautan tidak dapat dibuka pada perangkat ini.')),
      );
    }
  }

  Future<void> _toggleFavorite(
    BuildContext context,
    WidgetRef ref,
    String shopId,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final ok = await ref.read(favoriteTenantIdsProvider.notifier).toggleFavorite(shopId);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal memperbarui favorit. Coba lagi.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(barbershopDetailProvider(tenantId));
    final favorites = ref.watch(favoriteTenantIdsProvider).valueOrNull ?? const <String>{};
    final todayKey = currentWeekdayKeyWib(ref.watch(clockNowProvider)());

    return detailAsync.when(
      loading: () => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Detail Barbershop')),
        body: const AppDetailSkeleton(),
      ),
      error: (_, __) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Detail Barbershop')),
        body: AppErrorView(
          title: 'Gagal memuat detail barbershop',
          message: 'Periksa koneksi internetmu lalu coba lagi.',
          onRetry: () => ref.invalidate(barbershopDetailProvider(tenantId)),
        ),
      ),
      data: (detail) {
        if (detail == null) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(title: const Text('Detail Barbershop')),
            body: AppErrorView(
              title: 'Barbershop Tidak Ditemukan',
              message: 'Data barbershop tidak tersedia atau sedang dinonaktifkan.',
              retryLabel: 'Kembali',
              onRetry: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.home);
                }
              },
            ),
          );
        }

        final shop = detail.barbershop;
        final isFavorite = favorites.contains(shop.id);

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            backgroundColor: AppColors.background,
            bottomNavigationBar: _StickyDetailFooter(
              shop: shop,
              onBookTap: () => unawaited(
                context.push(AppRoutes.bookingCreatePath(shop.id)),
              ),
            ),
            body: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverAppBar(
                  expandedHeight: 300,
                  pinned: true,
                  backgroundColor: AppColors.background,
                  leading: Padding(
                    padding: const EdgeInsets.all(4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: 0.94),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: IconButton(
                        tooltip: 'Kembali',
                        onPressed: () {
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go(AppRoutes.home);
                          }
                        },
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      ),
                    ),
                  ),
                  actions: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.background.withValues(alpha: 0.94),
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: IconButton(
                          key: const Key('detail_favorite_button'),
                          tooltip: isFavorite ? 'Hapus dari favorit' : 'Simpan favorit',
                          onPressed: () => unawaited(_toggleFavorite(context, ref, shop.id)),
                          icon: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFavorite
                                ? AppColors.dangerText
                                : AppColors.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        Hero(
                          tag: 'barbershop-hero-${shop.id}',
                          child: AppNetworkImage(
                            url: shop.heroImageUrl,
                            width: double.infinity,
                            height: 300,
                            fallback: BarbershopPhotoFallback(shopName: shop.name),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.35, 1.0],
                              colors: [
                                Colors.transparent,
                                AppColors.background.withValues(alpha: 0.94),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: 18,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                                ),
                                child: AppStatusBadge(
                                  label: shop.isOpen ? 'BUKA' : 'TUTUP',
                                  tone: shop.isOpen
                                      ? AppBadgeTone.success
                                      : AppBadgeTone.danger,
                                  showDot: shop.isOpen,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                shop.name,
                                style: AppTypography.display,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${detail.activeBarbersCount} kapster aktif • ${shop.chairsCount} kursi potong',
                                style: AppTypography.helper.copyWith(
                                  color: AppColors.textSecondary,
                                  fontFeatures: AppTypography.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SliverPersistentHeader(
                  pinned: true,
                  delegate: _TabBarDelegate(
                    TabBar(
                      indicatorColor: AppColors.primary,
                      indicatorWeight: 2.5,
                      indicatorSize: TabBarIndicatorSize.tab,
                      labelColor: AppColors.primaryLight,
                      unselectedLabelColor: AppColors.textMuted,
                      dividerColor: AppColors.border,
                      labelStyle: TextStyle(
                        fontFamily: AppTypography.bodyFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedLabelStyle: TextStyle(
                        fontFamily: AppTypography.bodyFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                      tabs: [
                        Tab(text: 'Tentang'),
                        Tab(text: 'Layanan'),
                        Tab(text: 'Album'),
                      ],
                    ),
                  ),
                ),
              ],
              body: TabBarView(
                children: [
                  _AboutTab(
                    shop: shop,
                    todayKey: todayKey,
                    onLaunchUri: (uri) => unawaited(_launchUri(context, ref, uri)),
                  ),
                  _ServicesTab(services: detail.services),
                  _AlbumTab(gallery: detail.gallery),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  const _TabBarDelegate(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return ColoredBox(
      color: context.appBackground,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarDelegate oldDelegate) =>
      oldDelegate.tabBar != tabBar;
}

class _AboutTab extends StatelessWidget {
  const _AboutTab({
    required this.shop,
    required this.todayKey,
    required this.onLaunchUri,
  });

  final Barbershop shop;
  final String todayKey;
  final ValueChanged<Uri> onLaunchUri;

  List<({String label, IconData icon, Uri uri})> _buildSocialActions() {
    final actions = <({String label, IconData icon, Uri uri})>[];
    final seen = <String>{};

    void addIfAllowed(
      String label,
      IconData icon,
      String? rawUrl,
      bool Function(Uri?) validator,
    ) {
      if (rawUrl == null || rawUrl.trim().isEmpty) return;
      final uri = Uri.tryParse(rawUrl.trim());
      if (!validator(uri)) return;
      final normalized = uri.toString();
      if (seen.add(normalized)) {
        actions.add((label: label, icon: icon, uri: uri!));
      }
    }

    final beforeWa = actions.length;
    addIfAllowed(
      'WhatsApp',
      Icons.chat_outlined,
      shop.socialLinks['whatsapp'],
      isAllowedWhatsAppUri,
    );
    if (actions.length == beforeWa && shop.phone.trim().isNotEmpty) {
      final digits = shop.phone.replaceAll(RegExp('[^0-9]'), '');
      if (digits.length >= 8) {
        final waNumber = digits.startsWith('0')
            ? '62${digits.substring(1)}'
            : (digits.startsWith('8') ? '62$digits' : digits);
        addIfAllowed(
          'WhatsApp',
          Icons.chat_outlined,
          'https://wa.me/$waNumber',
          isAllowedWhatsAppUri,
        );
      }
    }

    final beforeIg = actions.length;
    addIfAllowed(
      'Instagram',
      Icons.camera_alt_outlined,
      shop.socialLinks['instagram'],
      isAllowedInstagramUri,
    );
    if (actions.length == beforeIg &&
        shop.instagramHandle != null &&
        shop.instagramHandle!.trim().isNotEmpty) {
      final handle = shop.instagramHandle!.trim().replaceFirst(RegExp('^@+'), '');
      if (RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(handle)) {
        final igUri = Uri.https('instagram.com', '/$handle');
        if (seen.add(igUri.toString())) {
          actions.add(
            (label: 'Instagram', icon: Icons.camera_alt_outlined, uri: igUri),
          );
        }
      }
    }

    for (final entry in shop.socialLinks.entries) {
      if (entry.key == 'whatsapp' || entry.key == 'instagram') continue;
      addIfAllowed(
        entry.key.toUpperCase(),
        Icons.link_rounded,
        entry.value,
        isSafeExternalUri,
      );
    }

    return actions;
  }

  List<String> _effectiveFacilities() {
    if (shop.facilities.isNotEmpty) return shop.facilities;
    return [
      '${shop.chairsCount} Kursi Potong',
      if (shop.washChairsCount > 0) '${shop.washChairsCount} Kursi Keramas',
      if (shop.hasCashierDesk) 'Meja Kasir',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final offDayKey = shop.defaultOffDay?.trim().toLowerCase();
    final socialActions = _buildSocialActions();
    final facilities = _effectiveFacilities();

    return ListView(
      key: const PageStorageKey<String>('detail_about'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        AppCard(
          radius: AppTheme.bannerRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Lokasi', style: AppTypography.cardTitle),
              const SizedBox(height: 8),
              Text(
                shop.address,
                style: AppTypography.body,
              ),
              const SizedBox(height: 8),
              Text(
                '${shop.chairsCount} kursi potong • ${shop.washChairsCount} kursi keramas',
                style: AppTypography.helper.copyWith(
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('detail_maps_button'),
                  onPressed: () => onLaunchUri(shop.buildGoogleMapsUri()),
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: const Text('Buka di Google Maps'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          radius: AppTheme.bannerRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Jam Operasional', style: AppTypography.cardTitle),
              const SizedBox(height: 12),
              for (final day in kIndonesianWeekdays) ...[
                _WeekdayRow(
                  label: day.label,
                  hours: shop.formattedHours,
                  isToday: day.key == todayKey,
                  isRoutineOff: day.key == offDayKey,
                ),
                if (day.key != 'sunday')
                  const Divider(color: AppColors.border, height: 14),
              ],
              if (offDayKey != null && offDayKey.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Hari libur rutin dapat dibuka secara manual oleh pemilik.',
                  style: AppTypography.helper.copyWith(color: AppColors.warning),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          radius: AppTheme.bannerRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Fasilitas', style: AppTypography.cardTitle),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in facilities)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        item,
                        style: AppTypography.helper.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (socialActions.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            radius: AppTheme.bannerRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Sosial Media & Kontak', style: AppTypography.cardTitle),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final action in socialActions)
                      Tooltip(
                        message: action.label,
                        child: InkWell(
                          key: Key('detail_social_${action.label.toLowerCase()}'),
                          onTap: () => onLaunchUri(action.uri),
                          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceElevated,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Icon(
                                  action.icon,
                                  color: AppColors.primary,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 80),
                                child: Text(
                                  action.label,
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _WeekdayRow extends StatelessWidget {
  const _WeekdayRow({
    required this.label,
    required this.hours,
    required this.isToday,
    required this.isRoutineOff,
  });

  final String label;
  final String hours;
  final bool isToday;
  final bool isRoutineOff;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: isToday
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
          : EdgeInsets.zero,
      decoration: isToday
          ? BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppTheme.chipRadius),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  label,
                  style: AppTypography.body.copyWith(
                    color: isToday ? AppColors.primaryLight : AppColors.textPrimary,
                    fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (isToday)
                  const AppStatusBadge(
                    label: 'HARI INI',
                    tone: AppBadgeTone.primary,
                    compact: true,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: isRoutineOff
                ? const AppStatusBadge(
                    label: 'Libur Rutin',
                    tone: AppBadgeTone.warning,
                    compact: true,
                  )
                : Text(
                    hours,
                    textAlign: TextAlign.end,
                    style: AppTypography.monoMetric.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ServicesTab extends StatelessWidget {
  const _ServicesTab({required this.services});

  final List<BarbershopService> services;

  AppBadgeTone _complexityTone(String complexityClass) => switch (complexityClass) {
        'sedang' => AppBadgeTone.warning,
        'rumit' => AppBadgeTone.danger,
        _ => AppBadgeTone.success,
      };

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return const AppEmptyState(
        icon: Icons.content_cut_outlined,
        title: 'Belum Ada Layanan',
        message: 'Katalog layanan barbershop ini belum tersedia.',
      );
    }

    final grouped = <String, List<BarbershopService>>{};
    for (final service in services) {
      grouped.putIfAbsent(service.serviceGroup, () => []).add(service);
    }

    return ListView(
      key: const PageStorageKey<String>('detail_services'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(entry.key, style: AppTypography.sectionTitle),
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entry.value.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: context.appBorder),
                  _ServiceRowItem(
                    service: entry.value[i],
                    complexityTone: _complexityTone(entry.value[i].complexityClass),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _ServiceRowItem extends StatelessWidget {
  const _ServiceRowItem({
    required this.service,
    required this.complexityTone,
  });

  final BarbershopService service;
  final AppBadgeTone complexityTone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                service.name,
                style: AppTypography.cardTitle,
              ),
              Text(
                service.formattedPrice,
                style: AppTypography.monoMetric.copyWith(
                  color: AppColors.primaryLight,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (service.description != null &&
              service.description!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(service.description!, style: AppTypography.helper),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.schedule_rounded,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '~${service.baseDurationMin} mnt',
                    style: AppTypography.monoMetric.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              AppStatusBadge(
                label: service.complexityLabel,
                tone: complexityTone,
                compact: true,
              ),
            ],
          ),
          if (service.barberOverrides.isNotEmpty) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.microRadius),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.08),
                  border: const Border(
                    left: BorderSide(color: AppColors.warning, width: 2.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final override in service.barberOverrides)
                      Text(
                        'Tarif khusus kapster: ${override.barberName} ${formatRupiah(override.price)}',
                        style: AppTypography.helper.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlbumTab extends StatelessWidget {
  const _AlbumTab({required this.gallery});

  final List<GalleryPhoto> gallery;

  Future<void> _openViewer(BuildContext context, GalleryPhoto photo) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: AppColors.background,
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  maxScale: 4,
                  child: AppNetworkImage(
                    url: photo.imageUrl,
                    fit: BoxFit.contain,
                    fallbackIcon: Icons.broken_image_outlined,
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton(
                  key: const Key('album_viewer_close'),
                  tooltip: 'Tutup',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.surfaceElevated,
                    side: const BorderSide(color: AppColors.border),
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              if (photo.caption != null && photo.caption!.isNotEmpty)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 20,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      photo.caption!,
                      style: AppTypography.body,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (gallery.isEmpty) {
      return const AppEmptyState(
        icon: Icons.photo_library_outlined,
        title: 'Belum Ada Foto Album',
        message: 'Galeri hasil potongan barbershop ini akan segera hadir.',
      );
    }

    return GridView.builder(
      key: const PageStorageKey<String>('detail_album'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      itemCount: gallery.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemBuilder: (context, index) {
        final photo = gallery[index];
        return TactileScale(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppNetworkImage(
                    url: photo.imageUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fallbackIcon: Icons.photo_outlined,
                  ),
                  if (photo.caption != null && photo.caption!.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 22, 10, 8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              AppColors.background.withValues(alpha: 0.90),
                            ],
                          ),
                        ),
                        child: Text(
                          photo.caption!,
                          style: AppTypography.helper.copyWith(
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('album_tile_$index'),
                        onTap: () => unawaited(_openViewer(context, photo)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StickyDetailFooter extends StatelessWidget {
  const _StickyDetailFooter({
    required this.shop,
    required this.onBookTap,
  });

  final Barbershop shop;
  final VoidCallback onBookTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appSurface,
        border: Border(top: BorderSide(color: context.appBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shop.name,
                      style: AppTypography.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shop.formattedHours,
                      style: AppTypography.monoMetric.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TactileScale(
                enabled: shop.isOpen,
                enableHaptics: true,
                child: ElevatedButton(
                  key: const Key('detail_book_button'),
                  onPressed: shop.isOpen ? onBookTap : null,
                  child: Text(shop.isOpen ? 'Pesan Sekarang' : 'Tutup'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
