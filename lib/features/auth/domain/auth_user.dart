import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

@immutable
class AuthUser {
  const AuthUser({
    required this.id,
    required this.fullName,
    required this.role,
    required this.isSuspended,
    this.email,
    this.phone,
    this.avatarUrl,
    this.tenantId,
    this.preferredLocale = 'id',
  });

  /// Constructs an [AuthUser] reading authorization claims strictly from
  /// [profileRow] (`public.profiles`) or `user.appMetadata`.
  /// Never reads `role`, `tenant_id`, or `is_suspended` from `user.userMetadata`.
  factory AuthUser.fromSupabase({
    required User user,
    Map<String, dynamic>? profileRow,
  }) {
    final appMeta = user.appMetadata;
    final userMeta = user.userMetadata;

    final rawRole = (profileRow?['role'] as String?) ?? (appMeta['role'] as String?);
    final rawTenantId =
        (profileRow?['tenant_id'] as String?) ?? (appMeta['tenant_id'] as String?);
    final suspended =
        (profileRow?['is_suspended'] == true) || (appMeta['is_suspended'] == true);

    final profileName = (profileRow?['full_name'] as String?)?.trim();
    final metaName = (userMeta?['full_name'] as String?)?.trim();
    final emailLocal = user.email?.split('@').first.trim();
    final resolvedName = _firstNonEmpty([
      profileName,
      metaName,
      emailLocal,
      'Pelanggan',
    ]);

    final locale = (profileRow?['preferred_locale'] as String?)?.trim();

    return AuthUser(
      id: user.id,
      email: user.email,
      fullName: resolvedName,
      phone: (profileRow?['phone'] as String?)?.trim(),
      avatarUrl: (profileRow?['avatar_url'] as String?)?.trim(),
      role: UserRole.fromClaim(rawRole),
      tenantId: (rawTenantId != null && rawTenantId.trim().isNotEmpty)
          ? rawTenantId.trim()
          : null,
      isSuspended: suspended,
      preferredLocale: (locale == 'en' || locale == 'id') ? locale! : 'id',
    );
  }

  final String id;
  final String? email;
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final UserRole role;
  final String? tenantId;
  final bool isSuspended;
  final String preferredLocale;

  static String _firstNonEmpty(List<String?> candidates) {
    for (final value in candidates) {
      if (value != null && value.isNotEmpty) return value;
    }
    return 'Pelanggan';
  }
}
