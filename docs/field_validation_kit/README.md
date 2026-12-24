# Paket Kit Uji Lapangan 30 Hari — Geges SmartBarber

Paket ini dipakai langsung saat turun ke 3 barbershop pilot di Tegal selama 30 hari. Target utamanya ada dua: menguji 5 asumsi bisnis paling berisiko (**RAT #1–#5**) sebelum menambah fitur besar atau biaya server, dan mengumpulkan **minimal 60 transaksi riil (`n >= 60`)** untuk evaluasi skripsi D4 TTG (Universitas Harkat Negeri, NIM `23090111`).

Semua angka target di dalam kit ini adalah **ambang uji hipotesis**, bukan hasil lapangan. Kolom hasil nyata dibiarkan kosong sampai diisi di lokasi.

## Isi Paket (8 Item)

| File | Kegunaan di Lapangan | Kapan Dipakai |
|---|---|---|
| [README.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/README.md) | Peta 3 mitra pilot, jadwal 4 minggu, dan cek kesiapan teknis sebelum kunjungan. | Sebelum mulai Minggu 1 |
| [01_PANDUAN_WAWANCARA_MOM_TEST_DAN_HARGA.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/01_PANDUAN_WAWANCARA_MOM_TEST_DAN_HARGA.md) | Skrip wawancara anti-bias (*The Mom Test*) per tipe toko, wawancara harga Van Westendorp + komitmen Level 4, dan draf surat kesediaan pilot 1 halaman. | Minggu 1 (baseline) & Minggu 3 (harga) |
| [02_LEMBAR_PELACAKAN_RAT_30_HARI.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/02_LEMBAR_PELACAKAN_RAT_30_HARI.md) | Form catat RAT #1–#5, stopwatch kasir `< 15 detik`, perbandingan Mode Solo vs QRIS manual, cek baterai Android untuk webhook Dompetku, dan cek kelengkapan data Bab 4. | Minggu 1–4 (harian/akhir pekan) |
| [03_KIT_STANDEE_QR_DAN_ONBOARDING_TOKO.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/03_KIT_STANDEE_QR_DAN_ONBOARDING_TOKO.md) | Naskah siap cetak standee meja A5 & stiker cermin A6, tautan QR resmi 3 mitra (`https://geges-smartbarber.pages.dev`), cara ekspor PNG dari `/mitra/`, naskah bio IG/WA, dan SOP setup 15 menit. | Pra-cetak & Minggu 1 kunjungan setup |
| [04_TRACKER_RAT_DAN_UNIT_ECONOMICS.csv](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/04_TRACKER_RAT_DAN_UNIT_ECONOMICS.csv) | Data mentah CSV (AARRR mingguan, scorecard RAT #1–#5, dan baseline BEP/unit economics). | Arsip / impor cepat |
| [04_TRACKER_RAT_DAN_UNIT_ECONOMICS.xlsx](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/04_TRACKER_RAT_DAN_UNIT_ECONOMICS.xlsx) | Workbook Excel berformula otomatis (`66` rumus, `0` error) untuk rekap mingguan, BEP, LTV/CAC, dan payback period. | Rekap tiap Minggu malam |
| [05_NASKAH_WA_DAN_CHECKLIST_KUNJUNGAN_HARI_1.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/05_NASKAH_WA_DAN_CHECKLIST_KUNJUNGAN_HARI_1.md) | Naskah WA pembuka per pemilik, checklist saku barang bawaan, daftar data database yang masih kosong, dan urutan demo 3 menit. | Sebelum & saat kunjungan hari ke-1 |
| [qr/](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/) | 3 file QR PNG `945×945` px hasil ekspor produksi `https://geges-smartbarber.pages.dev/mitra/` siap kirim ke percetakan. | Pra-cetak & demo hari ke-1 |

## Data Terverifikasi 3 Mitra Pilot Tegal

Sumber: [BLUEPRINT_VISUAL_DAN_ALUR_V2.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/BLUEPRINT_VISUAL_DAN_ALUR_V2.md#L260-L320) dan backend live `tnatlrsagnsebdbljxoy` `[High confidence]`.

| Mitra & Slug Resmi | Pemilik / Surat | Alamat & Jam Buka | WA & IG | Kapasitas & Kapster | Kasir & Libur | Segmen Bisnis |
|---|---|---|---|---|---|---|
| **Febrian Barbershop**<br>`febrian-barbershop` | Hanifan Qalbin Prasetyo<br>`001/SP-MITRA/FEBRIAN/XI/2026` | Jl. Pala Raya, Kademangan, Mejasem Barat, Kec. Kramat, Kab. Tegal 52181<br>`09.00–21.00 WIB` | `0878-9690-3760`<br>`@febrianbarbershop` | 4 kursi potong, 3 kapster aktif (**Febrian**, **Ferdi**, **Hakim**), Rp40.000–Rp50.000 | Ada kasir (**Irma**). Rotasi libur bergilir. | **Multi-Chair ICP** (target pendapatan utama; Smart Dispatch & komisi kapster aktif penuh) |
| **RR Barber Studio**<br>`rr-barber-studio` | Riyanto (Ryan)<br>`002/SP-MITRA/RR-STUDIO/XI/2026` | Samping Big Laundry, Jl. Projosumarto 1, Kaladawa, Kec. Talang, Kab. Tegal 52193<br>`10.00–21.00 WIB` | `0882-2632-3086`<br>`@rrbarberstudio4` | 2 kursi (1 cadangan), 1 kapster aktif (**Riyanto**), Rp30.000–Rp35.000 | Tanpa kasir khusus (ada meja kasir fisik). Libur rutin **Senin**. | **Solo Barber Studio** (uji Mode Solo `Bayar di Toko` & paket Starter Rp0) |
| **Stupid Culture Barbershop**<br>`stupid-culture` | Dinar Sam Hilal<br>`003/SP-MITRA/STUPIDCULTURE/XI/2026` | Jl. Kapten Ismail No. 20, Kota Tegal (Depan SJT Custom)<br>`09.00–20.30 WIB` | `0857-2756-6125`<br>`@stup.idculture` | 2 kursi (1 cadangan), 1 kapster aktif (**Dinar**), Rp25.000–Rp35.000 | Tanpa kasir khusus. Libur tidak menentu (*ad-hoc*). | **Solo Barber Studio** (uji Mode Solo `Bayar di Toko` & paket Starter Rp0) |

Catatan slug: pakai tepat `stupid-culture` untuk Stupid Culture Barbershop (jangan tambahkan `-barbershop` di belakangnya).

## Cek Kesiapan Teknis Sebelum Turun ke Toko

1. **Web Portal produksi sudah aktif gratis (`$0`) di `https://geges-smartbarber.pages.dev`** (Cloudflare Pages, `18/18` pengecekan live desktop/mobile lulus, `0` error CSP) dan Supabase Auth Redirect URLs sudah dikonfigurasi (`https://geges-smartbarber.pages.dev/**`). File QR PNG `945×945` px final tersimpan di [qr/](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/). Untuk tahap awal, tetap cetak di karton laminating sebelum memesan standee akrilik permanen. `[High confidence]`
2. **Perbedaan fitur Web vs APK saat ini:**
   - Portal browser (`web_portal/assets/js/booking.js`) melayani cek antrean live, status jeda kapster (`Jeda · Shalat/Makan/Istirahat/Urusan Toko`), booking Fuzzy Sugeno + Smart Dispatch, QRIS dinamis, unggah bukti transfer manual, serta **Mode Solo: Izinkan Bayar di Toko** (`allow_pay_at_shop`, tampil otomatis saat toko mengaktifkannya). `[High confidence]`
   - Fitur **Reschedule 1x Gratis** tersedia di APK Customer Flutter; fitur **Selesai & Bayar** (POS 2-ketuk), **Jeda Cepat** (`Shalat`/`Makan`/`Istirahat`/`Urusan Toko`), **Rekap Komisi Kapster**, dan **Checklist Aktivasi 5 Langkah** tersedia di APK Partner (build `80dba316`, `30,90 MB` `arm64-v8a`, terverifikasi di perangkat fisik). `[High confidence]`
3. **Jaga Supabase Free Tier tetap bangun.** Proyek gratis `tnatlrsagnsebdbljxoy` berhenti otomatis (*auto-pause*) bila 7 hari tanpa aktivitas `[High confidence]`. Pastikan minimal 1 transaksi atau pengecekan operasional tercatat setiap 5 hari.
4. **Pisahkan akun uji `@geges.test` dari data lapangan.** Akun `customer@geges.test`, `owner@geges.test`, `kasir@geges.test`, `barber@geges.test`, dan `superadmin@geges.test` hanya dipakai untuk demo dan pengujian internal. Jangan campur transaksi uji tersebut ke laporan Bab 4, lalu hapus seluruh akun `@geges.test` sebelum rilis publik Play Store. `[High confidence]`
5. **Cek surat kesediaan & izin data.** Gunakan draf 1 halaman di dokumen `01` jika ingin memperbarui kesepakatan uji coba 30 hari dan persetujuan pengambilan data anonim penelitian.

## Kalender Eksekusi 4 Minggu (30 Hari)

| Minggu | Fokus Utama | Tugas di Febrian Barbershop | Tugas di RR Studio & Stupid Culture | Output Wajib Akhir Minggu |
|---|---|---|---|---|
| **Minggu 1**<br>(Hari 1–7) | Setup, baseline & wawancara awal | Jalankan wawancara *Mom Test* (Track A) ke Febrian & Irma; lengkapi 5 langkah *Checklist Aktivasi* di dasbor; catat jumlah potong manual harian 7 hari terakhir sebagai pembanding; cek baterai HP kasir untuk webhook Dompetku; pasang QR standee sementara (kertas laminating dulu bila domain belum final). | Jalankan wawancara *Mom Test* (Track B) ke Riyanto & Dinar; aktifkan `Mode Solo: Izinkan Bayar di Toko` bila menguji tanpa verifikasi manual; uji 1 transaksi penuh + toggle `OFF` harian; pasang tautan QR di bio IG. | Baseline buku manual 3 toko + 3 lembar catatan *Mom Test* + 1 transaksi uji beres per toko. |
| **Minggu 2**<br>(Hari 8–14) | Observasi jam ramai & RAT #1–#3 | Dampingi kasir Irma saat Sabtu & Minggu sore; ukur stopwatch **20 tiket walk-in** (`target < 15 detik`); catat 50 penawaran QR nyata (scan vs buka web vs install APK vs booking lunas); hitung rasio transaksi tercatat tanpa diingatkan. | Pantau 10 pesanan daring pertama (waktu respons `< 2 menit`, gangguan saat pegang gunting); bandingkan kenyamanan *Bayar di Toko* vs QRIS manual. | Data awal RAT #1, RAT #2, dan RAT #3 di file `02` dan blok mingguan CSV `04`. |
| **Minggu 3**<br>(Hari 15–21) | Wawancara harga, kepercayaan & RAT #4–#5 | Evaluasi pemakaian **Rekap Komisi Kapster** di `SalesReportScreen`; wawancara **10 pelanggan** (Track C: TTL 15 menit, potongan refund 10% vs reschedule 1x gratis); jalankan wawancara harga **Van Westendorp + Pertanyaan #5** ke Febrian. | Jalankan wawancara harga **Van Westendorp + Pertanyaan #5** ke Riyanto & Dinar; cek apakah jadwal online benar-benar mengurangi chat WA di sela cukur. | Skor harga kualitatif 3 pemilik + 10 respons pelanggan + log RAT #4 & RAT #5. |
| **Minggu 4**<br>(Hari 22–30) | Keputusan pivot/lanjut & data skripsi | Pastikan total transaksi selesai lintas 3 toko mencapai **`n >= 60`**; audit data uji vs data riil; ekspor CSV Lab Skripsi dari Super Admin Console (`MAE`, `MAPE`, variansi beban kapster); minta tanda tangan komitmen Level 4 (opsional tanpa paksaan). | Tutup evaluasi 30 hari: putuskan apakah RR Studio & Stupid Culture bertahan di `Starter Rp0` atau ada fitur wajib yang membuat mereka siap bayar. | Keputusan tertulis **Lanjut / Pivot** per RAT #1–#5 + arsip CSV Bab 4 siap olah. |
