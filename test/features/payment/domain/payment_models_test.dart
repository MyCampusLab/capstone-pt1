import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/booking/domain/booking_models.dart';
import 'package:geges_smartbarber/features/payment/data/payment_media_service.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:geges_smartbarber/features/payment/presentation/providers/payment_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PaymentSession _makeSession({
  PaymentStatus paymentStatus = PaymentStatus.pending,
  String reservationStatus = 'waiting',
  bool proofLocked = false,
  DateTime? expiresAt,
  String? rejectionReason,
  String? qrisDynamicPayload = '000201010212...',
  BankAccountInfo? bankAccountInfo,
}) =>
    PaymentSession(
      reservationId: '44444444-4444-4444-8444-444444444401',
      paymentId: '55555555-5555-4555-8555-555555555501',
      tenantId: '11111111-1111-4111-8111-111111111101',
      tenantName: 'Febrian Barbershop',
      barberId: '22222222-2222-4222-8222-222222220101',
      barberName: 'Febrian (Febri)',
      chairNumber: 1,
      serviceName: 'Gentleman Cut',
      queueDate: '2026-12-20',
      ticketNumber: 'S-01',
      reservationStatus: reservationStatus,
      paymentMethod: PaymentMethodType.qris,
      paymentStatus: paymentStatus,
      baseAmount: 45000,
      uniqueCode: 23,
      amount: 45023,
      estimatedDuration: 47,
      estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
      expiresAt: expiresAt,
      qrisDynamicPayload: qrisDynamicPayload,
      bankAccountInfo: bankAccountInfo,
      proofLocked: proofLocked,
      rejectionReason: rejectionReason,
    );

void main() {
  group('PaymentStatus and PaymentMethodType parsing', () {
    test('maps database strings and defaults safely', () {
      expect(PaymentStatus.fromRaw('pending'), PaymentStatus.pending);
      expect(PaymentStatus.fromRaw('proof_submitted'), PaymentStatus.proofSubmitted);
      expect(PaymentStatus.fromRaw('verified'), PaymentStatus.verified);
      expect(PaymentStatus.fromRaw('paid'), PaymentStatus.verified);
      expect(PaymentStatus.fromRaw('rejected'), PaymentStatus.rejected);
      expect(PaymentStatus.fromRaw('expired'), PaymentStatus.expired);
      expect(PaymentStatus.fromRaw('refunded'), PaymentStatus.refunded);
      expect(PaymentStatus.fromRaw('unknown'), PaymentStatus.pending);

      expect(PaymentMethodType.fromRaw('qris'), PaymentMethodType.qris);
      expect(PaymentMethodType.fromRaw('transfer_manual'), PaymentMethodType.transferManual);
      expect(PaymentMethodType.fromRaw('cash'), PaymentMethodType.cash);
      expect(PaymentMethodType.fromRaw(null), PaymentMethodType.qris);
    });
  });

  group('BankAccountInfo.fromMap', () {
    test('parses snake_case and camelCase formats', () {
      final snake = BankAccountInfo.fromMap(const {
        'bank_name': 'BRI',
        'account_number': '1234567890',
        'account_holder': 'Hanifan Qalbin Prasetyo',
      });
      expect(snake.isComplete, isTrue);
      expect(snake.bankName, 'BRI');
      expect(snake.accountNumber, '1234567890');
      expect(snake.accountHolder, 'Hanifan Qalbin Prasetyo');

      final camel = BankAccountInfo.fromMap(const {
        'bankName': 'Mandiri',
        'rekening': '9988776655',
        'holder_name': 'Riyanto',
      });
      expect(camel.isComplete, isTrue);
      expect(camel.bankName, 'Mandiri');
      expect(camel.accountNumber, '9988776655');
      expect(camel.accountHolder, 'Riyanto');
    });

    test('marks null or incomplete maps as incomplete', () {
      expect(BankAccountInfo.fromMap(null).isComplete, isFalse);
      expect(BankAccountInfo.fromMap(const {'bank_name': 'BCA'}).isComplete, isFalse);
      expect(BankAccountInfo.fromMap(const {'account_number': '123'}).isComplete, isFalse);
    });
  });

  group('PaymentSession state helpers', () {
    final nowUtc = DateTime.utc(2026, 12, 20, 3, 15);

    test('hydrates from BookingResult cleanly', () {
      final booking = BookingResult(
        reservationId: 'res-1',
        paymentId: 'pay-1',
        tenantId: 'ten-1',
        barberId: 'bar-1',
        barberName: 'Ferdi',
        chairNumber: 2,
        serviceId: 'svc-1',
        serviceName: 'Gentleman Cut',
        queueDate: '2026-12-20',
        ticketNumber: 'S-05',
        status: 'waiting',
        paymentStatus: 'pending',
        baseAmount: 40000,
        uniqueCode: 12,
        expectedAmount: 40012,
        estimatedDuration: 35,
        fuzzyCrispDuration: 34.8,
        estimatedStartTime: DateTime.utc(2026, 12, 20, 4),
        expiresAt: nowUtc.add(const Duration(minutes: 15)),
        qrisDynamicPayload: '000201...',
      );
      final session = PaymentSession.fromBookingResult(booking);
      expect(session.ticketNumber, 'S-05');
      expect(session.amount, 40012);
      expect(session.uniqueCode, 12);
      expect(session.proofLocked, isFalse);
      expect(session.canUploadProofAt(nowUtc), isTrue);
      expect(session.needsCountdownAt(nowUtc), isTrue);
    });

    test('formats countdown and flags < 5 min urgency', () {
      expect(PaymentSession.formatCountdown(const Duration(minutes: 14, seconds: 5)), '14:05');
      expect(PaymentSession.formatCountdown(const Duration(seconds: -3)), '00:00');
      expect(PaymentSession.isCountdownUrgent(const Duration(minutes: 4, seconds: 59)), isTrue);
      expect(PaymentSession.isCountdownUrgent(const Duration(minutes: 5)), isFalse);
    });

    test('enforces proof_locked, local expiry, and rejection resubmission', () {
      final activePending = _makeSession(expiresAt: nowUtc.add(const Duration(minutes: 10)));
      expect(activePending.isExpiredAt(nowUtc), isFalse);
      expect(activePending.canUploadProofAt(nowUtc), isTrue);
      expect(activePending.needsCountdownAt(nowUtc), isTrue);

      final lockedPending = _makeSession(
        proofLocked: true,
        expiresAt: nowUtc.add(const Duration(minutes: 10)),
      );
      expect(lockedPending.canUploadProofAt(nowUtc), isFalse);
      expect(lockedPending.needsCountdownAt(nowUtc), isFalse);

      final locallyExpired = _makeSession(expiresAt: nowUtc);
      expect(locallyExpired.isExpiredAt(nowUtc), isTrue);
      expect(locallyExpired.canUploadProofAt(nowUtc), isFalse);
      expect(locallyExpired.needsCountdownAt(nowUtc), isFalse);

      final submitted = _makeSession(
        paymentStatus: PaymentStatus.proofSubmitted,
        proofLocked: true,
        expiresAt: nowUtc.subtract(const Duration(minutes: 10)),
      );
      expect(submitted.isProofSubmitted, isTrue);
      expect(submitted.isExpiredAt(nowUtc), isFalse);
      expect(submitted.canUploadProofAt(nowUtc), isFalse);

      // Rejected payment allows re-upload within its 15-minute grace window and expires after.
      final rejectedWithinGrace = _makeSession(
        paymentStatus: PaymentStatus.rejected,
        rejectionReason: 'Nominal kurang Rp 23',
        expiresAt: nowUtc.add(const Duration(minutes: 10)),
      );
      expect(rejectedWithinGrace.isRejected, isTrue);
      expect(rejectedWithinGrace.isExpiredAt(nowUtc), isFalse);
      expect(rejectedWithinGrace.canUploadProofAt(nowUtc), isTrue);
      expect(rejectedWithinGrace.needsCountdownAt(nowUtc), isTrue);

      final rejectedPastGrace = _makeSession(
        paymentStatus: PaymentStatus.rejected,
        rejectionReason: 'Nominal kurang Rp 23',
        expiresAt: nowUtc.subtract(const Duration(minutes: 5)),
      );
      expect(rejectedPastGrace.isRejected, isTrue);
      expect(rejectedPastGrace.isExpiredAt(nowUtc), isTrue);
      expect(rejectedPastGrace.canUploadProofAt(nowUtc), isFalse);
      expect(rejectedPastGrace.needsCountdownAt(nowUtc), isFalse);

      final verified = _makeSession(paymentStatus: PaymentStatus.verified);
      expect(verified.isVerified, isTrue);
      expect(verified.canUploadProofAt(nowUtc), isFalse);

      final refunded = _makeSession(
        paymentStatus: PaymentStatus.refunded,
        reservationStatus: 'cancelled',
      );
      expect(refunded.isVerified, isFalse);
      expect(refunded.isRefunded, isTrue);
      expect(refunded.isExpiredAt(nowUtc), isFalse);
      expect(refunded.canUploadProofAt(nowUtc), isFalse);
    });

    test('computes KB label for picked proof image', () {
      final proof = PickedProofImage(
        bytes: Uint8List(81920),
        fileName: 'struk.jpg',
        mimeType: 'image/jpeg',
      );
      expect(proof.sizeLabelKb, '~80 KB');
    });
  });

  group('PaymentFailure.fromError', () {
    test('maps every Migration 8 SQL error code to Indonesian message', () {
      final cases = <String, String>{
        'payment_expired': 'payment_expired',
        'payment_already_verified': 'payment_already_verified',
        'proof_already_submitted': 'proof_already_submitted',
        'payment_amount_conflict': 'payment_amount_conflict',
        'forbidden_payment_access': 'forbidden_payment_access',
        'reservation_not_waiting': 'reservation_not_waiting',
        'proof_file_not_found': 'proof_file_not_found',
        'invalid_proof_path': 'invalid_proof_path',
        'account_suspended': 'account_suspended',
        'unauthenticated': 'unauthenticated',
      };
      for (final entry in cases.entries) {
        final failure = PaymentFailure.fromError(
          PostgrestException(message: entry.key, code: 'P0001'),
        );
        expect(failure.code, entry.value);
        expect(failure.message, isNotEmpty);
      }
      final storageErr = PaymentFailure.fromError(const StorageException('413 Payload Too Large'));
      expect(storageErr.code, 'file_too_large');
    });
  });

  group('pickLatestPaymentSession & format detection', () {
    final t1 = DateTime.utc(2026, 12, 20, 3, 15);
    final t2 = DateTime.utc(2026, 12, 20, 3, 16);

    test('allows refunded to override verified regardless of source', () {
      final verified = _makeSession(paymentStatus: PaymentStatus.verified, reservationStatus: 'checked_in');
      final refunded = _makeSession(paymentStatus: PaymentStatus.refunded, reservationStatus: 'cancelled');
      expect(
        pickLatestPaymentSession(overrideSession: verified, streamSession: refunded)?.isRefunded,
        isTrue,
      );
      expect(
        pickLatestPaymentSession(overrideSession: refunded, streamSession: verified)?.isRefunded,
        isTrue,
      );
    });

    test('preserves optimistic proofSubmitted over stale pending stream', () {
      final stalePending = _makeSession(expiresAt: t2);
      final optimistic = _makeSession(
        paymentStatus: PaymentStatus.proofSubmitted,
        proofLocked: true,
        expiresAt: t2,
      ).copyWith(updatedAt: t1, isOptimisticProofSubmitted: true);

      final picked = pickLatestPaymentSession(
        overrideSession: optimistic,
        streamSession: stalePending,
      );
      expect(picked?.isProofSubmitted, isTrue);
    });

    test('prefers advanced state when timestamps are equal', () {
      final pending = _makeSession(expiresAt: t2).copyWith(updatedAt: t1);
      final rejected = _makeSession(
        paymentStatus: PaymentStatus.rejected,
        expiresAt: t2,
      ).copyWith(updatedAt: t1);
      expect(
        pickLatestPaymentSession(overrideSession: pending, streamSession: rejected)?.isRejected,
        isTrue,
      );
    });

    test('detects JPEG, PNG, and WebP headers accurately', () {
      expect(
        DeviceProofImagePickerService.detectImageFormat(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]))?.mime,
        'image/jpeg',
      );
      expect(
        DeviceProofImagePickerService.detectImageFormat(
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        )?.mime,
        'image/png',
      );
      expect(
        DeviceProofImagePickerService.detectImageFormat(
          Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
        )?.mime,
        'image/webp',
      );
      expect(
        DeviceProofImagePickerService.detectImageFormat(Uint8List.fromList([0, 0, 0, 0])),
        isNull,
      );
    });

    test('treats pending with proofLocked as awaiting verification', () {
      final locked = _makeSession(proofLocked: true, expiresAt: t2);
      expect(locked.isProofLockedPending, isTrue);
      expect(locked.isAwaitingVerification, isTrue);
      expect(locked.canUploadProofAt(t1), isFalse);
      expect(locked.needsCountdownAt(t1), isFalse);
    });
  });
}
