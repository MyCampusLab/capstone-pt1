import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/partner_cancellations/domain/partner_cancellation_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('PartnerCancellationItem & 10% refund rounding', () {
    test('computes whole-Rupiah 10% fee and net refund for odd amounts', () {
      final item = PartnerCancellationItem.fromMap(const {
        'reservation_id': '44444444-4444-4444-8444-444444444401',
        'tenant_id': '11111111-1111-4111-8111-111111111101',
        'ticket_number': 'S-01',
        'queue_date': '2026-12-20',
        'booking_type': 'online',
        'status': 'cancellation_requested',
        'customer_name': 'Raka',
        'estimated_duration': 30,
        'estimated_start_time': '2026-12-20T05:00:00Z',
        'charged_price': 45000,
        'payment_method': 'qris',
        'payment_status': 'verified',
        'payment_amount': 45017,
        'payment_received_amount': 45017,
      });

      expect(item.effectivePaidAmount, 45017);
      expect(item.effectiveAdminFee, 4502);
      expect(item.effectiveRefundAmount, 40515);
      expect(item.isPending, isTrue);
      expect(item.isEligibleForRefund, isTrue);
    });

    test('prefers server-stored refund amounts when present', () {
      final item = PartnerCancellationItem.fromMap(const {
        'reservation_id': '44444444-4444-4444-8444-444444444402',
        'tenant_id': '11111111-1111-4111-8111-111111111101',
        'ticket_number': 'S-02',
        'queue_date': '2026-12-20',
        'booking_type': 'online',
        'status': 'cancelled',
        'customer_name': 'Budi',
        'estimated_duration': 30,
        'estimated_start_time': '2026-12-20T06:00:00Z',
        'charged_price': 50000,
        'refund_status': 'completed',
        'refund_admin_fee': 5000,
        'refund_amount': 45000,
        'payment_method': 'transfer_manual',
        'payment_status': 'refunded',
      });

      expect(item.isCompleted, isTrue);
      expect(item.isEligibleForRefund, isFalse);
      expect(item.effectiveAdminFee, 5000);
      expect(item.effectiveRefundAmount, 45000);
    });

    test('recomputes pending refund preview from paymentReceivedAmount over stale DB values', () {
      final item = PartnerCancellationItem.fromMap(const {
        'reservation_id': '44444444-4444-4444-8444-444444444403',
        'tenant_id': '11111111-1111-4111-8111-111111111101',
        'ticket_number': 'S-03',
        'queue_date': '2026-12-20',
        'booking_type': 'online',
        'status': 'cancellation_requested',
        'customer_name': 'Sari',
        'estimated_duration': 30,
        'estimated_start_time': '2026-12-20T07:00:00Z',
        'charged_price': 45000,
        'payment_method': 'qris',
        'payment_status': 'verified',
        'payment_amount': 45000,
        'payment_received_amount': 45017,
        'refund_admin_fee': 4500,
        'refund_amount': 40500,
      });

      expect(item.effectivePaidAmount, 45017);
      expect(item.effectiveAdminFee, 4502);
      expect(item.effectiveRefundAmount, 40515);
    });

    test('rejects refund eligibility for null or cash payment methods', () {
      PartnerCancellationItem makeItem(String? method) => PartnerCancellationItem.fromMap({
            'reservation_id': '44444444-4444-4444-8444-444444444404',
            'tenant_id': '11111111-1111-4111-8111-111111111101',
            'ticket_number': 'S-04',
            'queue_date': '2026-12-20',
            'booking_type': 'online',
            'status': 'cancellation_requested',
            'customer_name': 'Bimo',
            'estimated_duration': 30,
            'estimated_start_time': '2026-12-20T08:00:00Z',
            'charged_price': 40000,
            'payment_method': method,
            'payment_status': 'verified',
            'payment_received_amount': 40000,
          });

      expect(makeItem(null).isEligibleForRefund, isFalse);
      expect(makeItem('cash').isEligibleForRefund, isFalse);
      expect(makeItem('qris').isEligibleForRefund, isTrue);
      expect(makeItem('transfer_manual').isEligibleForRefund, isTrue);
    });
  });

  group('PartnerCancellationBoard', () {
    test('falls back to list lengths when totals are omitted', () {
      const board = PartnerCancellationBoard(
        pendingRequests: [],
        history: [],
      );
      expect(board.pendingTotal, 0);
      expect(board.historyTotal, 0);
      expect(board.copyWith(isRealtimeConnected: true).isRealtimeConnected, isTrue);
    });
  });

  group('PartnerCancellationFailure.fromError', () {
    test('maps RPC, Auth, and Storage errors accurately', () {
      expect(
        PartnerCancellationFailure.fromError(const AuthException('expired')).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'account_suspended'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'denied', code: '42501'),
        ).isAuthBlocked,
        isTrue,
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'refund_note_required'),
        ).code,
        'refund_note_required',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'refund_proof_not_found'),
        ).code,
        'refund_proof_not_found',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'invalid_proof_path'),
        ).code,
        'invalid_proof_path',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'refund_already_completed'),
        ).code,
        'refund_already_completed',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'reservation_not_cancellation_requested'),
        ).code,
        'reservation_not_cancellation_requested',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'refund_payment_not_eligible'),
        ).code,
        'refund_payment_not_eligible',
      );
      expect(
        PartnerCancellationFailure.fromError(
          const StorageException('Payload too large', statusCode: '413'),
        ).code,
        'file_too_large',
      );
      final rls403 = PartnerCancellationFailure.fromError(
        const StorageException('new row violates row-level security policy', statusCode: '403'),
      );
      expect(rls403.code, 'forbidden_tenant_access');
      expect(rls403.isAuthBlocked, isTrue);
      expect(
        PartnerCancellationFailure.fromError(
          const PostgrestException(message: 'invalid_reservation_id'),
        ).code,
        'reservation_not_found',
      );
    });
  });
}
