import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/motion/app_motion.dart';
import 'package:geges_smartbarber/core/routing/app_routes.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/booking/domain/fuzzy_sugeno.dart';
import 'package:geges_smartbarber/features/booking/presentation/widgets/booking_stepper_header.dart';
import 'package:geges_smartbarber/features/customer/domain/barbershop.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/domain/partner_queue_models.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/providers/partner_queue_providers.dart';
import 'package:geges_smartbarber/features/partner_queue/presentation/widgets/manual_booking_success_sheet.dart';
import 'package:go_router/go_router.dart';

class ManualBookingScreen extends ConsumerStatefulWidget {
  const ManualBookingScreen({
    super.key,
    this.openedFromLiveQueue = false,
  });

  final bool openedFromLiveQueue;

  @override
  ConsumerState<ManualBookingScreen> createState() => _ManualBookingScreenState();
}

class _ManualBookingScreenState extends ConsumerState<ManualBookingScreen> {
  late final TextEditingController _nameController;
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  bool _isSheetOpen = false;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(manualBookingWizardProvider);
    _nameController = TextEditingController(text: initial.customerName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit(BookingContextData bookingContext) async {
    if (_isSheetOpen) return;
    final wizard = ref.read(manualBookingWizardProvider);
    final selectedMethod = wizard.paymentMethod;
    final cleanName = sanitizeNoteText(wizard.customerName, maxChars: 120);
    final displayName = cleanName.isNotEmpty
        ? cleanName
        : generateWalkInGuestName(ref.read(clockNowProvider)());

    final result = await ref
        .read(manualBookingWizardProvider.notifier)
        .submit(bookingContext, customerNameOverride: displayName);
    if (result == null || !mounted) return;

    _isSheetOpen = true;
    ManualBookingSuccessAction? action;
    try {
      action = await showManualBookingSuccessSheet(
        context,
        result: result,
        paymentMethod: selectedMethod,
        customerName: displayName,
      );
    } finally {
      _isSheetOpen = false;
    }

    if (!mounted) return;
    if (action == ManualBookingSuccessAction.openLiveQueue) {
      ref.read(partnerLiveQueueDateProvider.notifier).state = result.queueDate;
      if (widget.openedFromLiveQueue && Navigator.of(context).canPop()) {
        context.pop();
        return;
      }
      context.pushReplacement(AppRoutes.partnerLiveQueue);
      return;
    }
    ref.read(manualBookingWizardProvider.notifier).resetForNextWalkIn();
    final nextState = ref.read(manualBookingWizardProvider);
    _nameController.text = nextState.customerName;
    _phoneController.clear();
    _notesController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final contextAsync = ref.watch(manualBookingContextProvider);
    final state = ref.watch(manualBookingWizardProvider);
    final controller = ref.read(manualBookingWizardProvider.notifier);
    final nowUtc = ref.watch(clockNowProvider)().toUtc();
    final dateKeys = buildNext14JakartaDates(nowUtc).take(7).toList(growable: false);
    final staffUser = ref.watch(authUserProvider).valueOrNull;

    ref.listen<ManualBookingWizardState>(
      manualBookingWizardProvider,
      (previous, next) {
        final err = next.errorMessage;
        if (err != null && err != previous?.errorMessage) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(err), backgroundColor: AppColors.dangerSolid),
            );
          controller.clearError();
        }
      },
    );

    return PopScope(
      canPop: state.currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && state.currentStep > 0) {
          controller.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: context.appBackground,
        appBar: AppBar(title: const Text('Booking Manual (Walk-In)')),
        body: SafeArea(
          bottom: false,
          child: contextAsync.when(
            loading: () => const AppListCardSkeleton(),
            error: (error, _) {
              final failure = PartnerQueueFailure.fromError(error);
              final authBlocked = failure.isAuthBlocked;
              return AppErrorView(
                title: 'Gagal Memuat Katalog Toko',
                message: failure.message,
                retryLabel: authBlocked ? 'Keluar' : 'Coba Lagi',
                onRetry: () {
                  if (authBlocked) {
                    unawaited(ref.read(authActionProvider.notifier).signOut());
                    return;
                  }
                  ref.invalidate(manualBookingContextProvider);
                },
              );
            },
            data: (bookingContext) {
              if (bookingContext == null) {
                return AppErrorView(
                  title: 'Toko Tidak Ditemukan',
                  message: 'Data toko tidak tersedia untuk booking walk-in.',
                  retryLabel: 'Kembali',
                  onRetry: () => context.pop(),
                );
              }
              final shop = bookingContext.barbershop;
              if (!shop.isActive) {
                return AppErrorView(
                  title: 'Toko Dinonaktifkan',
                  message:
                      'Toko sedang dinonaktifkan oleh pengelola platform dan belum bisa membuat tiket baru.',
                  retryLabel: 'Kembali',
                  onRetry: () => context.pop(),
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
                includeReserveChairs: !state.isSmartDispatch,
              );
              final availAsync = ref.watch(
                manualBookingAvailabilityProvider(state.selectedDateKey),
              );
              final availability = availAsync.valueOrNull ?? const <String, BarberAvailability>{};
              final availabilityFailed = availAsync.hasError;
              final availabilityLoading = availAsync.isLoading && !availAsync.hasValue;
              final trimmedStaff = staffUser?.fullName.trim() ?? '';
              final cashierLabel = trimmedStaff.isNotEmpty ? trimmedStaff : 'Kasir';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BookingStepperHeader(
                    currentStep: state.currentStep,
                    onStepTap: controller.goToStep,
                  ),
                  if (!shop.isOpen)
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
                        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Toko ditandai Tutup untuk online — walk-in di kasir tetap aktif.',
                              style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: AppMotion.reduceMotion(context)
                          ? Duration.zero
                          : AppMotion.partnerFade,
                      switchInCurve: AppMotion.partnerCurve,
                      switchOutCurve: AppMotion.partnerCurve,
                      child: KeyedSubtree(
                        key: ValueKey<int>(state.currentStep),
                        child: switch (state.currentStep) {
                          0 => _StepServices(
                              services: bookingContext.services,
                              selectedIds: state.selectedServiceIds,
                              onToggle: controller.toggleService,
                            ),
                          1 => _StepBarbers(
                              contextData: bookingContext,
                              selectedServices: selectedServices,
                              dateKey: state.selectedDateKey,
                              isSmartDispatch: state.isSmartDispatch,
                              selectedBarberId: state.selectedBarberId,
                              availability: availability,
                              onSelectSmartDispatch: controller.selectSmartDispatch,
                              onSelectBarber: controller.selectBarber,
                            ),
                          _ => _StepScheduleAndPay(
                              bookingContext: bookingContext,
                              selectedServices: selectedServices,
                              summary: summary,
                              state: state,
                              dateKeys: dateKeys,
                              todayKey: dateKeys.first,
                              nowUtc: nowUtc,
                              availability: availability,
                              availabilityFailed: availabilityFailed,
                              availabilityLoading: availabilityLoading,
                              nameController: _nameController,
                              phoneController: _phoneController,
                              notesController: _notesController,
                              cashierName: cashierLabel,
                              onSelectDate: controller.selectDate,
                              onSelectSlot: controller.selectSlot,
                              onNameChanged: controller.setCustomerName,
                              onPhoneChanged: controller.setCustomerPhone,
                              onNotesChanged: controller.setNotes,
                              onPaymentMethodChanged: controller.setPaymentMethod,
                            ),
                        },
                      ),
                    ),
                  ),
                  _BottomActionBar(
                    step: state.currentStep,
                    selectedCount: selectedServices.length,
                    summary: summary,
                    isSubmitting: state.isSubmitting,
                    onBack: controller.previousStep,
                    onNext: () {
                      if (state.currentStep == 0) {
                        if (selectedServices.isEmpty) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('Pilih minimal satu layanan terlebih dahulu.'),
                                backgroundColor: AppColors.dangerSolid,
                              ),
                            );
                          return;
                        }
                        controller.nextStep();
                        return;
                      }
                      if (state.currentStep == 1) {
                        if (!state.isSmartDispatch &&
                            (state.selectedBarberId == null || state.selectedBarberId!.isEmpty)) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('Pilih Smart Dispatch atau salah satu kapster.'),
                                backgroundColor: AppColors.dangerSolid,
                              ),
                            );
                          return;
                        }
                        controller.nextStep();
                        return;
                      }
                      unawaited(_submit(bookingContext));
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StepServices extends StatelessWidget {
  const _StepServices({
    required this.services,
    required this.selectedIds,
    required this.onToggle,
  });

  final List<BarbershopService> services;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return const AppEmptyState(
        icon: Icons.content_cut_rounded,
        title: 'Belum Ada Layanan Aktif',
        message: 'Tambahkan layanan terlebih dahulu di menu Layanan.',
      );
    }

    final groups = <String, List<BarbershopService>>{};
    for (final s in services) {
      groups.putIfAbsent(s.serviceGroup, () => []).add(s);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        const Text(
          'Pilih layanan tamu (boleh lebih dari 1)',
          style: AppTypography.sectionTitle,
        ),
        const SizedBox(height: 10),
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Text(entry.key.toUpperCase(), style: AppTypography.microBadge),
          ),
          for (final service in entry.value) ...[
            _ServiceTile(
              service: service,
              selected: selectedIds.contains(service.id),
              onTap: () => onToggle(service.id),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.service,
    required this.selected,
    required this.onTap,
  });

  final BarbershopService service;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        key: Key('mb_service_${service.id}'),
        highlighted: selected,
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: selected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(service.name, style: AppTypography.cardTitle),
                  const SizedBox(height: 2),
                  Text(
                    '~${service.baseDurationMin} mnt · Kelas ${service.complexityClass}',
                    style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
                  ),
                  if (service.barberOverrides.isNotEmpty)
                    Text(
                      'Tarif khusus kapster tersedia',
                      style: AppTypography.helper.copyWith(color: AppColors.primaryLight),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  formatRupiah(service.price),
                  maxLines: 1,
                  style: AppTypography.monoMetric.copyWith(
                    fontSize: 15,
                    color: AppColors.primaryLight,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

class _StepBarbers extends StatelessWidget {
  const _StepBarbers({
    required this.contextData,
    required this.selectedServices,
    required this.dateKey,
    required this.isSmartDispatch,
    required this.selectedBarberId,
    required this.availability,
    required this.onSelectSmartDispatch,
    required this.onSelectBarber,
  });

  final BookingContextData contextData;
  final List<BarbershopService> selectedServices;
  final String dateKey;
  final bool isSmartDispatch;
  final String? selectedBarberId;
  final Map<String, BarberAvailability> availability;
  final VoidCallback onSelectSmartDispatch;
  final ValueChanged<String> onSelectBarber;

  @override
  Widget build(BuildContext context) {
    final primary = selectedServices.isEmpty
        ? null
        : selectPrimaryAndAdditional(selectedServices).primary;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        const Text('Pilih mode penempatan kursi', style: AppTypography.sectionTitle),
        const SizedBox(height: 10),
        AppCard(
          key: const Key('mb_smart_dispatch_card'),
          highlighted: isSmartDispatch,
          onTap: onSelectSmartDispatch,
          child: Row(
            children: [
              Icon(
                isSmartDispatch
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: isSmartDispatch ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Smart Dispatch (Tercepat)', style: AppTypography.cardTitle),
                    SizedBox(height: 2),
                    Text(
                      'Otomatis pilih kapster dengan beban antrean tercepat & tanpa biaya pilih.',
                      style: AppTypography.helper,
                    ),
                  ],
                ),
              ),
              const AppStatusBadge(
                label: 'Default',
                tone: AppBadgeTone.primary,
                compact: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text('Atau pilih kapster manual', style: AppTypography.cardTitle),
        const SizedBox(height: 8),
        for (final barber in contextData.barbers) ...[
          () {
            final offDates = contextData.offDatesByBarber[barber.id] ?? const <String>{};
            final isEligible = barber.isEligibleOnDate(
              dateKey: dateKey,
              offDates: offDates,
              tenantDefaultOffDay: contextData.barbershop.defaultOffDay,
              allowReserveChair: true,
            );
            final avail = availability[barber.id];
            final queueCount = avail?.activeQueueCount ?? 0;
            final price = selectedServices.isEmpty
                ? 0.0
                : contextData.totalPriceForBarber(
                    selectedServices,
                    isSmartDispatch: false,
                    barberId: barber.id,
                  );
            final fuzzyMin = primary == null
                ? 0
                : calculateFuzzySugeno(primary.complexityScore, barber.speedVal).roundedDuration;
            final isSelected = !isSmartDispatch && selectedBarberId == barber.id;

            return Opacity(
              opacity: isEligible ? 1 : 0.45,
              child: AppCard(
                key: Key('mb_barber_${barber.id}'),
                highlighted: isSelected,
                onTap: isEligible ? () => onSelectBarber(barber.id) : null,
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: isSelected ? AppColors.primary : AppColors.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Kursi #${barber.chairNumber} · ${barber.name}',
                                style: AppTypography.cardTitle,
                              ),
                              if (barber.isReserveChair)
                                const AppStatusBadge(
                                  label: 'Cadangan',
                                  tone: AppBadgeTone.info,
                                  compact: true,
                                ),
                              if (!isEligible)
                                const AppStatusBadge(
                                  label: 'Libur / Off',
                                  tone: AppBadgeTone.danger,
                                  compact: true,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$queueCount antrean aktif · ~$fuzzyMin mnt',
                            style: AppTypography.helper.copyWith(
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          formatRupiah(price),
                          maxLines: 1,
                          style: AppTypography.monoMetric.copyWith(
                            fontSize: 15,
                            color: AppColors.primaryLight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }(),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _StepScheduleAndPay extends StatelessWidget {
  const _StepScheduleAndPay({
    required this.bookingContext,
    required this.selectedServices,
    required this.summary,
    required this.state,
    required this.dateKeys,
    required this.todayKey,
    required this.nowUtc,
    required this.availability,
    required this.availabilityFailed,
    required this.availabilityLoading,
    required this.nameController,
    required this.phoneController,
    required this.notesController,
    required this.cashierName,
    required this.onSelectDate,
    required this.onSelectSlot,
    required this.onNameChanged,
    required this.onPhoneChanged,
    required this.onNotesChanged,
    required this.onPaymentMethodChanged,
  });

  final BookingContextData bookingContext;
  final List<BarbershopService> selectedServices;
  final SelectionSummary summary;
  final ManualBookingWizardState state;
  final List<String> dateKeys;
  final String todayKey;
  final DateTime nowUtc;
  final Map<String, BarberAvailability> availability;
  final bool availabilityFailed;
  final bool availabilityLoading;
  final TextEditingController nameController;
  final TextEditingController phoneController;
  final TextEditingController notesController;
  final String cashierName;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<String?> onSelectSlot;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String> onPhoneChanged;
  final ValueChanged<String> onNotesChanged;
  final ValueChanged<String> onPaymentMethodChanged;

  @override
  Widget build(BuildContext context) {
    final slots = generateBookingTimeSlots(
      dateKey: state.selectedDateKey,
      openTime: bookingContext.barbershop.openTime,
      closeTime: bookingContext.barbershop.closeTime,
      estimatedDurationMinutes: summary.previewDurationMinutes,
      nowUtc: nowUtc,
      eligibleBarbers: summary.eligibleBarbers,
      availability: availability,
      preferredBarberId: state.isSmartDispatch ? null : state.selectedBarberId,
    );
    final busyCount = slots.where((s) => !s.isPast && s.isBusy).length;
    final nextFreeSlot = slots.where((s) => s.isAvailable).firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        const Text('Tanggal Kunjungan', style: AppTypography.cardTitle),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final key in dateKeys) ...[
                () {
                  final noon = parseJakartaDateNoonUtc(key);
                  final label = key == todayKey
                      ? 'Hari Ini'
                      : '${shortIndonesianWeekday(jakartaWeekdayKey(key))} ${noon.day} ${shortIndonesianMonth(noon.month)}';
                  final selected = key == state.selectedDateKey;
                  return ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    onSelected: (_) => onSelectDate(key),
                    selectedColor: AppColors.primary.withValues(alpha: 0.22),
                    side: BorderSide(
                      color: selected ? AppColors.primary : context.appBorder,
                    ),
                  );
                }(),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.appSurface,
            borderRadius: BorderRadius.circular(AppTheme.tileRadius),
            border: Border.all(color: context.appBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                availabilityLoading
                    ? 'Memuat kepadatan slot antrean...'
                    : availabilityFailed
                        ? 'Gagal memuat slot terbaru — antrean tetap diproses oleh server.'
                        : busyCount == 0
                            ? 'Tidak ada slot bentrok terdeteksi.'
                            : '$busyCount slot sedang padat · Slot kosong terdekat: ${nextFreeSlot?.label ?? "Tidak ada"} WIB',
                style: AppTypography.helper.copyWith(
                  color: availabilityFailed
                      ? AppColors.warning
                      : availabilityLoading
                          ? AppColors.textMuted
                          : (busyCount == 0 ? AppColors.success : AppColors.warning),
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              if (!availabilityFailed && !availabilityLoading && slots.any((s) => s.isAvailable)) ...[
                const SizedBox(height: 8),
                const Text(
                  'Preferensi jam (disimpan sebagai catatan):',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final slot in slots.where((s) => s.isAvailable).take(6))
                      ChoiceChip(
                        label: Text(slot.label),
                        selected: state.selectedSlotLabel == slot.label,
                        onSelected: (selected) => onSelectSlot(selected ? slot.label : null),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text('Data Tamu', style: AppTypography.cardTitle),
        const SizedBox(height: 8),
        TextField(
          key: const Key('mb_customer_name_field'),
          controller: nameController,
          maxLength: 120,
          onChanged: onNameChanged,
          decoration: InputDecoration(
            labelText: 'Nama tamu (default otomatis)',
            suffixIcon: IconButton(
              tooltip: 'Kosongkan nama',
              onPressed: () {
                nameController.clear();
                onNameChanged('');
              },
              icon: const Icon(Icons.clear_rounded),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('mb_customer_phone_field'),
          controller: phoneController,
          maxLength: 32,
          keyboardType: TextInputType.phone,
          onChanged: onPhoneChanged,
          decoration: const InputDecoration(
            labelText: 'No. HP / WA (opsional)',
            hintText: 'Contoh: 0812xxxxxxxx',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('mb_notes_field'),
          controller: notesController,
          maxLines: 2,
          maxLength: 250,
          onChanged: onNotesChanged,
          decoration: const InputDecoration(
            labelText: 'Catatan gaya / permintaan (opsional)',
          ),
        ),
        const SizedBox(height: 14),
        const Text('Metode Pembayaran', style: AppTypography.cardTitle),
        const SizedBox(height: 8),
        _PaymentOptionCard(
          key: const Key('mb_pay_cash'),
          selected: state.paymentMethod == 'cash',
          title: 'Tunai',
          subtitle: 'Langsung ditandai lunas & masuk antrean hadir',
          badge: 'Default',
          onTap: () => onPaymentMethodChanged('cash'),
        ),
        const SizedBox(height: 8),
        _PaymentOptionCard(
          key: const Key('mb_pay_qris'),
          selected: state.paymentMethod == 'qris',
          title: 'QRIS Dinamis',
          subtitle: 'Tampilkan kode QR sesuai nominal pas di layar kasir',
          onTap: () => onPaymentMethodChanged('qris'),
        ),
        const SizedBox(height: 8),
        _PaymentOptionCard(
          key: const Key('mb_pay_transfer'),
          selected: state.paymentMethod == 'transfer_manual',
          title: 'Transfer Manual',
          subtitle: 'Masuk antrean hadir, verifikasi lunas di menu Verifikasi Bayar',
          onTap: () => onPaymentMethodChanged('transfer_manual'),
        ),
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Ringkasan Walk-In', style: AppTypography.cardTitle),
              const SizedBox(height: 6),
              Text(
                '${selectedServices.length} layanan · ${summary.formattedDuration}',
                style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
              ),
              const SizedBox(height: 4),
              Text(
                'Estimasi tagihan: ${summary.formattedPrice}',
                style: AppTypography.body.copyWith(
                  color: AppColors.primaryLight,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Dicatat oleh: $cashierName',
                style: AppTypography.helper,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PaymentOptionCard extends StatelessWidget {
  const _PaymentOptionCard({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
    this.badge,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        highlighted: selected,
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: selected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(title, style: AppTypography.cardTitle)),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        AppStatusBadge(label: badge!, tone: AppBadgeTone.success, compact: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppTypography.helper),
                ],
              ),
            ),
          ],
        ),
      );
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.step,
    required this.selectedCount,
    required this.summary,
    required this.isSubmitting,
    required this.onBack,
    required this.onNext,
  });

  final int step;
  final int selectedCount;
  final SelectionSummary summary;
  final bool isSubmitting;
  final VoidCallback onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final nextLabel = switch (step) {
      0 => 'Lanjut ke Kapster',
      1 => 'Lanjut ke Jadwal',
      _ => isSubmitting ? 'Membuat Tiket...' : 'Buat Tiket Walk-In',
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appSurface,
        border: Border(top: BorderSide(color: context.appBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selectedCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$selectedCount layanan · ${summary.formattedDuration}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.helper.copyWith(fontFeatures: AppTypography.tabular),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          summary.formattedPrice,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: AppTypography.monoMetric.copyWith(
                            fontSize: 15,
                            color: AppColors.primaryLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  if (step > 0) ...[
                    OutlinedButton(
                      key: const Key('mb_back_btn'),
                      onPressed: isSubmitting ? null : onBack,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(88, 48)),
                      child: const Text('Kembali'),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      key: step == 2 ? const Key('mb_submit_btn') : const Key('mb_next_btn'),
                      onPressed: isSubmitting ? null : onNext,
                      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                      child: Text(nextLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
