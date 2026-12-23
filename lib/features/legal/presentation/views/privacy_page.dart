import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_card.dart';

class _PrivacySection {
  const _PrivacySection(this.title, this.body);
  final String title;
  final String body;
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  static const List<_PrivacySection> _sections = [
    _PrivacySection(
      '1. Data yang Dikumpulkan',
      'Kami menyimpan nama, alamat email, nomor telepon opsional, riwayat pemesanan antrean, serta token notifikasi perangkat (FCM) agar informasi giliran dapat dikirim tepat waktu.',
    ),
    _PrivacySection(
      '2. Penggunaan Lokasi (GPS)',
      'Akses lokasi hanya digunakan saat pelanggan mencari barbershop terdekat pada halaman Beranda. Koordinat tidak dijual atau dibagikan ke pihak ketiga di luar kebutuhan tampilan jarak cabang.',
    ),
    _PrivacySection(
      '3. Penyimpanan Bukti Pembayaran 90 Hari',
      'Foto bukti transfer manual dan dokumen pendaftaran mitra disimpan secara privat di Supabase Storage dengan pembatasan akses per cabang. Bukti pembayaran dibersihkan berkala setelah 90 hari sejak transaksi selesai.',
    ),
    _PrivacySection(
      '4. Isolasi Data Multi-Tenant',
      'Setiap mitra hanya dapat membaca data antrean dan transaksi milik cabangnya sendiri melalui kebijakan Row-Level Security (RLS) pada tingkat database.',
    ),
    _PrivacySection(
      '5. Hak Pengguna',
      'Pengguna berhak memperbarui profil, mengganti kata sandi, atau meminta penghapusan akun melalui kontak dukungan resmi Geges SmartBarber.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Kebijakan Privasi')),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: _sections.length + 1,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Text(
                'Ringkasan perlindungan data pengguna pada ekosistem Geges SmartBarber.',
                style: AppTypography.body,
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
