import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';
import 'package:go_router/go_router.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  bool _initialized = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _hydrateFieldsIfNeeded() {
    if (_initialized) return;
    final profileAsync = ref.read(customerProfileProvider);
    if (profileAsync.hasValue) {
      final profile = profileAsync.valueOrNull;
      final authUser = ref.read(authUserProvider).valueOrNull;
      _nameController.text = profile?.fullName ?? authUser?.fullName ?? '';
      _phoneController.text = profile?.phone ?? authUser?.phone ?? '';
      _initialized = true;
    } else if (_nameController.text.isEmpty && _phoneController.text.isEmpty) {
      final authUser = ref.read(authUserProvider).valueOrNull;
      if (authUser != null) {
        _nameController.text = authUser.fullName;
        _phoneController.text = authUser.phone ?? '';
      }
    }
  }

  Future<void> _openAvatarPicker() async {
    final chosen = await showAppBottomSheet<ProofImageSource>(
      context: context,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Ubah Foto Profil', style: AppTypography.sectionTitle),
            const SizedBox(height: 14),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(Icons.photo_camera_rounded, color: AppColors.primary),
              title: const Text('Ambil dari Kamera', style: AppTypography.cardTitle),
              onTap: () => Navigator.of(sheetContext).pop(ProofImageSource.camera),
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
              title: const Text('Pilih dari Galeri', style: AppTypography.cardTitle),
              onTap: () => Navigator.of(sheetContext).pop(ProofImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await ref.read(profileActionProvider.notifier).pickAvatar(chosen);
  }

  Future<void> _save() async {
    final ok = await ref.read(profileActionProvider.notifier).saveProfile(
          fullName: _nameController.text,
          phone: _phoneController.text,
        );
    if (ok && mounted && context.canPop()) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(customerProfileProvider);
    final authUser = ref.watch(authUserProvider).valueOrNull;
    final actionState = ref.watch(profileActionProvider);

    ref.listen<ProfileActionState>(profileActionProvider, (previous, next) {
      final msg = next.feedbackMessage;
      if (msg != null && msg != previous?.feedbackMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
        ref.read(profileActionProvider.notifier).clearMessages();
      }
      final err = next.errorMessage;
      if (err != null && err != previous?.errorMessage) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(err), backgroundColor: _errorSnackBg),
          );
        ref.read(profileActionProvider.notifier).clearMessages();
      }
    });

    final profile = profileAsync.valueOrNull;
    if (profile != null || authUser != null) {
      _hydrateFieldsIfNeeded();
    }
    final email = profile?.email ?? authUser?.email ?? '-';
    final avatarUrl = profile?.avatarUrl ?? authUser?.avatarUrl;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Edit Profil')),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('edit_profile_save_btn'),
              onPressed: actionState.isSaving ? null : () => unawaited(_save()),
              icon: actionState.isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 20),
              label: Text(actionState.isSaving ? 'Menyimpan...' : 'Simpan Perubahan'),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: Semantics(
                button: true,
                label: 'Ubah foto profil',
                child: InkWell(
                  key: const Key('edit_profile_avatar_btn'),
                  customBorder: const CircleBorder(),
                  onTap: actionState.isPickingAvatar || actionState.isSaving
                      ? null
                      : () => unawaited(_openAvatarPicker()),
                  child: Stack(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 140,
                          height: 140,
                          child: actionState.pickedAvatar != null
                              ? Image.memory(
                                  actionState.pickedAvatar!.bytes,
                                  width: 140,
                                  height: 140,
                                  fit: BoxFit.cover,
                                )
                              : AppNetworkImage(
                                  url: avatarUrl,
                                  width: 140,
                                  height: 140,
                                  fallbackIcon: Icons.person_rounded,
                                ),
                        ),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.background, width: 3),
                          ),
                          child: const Icon(
                            Icons.camera_alt_rounded,
                            color: AppColors.background,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ketuk foto untuk mengganti avatar (dikompres otomatis)',
              textAlign: TextAlign.center,
              style: AppTypography.helper,
            ),
            const SizedBox(height: 24),
            TextField(
              key: const Key('edit_profile_name_field'),
              controller: _nameController,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Nama Lengkap',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('edit_profile_phone_field'),
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: 'Nomor Telepon / WhatsApp',
                hintText: '08xxxxxxxxxx',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Email (Tidak dapat diubah)',
                prefixIcon: Icon(Icons.email_outlined),
              ),
              child: Text(
                email,
                style: AppTypography.body.copyWith(color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
