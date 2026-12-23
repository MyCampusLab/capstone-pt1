import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_store/domain/partner_store_models.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/providers/partner_store_providers.dart';
import 'package:geges_smartbarber/features/partner_store/presentation/widgets/gallery_editor_sheets.dart';

class BarbershopGalleryScreen extends ConsumerStatefulWidget {
  const BarbershopGalleryScreen({super.key});

  @override
  ConsumerState<BarbershopGalleryScreen> createState() => _BarbershopGalleryScreenState();
}

class _BarbershopGalleryScreenState extends ConsumerState<BarbershopGalleryScreen> {
  bool _isSheetOpen = false;

  Future<void> _runWithSheetGuard(Future<void> Function() action) async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    try {
      await action();
    } finally {
      _isSheetOpen = false;
    }
  }

  Future<void> _confirmDelete(PartnerGalleryPhotoItem photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppModalDialog(
        title: 'Hapus Foto Galeri?',
        content: const Text(
          'Foto akan dihapus dari halaman pelanggan dan penyimpanan toko.',
          style: AppTypography.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            key: const Key('bg_confirm_delete_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerSolid,
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref.read(partnerStoreActionProvider.notifier).deleteGalleryPhoto(photo);
  }

  @override
  Widget build(BuildContext context) {
    final boardAsync = ref.watch(partnerGalleryBoardProvider);
    final actionState = ref.watch(partnerStoreActionProvider);
    final tenantId = ref.watch(authUserProvider.select((v) => v.valueOrNull?.tenantId));

    ref.listen<PartnerStoreActionState>(partnerStoreActionProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        if (!_isSheetOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid));
        }
        ref.read(partnerStoreActionProvider.notifier).clearMessages();
        return;
      }
      final info = next.infoMessage;
      if (info != null && info != previous?.infoMessage) {
        if (!_isSheetOpen) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(info), backgroundColor: context.appSurfaceElevated),
            );
        }
        ref.read(partnerStoreActionProvider.notifier).clearMessages();
      }
    });

    final board = boardAsync.hasError ? null : boardAsync.valueOrNull;
    final isConnected = board?.isRealtimeConnected ?? false;
    final canAdd = (board?.tenantIsActive ?? false) &&
        (board?.canAddMore ?? false) &&
        tenantId != null &&
        !actionState.isAnyBusy;

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        title: const Text('Galeri Album'),
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: AppStatusBadge(
                  key: const Key('bg_live_pill'),
                  label: isConnected ? 'LIVE' : 'TERJEDA',
                  tone: isConnected ? AppBadgeTone.success : AppBadgeTone.warning,
                  showDot: true,
                  compact: true,
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: board != null && board.tenantIsActive && tenantId != null
          ? FloatingActionButton.extended(
              key: const Key('bg_add_photo_btn'),
              backgroundColor: canAdd ? AppColors.primary : context.appSurfaceElevated,
              foregroundColor: canAdd ? context.appOnAccent : AppColors.textMuted,
              onPressed: canAdd
                  ? () => unawaited(
                        _runWithSheetGuard(
                          () => showAddGalleryPhotoSheet(
                            context,
                            tenantId: tenantId,
                            suggestedSortOrder: board.nextSuggestedSortOrder,
                          ),
                        ),
                      )
                  : null,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(board.canAddMore ? 'Tambah Foto' : 'Kuota Penuh'),
            )
          : null,
      body: SafeArea(
        child: boardAsync.when(
          loading: () => const AppListCardSkeleton(),
          error: (error, _) {
            final failure = PartnerStoreFailure.fromError(error);
            return AppErrorView(
              title: 'Gagal Memuat Galeri',
              message: failure.message,
              retryLabel: failure.isAuthBlocked ? 'Keluar' : 'Coba Lagi',
              onRetry: () {
                if (failure.isAuthBlocked) {
                  unawaited(ref.read(authActionProvider.notifier).signOut());
                  return;
                }
                ref.invalidate(partnerGalleryBoardProvider);
              },
            );
          },
          data: (liveBoard) {
            final canMutate = liveBoard.tenantIsActive && !actionState.isAnyBusy;
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(partnerGalleryBoardProvider);
                await ref.read(partnerGalleryBoardProvider.future).catchError((_) => liveBoard);
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!liveBoard.tenantIsActive) ...[
                            Container(
                              key: const Key('bg_inactive_tenant_banner'),
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: AppColors.danger.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                                border: Border.all(
                                  color: AppColors.danger.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Text(
                                'Toko sedang dinonaktifkan oleh Super Admin. Perubahan galeri dikunci sementara.',
                                style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                          AppCard(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${liveBoard.photos.length} / ${liveBoard.maxPhotos} foto tersimpan · Kompresi otomatis ke Storage',
                                    style: AppTypography.helper.copyWith(
                                      color: AppColors.textSecondary,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (liveBoard.photos.isEmpty)
                    const SliverPadding(
                      padding: EdgeInsets.fromLTRB(24, 32, 24, 96),
                      sliver: SliverToBoxAdapter(
                        child: AppEmptyState(
                          icon: Icons.photo_library_outlined,
                          title: 'Belum Ada Foto Galeri',
                          message: 'Unggah foto hasil potongan atau suasana toko agar pelanggan lebih yakin.',
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                      sliver: SliverGrid(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.72,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final photo = liveBoard.photos[index];
                            return _GalleryGridTile(
                              photo: photo,
                              canMutate: canMutate,
                              isDeleting: actionState.isBusyFor('gallery_delete_${photo.id}'),
                              onTap: () => unawaited(
                                showGalleryPhotoZoomDialog(context, photo: photo),
                              ),
                              onEdit: () => unawaited(
                                _runWithSheetGuard(
                                  () => showEditGalleryPhotoSheet(context, photo: photo),
                                ),
                              ),
                              onDelete: () => unawaited(
                                _runWithSheetGuard(() => _confirmDelete(photo)),
                              ),
                            );
                          },
                          childCount: liveBoard.photos.length,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GalleryGridTile extends StatelessWidget {
  const _GalleryGridTile({
    required this.photo,
    required this.canMutate,
    required this.isDeleting,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final PartnerGalleryPhotoItem photo;
  final bool canMutate;
  final bool isDeleting;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
        key: Key('bg_tile_${photo.id}'),
        decoration: BoxDecoration(
          color: context.appSurface,
          borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
          border: Border.all(color: context.appBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppNetworkImage(
                    url: photo.imageUrl,
                    fallbackIcon: Icons.broken_image_outlined,
                  ),
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('bg_zoom_tap_${photo.id}'),
                        onTap: onTap,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: IgnorePointer(
                      child: AppStatusBadge(
                        label: '#${photo.sortOrder}',
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
              child: Text(
                photo.caption ?? 'Tanpa keterangan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  key: Key('bg_edit_btn_${photo.id}'),
                  tooltip: 'Edit foto',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: canMutate ? onEdit : null,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  key: Key('bg_delete_btn_${photo.id}'),
                  tooltip: 'Hapus foto',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: canMutate && !isDeleting ? onDelete : null,
                  icon: isDeleting
                      ? const AppLoadingIndicator.button(size: 16)
                      : const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.dangerText,
                        ),
                ),
              ],
            ),
          ],
        ),
      );
}
