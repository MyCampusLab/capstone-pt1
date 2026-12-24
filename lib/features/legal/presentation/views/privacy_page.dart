import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_card.dart';
import 'package:geges_smartbarber/features/customer/presentation/providers/customer_providers.dart';
import 'package:geges_smartbarber/features/profile/presentation/providers/profile_providers.dart';

class _PrivacySection {
  const _PrivacySection(this.title, this.body);
  final String title;
  final String body;
}

class PrivacyPage extends ConsumerWidget {
  const PrivacyPage({super.key});

  static const List<_PrivacySection> _sections = [
    _PrivacySection(
      '1. Data yang Dikumpulkan',
      'Kami menyimpan nama, alamat email, nomor telepon opsional, riwayat pemesanan antrean, serta token notifikasi perangkat (FCM) agar informasi giliran dapat dikirim tepat waktu. Untuk calon mitra barbershop, kami juga memproses dokumen usaha dan foto identitas pemilik (KTP/KYC) yang termasuk Data Pribadi Spesifik berdasarkan UU PDP (UU No. 27 Tahun 2022), dibatasi khusus untuk verifikasi kemitraan oleh Super Admin.',
    ),
    _PrivacySection(
      '2. Penggunaan Lokasi (GPS)',
      'Akses lokasi hanya digunakan saat pelanggan mencari barbershop terdekat pada halaman Beranda. Koordinat tidak dijual atau dibagikan ke pihak ketiga di luar kebutuhan tampilan jarak cabang.',
    ),
    _PrivacySection(
      '3. Penyimpanan Bukti Pembayaran 90 Hari',
      'Foto bukti transfer manual disimpan secara privat di Supabase Storage dengan pembatasan akses per cabang dan dibersihkan berkala setelah 90 hari sejak transaksi selesai. Dokumen KTP/KYC disimpan terpisah di bucket privat kyc-documents (khusus Super Admin) serta dihapus atau dianonimkan ketika pengajuan ditolak permanen atau akun/kemitraan dihapus.',
    ),
    _PrivacySection(
      '4. Isolasi Data Multi-Tenant',
      'Setiap mitra hanya dapat membaca data antrean dan transaksi milik cabangnya sendiri melalui kebijakan Row-Level Security (RLS) pada tingkat database.',
    ),
    _PrivacySection(
      '5. Hak Subjek Data & Penghapusan Akun',
      'Sesuai UU PDP, kamu berhak melihat, memperbarui profil, mengganti kata sandi, dan menghapus akun secara permanen langsung dari aplikasi melalui menu Profil (Customer) atau Akun Saya (Partner). Penghapusan akun membersihkan foto profil dan dokumen KYC milikmu, sementara riwayat transaksi toko yang sudah selesai dianonimkan tanpa nama maupun nomor telepon pribadi agar pembukuan mitra tetap akurat.',
    ),
  ];

  Future<void> _openSupportWa(BuildContext context, WidgetRef ref, Uri uri) async {
    final opened = await ref.read(externalUrlLauncherProvider)(uri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Tidak dapat membuka WhatsApp dukungan di perangkat ini.'),
            backgroundColor: AppColors.dangerSolid,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supportWaUri = ref.watch(supportWhatsAppUriProvider);

    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Kebijakan Privasi')),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: _sections.length + 1 + (supportWaUri != null ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Text(
                'Ringkasan perlindungan data pengguna pada ekosistem Geges SmartBarber sesuai UU PDP (UU No. 27 Tahun 2022).',
                style: AppTypography.body,
              );
            }
            if (index == _sections.length + 1 && supportWaUri != null) {
              return OutlinedButton.icon(
                key: const Key('privacy_support_wa_btn'),
                onPressed: () => unawaited(_openSupportWa(context, ref, supportWaUri)),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: const Text('Hubungi Dukungan Privasi (WhatsApp)'),
              );
            }
            final section = _sections[index - 1];
            return AppCard(
              radius: AppTheme.bannerRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(section.title, style: AppTypography.cardTitle),
                  const SizedBox(height: 6),
                  Text(section.body, style: AppTypography.body),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
