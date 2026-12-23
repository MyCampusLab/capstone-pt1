import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';

/// Non-blocking top banner per ADR-005 so open tickets remain visible offline.
class OfflineStatusBanner extends StatelessWidget {
  const OfflineStatusBanner({
    required this.isOffline,
    required this.child,
    super.key,
    this.message = 'Offline — Status antrean dijeda',
  });

  final bool isOffline;
  final Widget child;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (isOffline)
          Material(
            color: AppColors.primary,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 16,
                      color: context.appOnAccent,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        message,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.helper.copyWith(
                          color: context.appOnAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: isOffline,
            child: child,
          ),
        ),
      ],
    );
  }
}
