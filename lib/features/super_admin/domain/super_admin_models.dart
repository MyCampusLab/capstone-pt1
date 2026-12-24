import 'package:flutter/foundation.dart';
import 'package:geges_smartbarber/core/utils/csv_export_formatter.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

int _parseInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _parseNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double _parseDouble(Object? raw, {double fallback = 0}) {
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

double? _parseNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num && raw.isFinite) return raw.toDouble();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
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

Map<String, dynamic> _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _asMapList(Object? raw) {
  if (raw is! List) return const [];
  final list = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is Map<String, dynamic>) {
      list.add(item);
    } else if (item is Map) {
      list.add(Map<String, dynamic>.from(item));
    }
  }
  return list;
}

final RegExp _validSlugRegex = RegExp(r'^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$');

/// Produces a canonical tenant slug matching SQL CHECK `^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$`.
String suggestTenantSlug(String businessName) {
  var slug = businessName
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.length > 64) {
    slug = slug.substring(0, 64).replaceAll(RegExp(r'-+$'), '');
  }
  if (slug.length < 3) {
    slug = '${slug.replaceAll('-', '')}barber';
  }
  return slug;
}

bool isValidTenantSlug(String raw) => _validSlugRegex.hasMatch(raw.trim().toLowerCase());

enum ApplicationFilterStatus {
  pending('Menunggu'),
  approved('Disetujui'),
  rejected('Ditolak'),
  all('Semua');

  const ApplicationFilterStatus(this.label);
  final String label;

  bool matches(SuperAdminApplicationItem item) => switch (this) {
        ApplicationFilterStatus.pending => item.status == 'pending',
        ApplicationFilterStatus.approved => item.status == 'approved',
        ApplicationFilterStatus.rejected => item.status == 'rejected',
        ApplicationFilterStatus.all => true,
      };
}

enum BroadcastScope {
  allPartners('all_partners', 'Semua Mitra'),
  tenantStaff('tenant_staff', 'Staf 1 Toko'),
  allCustomers('all_customers', 'Semua Pelanggan'),
  allUsers('all_users', 'Semua Pengguna');

  const BroadcastScope(this.dbValue, this.label);
  final String dbValue;
  final String label;
}

@immutable
class SuperAdminKpis {
  const SuperAdminKpis({
    required this.totalTenants,
    required this.activeTenants,
    required this.suspendedTenants,
    required this.pendingApplications,
    required this.approvedApplications,
    required this.rejectedApplications,
  });

  factory SuperAdminKpis.fromMap(Map<String, dynamic> map) => SuperAdminKpis(
        totalTenants: _parseInt(map['total_tenants']),
        activeTenants: _parseInt(map['active_tenants']),
        suspendedTenants: _parseInt(map['suspended_tenants']),
        pendingApplications: _parseInt(map['pending_applications']),
        approvedApplications: _parseInt(map['approved_applications']),
        rejectedApplications: _parseInt(map['rejected_applications']),
      );

  final int totalTenants;
  final int activeTenants;
  final int suspendedTenants;
  final int pendingApplications;
  final int approvedApplications;
  final int rejectedApplications;
}

@immutable
class SuperAdminApplicationItem {
  const SuperAdminApplicationItem({
    required this.id,
    required this.applicantUserId,
    required this.businessName,
    required this.ownerName,
    required this.ownerEmail,
    required this.ownerPhone,
    required this.address,
    required this.packageCode,
    required this.packagePrice,
    required this.status,
    this.legalName,
    this.taxId,
    this.businessDocPath,
    this.taxDocPath,
    this.reviewNote,
    this.reviewedAt,
    this.approvedTenantId,
    this.createdAt,
  });

  factory SuperAdminApplicationItem.fromMap(Map<String, dynamic> map) =>
      SuperAdminApplicationItem(
        id: _parseString(map['id']),
        applicantUserId: _parseString(map['applicant_user_id']),
        businessName: _parseString(map['business_name'], fallback: 'Calon Mitra'),
        legalName: _parseNullableString(map['legal_name']),
        ownerName: _parseString(map['owner_name'], fallback: '-'),
        ownerEmail: _parseString(map['owner_email'], fallback: '-'),
        ownerPhone: _parseString(map['owner_phone'], fallback: '-'),
        address: _parseString(map['address'], fallback: '-'),
        taxId: _parseNullableString(map['tax_id']),
        businessDocPath: _parseNullableString(map['business_doc_path']),
        taxDocPath: _parseNullableString(map['tax_doc_path']),
        packageCode: _parseString(map['package_code'], fallback: 'free_partner'),
        packagePrice: _parseDouble(map['package_price']),
        status: _parseString(map['status'], fallback: 'pending'),
        reviewNote: _parseNullableString(map['review_note']),
        reviewedAt: _parseDateTime(map['reviewed_at']),
        approvedTenantId: _parseNullableString(map['approved_tenant_id']),
        createdAt: _parseDateTime(map['created_at']),
      );

  final String id;
  final String applicantUserId;
  final String businessName;
  final String? legalName;
  final String ownerName;
  final String ownerEmail;
  final String ownerPhone;
  final String address;
  final String? taxId;
  final String? businessDocPath;
  final String? taxDocPath;
  final String packageCode;
  final double packagePrice;
  final String status;
  final String? reviewNote;
  final DateTime? reviewedAt;
  final String? approvedTenantId;
  final DateTime? createdAt;

  bool get isPending => status == 'pending';
  bool get hasAnyDocument => businessDocPath != null || taxDocPath != null;

  String get packageLabel => switch (packageCode) {
        'free_partner' => 'Mitra Riset (Rp 0)',
        'monthly' => 'Bulanan',
        'yearly' => 'Tahunan',
        _ => packageCode,
      };

  String get statusLabel => switch (status) {
        'pending' => 'Menunggu',
        'approved' => 'Disetujui',
        'rejected' => 'Ditolak',
        'cancelled' => 'Dibatalkan',
        _ => status,
      };
}

@immutable
class SuperAdminTenantItem {
  const SuperAdminTenantItem({
    required this.id,
    required this.slug,
    required this.name,
    required this.ownerName,
    required this.phone,
    required this.address,
    required this.openTime,
    required this.closeTime,
    required this.chairsCount,
    required this.isOpen,
    required this.isActive,
    required this.hasQris,
    required this.activeBarbersCount,
    required this.staffCount,
    required this.liveQueueCount,
    required this.completedTodayCount,
    this.subscriptionTier = 'trial_pilot',
    this.subscriptionStatus = 'trial',
    this.maxActiveBarbers = 10,
    this.subscriptionExpiresAt,
    this.gracePeriodEndsAt,
    this.allowPayAtShop = false,
    this.createdAt,
  });

  factory SuperAdminTenantItem.fromMap(Map<String, dynamic> map) => SuperAdminTenantItem(
        id: _parseString(map['id']),
        slug: _parseString(map['slug']),
        name: _parseString(map['name'], fallback: 'Barbershop'),
        ownerName: _parseString(map['owner_name'], fallback: '-'),
        phone: _parseString(map['phone'], fallback: '-'),
        address: _parseString(map['address'], fallback: '-'),
        openTime: _parseString(map['open_time'], fallback: '09:00'),
        closeTime: _parseString(map['close_time'], fallback: '21:00'),
        chairsCount: _parseInt(map['chairs_count']),
        isOpen: map['is_open'] == true,
        isActive: map['is_active'] != false,
        hasQris: map['has_qris'] == true,
        activeBarbersCount: _parseInt(map['active_barbers_count']),
        staffCount: _parseInt(map['staff_count']),
        liveQueueCount: _parseInt(map['live_queue_count']),
        completedTodayCount: _parseInt(map['completed_today_count']),
        subscriptionTier: _parseString(map['subscription_tier'], fallback: 'trial_pilot'),
        subscriptionStatus: _parseString(map['subscription_status'], fallback: 'trial'),
        maxActiveBarbers: _parseInt(map['max_active_barbers']) > 0
            ? _parseInt(map['max_active_barbers'])
            : 10,
        subscriptionExpiresAt: _parseDateTime(map['subscription_expires_at']),
        gracePeriodEndsAt: _parseDateTime(map['grace_period_ends_at']),
        allowPayAtShop: map['allow_pay_at_shop'] == true,
        createdAt: _parseDateTime(map['created_at']),
      );

  final String id;
  final String slug;
  final String name;
  final String ownerName;
  final String phone;
  final String address;
  final String openTime;
  final String closeTime;
  final int chairsCount;
  final bool isOpen;
  final bool isActive;
  final bool hasQris;
  final int activeBarbersCount;
  final int staffCount;
  final int liveQueueCount;
  final int completedTodayCount;
  final String subscriptionTier;
  final String subscriptionStatus;
  final int maxActiveBarbers;
  final DateTime? subscriptionExpiresAt;
  final DateTime? gracePeriodEndsAt;
  final bool allowPayAtShop;
  final DateTime? createdAt;

  String get subscriptionTierLabel => switch (subscriptionTier) {
        'starter' => 'Starter',
        'pro' => 'Pro',
        'enterprise' => 'Ekspansi',
        _ => 'Trial',
      };

  String get subscriptionStatusLabel => switch (subscriptionStatus) {
        'active' => 'Aktif',
        'grace_period' => 'Masa Tenggang',
        'suspended_readonly' => 'Baca Saja',
        _ => 'Trial',
      };
}

@immutable
class SuperAdminStaffMember {
  const SuperAdminStaffMember({
    required this.userId,
    required this.fullName,
    required this.role,
    required this.isSuspended,
    this.email,
    this.phone,
    this.chairNumber,
    this.isOnDuty,
    this.barberIsActive,
  });

  factory SuperAdminStaffMember.fromMap(Map<String, dynamic> map) => SuperAdminStaffMember(
        userId: _parseString(map['user_id']),
        fullName: _parseString(map['full_name'], fallback: 'Staf'),
        email: _parseNullableString(map['email']),
        phone: _parseNullableString(map['phone']),
        role: _parseString(map['role'], fallback: 'barberman'),
        isSuspended: map['is_suspended'] == true,
        chairNumber: _parseNullableInt(map['chair_number']),
        isOnDuty: map['is_on_duty'] is bool ? map['is_on_duty'] as bool : null,
        barberIsActive: map['barber_is_active'] is bool ? map['barber_is_active'] as bool : null,
      );

  final String userId;
  final String fullName;
  final String? email;
  final String? phone;
  final String role;
  final bool isSuspended;
  final int? chairNumber;
  final bool? isOnDuty;
  final bool? barberIsActive;

  String get roleLabel => switch (role) {
        'admin_owner' => 'Pemilik Toko',
        'cashier' => 'Kasir',
        'barberman' => 'Kapster',
        _ => role,
      };
}

@immutable
class SuperAdminConsoleData {
  const SuperAdminConsoleData({
    required this.serverNow,
    required this.todayWib,
    required this.kpis,
    required this.applications,
    required this.tenants,
    this.isRealtimeConnected = false,
  });

  factory SuperAdminConsoleData.fromMap(
    Map<String, dynamic> map, {
    bool isRealtimeConnected = false,
  }) =>
      SuperAdminConsoleData(
        serverNow: _parseDateTime(map['server_now']) ?? DateTime.now().toUtc(),
        todayWib: _parseString(map['today_wib']),
        kpis: SuperAdminKpis.fromMap(_asMap(map['kpis'])),
        applications: List<SuperAdminApplicationItem>.unmodifiable(
          _asMapList(map['applications']).map(SuperAdminApplicationItem.fromMap),
        ),
        tenants: List<SuperAdminTenantItem>.unmodifiable(
          _asMapList(map['tenants']).map(SuperAdminTenantItem.fromMap),
        ),
        isRealtimeConnected: isRealtimeConnected,
      );

  final DateTime serverNow;
  final String todayWib;
  final SuperAdminKpis kpis;
  final List<SuperAdminApplicationItem> applications;
  final List<SuperAdminTenantItem> tenants;
  final bool isRealtimeConnected;

  SuperAdminConsoleData copyWith({bool? isRealtimeConnected}) => SuperAdminConsoleData(
        serverNow: serverNow,
        todayWib: todayWib,
        kpis: kpis,
        applications: applications,
        tenants: tenants,
        isRealtimeConnected: isRealtimeConnected ?? this.isRealtimeConnected,
      );
}

@immutable
class ThesisAccuracyMetrics {
  const ThesisAccuracyMetrics({
    required this.sampleCount,
    required this.meetsMaeTarget,
    required this.meetsMapeTarget,
    required this.passesThesisTarget,
    this.maeMinutesRounded,
    this.maeMinutesCrisp,
    this.mapePercentage,
  });

  factory ThesisAccuracyMetrics.fromMap(Map<String, dynamic> map) => ThesisAccuracyMetrics(
        sampleCount: _parseInt(map['sample_count']),
        maeMinutesRounded: _parseNullableDouble(map['mae_minutes_rounded']),
        maeMinutesCrisp: _parseNullableDouble(map['mae_minutes_crisp']),
        mapePercentage: _parseNullableDouble(map['mape_percentage']),
        meetsMaeTarget: map['meets_mae_target'] == true,
        meetsMapeTarget: map['meets_mape_target'] == true,
        passesThesisTarget: map['passes_thesis_target'] == true,
      );

  final int sampleCount;
  final double? maeMinutesRounded;
  final double? maeMinutesCrisp;
  final double? mapePercentage;
  final bool meetsMaeTarget;
  final bool meetsMapeTarget;
  final bool passesThesisTarget;
}

@immutable
class ThesisLatencyMetrics {
  const ThesisLatencyMetrics({
    required this.sampleCount,
    required this.meetsLatencyTarget,
    this.avgLatencyMs,
    this.p50LatencyMs,
    this.p95LatencyMs,
    this.p99LatencyMs,
    this.maxLatencyMs,
    this.pctUnder50Ms,
  });

  factory ThesisLatencyMetrics.fromMap(Map<String, dynamic> map) => ThesisLatencyMetrics(
        sampleCount: _parseInt(map['sample_count']),
        avgLatencyMs: _parseNullableDouble(map['avg_latency_ms']),
        p50LatencyMs: _parseNullableDouble(map['p50_latency_ms']),
        p95LatencyMs: _parseNullableDouble(map['p95_latency_ms']),
        p99LatencyMs: _parseNullableDouble(map['p99_latency_ms']),
        maxLatencyMs: _parseNullableDouble(map['max_latency_ms']),
        pctUnder50Ms: _parseNullableDouble(map['pct_under_50ms']),
        meetsLatencyTarget: map['meets_latency_target'] == true,
      );

  final int sampleCount;
  final double? avgLatencyMs;
  final double? p50LatencyMs;
  final double? p95LatencyMs;
  final double? p99LatencyMs;
  final double? maxLatencyMs;
  final double? pctUnder50Ms;
  final bool meetsLatencyTarget;
}

@immutable
class ThesisDispatchVarianceBucket {
  const ThesisDispatchVarianceBucket({
    required this.activeBarbers,
    required this.totalCuts,
    required this.avgMinutesPerBarber,
    required this.varianceMinutesSq,
    required this.stddevMinutes,
    required this.minMinutes,
    required this.maxMinutes,
  });

  factory ThesisDispatchVarianceBucket.fromMap(Map<String, dynamic> map) =>
      ThesisDispatchVarianceBucket(
        activeBarbers: _parseInt(map['active_barbers']),
        totalCuts: _parseInt(map['total_cuts']),
        avgMinutesPerBarber: _parseDouble(map['avg_minutes_per_barber']),
        varianceMinutesSq: _parseDouble(map['variance_minutes_sq']),
        stddevMinutes: _parseDouble(map['stddev_minutes']),
        minMinutes: _parseDouble(map['min_minutes']),
        maxMinutes: _parseDouble(map['max_minutes']),
      );

  final int activeBarbers;
  final int totalCuts;
  final double avgMinutesPerBarber;
  final double varianceMinutesSq;
  final double stddevMinutes;
  final double minMinutes;
  final double maxMinutes;
}

@immutable
class ThesisWorkloadVariance {
  const ThesisWorkloadVariance({
    required this.smartDispatch,
    required this.manualDispatch,
    required this.overallVarianceMinutesSq,
    required this.overallStddevMinutes,
  });

  factory ThesisWorkloadVariance.fromMap(Map<String, dynamic> map) => ThesisWorkloadVariance(
        smartDispatch: ThesisDispatchVarianceBucket.fromMap(_asMap(map['smart_dispatch'])),
        manualDispatch: ThesisDispatchVarianceBucket.fromMap(_asMap(map['manual_dispatch'])),
        overallVarianceMinutesSq: _parseDouble(map['overall_variance_minutes_sq']),
        overallStddevMinutes: _parseDouble(map['overall_stddev_minutes']),
      );

  final ThesisDispatchVarianceBucket smartDispatch;
  final ThesisDispatchVarianceBucket manualDispatch;
  final double overallVarianceMinutesSq;
  final double overallStddevMinutes;
}

@immutable
class ThesisBarberWorkload {
  const ThesisBarberWorkload({
    required this.barberId,
    required this.barberName,
    required this.tenantName,
    required this.chairNumber,
    required this.completedCuts,
    required this.totalMinutesWorked,
    required this.smartDispatchCuts,
    required this.manualCuts,
  });

  factory ThesisBarberWorkload.fromMap(Map<String, dynamic> map) => ThesisBarberWorkload(
        barberId: _parseString(map['barber_id']),
        barberName: _parseString(map['barber_name'], fallback: 'Kapster'),
        tenantName: _parseString(map['tenant_name'], fallback: 'Barbershop'),
        chairNumber: _parseInt(map['chair_number']),
        completedCuts: _parseInt(map['completed_cuts']),
        totalMinutesWorked: _parseDouble(map['total_minutes_worked']),
        smartDispatchCuts: _parseInt(map['smart_dispatch_cuts']),
        manualCuts: _parseInt(map['manual_cuts']),
      );

  final String barberId;
  final String barberName;
  final String tenantName;
  final int chairNumber;
  final int completedCuts;
  final double totalMinutesWorked;
  final int smartDispatchCuts;
  final int manualCuts;
}

@immutable
class ThesisTenantSummary {
  const ThesisTenantSummary({
    required this.tenantId,
    required this.tenantSlug,
    required this.tenantName,
    required this.sampleCount,
    this.maeMinutesRounded,
    this.mapePercentage,
    this.avgLatencyMs,
  });

  factory ThesisTenantSummary.fromMap(Map<String, dynamic> map) => ThesisTenantSummary(
        tenantId: _parseString(map['tenant_id']),
        tenantSlug: _parseString(map['tenant_slug']),
        tenantName: _parseString(map['tenant_name'], fallback: 'Barbershop'),
        sampleCount: _parseInt(map['sample_count']),
        maeMinutesRounded: _parseNullableDouble(map['mae_minutes_rounded']),
        mapePercentage: _parseNullableDouble(map['mape_percentage']),
        avgLatencyMs: _parseNullableDouble(map['avg_latency_ms']),
      );

  final String tenantId;
  final String tenantSlug;
  final String tenantName;
  final int sampleCount;
  final double? maeMinutesRounded;
  final double? mapePercentage;
  final double? avgLatencyMs;
}

@immutable
class ThesisLabData {
  const ThesisLabData({
    required this.generatedAt,
    required this.accuracy,
    required this.latency,
    required this.workloadVariance,
    required this.barberWorkloads,
    required this.tenantSummaries,
    this.tenantId,
  });

  factory ThesisLabData.fromMap(Map<String, dynamic> map) => ThesisLabData(
        tenantId: _parseNullableString(map['tenant_id']),
        generatedAt: _parseDateTime(map['generated_at']) ?? DateTime.now().toUtc(),
        accuracy: ThesisAccuracyMetrics.fromMap(_asMap(map['accuracy'])),
        latency: ThesisLatencyMetrics.fromMap(_asMap(map['latency'])),
        workloadVariance: ThesisWorkloadVariance.fromMap(_asMap(map['workload_variance'])),
        barberWorkloads: List<ThesisBarberWorkload>.unmodifiable(
          _asMapList(map['barber_workloads']).map(ThesisBarberWorkload.fromMap),
        ),
        tenantSummaries: List<ThesisTenantSummary>.unmodifiable(
          _asMapList(map['tenant_summaries']).map(ThesisTenantSummary.fromMap),
        ),
      );

  final String? tenantId;
  final DateTime generatedAt;
  final ThesisAccuracyMetrics accuracy;
  final ThesisLatencyMetrics latency;
  final ThesisWorkloadVariance workloadVariance;
  final List<ThesisBarberWorkload> barberWorkloads;
  final List<ThesisTenantSummary> tenantSummaries;
}

@immutable
class ThesisExportRow {
  const ThesisExportRow({
    required this.reservationId,
    required this.tenantSlug,
    required this.tenantName,
    required this.queueDate,
    required this.ticketNumber,
    required this.customerName,
    required this.barberName,
    required this.chairNumber,
    required this.serviceName,
    required this.x1Complexity,
    required this.x2BarberSpeed,
    required this.zCrispMin,
    required this.estDurationMin,
    required this.actualDurationMin,
    required this.isSmartDispatch,
    required this.bookingType,
    this.actualDurationSeconds,
    this.absErrorMin,
    this.pctError,
    this.bookingLatencyMs,
    this.actualStartTime,
    this.actualEndTime,
  });

  factory ThesisExportRow.fromMap(Map<String, dynamic> map) => ThesisExportRow(
        reservationId: _parseString(map['reservation_id']),
        tenantSlug: _parseString(map['tenant_slug']),
        tenantName: _parseString(map['tenant_name']),
        queueDate: _parseString(map['queue_date']),
        ticketNumber: _parseString(map['ticket_number']),
        customerName: _parseString(map['customer_name']),
        barberName: _parseString(map['barber_name']),
        chairNumber: _parseInt(map['chair_number']),
        serviceName: _parseString(map['service_name']),
        x1Complexity: _parseDouble(map['x1_complexity']),
        x2BarberSpeed: _parseDouble(map['x2_barber_speed']),
        zCrispMin: _parseDouble(map['z_crisp_min']),
        estDurationMin: _parseInt(map['est_duration_min']),
        actualDurationMin: _parseDouble(map['actual_duration_min']),
        actualDurationSeconds: _parseNullableInt(map['actual_duration_seconds']),
        absErrorMin: _parseNullableDouble(map['abs_error_min']),
        pctError: _parseNullableDouble(map['pct_error']),
        isSmartDispatch: map['is_smart_dispatch'] == true,
        bookingType: _parseString(map['booking_type']),
        bookingLatencyMs: _parseNullableDouble(map['booking_latency_ms']),
        actualStartTime: _parseDateTime(map['actual_start_time']),
        actualEndTime: _parseDateTime(map['actual_end_time']),
      );

  final String reservationId;
  final String tenantSlug;
  final String tenantName;
  final String queueDate;
  final String ticketNumber;
  final String customerName;
  final String barberName;
  final int chairNumber;
  final String serviceName;
  final double x1Complexity;
  final double x2BarberSpeed;
  final double zCrispMin;
  final int estDurationMin;
  final double actualDurationMin;
  final int? actualDurationSeconds;
  final double? absErrorMin;
  final double? pctError;
  final bool isSmartDispatch;
  final String bookingType;
  final double? bookingLatencyMs;
  final DateTime? actualStartTime;
  final DateTime? actualEndTime;
}

@immutable
class ThesisExportBundle {
  const ThesisExportBundle({
    required this.totalCount,
    required this.truncated,
    required this.rows,
  });

  factory ThesisExportBundle.fromMap(Map<String, dynamic> map) => ThesisExportBundle(
        totalCount: _parseInt(map['total_count']),
        truncated: map['truncated'] == true,
        rows: List<ThesisExportRow>.unmodifiable(
          _asMapList(map['rows']).map(ThesisExportRow.fromMap),
        ),
      );

  final int totalCount;
  final bool truncated;
  final List<ThesisExportRow> rows;
}

@immutable
class BroadcastResult {
  const BroadcastResult({
    required this.recipientsCount,
    required this.totalMatching,
    required this.truncated,
    required this.targetScope,
    required this.sentAt,
  });

  factory BroadcastResult.fromMap(Map<String, dynamic> map) => BroadcastResult(
        recipientsCount: _parseInt(map['recipients_count']),
        totalMatching: _parseInt(map['total_matching'], fallback: _parseInt(map['recipients_count'])),
        truncated: map['truncated'] == true,
        targetScope: _parseString(map['target_scope']),
        sentAt: _parseDateTime(map['sent_at']) ?? DateTime.now().toUtc(),
      );

  final int recipientsCount;
  final int totalMatching;
  final bool truncated;
  final String targetScope;
  final DateTime sentAt;
}

/// Builds a formula-safe RFC 4180 Bab 4 Thesis CSV with UTF-8 BOM.
String buildThesisLabCsv(ThesisExportBundle bundle) {
  const headers = [
    'reservation_id',
    'tenant_slug',
    'tenant_name',
    'queue_date',
    'ticket_number',
    'customer_name',
    'barber_name',
    'chair_number',
    'service_name',
    'x1_complexity',
    'x2_barber_speed',
    'z_crisp_min',
    'est_duration_min',
    'actual_duration_min',
    'actual_duration_seconds',
    'abs_error_min',
    'pct_error',
    'is_smart_dispatch',
    'booking_type',
    'booking_latency_ms',
    'actual_start_time',
    'actual_end_time',
  ];

  final rows = bundle.rows
      .map(
        (r) => <({String value, bool isNumeric})>[
          (value: r.reservationId, isNumeric: false),
          (value: r.tenantSlug, isNumeric: false),
          (value: r.tenantName, isNumeric: false),
          (value: r.queueDate, isNumeric: false),
          (value: r.ticketNumber, isNumeric: false),
          (value: r.customerName, isNumeric: false),
          (value: r.barberName, isNumeric: false),
          (value: '${r.chairNumber}', isNumeric: true),
          (value: r.serviceName, isNumeric: false),
          (value: r.x1Complexity.toStringAsFixed(2), isNumeric: true),
          (value: r.x2BarberSpeed.toStringAsFixed(2), isNumeric: true),
          (value: r.zCrispMin.toStringAsFixed(2), isNumeric: true),
          (value: '${r.estDurationMin}', isNumeric: true),
          (value: r.actualDurationMin.toStringAsFixed(2), isNumeric: true),
          (value: r.actualDurationSeconds?.toString() ?? '', isNumeric: r.actualDurationSeconds != null),
          (value: r.absErrorMin?.toStringAsFixed(2) ?? '', isNumeric: r.absErrorMin != null),
          (value: r.pctError?.toStringAsFixed(2) ?? '', isNumeric: r.pctError != null),
          (value: r.isSmartDispatch ? 'true' : 'false', isNumeric: false),
          (value: r.bookingType, isNumeric: false),
          (value: r.bookingLatencyMs?.toStringAsFixed(2) ?? '', isNumeric: r.bookingLatencyMs != null),
          (value: r.actualStartTime?.toIso8601String() ?? '', isNumeric: false),
          (value: r.actualEndTime?.toIso8601String() ?? '', isNumeric: false),
        ],
      )
      .toList(growable: false);

  return buildCsvDocument(headers: headers, rows: rows);
}

class SuperAdminFailure implements Exception {
  const SuperAdminFailure({
    required this.code,
    required this.message,
    this.isAuthBlocked = false,
  });

  factory SuperAdminFailure.fromError(Object error) {
    if (error is SuperAdminFailure) return error;
    if (error is AuthException) {
      return const SuperAdminFailure(
        code: 'unauthenticated',
        message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
        isAuthBlocked: true,
      );
    }
    if (error is PostgrestException) {
      final raw = '${error.message} ${error.details ?? ''} ${error.code ?? ''}'.toLowerCase();
      if (raw.contains('unauthenticated') || error.code == '28000') {
        return const SuperAdminFailure(
          code: 'unauthenticated',
          message: 'Sesi Anda telah berakhir. Silakan masuk kembali.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('account_suspended')) {
        return const SuperAdminFailure(
          code: 'account_suspended',
          message: 'Akun Anda sedang dinonaktifkan.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('forbidden_super_admin_access')) {
        return const SuperAdminFailure(
          code: 'forbidden_super_admin_access',
          message: 'Halaman ini khusus Super Admin platform.',
          isAuthBlocked: true,
        );
      }
      if (raw.contains('application_not_found')) {
        return const SuperAdminFailure(
          code: 'application_not_found',
          message: 'Data pengajuan mitra tidak ditemukan.',
        );
      }
      if (raw.contains('application_not_pending')) {
        return const SuperAdminFailure(
          code: 'application_not_pending',
          message: 'Pengajuan ini sudah diproses sebelumnya.',
        );
      }
      if (raw.contains('applicant_suspended')) {
        return const SuperAdminFailure(
          code: 'applicant_suspended',
          message: 'Akun pemohon sedang disuspend dan tidak dapat diaktifkan.',
        );
      }
      if (raw.contains('applicant_already_partner')) {
        return const SuperAdminFailure(
          code: 'applicant_already_partner',
          message: 'Akun pemohon sudah terdaftar sebagai mitra atau staf toko lain.',
        );
      }
      if (raw.contains('invalid_tenant_slug')) {
        return const SuperAdminFailure(
          code: 'invalid_tenant_slug',
          message: 'Slug hanya boleh huruf kecil, angka, dan tanda hubung (3–64 karakter).',
        );
      }
      if (raw.contains('tenant_slug_taken') || error.code == '23505') {
        return const SuperAdminFailure(
          code: 'tenant_slug_taken',
          message: 'Slug toko sudah dipakai mitra lain. Gunakan slug berbeda.',
        );
      }
      if (raw.contains('rejection_note_required')) {
        return const SuperAdminFailure(
          code: 'rejection_note_required',
          message: 'Alasan penolakan wajib diisi minimal 5 karakter.',
        );
      }
      if (raw.contains('tenant_not_found')) {
        return const SuperAdminFailure(
          code: 'tenant_not_found',
          message: 'Data toko mitra tidak ditemukan.',
        );
      }
      if (raw.contains('cannot_suspend_super_admin')) {
        return const SuperAdminFailure(
          code: 'cannot_suspend_super_admin',
          message: 'Akun Super Admin tidak dapat disuspend.',
        );
      }
      if (raw.contains('cannot_suspend_non_staff')) {
        return const SuperAdminFailure(
          code: 'cannot_suspend_non_staff',
          message: 'Hanya akun staf mitra yang dapat disuspend dari konsol ini.',
        );
      }
      if (raw.contains('user_not_found')) {
        return const SuperAdminFailure(
          code: 'user_not_found',
          message: 'Akun staf tidak ditemukan.',
        );
      }
      if (raw.contains('broadcast_cooldown_active')) {
        return const SuperAdminFailure(
          code: 'broadcast_cooldown_active',
          message: 'Pengumuman dengan judul sama baru dikirim. Tunggu 60 detik sebelum mengirim ulang.',
        );
      }
      if (raw.contains('invalid_broadcast_scope')) {
        return const SuperAdminFailure(
          code: 'invalid_broadcast_scope',
          message: 'Target penerima broadcast tidak valid.',
        );
      }
      if (raw.contains('invalid_broadcast_content')) {
        return const SuperAdminFailure(
          code: 'invalid_broadcast_content',
          message: 'Judul minimal 3 karakter dan isi pesan minimal 5 karakter.',
        );
      }
      if (raw.contains('invalid_tenant_id') ||
          raw.contains('invalid_application_id') ||
          raw.contains('invalid_review_note')) {
        return const SuperAdminFailure(
          code: 'invalid_input',
          message: 'Data input tidak valid. Periksa kembali isian Anda.',
        );
      }
    }
    return const SuperAdminFailure(
      code: 'network_error',
      message: 'Gagal memuat atau menyimpan data platform. Periksa koneksi lalu coba lagi.',
    );
  }

  final String code;
  final String message;
  final bool isAuthBlocked;

  @override
  String toString() => 'SuperAdminFailure($code): $message';
}

bool isSafeKycDocPath(String? raw) {
  final clean = raw?.trim() ?? '';
  if (clean.isEmpty || clean.contains('..') || clean.contains(r'\')) return false;
  return RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[a-z0-9._-]{4,120}\.(jpg|jpeg|png|webp|pdf)$',
  ).hasMatch(clean);
}

bool isPdfDocPath(String? raw) => (raw ?? '').trim().toLowerCase().endsWith('.pdf');

bool isSafeExternalDocUri(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (!isSafeExternalUri(uri)) return false;
  return uri!.host.toLowerCase().endsWith('.supabase.co');
}
