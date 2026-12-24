import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/utils/formatters.dart';
import 'package:geges_smartbarber/core/widgets/widgets.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/bookings/domain/customer_booking.dart';

Future<bool> showCancelUnpaidDialog(
  BuildContext context,
  String ticketNumber, {
  bool isExpired = false,
}) async {
  final bodyText = isExpired
      ? 'Slot kursi akan segera dilepas. Jika kamu sudah terlanjur transfer/bayar QRIS sebelum batas waktu habis, jangan batalkan dulu dan tunggu konfirmasi kasir.'
      : 'Slot kursi akan segera dilepas kembali untuk pelanggan lain. Tindakan ini tidak dapat dibatalkan.';
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Batalkan Tiket $ticketNumber?',
      content: Text(bodyText, style: AppTypography.body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Kembali'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 44),
            backgroundColor: AppColors.dangerSolid,
            foregroundColor: AppColors.textPrimary,
          ),
          child: const Text('Ya, Batalkan'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> showWithdrawRefundDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppModalDialog(
      title: 'Tarik Pengajuan Refund?',
      content: const Text(
        'Tiketmu akan kembali aktif sebagai antrean Terjadwal dan potongan admin tidak jadi dikenakan.',
        style: AppTypography.body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: ElevatedButton.styleFrom(minimumSize: const Size(0, 44)),
          child: const Text('Ya, Tarik'),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> showRefundRequestSheet(
  BuildContext context,
  CustomerBooking booking,
) {
  return showAppBottomSheet<String>(
    context: context,
    builder: (_) => _RefundRequestForm(booking: booking),
  );
}

class _RefundRequestForm extends StatefulWidget {
  const _RefundRequestForm({required this.booking});

  final CustomerBooking booking;

  @override
  State<_RefundRequestForm> createState() => _RefundRequestFormState();
}

class _RefundRequestFormState extends State<_RefundRequestForm> {
  final TextEditingController _reasonController = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _submit() {
    final cleaned = sanitizeNoteText(_reasonController.text, maxChars: 500);
    if (cleaned.runes.length < 5) {
      setState(() {
        _validationError = 'Tuliskan alasan refund minimal 5 karakter.';
      });
      return;
    }
    Navigator.of(context).pop(cleaned);
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.booking.previewRefundAmounts();
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Ajukan Refund 10%', style: AppTypography.sectionTitle),
          const SizedBox(height: 6),
          Text(
            'Sesuai kebijakan layanan, pengajuan refund sebelum check-in dikenakan biaya admin 10%.',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.bannerRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                _SheetRow(label: 'Total Dibayar', value: formatRupiah(preview.total)),
                const SizedBox(height: 6),
                _SheetRow(
                  label: 'Potongan Admin (10%)',
                  value: '-${formatRupiah(preview.adminFee)}',
                  valueColor: AppColors.warning,
                ),
                const Divider(color: AppColors.border, height: 16),
                _SheetRow(
                  label: 'Dana Kembali',
                  value: formatRupiah(preview.netRefund),
                  valueColor: AppColors.success,
                  bold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('refund_reason_field'),
            controller: _reasonController,
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: 'Alasan Pembatalan / Refund',
              hintText: 'Contoh: Ada keperluan mendadak di kantor',
              errorText: _validationError,
            ),
            onChanged: (_) {
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            key: const Key('refund_submit_btn'),
            onPressed: _submit,
            child: const Text('Kirim Pengajuan Refund'),
          ),
        ],
      ),
    );
  }
}

Future<({int stars, String feedback})?> showBookingRatingSheet(
  BuildContext context,
  String tenantName,
) {
  return showAppBottomSheet<({int stars, String feedback})>(
    context: context,
    builder: (_) => _BookingRatingForm(tenantName: tenantName),
  );
}

class _BookingRatingForm extends StatefulWidget {
  const _BookingRatingForm({required this.tenantName});

  final String tenantName;

  @override
  State<_BookingRatingForm> createState() => _BookingRatingFormState();
}

class _BookingRatingFormState extends State<_BookingRatingForm> {
  int _selectedStars = 0;
  final TextEditingController _feedbackController = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_selectedStars < 1 || _selectedStars > 5) {
      setState(() {
        _validationError = 'Pilih minimal 1 bintang terlebih dahulu.';
      });
      return;
    }
    Navigator.of(context).pop((
      stars: _selectedStars,
      feedback: sanitizeNoteText(_feedbackController.text, maxChars: 500),
    ),);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Beri Rating ${widget.tenantName}', style: AppTypography.sectionTitle),
          const SizedBox(height: 6),
          Text(
            'Masukanmu membantu kapster menjaga kualitas layanan.',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var star = 1; star <= 5; star++)
                IconButton(
                  key: Key('rating_star_$star'),
                  tooltip: '$star bintang',
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() {
                      _selectedStars = star;
                      _validationError = null;
                    });
                  },
                  iconSize: 38,
                  icon: Icon(
                    star <= _selectedStars ? Icons.star_rounded : Icons.star_outline_rounded,
                    color: star <= _selectedStars ? AppColors.primary : AppColors.textMuted,
                  ),
                ),
            ],
          ),
          if (_validationError != null)
            Text(
              _validationError!,
              textAlign: TextAlign.center,
              style: AppTypography.helper.copyWith(color: AppColors.dangerText),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('rating_feedback_field'),
            controller: _feedbackController,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Ulasan (Opsional)',
              hintText: 'Ceritakan pengalaman cukurmu...',
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            key: const Key('rating_submit_btn'),
            onPressed: _submit,
            child: const Text('Kirim Rating'),
          ),
        ],
      ),
    );
  }
}

Future<String?> showRescheduleBookingSheet(
  BuildContext context,
  CustomerBooking booking, {
  DateTime? nowUtc,
}) {
  return showAppBottomSheet<String>(
    context: context,
    builder: (_) => _RescheduleBookingForm(
      booking: booking,
      nowUtc: (nowUtc ?? DateTime.now()).toUtc(),
    ),
  );
}

class _RescheduleBookingForm extends StatefulWidget {
  const _RescheduleBookingForm({
    required this.booking,
    required this.nowUtc,
  });

  final CustomerBooking booking;
  final DateTime nowUtc;

  @override
  State<_RescheduleBookingForm> createState() => _RescheduleBookingFormState();
}

class _RescheduleBookingFormState extends State<_RescheduleBookingForm> {
  late final List<String> _options = buildNext14JakartaDates(widget.nowUtc)
      .where((dateKey) => dateKey != widget.booking.queueDate)
      .toList(growable: false);
  String? _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedDate = _options.isNotEmpty ? _options.first : null;
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Ubah Jadwal Gratis (1x)', style: AppTypography.sectionTitle),
          const SizedBox(height: 6),
          Text(
            'Pilih tanggal baru tanpa potongan biaya admin 10%. Berlaku minimal 2 jam sebelum giliran.',
            style: AppTypography.helper.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final dateKey in _options)
                ChoiceChip(
                  key: Key('reschedule_date_$dateKey'),
                  label: Text(formatIndonesianDateLong(dateKey)),
                  selected: _selectedDate == dateKey,
                  selectedColor: AppColors.primary.withValues(alpha: 0.22),
                  onSelected: (_) => setState(() => _selectedDate = dateKey),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            key: const Key('reschedule_confirm_btn'),
            onPressed: _selectedDate == null
                ? null
                : () => Navigator.of(context).pop(_selectedDate),
            child: const Text('Konfirmasi Jadwal Baru'),
          ),
        ],
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppTypography.helper)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.body.copyWith(
              fontFamily: AppTypography.monoFamily,
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: AppTypography.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
