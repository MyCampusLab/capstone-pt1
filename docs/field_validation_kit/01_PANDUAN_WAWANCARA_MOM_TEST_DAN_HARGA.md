# Panduan Wawancara *The Mom Test*, Harga & Surat Kesediaan Pilot

Dokumen ini berisi pertanyaan siap baca saat bertemu pemilik toko, kasir, dan pelanggan. Aturan utamanya sederhana: tanyakan **kejadian yang sudah benar-benar terjadi dalam 7 hari terakhir**, jangan tanyakan pendapat soal masa depan seperti *"Menurut Mas, aplikasi ini bagus nggak?"*. Orang Indonesia cenderung menjawab sopan meski sebenarnya tidak akan memakai aplikasinya. `[Medium confidence]`

## Aturan Cepat Sebelum Mulai Wawancara

1. **Larangan kalimat pujian:** Jangan jelaskan fitur panjang lebar di 10 menit pertama. Dengarkan cerita masalah mereka dulu.
2. **Minta angka dan cerita spesifik:** Setiap kali dijawab *"sering"* atau *"kadang-kadang"*, kejar dengan *"Terakhir kejadiannya kapan dan berapa orang?"*.
3. **Catat kutipan asli:** Tulis kata persis yang diucapkan narasumber (misal *"males nunggu nggak jelas"*), bukan ringkasan bahasamu sendiri.
4. **Pisahkan catatan observasi dan asumsi:** Isi fakta yang terlihat di meja kasir pada kolom catatan.

---

## Track A — Multi-Chair Barbershop (Febrian Barbershop)

Narasumber: **Hanifan Qalbin Prasetyo (Pemilik / Febrian)** dan **Irma (Kasir)**. Target durasi: 15–20 menit di luar jam ramai (misal Senin–Kamis pukul 10.00–13.00 WIB).

| # | Pertanyaan Anti-Bias | Apa yang Sedang Diuji | Ringkasan Jawaban & Kutipan Asli |
|---|---|---|---|
| A1 | *"Sabtu atau Minggu kemarin pas kursi penuh, kira-kira berapa orang yang masuk lalu balik kanan?"* | Besarnya *walk-in drop-off* riil (memverifikasi asumsi 15–25%). | `........................` |
| A2 | *"Dalam 7 hari terakhir, pernah ada chat WA bentrok dengan tamu yang sudah duduk? Ceritakan kejadian terakhirnya."* | Frekuensi bentrok jadwal WA vs walk-in. | `........................` |
| A3 | *"Tadi malam waktu tutup toko, gimana cara Irma dan Mas Febrian hitung uang kas plus komisi Ferdi dan Hakim? Pernah selisih nggak?"* | Kebutuhan nyata fitur **Rekap Komisi Kapster** (`SalesReportScreen`). | `........................` |
| A4 | *"Sebelum Geges, pernah coba aplikasi kasir atau buku booking lain? Sekarang masih dipakai atau berhenti? Kenapa?"* | Pemicu gagal (*churn*) di alat sebelumnya & harga pembanding. | `........................` |
| A5 | *"Dari 10 pelanggan yang biasa pesan lewat WA, berapa yang benar-benar transfer duluan sebelum datang?"* | Tingkat kesiapan bayar di muka (QRIS sebelum cukur). | `........................` |
| A6 | *"Pas antrean menumpuk 4 orang sekaligus di meja kasir, hal apa yang paling bikin Irma males membuka HP atau aplikasi?"* | Hambatan nyata batas waktu input `< 15 detik`. | `........................` |

Catatan observasi lapangan Febrian (alat hitung yang sekarang dipakai, buku nota, HP kasir merek/seri):

```text
Tanggal kunjungan   : ______________________
Nama narasumber     : ______________________
Alat catat saat ini : ______________________
Rata-rata potong/hr : Hari biasa ____ | Akhir pekan ____
Merek/OS HP kasir   : ______________________
Kutipan penting     : ______________________
```

---

## Track B — Solo Barber Studio (RR Barber Studio & Stupid Culture)

Narasumber: **Riyanto / Ryan** (`rr-barber-studio`) dan **Dinar Sam Hilal** (`stupid-culture`). Target durasi: 10–15 menit saat toko kosong.

| # | Pertanyaan Anti-Bias | Apa yang Sedang Diuji | Ringkasan Jawaban & Kutipan Asli |
|---|---|---|---|
| B1 | *"Dalam 3 hari terakhir, berapa kali Mas harus berhenti pegang gunting/mesin cuma buat balas chat WA tanya masih antre atau nggak?"* | Nyeri nyata gangguan chat WA pada solo barber. | `........................` |
| B2 | *"Kalau Mas mendadak tutup atau libur di luar jadwal rutin, biasanya info ke pelanggan lewat mana? Masih sering ada yang telanjur datang?"* | Nilai tombol status `OFF` & halaman antrean browser. | `........................` |
| B3 | *"Kalau pelanggan transfer QRIS dari rumah saat Mas lagi cukur orang, biasanya Mas cek mutasi HP kapan?"* | Risiko macet verifikasi manual vs kebutuhan **Mode Solo (`Bayar di Toko`)**. | `........................` |
| B4 | *"Seminggu terakhir, berapa tamu baru yang datang gara-gara lihat Instagram toko Mas?"* | Peluang kanal tautan `/antrean/?toko=<slug>` di bio IG. | `........................` |
| B5 | *"Dari 10 pelanggan langganan Mas, kira-kira berapa yang menurut Mas mau bayar duluan sebelum duduk di kursi?"* | Kecocokan bayar di muka vs bayar setelah cukur. | `........................` |
| B6 | *"Pernah coba aplikasi kasir/booking sebelumnya? Apa alasan paling cepat bikin Mas males lanjut pakai?"* | Ambang kerumitan UX untuk pemilik solo. | `........................` |

Lembar catatan per toko (gandakan untuk RR Barber Studio dan Stupid Culture):

```text
Nama toko           : ______________________
Tanggal kunjungan   : ______________________
Nama narasumber     : ______________________
Rata-rata potong/hr : Hari biasa ____ | Akhir pekan ____
Status QRIS statis  : [ ] Ada (merek: ________)   [ ] Belum ada
Merek/OS HP owner   : ______________________
Kutipan penting     : ______________________
```

---

## Track C — Pelanggan B2C (Minimal 10 Responden)

Sasar 2 kelompok: pelanggan di ruang tunggu yang ditawari QR meja, dan pelanggan yang berhenti di layar konfirmasi / batal booking. Durasi: 2–3 menit.

| # | Pertanyaan Singkat | Tujuan Uji |
|---|---|---|
| C1 | *"Kalau cuma buat lihat antrean dan booking barbershop ini, Mas lebih nyaman buka tautan browser lewat QR atau unduh aplikasi ukuran ~32 MB?"* | RAT #1 (friksi APK vs Web Booking). |
| C2 | *"Tadi waktu lihat batas bayar QRIS 15 menit, sempat bingung atau buru-buru nggak? Di bagian mana?"* | Friksi batas TTL 15 menit. |
| C3 | *"Kalau ada acara mendadak, Mas lebih milih bisa pindah jadwal 1 kali gratis (minimal 2 jam sebelumnya) atau batal dengan potongan admin 10%?"* | RAT #4 (reschedule 1x gratis vs refund 10%). |
| C4 | *"Seberapa sering Mas jadi pergi cari tempat lain karena pas sampai barbershop ternyata kursi penuh?"* | Validasi kebutuhan kepastian jam giliran. |
| C5 | *"Kira-kira apa yang bikin Mas ragu bayar QRIS duluan untuk cukur di sini?"* | Akar hambatan kepercayaan. |

Tabel rekap cepat 10 responden pelanggan (isi kode `P1`–`P10`, tanpa nama lengkap atau nomor HP untuk menjaga privasi):

| Kode | Toko | Pilih Web / APK | Komentar TTL 15 mnt | Pilih Reschedule / Refund 10% | Alasan Ragu Bayar di Muka |
|---|---|---|---|---|---|
| P1 | | | | | |
| P2 | | | | | |
| P3 | | | | | |
| P4 | | | | | |
| P5 | | | | | |
| P6 | | | | | |
| P7 | | | | | |
| P8 | | | | | |
| P9 | | | | | |
| P10 | | | | | |

---

## Wawancara Harga Van Westendorp + Uji Komitmen Level 4

Gunakan skrip ini pada Minggu 3 setelah pemilik toko benar-benar mencoba aplikasi selama minimal 10–14 hari.

**Kalimat pengantar:**
> *"Mas, anggap sistem Geges sudah berjalan rapi 3 bulan: antrean jelas, bentrok WA berkurang, dan laporan kas plus komisi kapster terekap tiap malam. Saya minta patokan harga yang jujur untuk langganan per bulan di toko Mas."*

1. **Terlalu mahal (`PM`):** *"Di angka berapa per bulan Mas langsung menolak dan merasa nggak masuk akal buat dipakai?"*
2. **Terlalu murah (`TL`):** *"Di angka berapa per bulan Mas malah curiga aplikasinya murahan, nggak dirawat, atau bakal mati?"*
3. **Mulai mahal tapi masih dipertimbangkan (`M`):** *"Di angka berapa per bulan mulai terasa cukup berat, tapi Mas masih mau mikir buat bayar karena hasilnya jelas?"*
4. **Terasa untung / *bargain* (`B`):** *"Di angka berapa per bulan Mas merasa itu murah banget dan langsung cocok?"*
5. **Uji komitmen Level 4 (wajib ditanyakan):** *"Kalau masa gratis selesai nanti dengan kondisi fitur hari ini, apakah Mas bersedia lanjut bayar di angka [isi jawaban #4 atau #3] mulai bulan ke-4? Kalau belum, 1 fitur apa yang wajib beres dulu?"*

### Lembar Skor Kualitatif Harga

| Nama Toko | Kapster Aktif | #1 Terlalu Mahal | #2 Terlalu Murah | #3 Mulai Mahal | #4 Untung | #5 Bersedia Lanjut? (Ya / Syarat / Tidak) | 1 Fitur Wajib Sebelum Bayar |
|---|---|---|---|---|---|---|---|
| Febrian Barbershop | 3 | Rp | Rp | Rp | Rp | | |
| RR Barber Studio | 1 | Rp | Rp | Rp | Rp | | |
| Stupid Culture | 1 | Rp | Rp | Rp | Rp | | |
| Prospek luar #1 | | Rp | Rp | Rp | Rp | | |
| Prospek luar #2 | | Rp | Rp | Rp | Rp | | |

Catatan keandalan: validasi statistik Van Westendorp idealnya membutuhkan 100–300 responden `[Medium confidence]`. Dengan 3 mitra pilot ditambah beberapa toko prospek di Tegal, perlakukan angka di atas sebagai **arah kualitatif awal** untuk menentukan paket uji (`Starter Rp0` vs `Pro Rp25.000/kapster/bln`), lalu buktikan lewat pembayaran nyata.

---

## Template 1 Halaman: Surat Kesediaan Uji Pilot 30 Hari & Komitmen Harga (Level 4)

*(Salin dan cetak 1 halaman per mitra jika diperlukan pembaruan persetujuan uji lapangan.)*

```text
SURAT KESEDIAAN UJI PILOT 30 HARI — GEGES SMARTBARBER
Tanggal: ____ / ____ / 2026

Saya yang bertanda tangan di bawah ini:
- Nama Pemilik     : ______________________________________
- Nama Barbershop  : ______________________________________
- Alamat           : ______________________________________
- Jumlah Kapster   : ______ kapster aktif | Kasir khusus: [ ] Ya  [ ] Tidak

Menyatakan bersedia mengikuti uji lapangan 30 hari aplikasi Geges SmartBarber
(periode ____ / ____ / 2026 s.d. ____ / ____ / 2026) dengan ketentuan:

1. Biaya selama masa uji 30 hari: Rp0 (gratis penuh, tanpa potongan transaksi QRIS).
   Seluruh uang pelanggan masuk langsung ke rekening/QRIS milik barbershop.
2. Ruang lingkup uji: pemasangan 1 standee QR meja/cermin, pencatatan transaksi
   walk-in/online, dan evaluasi singkat mingguan bersama tim pengembang
   (Irsyad — Universitas Harkat Negeri, NIM 23090111).
3. Privasi & penelitian: data durasi dan jumlah antrean yang dipakai untuk laporan
   skripsi D4 TTG bersifat anonim tanpa menampilkan nomor HP, email, atau identitas
   pribadi pelanggan. Barbershop berhak berhenti kapan saja dengan pemberitahuan WA.
4. Pernyataan niat pasca-pilot (opsional — bukti komitmen Level 4, bukan tagihan):
   [ ] Bersedia lanjut pada paket Starter Rp0/bln (1 kapster aktif)
   [ ] Bersedia lanjut berbayar di kisaran Rp _________/bln apabila target manfaat
       tercapai dan fitur berikut tersedia: _____________________________________
   [ ] Belum bersedia memutuskan sebelum hasil 30 hari selesai.

Pemilik / Perwakilan Mitra                  Pengembang Geges SmartBarber


( ________________________ )                ( ________________________ )
Nama:                                       Nama:
```
