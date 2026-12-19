import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geges_smartbarber/features/auth/data/auth_repository.dart';
import 'package:geges_smartbarber/features/auth/domain/auth_user.dart';
import 'package:geges_smartbarber/features/auth/domain/user_role.dart';
import 'package:geges_smartbarber/features/auth/presentation/providers/auth_providers.dart';
import 'package:geges_smartbarber/features/partner_payments/data/partner_payment_repository.dart';
import 'package:geges_smartbarber/features/partner_payments/domain/partner_payment_models.dart';
import 'package:geges_smartbarber/features/partner_payments/presentation/providers/partner_payment_providers.dart';
import 'package:geges_smartbarber/features/payment/domain/payment_models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockPartnerPaymentRepository extends Mock implements PartnerPaymentRepository {}

const String _tenantId = '11111111-1111-4111-8111-111111111101';
const String _paymentId1 = '55555555-5555-4555-8555-555555555501';
const String _resId1 = '44444444-4444-4444-8444-444444444401';
const String _unmatchedId1 = '66666666-6666-4666-8666-666666666601';

void main() {
  group('PartnerPaymentBoard parsing & ranking', () {
    test('parses 3 lists, total counts, WIB times, minute countdown, and blank fallbacks', () {
      final board = PartnerPaymentBoard.fromMap(const {
        'active_qris_total': 125,
        'unmatched_total': 4,
        'manual_proofs_total': 102,
        'active_qris': [
          {
            'payment_id': _paymentId1,
            'reservation_id': _resId1,
            'tenant_id': _tenantId,
            'ticket_number': 'S-01',
            'customer_name': 'Bagas',
            'queue_date': '2026-12-20',
            'estimated_start_time': '2026-12-20T06:30:00Z',
            'estimated_duration': 35,
            'barber_name': 'Febrian',
            'chair_number': 1,
            'service_name': 'Cut Only',
            'payment_method': 'qris',
            'payment_status': 'pending',
            'base_amount': 45000,
            'unique_code': 17,
            'amount': 45017,
            'proof_locked': false,
            'expires_at': '2026-12-20T06:45:00Z',
            'created_at': '2026-12-20T06:30:00Z',
          },
        ],
        'unmatched_notifications': [
          {
            'id': _unmatchedId1,
            'tenant_id': _tenantId,
            'dompetku_tx_id': 'TX-12345',
            'amount': 45017,
            'app_source': 'DANA',
            'payer_name': '   ',
            'raw_message': 'Dana masuk Rp45.017',
            'received_at': '2026-12-19T18:10:00Z',
          },
        ],
        'manual_proofs': [
          {
            'payment_id': '55555555-5555-4555-8555-555555555502',
            'reservation_id': '44444444-4444-4444-8444-444444444402',
            'tenant_id': _tenantId,
            'ticket_number': 'S-02',
            'customer_name': 'Deni',
            'payment_method': 'transfer_manual',
            'payment_status': 'proof_submitted',
            'base_amount': 40000,
            'unique_code': 5,
            'amount': 40005,
            'proof_storage_path': '$_tenantId/u1/proof.jpg',
            'proof_locked': true,
          },
        ],
      });

      expect(board.activeQris, hasLength(1));
      expect(board.activeQrisTotal, 125);
      expect(board.unmatchedTotal, 4);
      expect(board.manualProofsTotal, 102);
      expect(board.isRealtimeConnected, isTrue);

      final qris = board.activeQris.first;
      expect(qris.paymentMethod, PaymentMethodType.qris);
      expect(qris.paymentStatus, PaymentStatus.pending);
      expect(qris.formattedStartTimeWib, '13:30');
      expect(qris.isExpiredAt(DateTime.utc(2026, 12, 20, 6, 40)), isFalse);
      expect(qris.formattedRemainingMinutesAt(DateTime.utc(2026, 12, 20, 6, 40)), '5 mnt');
      expect(qris.formattedRemainingMinutesAt(DateTime.utc(2026, 12, 20, 6, 44, 30)), '< 1 mnt');
      expect(qris.isExpiredAt(DateTime.utc(2026, 12, 20, 6, 45)), isTrue);
      expect(qris.formattedRemainingMinutesAt(DateTime.utc(2026, 12, 20, 6, 45)), '0 mnt');

      final unm = board.unmatchedNotifications.first;
      expect(unm.payerName, isNull);
      expect(unm.formattedReceivedTimeWib, '01:10');
    });

    test('rankCandidatesFor orders exact match -> base match -> earliest createdAt', () {
      const unmatched = UnmatchedPaymentItem(
        id: _unmatchedId1,
        tenantId: _tenantId,
        dompetkuTxId: 'TX-99',
        amount: 45000,
        appSource: 'QRIS',
      );
      final board = PartnerPaymentBoard(
        activeQris: [
          PartnerPaymentItem(
            paymentId: 'p-mismatch',
            reservationId: 'r-mismatch',
            tenantId: _tenantId,
            ticketNumber: 'S-01',
            customerName: 'A',
            queueDate: '2026-12-20',
            estimatedDuration: 30,
            paymentMethod: PaymentMethodType.qris,
            paymentStatus: PaymentStatus.pending,
            baseAmount: 30000,
            uniqueCode: 10,
            amount: 30010,
            proofLocked: false,
            createdAt: DateTime.utc(2026, 12, 20, 1),
          ),
          PartnerPaymentItem(
            paymentId: 'p-base',
            reservationId: 'r-base',
            tenantId: _tenantId,
            ticketNumber: 'S-02',
            customerName: 'B',
            queueDate: '2026-12-20',
            estimatedDuration: 30,
            paymentMethod: PaymentMethodType.qris,
            paymentStatus: PaymentStatus.pending,
            baseAmount: 45000,
            uniqueCode: 23,
            amount: 45023,
            proofLocked: false,
            createdAt: DateTime.utc(2026, 12, 20, 2),
          ),
        ],
        unmatchedNotifications: const [unmatched],
        manualProofs: [
          PartnerPaymentItem(
            paymentId: 'p-exact-late',
            reservationId: 'r-exact-late',
            tenantId: _tenantId,
            ticketNumber: 'S-03',
            customerName: 'C',
            queueDate: '2026-12-20',
            estimatedDuration: 30,
            paymentMethod: PaymentMethodType.transferManual,
            paymentStatus: PaymentStatus.proofSubmitted,
            baseAmount: 44990,
            uniqueCode: 10,
            amount: 45000,
            proofLocked: true,
            createdAt: DateTime.utc(2026, 12, 20, 4),
          ),
          PartnerPaymentItem(
            paymentId: 'p-exact-early',
            reservationId: 'r-exact-early',
            tenantId: _tenantId,
            ticketNumber: 'S-04',
            customerName: 'D',
            queueDate: '2026-12-20',
            estimatedDuration: 30,
            paymentMethod: PaymentMethodType.transferManual,
            paymentStatus: PaymentStatus.proofSubmitted,
            baseAmount: 44980,
            uniqueCode: 20,
            amount: 45000,
            proofLocked: true,
            createdAt: DateTime.utc(2026, 12, 20, 3),
          ),
        ],
      );

      final ranked = board.rankCandidatesFor(unmatched);
      expect(
        ranked.map((c) => c.item.reservationId).toList(),
        ['r-exact-early', 'r-exact-late', 'r-base', 'r-mismatch'],
      );
      expect(ranked[0].isExactAmountMatch, isTrue);
      expect(ranked[2].isBaseAmountMatch, isTrue);
      expect(ranked[3].isExactAmountMatch, isFalse);
      expect(ranked[3].isBaseAmountMatch, isFalse);
    });
  });

  group('PartnerPaymentFailure & Repository guards', () {
    test('maps AuthException, PostgrestException, StorageException, and SQL codes safely', () {
      expect(
        PartnerPaymentFailure.fromError(const AuthException('expired')).code,
        'unauthenticated',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        ).code,
        'unauthenticated',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const PostgrestException(message: 'permission denied', code: '42501'),
        ).code,
        'forbidden_tenant_access',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const PostgrestException(message: 'dompetku_tx_already_used', code: 'P0001'),
        ).code,
        'dompetku_tx_already_used',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const PostgrestException(message: 'missing', code: 'P0002'),
        ).code,
        'payment_not_found',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const PostgrestException(message: 'bad', code: '22023'),
        ).code,
        'invalid_input',
      );
      expect(
        PartnerPaymentFailure.fromError(
          const StorageException('denied', statusCode: '403'),
        ).code,
        'forbidden_tenant_access',
      );
      final unknown = PartnerPaymentFailure.fromError(Exception('pg_secret_internal_token'));
      expect(unknown.code, 'unknown');
      expect(unknown.message, isNot(contains('pg_secret_internal_token')));
    });

    test('SupabasePartnerPaymentRepository rejects invalid UUIDs, traversal paths, and short notes',
        () async {
      final client = _MockSupabaseClient();
      final repo = SupabasePartnerPaymentRepository(client: client);

      await expectLater(
        repo.fetchBoard('bad'),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'invalid_tenant_id')),
      );
      await expectLater(
        repo.verifyPaymentManual(paymentId: 'bad'),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'invalid_input')),
      );
      await expectLater(
        repo.rejectPaymentProof(paymentId: _paymentId1, reason: 'no'),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'invalid_input')),
      );
      await expectLater(
        repo.dismissUnmatchedPayment(unmatchedId: _unmatchedId1, note: 'ok'),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'invalid_input')),
      );
      await expectLater(
        repo.reconcileUnmatchedPayment(unmatchedId: 'bad', reservationId: _resId1),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'invalid_input')),
      );
      expect(await repo.createProofSignedUrl('../secret.jpg'), isNull);
      expect(await repo.createProofSignedUrl(r'a\b.jpg'), isNull);
      verifyZeroInteractions(client);
    });

    test('UnconfiguredPartnerPaymentRepository returns unconfigured failure', () async {
      const repo = UnconfiguredPartnerPaymentRepository();
      await expectLater(
        repo.fetchBoard(_tenantId),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'unconfigured')),
      );
      await expectLater(
        repo.verifyPaymentManual(paymentId: _paymentId1),
        throwsA(isA<PartnerPaymentFailure>().having((e) => e.code, 'code', 'unconfigured')),
      );
    });
  });

  group('Provider RBAC & Action Controller', () {
    test('partnerPaymentBoardProvider blocks barberman, customer, suspended, and invalid tenantId',
        () async {
      for (final user in const [
        AuthUser(id: 'u1', fullName: 'B', role: UserRole.barberman, isSuspended: false, tenantId: _tenantId),
        AuthUser(id: 'u2', fullName: 'C', role: UserRole.customer, isSuspended: false),
        AuthUser(id: 'u3', fullName: 'S', role: UserRole.cashier, isSuspended: true, tenantId: _tenantId),
        AuthUser(id: 'u4', fullName: 'X', role: UserRole.adminOwner, isSuspended: false),
      ]) {
        final authRepo = _MockAuthRepository();
        final payRepo = _MockPartnerPaymentRepository();
        when(authRepo.authStateChanges).thenAnswer((_) => Stream<AuthUser?>.value(user));
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            partnerPaymentRepositoryProvider.overrideWithValue(payRepo),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authUserProvider.future);
        await expectLater(
          container.read(partnerPaymentBoardProvider.future),
          throwsA(isA<PartnerPaymentFailure>()),
        );
        verifyZeroInteractions(payRepo);
      }
    });

    test('PartnerPaymentActionController serializes concurrent taps and invalidates board on auth error',
        () async {
      final authRepo = _MockAuthRepository();
      final payRepo = _MockPartnerPaymentRepository();
      final gate = Completer<void>();
      var boardCalls = 0;

      when(authRepo.authStateChanges).thenAnswer(
        (_) => Stream<AuthUser?>.value(
          const AuthUser(
            id: 'c1',
            fullName: 'Kasir',
            role: UserRole.cashier,
            tenantId: _tenantId,
            isSuspended: false,
          ),
        ),
      );
      when(() => payRepo.watchBoard(_tenantId)).thenAnswer((_) {
        boardCalls++;
        return Stream.value(
          const PartnerPaymentBoard(
            activeQris: [],
            unmatchedNotifications: [],
            manualProofs: [],
          ),
        );
      });
      when(() => payRepo.verifyPaymentManual(paymentId: _paymentId1))
          .thenAnswer((_) => gate.future);

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          partnerPaymentRepositoryProvider.overrideWithValue(payRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authUserProvider.future);
      final sub = container.listen(partnerPaymentBoardProvider, (_, __) {});
      addTearDown(sub.close);
      await container.read(partnerPaymentBoardProvider.future);
      expect(boardCalls, 1);

      final notifier = container.read(partnerPaymentActionProvider.notifier);
      final f1 = notifier.verifyManual(paymentId: _paymentId1);
      final f2 = notifier.verifyManual(paymentId: _paymentId1);
      expect(await f2, isFalse); // second call blocked while busy

      gate.completeError(
        const PartnerPaymentFailure(code: 'account_suspended', message: 'Suspended'),
      );
      expect(await f1, isFalse);
      verify(() => payRepo.verifyPaymentManual(paymentId: _paymentId1)).called(1);
      await container.read(partnerPaymentBoardProvider.future);
      expect(boardCalls, greaterThanOrEqualTo(2));
    });
  });
}
