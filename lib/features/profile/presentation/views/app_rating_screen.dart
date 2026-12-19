import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';

const Color _errorSnackBg = Color(0xFFB91C1C);

class AppRatingScreen extends ConsumerStatefulWidget {
  const AppRatingScreen({super.key});

  @override
  ConsumerState<AppRatingScreen> createState() => _AppRatingScreenState();
}

class _AppRatingScreenState extends ConsumerState<AppRatingScreen> {
  final TextEditingController _feedbackController = TextEditingController();
  int _stars = 0;
  bool _submitted = false;

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ok = await ref.read(profileActionProvider.notifier).submitRating(
          stars: _stars,
          feedback: _feedbackController.text,
        );
    if (ok && mounted) {
      setState(() => _submitted = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actionState = ref.watch(profileActionProvider);

    ref.listen<ProfileActionState>(profileActionProvider, (previous, next) {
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

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Rating Aplikasi')),
      body: SafeArea(
        child: _submitted
            ? AppEmptyState(
                icon: Icons.verified_rounded,
                iconColor: AppColors.success,
                title: 'Terima Kasih!',
                message:
                    'Penilaian $_stars/5 bintang dan masukan Anda sudah tercatat untuk pengembangan Geges SmartBarber.',
                actionLabel: 'Kirim Ulasan Lain',
                onAction: () => setState(() {
                  _submitted = false;
                  _stars = 0;
                  _feedbackController.clear();
                }),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  AppCard(
                    highlighted: true,
                    child: Column(
                      children: [
                        const Text(
                          'Seberapa nyaman pengalaman Anda?',
                          textAlign: TextAlign.center,
                          style: AppTypography.sectionTitle,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Ketuk bintang di bawah untuk memberi penilaian aplikasi.',
                          textAlign: TextAlign.center,
                          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 2,
                          children: [
                            for (var star = 1; star <= 5; star++)
                              IconButton(
                                key: Key('app_rating_star_$star'),
                                tooltip: '$star bintang',
                                iconSize: 40,
                                onPressed: () => setState(() => _stars = star),
                                icon: Icon(
                                  star <= _stars ? Icons.star_rounded : Icons.star_outline_rounded,
                                  color: star <= _stars ? AppColors.primary : AppColors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('app_rating_feedback_field'),
                    controller: _feedbackController,
                    maxLines: 4,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Masukan / Saran (Opsional)',
                      hintText: 'Tulis hal yang Anda sukai atau perlu diperbaiki...',
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const Key('app_rating_submit_btn'),
                      onPressed: actionState.isSaving ? null : () => unawaited(_submit()),
                      child: Text(actionState.isSaving ? 'Mengirim...' : 'Kirim Rating'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
