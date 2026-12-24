import 'package:flutter/material.dart';
import 'package:geges_smartbarber/core/theme/app_colors.dart';
import 'package:geges_smartbarber/core/theme/app_theme.dart';
import 'package:geges_smartbarber/core/theme/app_typography.dart';
import 'package:geges_smartbarber/core/widgets/app_card.dart';

class _LegalSection {
  const _LegalSection(this.title, this.body);
  final String title;
  final String body;
}

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  static const List<_LegalSection> _sections = [
    _LegalSection(
      '1. Layanan & Multi-Cabang',
      'Geges SmartBarber menghubungkan pelanggan dengan barbershop mitra resmi yang terverifikasi pada jaringan Geges SmartBarber. Tarif layanan, jam operasional, dan ketersediaan kapster mengikuti konfigurasi aktif masing-masing mitra.',
    ),
    _LegalSection(
      '2. Pembayaran QRIS Dinamis 15 Menit',
      'Setiap pemesanan daring dengan metode QRIS memiliki kode unik otomatis dan batas waktu bayar 15 menit. Dana masuk langsung ke rekening atau QRIS merchant milik barbershop mitra (0% biaya gateway). Geges SmartBarber berfungsi sebagai sistem antrean dan pencatatan, bukan penampung dana (escrow). Bila melewati 15 menit tanpa pembayaran atau unggah bukti, sistem membatalkan antrean otomatis agar slot kembali terbuka.',
    ),
    _LegalSection(
      '3. Kehadiran Fisik H-10 Menit',
      'Setelah pembayaran lunas, pelanggan wajib hadir di lokasi minimal 10 menit sebelum estimasi giliran dan menunjukkan kode QR Check-In kepada kasir. Bila terlambat saat dipanggil, kasir berhak memindahkan antrean ke status ditunda sementara untuk mendahulukan tamu yang sudah hadir.',
    ),
    _LegalSection(
      '4. Pembatalan & Potongan Refund 10%',
      'Pengajuan pembatalan pada pesanan yang sudah dibayar dikenakan potongan biaya administrasi sebesar 10%. Pengembalian dana diproses manual oleh mitra terkait dalam batas SLA maksimal 3×24 jam kerja disertai unggahan bukti transfer refund. Bila pengembalian melewati batas SLA, pelanggan dapat mengajukan eskalasi sengketa kepada dukungan resmi Geges SmartBarber.',
    ),
    _LegalSection(
      '5. Kemitraan & Penyalahgunaan Akun',
      'Pengelola berhak menonaktifkan akun sementara apabila ditemukan pemalsuan bukti bayar, penyalahgunaan antrean fiktif, atau pelanggaran hak akses lintas cabang.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(title: const Text('Syarat Layanan')),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: _sections.length + 1,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Text(
                'Berlaku untuk seluruh pengguna Geges SmartBarber dan SmartBarber Partner.',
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
