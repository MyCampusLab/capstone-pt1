import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/domain/promo_banner.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/active_ticket_banner.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/barbershop_card.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/promo_carousel.dart';
import 'package:go_router/go_router.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(searchQueryProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final location = ref.read(customerLocationProvider);
      if (!location.hasLocation && !location.isLoading) {
        unawaited(ref.read(customerLocationProvider.notifier).refresh());
      }
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      ref.read(searchQueryProvider.notifier).state = value;
    });
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _searchController.clear();
    ref.read(searchQueryProvider.notifier).state = '';
  }

  Future<void> _onRefresh() async {
    ref
      ..invalidate(barbershopsProvider)
      ..invalidate(promoBannersProvider);
    await Future.wait([
      ref.read(barbershopsProvider.future).catchError((_) => const <Barbershop>[]),
      ref.read(promoBannersProvider.future).catchError((_) => const <PromoBanner>[]),
      ref.read(favoriteTenantIdsProvider.notifier).load(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(customerLocationProvider);
    final unreadCount = ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final activeTicket = ref.watch(activeTicketProvider).valueOrNull;
    final promoAsync = ref.watch(promoBannersProvider);
    final shopsAsync = ref.watch(filteredBarbershopsProvider);
    final query = ref.watch(searchQueryProvider).trim();
    final favorites = ref.watch(favoriteTenantIdsProvider).valueOrNull ?? const <String>{};
    final now = ref.watch(clockNowProvider)();

    final isSearching = query.isNotEmpty;
    final loadedShopsCount = shopsAsync.valueOrNull?.length ?? 0;
    final controlButtonStyle = IconButton.styleFrom(
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
      minimumSize: const Size(48, 48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.primary,
          backgroundColor: AppColors.surfaceElevated,
          onRefresh: _onRefresh,
          child: ListView(
            key: const Key('home_list_view'),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              // 1. Brand mark + GPS location header + controls
              StaggeredReveal(
                child: Row(
                  children: [
                  const BrandLogoMark.customer(size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () => unawaited(
                        ref.read(customerLocationProvider.notifier).refresh(),
                      ),
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.location_on_rounded,
                                    color: AppColors.primary,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      'Lokasi Saya',
                                      style: AppTypography.microBadge.copyWith(
                                        color: AppColors.textMuted,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                location.label,
                                style: AppTypography.cardTitle.copyWith(fontSize: 14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const Key('home_refresh_location_btn'),
                    tooltip: 'Perbarui lokasi',
                    onPressed: location.isLoading
                        ? null
                        : () => unawaited(
                              ref.read(customerLocationProvider.notifier).refresh(),
                            ),
                    style: controlButtonStyle,
                    icon: location.isLoading
                        ? const AppLoadingIndicator(size: 18)
                        : const Icon(Icons.my_location_rounded, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        key: const Key('home_notifications_btn'),
                        tooltip: unreadCount > 0
                            ? 'Notifikasi, $unreadCount belum dibaca'
                            : 'Notifikasi',
                        onPressed: () => unawaited(context.push(AppRoutes.notifications)),
                        style: controlButtonStyle,
                        icon: const Icon(Icons.notifications_outlined, size: 22),
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          top: -3,
                          right: -3,
                          child: IgnorePointer(
                            child: ExcludeSemantics(
                              child: Container(
                                key: const Key('home_notif_badge'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                constraints: const BoxConstraints(minWidth: 20),
                                decoration: BoxDecoration(
                                  color: AppColors.dangerSolid,
                                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                                  border: Border.all(
                                    color: AppColors.background,
                                    width: 1.5,
                                  ),
                                ),
                                child: Text(
                                  unreadCount > 9 ? '9+' : '$unreadCount',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.microBadge.copyWith(
                                    color: AppColors.textPrimary,
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Search bar (100ms debounce)
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) => TextField(
                  key: const Key('home_search_field'),
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Cari Barbershop atau Layanan',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: value.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 3. Live perforated active ticket stub (Realtime)
              if (activeTicket != null) ...[
                StaggeredReveal(
                  index: 1,
                  child: ActiveTicketBanner(
                    ticket: activeTicket,
                    now: now,
                    onTap: () => unawaited(
                      context.push(
                        AppRoutes.bookingDetailPath(
                          activeTicket.id,
                          focusQr: activeTicket.canShowQrCheckIn,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // 4. Promo carousel & editorial display header (replaced when searching)
              if (!isSearching) ...[
                promoAsync.when(
                  data: (banners) {
                    if (banners.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: PromoCarousel(
                        banners: banners,
                        onTapBanner: (banner) {
                          final tid = banner.tenantId;
                          if (tid != null && tid.isNotEmpty) {
                            unawaited(
                              context.push(AppRoutes.barbershopDetailPath(tid)),
                            );
                          }
                        },
                      ),
                    );
                  },
                  loading: () => const Padding(
                    padding: EdgeInsets.only(bottom: 24),
                    child: AppShimmerBox(
                      width: double.infinity,
                      height: 160,
                      borderRadius: BorderRadius.all(Radius.circular(AppTheme.cardRadius)),
                    ),
                  ),
                  error: (_, __) => const SizedBox.shrink(),
                ),
                StaggeredReveal(
                  index: 2,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Barbershop\ndi dekatmu',
                            style: AppTypography.display.copyWith(height: 1.12),
                          ),
                        ),
                      ),
                      if (loadedShopsCount > 0) ...[
                        const SizedBox(width: 12),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '$loadedShopsCount lokasi',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.microBadge.copyWith(
                              color: AppColors.primaryLight,
                              fontFeatures: AppTypography.tabular,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, thickness: 1, color: AppColors.border),
                const SizedBox(height: 16),
              ] else ...[
                shopsAsync.maybeWhen(
                  data: (shops) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Ditemukan ${shops.length} hasil',
                      style: AppTypography.sectionTitle,
                    ),
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],

              // 5. Barbershop feed
              shopsAsync.when(
                loading: () => const Column(
                  children: [
                    BarbershopCardSkeleton(),
                    SizedBox(height: 16),
                    BarbershopCardSkeleton(),
                  ],
                ),
                error: (_, __) => AppErrorView(
                  title: 'Gagal memuat barbershop',
                  message: 'Periksa koneksi internet Anda lalu coba lagi.',
                  onRetry: () => ref.invalidate(barbershopsProvider),
                ),
                data: (shops) {
                  if (shops.isEmpty) {
                    return AppEmptyState(
                      icon: isSearching
                          ? Icons.search_off_rounded
                          : Icons.storefront_outlined,
                      title: isSearching
                          ? 'Hasil Tidak Ditemukan'
                          : 'Belum Ada Barbershop Aktif',
                      message: isSearching
                          ? 'Tidak ditemukan hasil untuk "$query".'
                          : 'Daftar mitra barbershop akan muncul di sini saat tersedia.',
                      actionLabel: isSearching ? 'Hapus Pencarian' : 'Muat Ulang',
                      onAction: isSearching
                          ? _clearSearch
                          : () => ref.invalidate(barbershopsProvider),
                    );
                  }
                  return Column(
                    children: [
                      for (var i = 0; i < shops.length; i++) ...[
                        if (i > 0) const SizedBox(height: 16),
                        BarbershopCard(
                          key: Key('barbershop_card_${shops[i].slug}'),
                          shop: shops[i],
                          distanceKm: shops[i].distanceKmFrom(
                            location.latitude,
                            location.longitude,
                          ),
                          isFavorite: favorites.contains(shops[i].id),
                          onTap: () => unawaited(
                            context.push(AppRoutes.barbershopDetailPath(shops[i].id)),
                          ),
                          onBookTap: () => unawaited(
                            context.push(AppRoutes.bookingCreatePath(shops[i].id)),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
