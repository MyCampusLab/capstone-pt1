import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/domain/fuzzy_sugeno.dart';
import 'package:geges_smartbarber/features/booking/presentation/providers/booking_providers.dart';
import 'package:geges_smartbarber/features/booking/presentation/widgets/booking_confirmation_sheet.dart';
import 'package:geges_smartbarber/features/booking/presentation/widgets/booking_stepper_header.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:go_router/go_router.dart';

class AppointmentScreen extends ConsumerStatefulWidget {
  const AppointmentScreen({
    required this.tenantId,
    super.key,
    this.initialStyleNote,
  });

  final String tenantId;
  final String? initialStyleNote;

  @override
  ConsumerState<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends ConsumerState<AppointmentScreen> {
  late final ({String tenantId, String? initialStyleNote}) _wizardArgs;
  late final TextEditingController _generalNoteController;
  bool _isSheetOpen = false;

  @override
  void initState() {
    super.initState();
    final sanitizedNote = sanitizeNoteText(widget.initialStyleNote);
    _wizardArgs = (
      tenantId: widget.tenantId,
      initialStyleNote: widget.initialStyleNote,
    );
    _generalNoteController = TextEditingController(text: sanitizedNote);
  }

  @override
  void dispose() {
    _generalNoteController.dispose();
    super.dispose();
  }

  Future<void> _openConfirmation(BookingContextData bookingContext) async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    BookingResult? result;
    try {
      result = await showBookingConfirmationSheet(
        context: context,
        wizardArgs: _wizardArgs,
        bookingContext: bookingContext,
      );
    } finally {
      _isSheetOpen = false;
    }
    if (result == null || !mounted) return;
    ref
      ..invalidate(activeTicketProvider)
      ..invalidate(
        bookingAvailabilityProvider(
          (tenantId: widget.tenantId, queueDate: result.queueDate),
        ),
      );
    context.pushReplacement(
      AppRoutes.paymentPath(result.reservationId),
      extra: result,
    );
  }

  @override
  Widget build(BuildContext context) {
    final contextAsync = ref.watch(bookingContextProvider(widget.tenantId));
    final state = ref.watch(bookingWizardProvider(_wizardArgs));
    final controller = ref.read(bookingWizardProvider(_wizardArgs).notifier);
    final nowUtc = ref.watch(clockNowProvider)().toUtc();
    final dateKeys = buildNext14JakartaDates(nowUtc);

    return PopScope(
      canPop: state.currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && state.currentStep > 0) {
          controller.previousStep();
        }
      },
      child: contextAsync.when(
        loading: () => Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Buat Booking')),
          body: const Center(child: AppLoadingIndicator()),
        ),
        error: (_, __) => Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(title: const Text('Buat Booking')),
          body: AppErrorView(
            title: 'Gagal Memuat Data Booking',
            message: 'Periksa koneksi internet Anda lalu coba lagi.',
            onRetry: () => ref.invalidate(bookingContextProvider(widget.tenantId)),
          ),
        ),
        data: (bookingContext) {
          if (bookingContext == null) {
            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(title: const Text('Buat Booking')),
              body: AppErrorView(
                title: 'Barbershop Tidak Ditemukan',
                message: 'Data barbershop tidak tersedia atau sedang dinonaktifkan.',
                retryLabel: 'Kembali',
                onRetry: () => context.go(AppRoutes.home),
              ),
            );
          }

          final shop = bookingContext.barbershop;
          if (!shop.isOpen) {
            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(title: Text(shop.name)),
              body: SafeArea(
                child: AppEmptyState(
                  icon: Icons.store_mall_directory_outlined,
                  iconColor: AppColors.danger,
                  title: '${shop.name} Sedang Tutup',
                  message:
                      'Maaf, barbershop ini sedang tidak menerima pesanan online.\nSilakan cek kembali nanti.',
                  actionLabel: 'Kembali ke Beranda',
                  onAction: () => context.go(AppRoutes.home),
                ),
              ),
            );
          }

          final selectedServices = bookingContext.services
              .where((s) => state.selectedServiceIds.contains(s.id))
              .toList(growable: false);
          final summary = computeSelectionSummary(
            context: bookingContext,
            selectedServices: selectedServices,
            dateKey: state.selectedDateKey,
            isSmartDispatch: state.isSmartDispatch,
            selectedBarberId: state.selectedBarberId,
          );
          final availAsync = ref.watch(
            bookingAvailabilityProvider(
              (tenantId: widget.tenantId, queueDate: state.selectedDateKey),
            ),
          );
          final availability = availAsync.valueOrNull ?? const <String, BarberAvailability>{};

          final canProceed = switch (state.currentStep) {
            0 => selectedServices.isNotEmpty,
            1 => state.isSmartDispatch
                ? bookingContext.barbers.any((b) => b.isActive && b.isOnDuty && !b.isReserveChair)
                : (state.selectedBarberId != null &&
                    bookingContext.barbers.any(
                      (b) =>
                          b.id == state.selectedBarberId &&
                          b.isActive &&
                          b.isOnDuty &&
                          !b.isReserveChair,
                    )),
            _ => selectedServices.isNotEmpty && !summary.isDateOff,
          };

          final ctaLabel = state.currentStep < 2 ? 'LANJUT' : 'KONFIRMASI BOOKING';

          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              title: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              leading: IconButton(
                tooltip: 'Kembali',
                onPressed: () {
                  if (state.currentStep > 0) {
                    controller.previousStep();
                  } else if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(AppRoutes.home);
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            bottomNavigationBar: _WizardFooter(
              summaryText: selectedServices.isEmpty
                  ? 'Pilih minimal 1 layanan'
                  : '${selectedServices.length} layanan • ${summary.formattedPrice}',
              durationText: selectedServices.isEmpty ? null : summary.formattedDuration,
              ctaLabel: ctaLabel,
              onPressed: !canProceed
                  ? null
                  : () {
                      if (state.currentStep < 2) {
                        controller.nextStep();
                      } else {
                        unawaited(_openConfirmation(bookingContext));
                      }
                    },
            ),
            body: Column(
              children: [
                BookingStepperHeader(
                  currentStep: state.currentStep,
                  onStepTap: controller.goToStep,
                ),
                Expanded(
                  child: switch (state.currentStep) {
                    0 => _ServiceStep(
                        services: bookingContext.services,
                        selectedIds: state.selectedServiceIds,
                        serviceNotes: state.serviceNotes,
                        generalNoteController: _generalNoteController,
                        errorMessage: state.errorMessage,
                        onToggleService: controller.toggleService,
                        onServiceNoteChanged: controller.setServiceNote,
                        onGeneralNoteChanged: controller.setGeneralNote,
                      ),
                    1 => _BarberStep(
                        bookingContext: bookingContext,
                        selectedServices: selectedServices,
                        dateKey: state.selectedDateKey,
                        availability: availability,
                        hasAvailabilityError: availAsync.hasError,
                        onRetryAvailability: () => ref.invalidate(
                          bookingAvailabilityProvider(
                            (tenantId: widget.tenantId, queueDate: state.selectedDateKey),
                          ),
                        ),
                        isSmartDispatch: state.isSmartDispatch,
                        selectedBarberId: state.selectedBarberId,
                        onSelectSmart: controller.selectSmartDispatch,
                        onSelectFavoriteMode: () {
                          final firstOnDuty = bookingContext.barbers
                              .where((b) => b.isActive && b.isOnDuty && !b.isReserveChair)
                              .firstOrNull;
                          controller.selectFavoriteMode(defaultBarberId: firstOnDuty?.id);
                        },
                        onSelectBarber: controller.selectBarber,
                      ),
                    _ => _ScheduleStep(
                        bookingContext: bookingContext,
                        dateKeys: dateKeys,
                        selectedDateKey: state.selectedDateKey,
                        selectedSlotLabel: state.selectedSlotLabel,
                        isSmartDispatch: state.isSmartDispatch,
                        selectedBarberId: state.selectedBarberId,
                        summary: summary,
                        nowUtc: nowUtc,
                        availability: availability,
                        isLoadingAvailability: availAsync.isLoading,
                        hasAvailabilityError: availAsync.hasError,
                        onRetryAvailability: () => ref.invalidate(
                          bookingAvailabilityProvider(
                            (tenantId: widget.tenantId, queueDate: state.selectedDateKey),
                          ),
                        ),
                        onSelectDate: controller.selectDate,
                        onSelectSlot: controller.selectSlot,
                      ),
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ServiceStep extends StatelessWidget {
  const _ServiceStep({
    required this.services,
    required this.selectedIds,
    required this.serviceNotes,
    required this.generalNoteController,
    required this.onToggleService,
    required this.onServiceNoteChanged,
    required this.onGeneralNoteChanged,
    this.errorMessage,
  });

  final List<BarbershopService> services;
  final Set<String> selectedIds;
  final Map<String, String> serviceNotes;
  final TextEditingController generalNoteController;
  final String? errorMessage;
  final ValueChanged<String> onToggleService;
  final void Function(String serviceId, String note) onServiceNoteChanged;
  final ValueChanged<String> onGeneralNoteChanged;

  AppBadgeTone _complexityTone(String c) => switch (c) {
        'sedang' => AppBadgeTone.warning,
        'rumit' => AppBadgeTone.danger,
        _ => AppBadgeTone.success,
      };

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return const AppEmptyState(
        icon: Icons.content_cut_outlined,
        title: 'Katalog Layanan Kosong',
        message: 'Barbershop ini belum menambahkan layanan yang bisa dipesan online.',
      );
    }

    final grouped = <String, List<BarbershopService>>{};
    for (final service in services) {
      grouped.putIfAbsent(service.serviceGroup, () => []).add(service);
    }

    return ListView(
      key: const PageStorageKey<String>('booking_step_services'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const Text('Pilih Layanan', style: AppTypography.sectionTitle),
        const SizedBox(height: 4),
        Text(
          'Anda dapat memilih lebih dari satu layanan. Sistem memakai kerumitan tertinggi untuk estimasi Fuzzy Sugeno.',
          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('booking_general_note_field'),
          controller: generalNoteController,
          maxLength: 250,
          onChanged: onGeneralNoteChanged,
          decoration: const InputDecoration(
            hintText: 'Catatan gaya umum (opsional, mis. taper fade rapi)',
            prefixIcon: Icon(Icons.edit_note_rounded),
            counterText: '',
          ),
        ),
        if (errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            errorMessage!,
            style: AppTypography.helper.copyWith(
              color: AppColors.dangerText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 18),
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(entry.key, style: AppTypography.cardTitle),
          ),
          for (final service in entry.value) ...[
            _SelectableServiceCard(
              service: service,
              selected: selectedIds.contains(service.id),
              noteValue: serviceNotes[service.id] ?? '',
              complexityTone: _complexityTone(service.complexityClass),
              onTap: () => onToggleService(service.id),
              onNoteChanged: (note) => onServiceNoteChanged(service.id, note),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _SelectableServiceCard extends StatefulWidget {
  const _SelectableServiceCard({
    required this.service,
    required this.selected,
    required this.noteValue,
    required this.complexityTone,
    required this.onTap,
    required this.onNoteChanged,
  });

  final BarbershopService service;
  final bool selected;
  final String noteValue;
  final AppBadgeTone complexityTone;
  final VoidCallback onTap;
  final ValueChanged<String> onNoteChanged;

  @override
  State<_SelectableServiceCard> createState() => _SelectableServiceCardState();
}

class _SelectableServiceCardState extends State<_SelectableServiceCard> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.noteValue);
  }

  @override
  void didUpdateWidget(covariant _SelectableServiceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.selected && oldWidget.selected && _noteController.text.isNotEmpty) {
      _noteController.clear();
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.service;
    final borderColor = widget.selected ? AppColors.primary : AppColors.border;
    final bgColor = widget.selected
        ? AppColors.primary.withValues(alpha: 0.1)
        : AppColors.surface;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      child: InkWell(
        key: Key('booking_service_${s.id}'),
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
            border: Border.all(
              color: borderColor,
              width: widget.selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    widget.selected
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: widget.selected ? AppColors.primary : AppColors.textMuted,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(s.name, style: AppTypography.cardTitle),
                        Text(
                          s.formattedPrice,
                          style: AppTypography.tabularMetric.copyWith(
                            color: AppColors.primaryLight,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(AppTheme.chipRadius),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '~${s.baseDurationMin} mnt',
                      style: AppTypography.microBadge.copyWith(
                        color: AppColors.textSecondary,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ),
                  AppStatusBadge(
                    label: s.complexityLabel,
                    tone: widget.complexityTone,
                    compact: true,
                  ),
                ],
              ),
              if (s.barberOverrides.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final o in s.barberOverrides)
                  Text(
                    'Tarif khusus ${o.barberName}: ${formatRupiah(o.price)}',
                    style: AppTypography.helper.copyWith(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
              ],
              if (widget.selected) ...[
                const SizedBox(height: 10),
                TextField(
                  key: Key('booking_service_note_${s.id}'),
                  controller: _noteController,
                  maxLength: 120,
                  onChanged: widget.onNoteChanged,
                  decoration: const InputDecoration(
                    hintText: 'Catatan khusus layanan ini (opsional)',
                    isDense: true,
                    counterText: '',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BarberStep extends StatelessWidget {
  const _BarberStep({
    required this.bookingContext,
    required this.selectedServices,
    required this.dateKey,
    required this.availability,
    required this.hasAvailabilityError,
    required this.onRetryAvailability,
    required this.isSmartDispatch,
    required this.selectedBarberId,
    required this.onSelectSmart,
    required this.onSelectFavoriteMode,
    required this.onSelectBarber,
  });

  final BookingContextData bookingContext;
  final List<BarbershopService> selectedServices;
  final String dateKey;
  final Map<String, BarberAvailability> availability;
  final bool hasAvailabilityError;
  final VoidCallback onRetryAvailability;
  final bool isSmartDispatch;
  final String? selectedBarberId;
  final VoidCallback onSelectSmart;
  final VoidCallback onSelectFavoriteMode;
  final ValueChanged<String> onSelectBarber;

  @override
  Widget build(BuildContext context) {
    final activeBarbers = bookingContext.barbers
        .where((b) => b.isActive && b.isOnDuty && !b.isReserveChair)
        .toList(growable: false);

    if (activeBarbers.isEmpty) {
      return const AppEmptyState(
        icon: Icons.person_off_outlined,
        title: 'Belum Ada Kapster Bertugas',
        message: 'Saat ini belum ada kapster aktif yang dapat menerima antrean online.',
      );
    }

    final hasOverrides = selectedServices.any((s) => s.barberOverrides.isNotEmpty);
    final primaryService = selectedServices.isNotEmpty
        ? selectPrimaryAndAdditional(selectedServices).primary
        : bookingContext.services.firstOrNull;

    return ListView(
      key: const PageStorageKey<String>('booking_step_barber'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const Text('Siapa yang Mencukur?', style: AppTypography.sectionTitle),
        const SizedBox(height: 4),
        Text(
          'Smart Dispatch membagi antrean secara adil berdasarkan beban kerja tersisa.',
          style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),

        // Mode 1: Smart Dispatch (Default, Gratis)
        _DispatchModeCard(
          key: const Key('booking_mode_smart'),
          selected: isSmartDispatch,
          icon: Icons.auto_awesome_rounded,
          title: 'Dipilihkan Sistem (Adil & Cepat)',
          badgeLabel: 'GRATIS',
          badgeTone: AppBadgeTone.success,
          description:
              'Sistem memilih kapster dengan sisa antrean paling ringan agar waktu tunggu minimal.',
          onTap: onSelectSmart,
        ),
        const SizedBox(height: 12),

        // Mode 2: Favorite Barber
        _DispatchModeCard(
          key: const Key('booking_mode_favorite'),
          selected: !isSmartDispatch,
          icon: Icons.stars_rounded,
          title: 'Pilih Kapster Favorit',
          badgeLabel: bookingContext.barbershop.barberSelectionFee > 0
              ? '+${formatRupiah(bookingContext.barbershop.barberSelectionFee)}'
              : 'TANPA BIAYA TAMBAHAN',
          badgeTone: bookingContext.barbershop.barberSelectionFee > 0
              ? AppBadgeTone.warning
              : AppBadgeTone.primary,
          description: hasOverrides
              ? 'Pilih kapster tertentu. Beberapa layanan memiliki tarif khusus per kapster.'
              : 'Pilih langsung kapster langganan Anda dari daftar aktif di bawah.',
          onTap: onSelectFavoriteMode,
        ),
        const SizedBox(height: 20),

        if (hasAvailabilityError) ...[
          _AvailabilityWarningBanner(onRetry: onRetryAvailability),
          const SizedBox(height: 12),
        ],
        const Text('Kapster Aktif', style: AppTypography.cardTitle),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < activeBarbers.length; index++) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Builder(
                    builder: (context) {
                      final barber = activeBarbers[index];
                      final isSelected = !isSmartDispatch && selectedBarberId == barber.id;
                      final queueCount = availability[barber.id]?.activeQueueCount ?? 0;
                      final fuzzyDur = primaryService != null
                          ? calculateFuzzySugeno(
                              primaryService.complexityScore,
                              barber.speedVal,
                            ).roundedDuration
                          : 30;
                      final totalPrice = bookingContext.totalPriceForBarber(
                        selectedServices,
                        isSmartDispatch: false,
                        barberId: barber.id,
                      );

                      return Material(
                        color: isSelected
                            ? AppColors.primary.withValues(alpha: 0.12)
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                        child: InkWell(
                          key: Key('booking_barber_${barber.chairNumber}'),
                          onTap: () => onSelectBarber(barber.id),
                          borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                          child: Container(
                            width: 162,
                            constraints: const BoxConstraints(minHeight: 214),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                              border: Border.all(
                                color: isSelected ? AppColors.primary : AppColors.border,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 70,
                                  height: 70,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected ? AppColors.primary : AppColors.border,
                                      width: 2,
                                    ),
                                  ),
                                  child: AppNetworkImage(
                                    url: barber.avatarUrl,
                                    width: 70,
                                    height: 70,
                                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                                    fallbackIcon: Icons.person_rounded,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  barber.name,
                                  style: AppTypography.cardTitle.copyWith(fontSize: 14),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Kursi #${barber.chairNumber} • ~$fuzzyDur mnt',
                                  style: AppTypography.helper.copyWith(
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  hasAvailabilityError
                                      ? 'Antrean live tertunda'
                                      : '$queueCount antrean aktif',
                                  style: AppTypography.helper.copyWith(
                                    color: hasAvailabilityError
                                        ? AppColors.textMuted
                                        : (queueCount == 0
                                            ? AppColors.success
                                            : AppColors.warning),
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: AppTypography.tabular,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  formatRupiah(totalPrice),
                                  style: AppTypography.tabularMetric.copyWith(
                                    fontSize: 13,
                                    color: AppColors.primaryLight,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DispatchModeCard extends StatelessWidget {
  const _DispatchModeCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.badgeLabel,
    required this.badgeTone,
    required this.description,
    required this.onTap,
    super.key,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String badgeLabel;
  final AppBadgeTone badgeTone;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.12)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary
                      : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                ),
                child: Icon(
                  icon,
                  color: selected ? AppColors.background : AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: AppTypography.cardTitle),
                        AppStatusBadge(
                          label: badgeLabel,
                          tone: badgeTone,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: AppTypography.helper.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleStep extends StatelessWidget {
  const _ScheduleStep({
    required this.bookingContext,
    required this.dateKeys,
    required this.selectedDateKey,
    required this.selectedSlotLabel,
    required this.isSmartDispatch,
    required this.selectedBarberId,
    required this.summary,
    required this.nowUtc,
    required this.availability,
    required this.isLoadingAvailability,
    required this.hasAvailabilityError,
    required this.onRetryAvailability,
    required this.onSelectDate,
    required this.onSelectSlot,
  });

  final BookingContextData bookingContext;
  final List<String> dateKeys;
  final String selectedDateKey;
  final String? selectedSlotLabel;
  final bool isSmartDispatch;
  final String? selectedBarberId;
  final SelectionSummary summary;
  final DateTime nowUtc;
  final Map<String, BarberAvailability> availability;
  final bool isLoadingAvailability;
  final bool hasAvailabilityError;
  final VoidCallback onRetryAvailability;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<String?> onSelectSlot;

  @override
  Widget build(BuildContext context) {
    final slots = generateBookingTimeSlots(
      dateKey: selectedDateKey,
      openTime: bookingContext.barbershop.openTime,
      closeTime: bookingContext.barbershop.closeTime,
      estimatedDurationMinutes: summary.previewDurationMinutes,
      nowUtc: nowUtc,
      eligibleBarbers: summary.eligibleBarbers,
      availability: availability,
      preferredBarberId: isSmartDispatch ? null : selectedBarberId,
    );
    final hasAvailableSlot = slots.any((s) => s.isAvailable);
    final nextOpenDate = findNextOpenDateKey(
      context: bookingContext,
      dateKeys: dateKeys,
      currentDateKey: selectedDateKey,
      isSmartDispatch: isSmartDispatch,
      selectedBarberId: selectedBarberId,
    );

    final selectedSlot = selectedSlotLabel == null
        ? null
        : slots.where((s) => s.label == selectedSlotLabel).firstOrNull;
    final estimatedEnd = selectedSlot?.startUtc.add(
      Duration(minutes: summary.previewDurationMinutes),
    );

    return ListView(
      key: const PageStorageKey<String>('booking_step_schedule'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const Text('Pilih Hari', style: AppTypography.sectionTitle),
        const SizedBox(height: 12),
        SizedBox(
          height: 98,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: dateKeys.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final dateKey = dateKeys[index];
              final noonUtc = parseJakartaDateNoonUtc(dateKey);
              final weekdayKey = kIndonesianWeekdays[noonUtc.weekday - 1].key;
              final eligible = bookingContext.eligibleBarbersForDate(dateKey);
              final isDayOff = isSmartDispatch
                  ? eligible.isEmpty
                  : (selectedBarberId == null ||
                      !eligible.any((b) => b.id == selectedBarberId));
              final isSelected = dateKey == selectedDateKey;

              return Material(
                color: isSelected
                    ? AppColors.primary
                    : (isDayOff ? AppColors.surface : AppColors.surfaceElevated),
                borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                child: InkWell(
                  key: Key('booking_day_$index'),
                  onTap: () => onSelectDate(dateKey),
                  borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                  child: Container(
                    width: 68,
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : (isDayOff
                                ? AppColors.danger.withValues(alpha: 0.45)
                                : AppColors.border),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            shortIndonesianWeekday(weekdayKey),
                            style: AppTypography.helper.copyWith(
                              color: isSelected
                                  ? AppColors.background
                                  : AppColors.textMuted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${noonUtc.day}',
                            style: AppTypography.sectionTitle.copyWith(
                              color: isSelected
                                  ? AppColors.background
                                  : (isDayOff
                                      ? AppColors.textMuted
                                      : AppColors.textPrimary),
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isDayOff
                                ? 'LIBUR'
                                : shortIndonesianMonth(noonUtc.month),
                            style: AppTypography.microBadge.copyWith(
                              color: isSelected
                                  ? AppColors.background
                                  : (isDayOff
                                      ? AppColors.dangerText
                                      : AppColors.textSecondary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),

        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Text('Preferensi Jam', style: AppTypography.sectionTitle),
            if (isLoadingAvailability)
              const AppLoadingIndicator(size: 16),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Jam yang dicoret sudah lewat atau penuh. Urutan pasti dihitung otomatis oleh sistem.',
          style: AppTypography.helper,
        ),
        const SizedBox(height: 12),

        if (hasAvailabilityError) ...[
          _AvailabilityWarningBanner(onRetry: onRetryAvailability),
          const SizedBox(height: 12),
        ],
        if (summary.isDateOff)
          AppCard(
            radius: AppTheme.bannerRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppStatusBadge(
                  label: 'LIBUR',
                  tone: AppBadgeTone.danger,
                  compact: true,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Tidak ada kapster aktif pada tanggal ini.',
                  style: AppTypography.cardTitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Silakan pilih tanggal lain yang tersedia.',
                  style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                ),
                if (nextOpenDate != null) ...[
                  const SizedBox(height: 12),
                  ElevatedButton(
                    key: const Key('booking_pick_next_open_btn'),
                    onPressed: () => onSelectDate(nextOpenDate),
                    child: const Text('Pilih Hari Buka Berikutnya'),
                  ),
                ],
              ],
            ),
          )
        else ...[
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: slots.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              mainAxisExtent: 48,
            ),
            itemBuilder: (context, index) {
              final slot = slots[index];
              final isSelected = selectedSlotLabel == slot.label && slot.isAvailable;
              final fg = isSelected
                  ? AppColors.background
                  : (slot.isAvailable
                      ? AppColors.textPrimary
                      : AppColors.textMuted);

              return Material(
                color: isSelected
                    ? AppColors.primary
                    : (slot.isAvailable
                        ? AppColors.surface
                        : AppColors.background),
                borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                child: InkWell(
                  key: Key('booking_slot_${slot.label}'),
                  onTap: !slot.isAvailable
                      ? null
                      : () => onSelectSlot(isSelected ? null : slot.label),
                  borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : (slot.isAvailable
                                ? AppColors.border
                                : AppColors.border.withValues(alpha: 0.5)),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        slot.label,
                        style: AppTypography.helper.copyWith(
                          color: fg,
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          fontFeatures: AppTypography.tabular,
                          decoration: slot.isAvailable
                              ? TextDecoration.none
                              : TextDecoration.lineThrough,
                          decorationColor: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (!hasAvailableSlot && nextOpenDate != null) ...[
            const SizedBox(height: 14),
            AppCard(
              radius: AppTheme.bannerRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Slot Hari Ini Sudah Penuh / Lewat',
                    style: AppTypography.cardTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pindah ke hari buka berikutnya untuk jadwal yang lebih lega.',
                    style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    key: const Key('booking_pick_tomorrow_btn'),
                    onPressed: () => onSelectDate(nextOpenDate),
                    child: const Text('Pilih Besok'),
                  ),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 20),

        // Fuzzy Sugeno estimate summary card
        AppCard(
          key: const Key('booking_fuzzy_summary_card'),
          highlighted: true,
          radius: AppTheme.bannerRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppStatusBadge(
                label: 'ESTIMASI FUZZY SUGENO',
                tone: AppBadgeTone.primary,
                compact: true,
                showDot: true,
              ),
              const SizedBox(height: 10),
              Text(
                summary.formattedDuration,
                style: AppTypography.display.copyWith(
                  color: AppColors.primaryLight,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                estimatedEnd != null && selectedSlot != null
                    ? 'Estimasi selesai sekitar ${formatTimeWib(estimatedEnd)} bila mulai ${selectedSlot.label} WIB.'
                    : 'Dihitung dari kerumitan layanan tertinggi dan kecepatan kapster.',
                style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AvailabilityWarningBanner extends StatelessWidget {
  const _AvailabilityWarningBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('booking_availability_warning'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, size: 18, color: AppColors.warning),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Ketersediaan antrean live belum termuat. Slot akhir tetap divalidasi server.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text('Muat Ulang'),
          ),
        ],
      ),
    );
  }
}

class _WizardFooter extends StatelessWidget {
  const _WizardFooter({
    required this.summaryText,
    required this.ctaLabel,
    required this.onPressed,
    this.durationText,
  });

  final String summaryText;
  final String? durationText;
  final String ctaLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text(
                    summaryText,
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      fontFeatures: AppTypography.tabular,
                    ),
                  ),
                  if (durationText != null)
                    Text(
                      durationText!,
                      style: AppTypography.helper.copyWith(
                        color: AppColors.primaryLight,
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                key: const Key('booking_footer_cta'),
                onPressed: onPressed,
                child: Text(ctaLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
