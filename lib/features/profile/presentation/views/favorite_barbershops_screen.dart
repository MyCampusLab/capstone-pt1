import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/customer/presentation/widgets/barbershop_card.dart';
import 'package:go_router/go_router.dart';

class FavoriteBarbershopsScreen extends ConsumerWidget {
  const FavoriteBarbershopsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shopsAsync = ref.watch(barbershopsProvider);
    final favsAsync = ref.watch(favoriteTenantIdsProvider);
    final location = ref.watch(customerLocationProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Barbershop Favorit')),
      body: SafeArea(
        child: favsAsync.hasError
            ? AppErrorView(
                title: 'Gagal Memuat Favorit',
                message: 'Periksa koneksi internetmu lalu coba lagi.',
                onRetry: () {
                  ref.invalidate(barbershopsProvider);
                  unawaited(ref.read(favoriteTenantIdsProvider.notifier).load());
                },
              )
            : shopsAsync.when(
                loading: () => ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  children: const [
                    BarbershopCardSkeleton(),
                    SizedBox(height: 14),
                    BarbershopCardSkeleton(),
                  ],
                ),
                error: (_, __) => AppErrorView(
                  title: 'Gagal Memuat Favorit',
                  message: 'Periksa koneksi internetmu lalu coba lagi.',
                  onRetry: () {
                    ref.invalidate(barbershopsProvider);
                    unawaited(ref.read(favoriteTenantIdsProvider.notifier).load());
                  },
                ),
                data: (shops) {
                  if (favsAsync.isLoading && !favsAsync.hasValue) {
                    return ListView(
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: const [
                        BarbershopCardSkeleton(),
                        SizedBox(height: 14),
                        BarbershopCardSkeleton(),
                      ],
                    );
                  }
                  final favoriteIds = favsAsync.valueOrNull ?? const <String>{};
                  final favorites = shops
                      .where((shop) => favoriteIds.contains(shop.id))
                      .toList(growable: false);
            return RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.surfaceElevated,
              onRefresh: () async {
                ref.invalidate(barbershopsProvider);
                await Future.wait([
                  ref.read(barbershopsProvider.future).catchError((_) => const <Barbershop>[]),
                  ref.read(favoriteTenantIdsProvider.notifier).load(),
                ]);
              },
              child: favorites.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(20),
                      children: [
                        const SizedBox(height: 36),
                        AppEmptyState(
                          icon: Icons.favorite_outline_rounded,
                          title: 'Belum Ada Favorit',
                          message:
                              'Ketuk ikon hati di halaman detail barbershop agar mudah ditemukan kembali di sini.',
                          actionLabel: 'Jelajahi Barbershop',
                          onAction: () => context.go(AppRoutes.home),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      itemCount: favorites.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (_, index) {
                        final shop = favorites[index];
                        final distance = location.hasLocation
                            ? shop.distanceKmFrom(location.latitude, location.longitude)
                            : null;
                        return BarbershopCard(
                          shop: shop,
                          isFavorite: true,
                          distanceKm: distance,
                          onTap: () => unawaited(
                            context.push(AppRoutes.barbershopDetailPath(shop.id)),
                          ),
                          onBookTap: shop.isOpen
                              ? () => unawaited(
                                    context.push(AppRoutes.bookingCreatePath(shop.id)),
                                  )
                              : null,
                        );
                      },
                    ),
            );
          },
        ),
      ),
    );
  }
}
