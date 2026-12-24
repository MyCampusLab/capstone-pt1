import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/widgets/app_status_badge.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}

String _parseString(Object? raw, {String fallback = ''}) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

String? _parseNullableString(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is DateTime) return raw.toUtc();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toUtc();
  }
  return null;
}

@immutable
class PartnerNextSchedule {
  const PartnerNextSchedule({
    required this.reservationId,
    required this.ticketNumber,
    required this.customerName,
    required this.status,
    required this.estimatedDuration,
    required this.isSmartDispatch,
    this.estimatedStartTime,
    this.barberName,
    this.chairNumber,
    this.serviceName,
    this.arrivedAt,
  });

  factory PartnerNextSchedule.fromMap(Map<String, dynamic> map) => PartnerNextSchedule(
        reservationId: _parseString(map['reservation_id']),
        ticketNumber: _parseString(map['ticket_number'], fallback: '-'),
        customerName: _parseString(map['customer_name'], fallback: 'Tamu'),
        status: _parseString(map['status'], fallback: 'checked_in'),
        estimatedStartTime: _parseDateTime(map['estimated_start_time']),
        estimatedDuration: _parseInt(map['estimated_duration']),
        barberName: _parseNullableString(map['barber_name']),
        chairNumber: map['chair_number'] == null ? null : _parseInt(map['chair_number']),
        serviceName: _parseNullableString(map['service_name']),
        arrivedAt: _parseDateTime(map['arrived_at']),
        isSmartDispatch: map['is_smart_dispatch'] == true,
      );

  final String reservationId;
  final String ticketNumber;
  final String customerName;
  final String status;
  final DateTime? estimatedStartTime;
  final int estimatedDuration;
  final String? barberName;
  final int? chairNumber;
  final String? serviceName;
  final DateTime? arrivedAt;
  final bool isSmartDispatch;

  String get statusLabel => switch (status) {
        'checked_in' => 'Siap Dicukur',
        'in_service' => 'Sedang Dicukur',
        'on_hold' => 'Ditunda',
        _ => 'Terjadwal',
      };

  AppBadgeTone get statusTone => switch (status) {
        'checked_in' => AppBadgeTone.primary,
        'in_service' => AppBadgeTone.success,
        'on_hold' => AppBadgeTone.warning,
        _ => AppBadgeTone.neutral,
      };

  String get formattedStartTimeWib {
    final start = estimatedStartTime;
    if (start == null) return '--:--';
    final wib = start.toUtc().add(const Duration(hours: 7));
    final hh = wib.hour.toString().padLeft(2, '0');
    final mm = wib.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

@immutable
class PartnerSetupChecklist {
  const PartnerSetupChecklist({
    required this.activeServicesCount,
    required this.activeBarbersCount,
    required this.hasQrisConfigured,
    required this.hasAnyBooking,
  });

  factory PartnerSetupChecklist.fromMap(Map<String, dynamic> map) =>
      PartnerSetupChecklist(
        activeServicesCount: _parseInt(map['active_services_count']),
        activeBarbersCount: _parseInt(map['active_barbers_count']),
        hasQrisConfigured: map['has_qris_configured'] == true,
        hasAnyBooking: map['has_any_booking'] == true,
      );

  final int activeServicesCount;
  final int activeBarbersCount;
  final bool hasQrisConfigured;
  final bool hasAnyBooking;

  bool get hasServices => activeServicesCount > 0;
  bool get hasBarbers => activeBarbersCount > 0;

  // Step 1 ("Akun disetujui & toko aktif") starts complete per Endowed Progress.
  int get completedSteps =>
      1 +
      (hasServices ? 1 : 0) +
      (hasBarbers ? 1 : 0) +
      (hasQrisConfigured ? 1 : 0) +
      (hasAnyBooking ? 1 : 0);

  bool get isAllComplete => completedSteps >= 5;
}

@immutable
class PartnerSubscriptionInfo {
  const PartnerSubscriptionInfo({
    required this.tier,
    required this.status,
    required this.maxActiveBarbers,
    required this.activeBarbersCount,
    this.expiresAt,
    this.gracePeriodEndsAt,
  });

  factory PartnerSubscriptionInfo.fromMap(Map<String, dynamic> map) =>
      PartnerSubscriptionInfo(
        tier: _parseString(map['tier'], fallback: 'trial_pilot'),
        status: _parseString(map['status'], fallback: 'trial'),
        maxActiveBarbers: _parseInt(map['max_active_barbers']),
        activeBarbersCount: _parseInt(map['active_barbers_count']),
        expiresAt: _parseDateTime(map['expires_at']),
        gracePeriodEndsAt: _parseDateTime(map['grace_period_ends_at']),
      );

  final String tier;
  final String status;
  final int maxActiveBarbers;
  final int activeBarbersCount;
  final DateTime? expiresAt;
  final DateTime? gracePeriodEndsAt;

  bool get isGracePeriod => status == 'grace_period';
  bool get isSuspendedReadOnly => status == 'suspended_readonly';

  String get tierLabel => switch (tier) {
        'starter' => 'Starter',
        'pro' => 'Pro',
        'enterprise' => 'Ekspansi',
        _ => 'Trial Pilot',
      };

  String get statusLabel => switch (status) {
        'active' => 'Aktif',
        'grace_period' => 'Masa Tenggang',
        'suspended_readonly' => 'Baca Saja',
        _ => 'Uji Coba',
      };

  int get monthlyEstimateIdr => switch (tier) {
        'starter' || 'trial_pilot' => 0,
        'enterprise' => 199000,
        _ => (activeBarbersCount < 2 ? 2 : activeBarbersCount) * 25000,
      };
}

@immutable
class PartnerDashboardSummary {
  const PartnerDashboardSummary({
    required this.tenantId,
    required this.tenantName,
    required this.tenantSlug,
    required this.isOpen,
    required this.isActive,
    required this.openTime,
    required this.closeTime,
    required this.todayWib,
    required this.verificationToday,
    required this.scheduledToday,
    required this.activeToday,
    required this.unpaidToday,
    required this.completedToday,
    required this.cancelledToday,
    required this.proofSubmittedTotal,
    required this.unmatchedPaymentsCount,
    required this.pendingVerificationBadge,
    required this.liveQueueBadge,
    required this.pendingRefundsBadge,
    this.defaultOffDay,
    this.nextSchedule,
    this.setupChecklist,
    this.subscription,
    this.isRealtimeConnected = true,
  });

  factory PartnerDashboardSummary.fromMap(
    Map<String, dynamic> map, {
    bool isRealtimeConnected = true,
  }) {
    final rawNext = map['next_schedule'];
    final nextSchedule = rawNext is Map<String, dynamic>
        ? PartnerNextSchedule.fromMap(rawNext)
        : rawNext is Map
            ? PartnerNextSchedule.fromMap(Map<String, dynamic>.from(rawNext))
            : null;
    final rawChecklist = map['setup_checklist'];
    final setupChecklist = rawChecklist is Map<String, dynamic>
        ? PartnerSetupChecklist.fromMap(rawChecklist)
        : rawChecklist is Map
            ? PartnerSetupChecklist.fromMap(Map<String, dynamic>.from(rawChecklist))
            : null;
    final rawSub = map['subscription'];
    final subscription = rawSub is Map<String, dynamic>
        ? PartnerSubscriptionInfo.fromMap(rawSub)
        : rawSub is Map
            ? PartnerSubscriptionInfo.fromMap(Map<String, dynamic>.from(rawSub))
            : null;

    return PartnerDashboardSummary(
      tenantId: _parseString(map['tenant_id']),
      tenantName: _parseString(map['tenant_name'], fallback: 'Mitra Barbershop'),
      tenantSlug: _parseString(map['tenant_slug']),
      isOpen: map['is_open'] == true,
      // Fail-closed: missing or non-true is_active keeps the operational toggle disabled.
      isActive: map['is_active'] == true,
      openTime: _parseString(map['open_time'], fallback: '09:00'),
      closeTime: _parseString(map['close_time'], fallback: '21:00'),
      defaultOffDay: _parseNullableString(map['default_off_day']),
      todayWib: _parseString(map['today_wib']),
      verificationToday: _parseInt(map['verification_today']),
      scheduledToday: _parseInt(map['scheduled_today']),
      activeToday: _parseInt(map['active_today']),
      unpaidToday: _parseInt(map['unpaid_today']),
      completedToday: _parseInt(map['completed_today']),
      cancelledToday: _parseInt(map['cancelled_today']),
      proofSubmittedTotal: _parseInt(map['proof_submitted_total']),
      unmatchedPaymentsCount: _parseInt(map['unmatched_payments_count']),
      pendingVerificationBadge: _parseInt(map['pending_verification_badge']),
      liveQueueBadge: _parseInt(map['live_queue_badge']),
      pendingRefundsBadge: _parseInt(map['pending_refunds_badge']),
      nextSchedule: nextSchedule,
      setupChecklist: setupChecklist,
      subscription: subscription,
      isRealtimeConnected: isRealtimeConnected,
    );
  }

  final String tenantId;
  final String tenantName;
  final String tenantSlug;
  final bool isOpen;
  final bool isActive;
  final String openTime;
  final String closeTime;
  final String? defaultOffDay;
  final String todayWib;
  final int verificationToday;
  final int scheduledToday;
  final int activeToday;
  final int unpaidToday;
  final int completedToday;
  final int cancelledToday;
  final int proofSubmittedTotal;
  final int unmatchedPaymentsCount;
  final int pendingVerificationBadge;
  final int liveQueueBadge;
  final int pendingRefundsBadge;
  final PartnerNextSchedule? nextSchedule;
  final PartnerSetupChecklist? setupChecklist;
  final PartnerSubscriptionInfo? subscription;
  final bool isRealtimeConnected;

  PartnerDashboardSummary copyWith({
    bool? isOpen,
    bool? isRealtimeConnected,
  }) =>
      PartnerDashboardSummary(
        tenantId: tenantId,
        tenantName: tenantName,
        tenantSlug: tenantSlug,
        isOpen: isOpen ?? this.isOpen,
        isActive: isActive,
        openTime: openTime,
        closeTime: closeTime,
        defaultOffDay: defaultOffDay,
        todayWib: todayWib,
        verificationToday: verificationToday,
        scheduledToday: scheduledToday,
        activeToday: activeToday,
        unpaidToday: unpaidToday,
        completedToday: completedToday,
        cancelledToday: cancelledToday,
        proofSubmittedTotal: proofSubmittedTotal,
        unmatchedPaymentsCount: unmatchedPaymentsCount,
        pendingVerificationBadge: pendingVerificationBadge,
        liveQueueBadge: liveQueueBadge,
        pendingRefundsBadge: pendingRefundsBadge,
        nextSchedule: nextSchedule,
        setupChecklist: setupChecklist,
        subscription: subscription,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class PartnerMenuTileSpec {
  const PartnerMenuTileSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.icon,
    required this.ownerOnly,
    this.badgeCount = 0,
    this.badgeTone = AppBadgeTone.neutral,
  });

  final String id;
  final String title;
  final String subtitle;
  final String route;
  final IconData icon;
  final bool ownerOnly;
  final int badgeCount;
  final AppBadgeTone badgeTone;
}

/// Builds the hub menu grid strictly scoped by role (10 owner tiles, 5 cashier tiles).
/// Returns an empty list for non-admin roles (fail-closed).
List<PartnerMenuTileSpec> buildPartnerMenuTiles({
  required UserRole role,
  required PartnerDashboardSummary summary,
}) {
  if (role != UserRole.adminOwner && role != UserRole.cashier) {
    return const [];
  }

  final allTiles = <PartnerMenuTileSpec>[
    PartnerMenuTileSpec(
      id: 'payments',
      title: 'Verifikasi Bayar',
      subtitle: 'QRIS & transfer manual',
      route: AppRoutes.partnerPayments,
      icon: Icons.verified_outlined,
      ownerOnly: false,
      badgeCount: summary.pendingVerificationBadge,
      badgeTone: AppBadgeTone.info,
    ),
    PartnerMenuTileSpec(
      id: 'live_queue',
      title: 'Antrean Live',
      subtitle: 'Pantau & scan QR hadir',
      route: AppRoutes.partnerLiveQueue,
      icon: Icons.groups_rounded,
      ownerOnly: false,
      badgeCount: summary.liveQueueBadge,
      badgeTone: AppBadgeTone.success,
    ),
    PartnerMenuTileSpec(
      id: 'cancellations',
      title: 'Request Batal',
      subtitle: 'Cek refund & potongan',
      route: AppRoutes.partnerCancellations,
      icon: Icons.assignment_return_outlined,
      ownerOnly: false,
      badgeCount: summary.pendingRefundsBadge,
      badgeTone: AppBadgeTone.warning,
    ),
    const PartnerMenuTileSpec(
      id: 'manual_booking',
      title: 'Booking Manual',
      subtitle: 'Input cepat walk-in',
      route: AppRoutes.partnerManualBooking,
      icon: Icons.add_circle_outline_rounded,
      ownerOnly: false,
    ),
    const PartnerMenuTileSpec(
      id: 'barbers',
      title: 'Karyawan',
      subtitle: 'Shift, libur & kecepatan',
      route: AppRoutes.partnerBarbers,
      icon: Icons.badge_outlined,
      ownerOnly: true,
    ),
    const PartnerMenuTileSpec(
      id: 'services',
      title: 'Layanan',
      subtitle: 'Tarif & tingkat rumit',
      route: AppRoutes.partnerServices,
      icon: Icons.content_cut_rounded,
      ownerOnly: true,
    ),
    const PartnerMenuTileSpec(
      id: 'settings',
      title: 'Profil Toko',
      subtitle: 'Jam buka, QRIS & webhook',
      route: AppRoutes.partnerSettings,
      icon: Icons.storefront_outlined,
      ownerOnly: true,
    ),
    const PartnerMenuTileSpec(
      id: 'gallery',
      title: 'Galeri Album',
      subtitle: 'Foto hasil & suasana',
      route: AppRoutes.partnerGallery,
      icon: Icons.photo_library_outlined,
      ownerOnly: true,
    ),
    const PartnerMenuTileSpec(
      id: 'sales_report',
      title: 'Laporan Kas',
      subtitle: 'Omzet, biaya & laba bersih',
      route: AppRoutes.partnerSalesReport,
      icon: Icons.bar_chart_rounded,
      ownerOnly: true,
    ),
    const PartnerMenuTileSpec(
      id: 'account',
      title: 'Akun Saya',
      subtitle: 'Profil & ganti password',
      route: AppRoutes.partnerAccount,
      icon: Icons.manage_accounts_outlined,
      ownerOnly: false,
    ),
  ];

  if (role == UserRole.cashier) {
    return allTiles.where((tile) => !tile.ownerOnly).toList(growable: false);
  }
  return allTiles;
}

class PartnerDashboardFailure implements Exception {
  const PartnerDashboardFailure({
    required this.code,
    required this.message,
  });

  factory PartnerDashboardFailure.unconfigured() => const PartnerDashboardFailure(
        code: 'unconfigured',
        message: 'Koneksi Supabase belum dikonfigurasi.',
      );

  factory PartnerDashboardFailure.invalidTenantId() => const PartnerDashboardFailure(
        code: 'invalid_tenant_id',
        message: 'Identitas toko tidak valid. Silakan hubungi Super Admin.',
      );

  factory PartnerDashboardFailure.fromError(Object error) {
    if (error is PartnerDashboardFailure) return error;

    if (error is PostgrestException) {
      final pgCode = error.code?.trim().toUpperCase() ?? '';
      final msg = error.message.toLowerCase();
      for (final entry in _knownCodes.entries) {
        if (msg.contains(entry.key)) {
          return PartnerDashboardFailure(code: entry.key, message: entry.value);
        }
      }
      if (pgCode == '28000' || pgCode == 'PGRST301' || msg.contains('jwt expired')) {
        return const PartnerDashboardFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        );
      }
      if (pgCode == '42501') {
        return const PartnerDashboardFailure(
          code: 'forbidden_tenant_access',
          message: 'Anda tidak memiliki izin mengakses dasbor toko ini.',
        );
      }
      if (pgCode == 'P0002') {
        return const PartnerDashboardFailure(
          code: 'tenant_not_found',
          message: 'Data toko tidak ditemukan. Hubungi Super Admin.',
        );
      }
      if (pgCode == '22023') {
        return const PartnerDashboardFailure(
          code: 'invalid_input',
          message: 'Permintaan tidak valid. Silakan muat ulang halaman.',
        );
      }
    }

    final raw = error.toString().toLowerCase();
    if (raw.contains('jwt expired') || raw.contains('pgrst301')) {
      return const PartnerDashboardFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
      );
    }
    for (final entry in _knownCodes.entries) {
      if (raw.contains(entry.key)) {
        return PartnerDashboardFailure(code: entry.key, message: entry.value);
      }
    }
    return const PartnerDashboardFailure(
      code: 'unknown',
      message: 'Gagal memuat data dasbor toko. Periksa koneksi lalu coba lagi.',
    );
  }

  static const Map<String, String> _knownCodes = {
    'unauthenticated': 'Sesi Anda telah berakhir. Silakan masuk kembali.',
    'account_suspended': 'Akun Anda sedang dinonaktifkan oleh pengelola platform.',
    'forbidden_tenant_access': 'Anda tidak memiliki izin mengakses dasbor toko ini.',
    'tenant_not_found': 'Data toko tidak ditemukan. Hubungi Super Admin.',
    'tenant_inactive': 'Toko sedang dinonaktifkan sehingga operasional tidak dapat diubah.',
    'invalid_tenant_id': 'Identitas toko tidak valid. Silakan hubungi Super Admin.',
    'invalid_input': 'Permintaan tidak valid. Silakan muat ulang halaman.',
    'unconfigured': 'Koneksi Supabase belum dikonfigurasi.',
  };

  final String code;
  final String message;

  bool get isAuthBlocked =>
      code == 'unauthenticated' ||
      code == 'account_suspended' ||
      code == 'forbidden_tenant_access';

  @override
  String toString() => 'PartnerDashboardFailure($code): $message';
}
