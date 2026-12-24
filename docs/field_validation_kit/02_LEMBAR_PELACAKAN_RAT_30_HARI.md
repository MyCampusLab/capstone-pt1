# Lembar Pelacakan RAT 30 Hari, Ketahanan Webhook & Data Bab 4

Dokumen ini menjadi buku catatan utama selama 30 hari di lapangan. Setiap keputusan menambah fitur atau mengubah model harga wajib mengikuti angka **Lulus / Gagal** di tabel ini.

## Ringkasan Ambang Lulus / Gagal (RAT #1–#5)

Mengacu pada Bagian 8 [BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md#L306-L316) dan pembaruan fitur Sprint 3B (`acdabd38`).

| Kode | Asumsi Paling Berisiko | Bukti yang Diukur | Ambang Lulus (*Pass*) | Ambang Gagal (*Fail*) | Keputusan Jika Gagal (*Pivot*) | Status |
|---|---|---|---|---|---|---|
| **RAT #1** | Pelanggan Tegal mau memakai alur digital saat antre (Web Browser vs APK `--split-per-abi` `~32,3 MB`). | Dari 50 penawaran nyata via QR meja selama 14 hari: catat `Scan` -> `Buka Web / Install APK` -> `Booking Selesai`. | `>= 25%` (`>= 13/50`) menyelesaikan 1 booking. | `< 10%` (`< 5/50`) setelah 50 penawaran. | Fokuskan penuh ke **Web Booking ringan** (termasuk opsi *Bayar di Toko* di `web_portal/assets/js/booking.js`), jadikan APK hanya untuk pelanggan rutin. | `[ ] Belum` |
| **RAT #2** | Kasir **Febrian (Irma)** mau mencatat semua tamu walk-in tanpa balik ke buku tulis. | Stopwatch 20 tiket walk-in Sabtu/Minggu sore + rasio potong tercatat di aplikasi minggu ke-2. | Rata-rata `< 15 detik` dan `>= 80%` potong harian tercatat tanpa diingatkan. | `< 50%` tercatat atau kasir kembali ke buku. | Sederhanakan layar input walk-in jadi 1 layar cepat & dorong penggunaan rutin **Rekap Komisi Kapster** di `SalesReportScreen`. | `[ ] Belum` |
| **RAT #3** | Solo barber (**RR Studio** & **Stupid Culture**) tetap nyaman menerima booking daring tanpa kasir. | 10 pesanan daring: waktu respons konfirmasi, berapa kali potong terganggu, & preferensi *Bayar di Toko* vs QRIS manual. | Respons `< 2 menit` dan pemilik menyatakan tidak mengganggu cukur. | Sering terlewat sampai tamu duduk atau pemilik mengeluh repot. | Standarkan solo barber ke **Mode Solo (`allow_pay_at_shop = true`)** atau aktifkan webhook otomatis penuh tanpa verifikasi manual. | `[ ] Belum` |
| **RAT #4** | Aturan potongan refund 10% tidak menghambat niat bayar di muka, dan opsi **Reschedule 1x Gratis** menurunkan ketakutan batal. | Konversi `Masuk Konfirmasi` -> `Lanjut Bayar` -> `Lunas`, jumlah pemakaian reschedule, dan alasan 10 pelanggan batal. | Konversi `>= 50%` dan `< 2/10` menyebut potongan 10% sebagai alasan batal. | `>= 5/10` batal karena potongan 10%. | Jadikan **Reschedule 1x Gratis (>= H-2 jam)** pesan utama di layar konfirmasi dan evaluasi penurunan/penghapusan potongan 10% selama uji awal. | `[ ] Belum` |
| **RAT #5** | Minimal 2 dari 3 mitra bersedia lanjut membayar setelah masa gratis 30 hari. | Wawancara Van Westendorp + komitmen Level 4 (tanda tangan surat kesediaan / kesepakatan bulan ke-4). | `>= 2/3` mitra sepakat harga realistis (mis. `Rp50.000–Rp100.000/bln`) dengan syarat jelas. | `0/3` mau membayar walau `Rp35.000/bln`. | Identifikasi 1 fitur wajib bayar (komisi kapster / pengingat WA) atau ubah satuan tagihan. | `[ ] Belum` |

---

## Log RAT #1 — Funnel QR Meja (Target 50 Penawaran dalam 14 Hari)

Catat terpisah untuk jalur **Browser (`/antrean/`)** dan **Install APK (`~32,3 MB` arm64-v8a)** agar terlihat jelas sumber friksi sebenarnya.

| Tanggal | Toko | Kanal Ditawarkan (Web / APK) | Jml Ditawari | Jml Scan QR | Buka Web / Selesai Install | Lanjut Booking | Selesai Lunas / Tiket | Hambatan Terbanyak |
|---|---|---|---|---|---|---|---|---|
| | | | | | | | | |
| | | | | | | | | |
| | | | | | | | | |
| | | | | | | | | |
| | | | | | | | | |
| **TOTAL** | | | **Target: 50** | | | | | |

---

## Log RAT #2 — Stopwatch Kasir `< 15 Detik` & Disiplin Harian (Febrian Barbershop)

Ukur dari saat Irma mulai menekan tombol tambah walk-in hingga nomor tiket antrean tampil di layar. Ambil 20 sampel saat jam ramai Sabtu & Minggu.

| # | Hari / Jam (WIB) | Waktu Input (detik) | Berhasil `< 15 dtk`? (Y/T) | Ada Kendala / Salah Ketuk? |
|---|---|---|---|---|
| 1 | | | | |
| 2 | | | | |
| 3 | | | | |
| 4 | | | | |
| 5 | | | | |
| 6 | | | | |
| 7 | | | | |
| 8 | | | | |
| 9 | | | | |
| 10 | | | | |
| 11 | | | | |
| 12 | | | | |
| 13 | | | | |
| 14 | | | | |
| 15 | | | | |
| 16 | | | | |
| 17 | | | | |
| 18 | | | | |
| 19 | | | | |
| 20 | | | | |

**Rekap Disiplin Pencatatan Mingguan (Febrian Barbershop):**

| Minggu | Total Potong Riil (Buku/Hitungan Kursi) | Tercatat di Aplikasi | Capture Rate (%) | Diingatkan Founder? (Y/T) | Dipakai untuk Cek **Rekap Komisi Kapster**? (Y/T) | Checklist Aktivasi 5 Langkah Selesai? |
|---|---|---|---|---|---|---|
| Minggu 1 | | | | | | `.../5` |
| Minggu 2 | | | | | | `.../5` |
| Minggu 3 | | | | | | `.../5` |
| Minggu 4 | | | | | | `.../5` |

---

## Log RAT #3 — Uji Mode Solo (RR Barber Studio & Stupid Culture)

Catat 10 pesanan daring nyata (5 di RR Studio, 5 di Stupid Culture) dan bandingkan mode **QRIS/Transfer Manual** vs **Mode Solo: Izinkan Bayar di Toko** (`BarbershopSettingsScreen` -> switch `Mode Solo: Izinkan Bayar di Toko`).

| # | Toko | Mode Uji (QRIS Manual / Bayar di Toko) | Jam Pesan | Jam Respon / Dilihat | Waktu Respon (menit) | Ganggu Saat Cukur? (Y/T) | Tamu Datang Sesuai Jam? (Y/T) | Catatan Pemilik |
|---|---|---|---|---|---|---|---|---|
| 1 | | | | | | | | |
| 2 | | | | | | | | |
| 3 | | | | | | | | |
| 4 | | | | | | | | |
| 5 | | | | | | | | |
| 6 | | | | | | | | |
| 7 | | | | | | | | |
| 8 | | | | | | | | |
| 9 | | | | | | | | |
| 10 | | | | | | | | |

---

## Log RAT #4 — Kepercayaan Bayar, Reschedule 1x Gratis & Alasan Batal

| Minggu | Toko | Masuk Layar Konfirmasi | Lanjut ke QRIS / Bayar | Lunas / Tiket Aktif | Konversi (%) | Pakai Reschedule 1x Gratis (`reschedule_count`) | Batal Expired 15 mnt | Ajukan Refund 10% |
|---|---|---|---|---|---|---|---|---|
| Minggu 1 | | | | | | | | |
| Minggu 2 | | | | | | | | |
| Minggu 3 | | | | | | | | |
| Minggu 4 | | | | | | | | |

**Log 10 Alasan Batal / Tidak Jadi Bayar (P1–P10):**

| Kode | Toko | Tahap Batal (Konfirmasi / QRIS / Sesudah Bayar) | Menyebut Potongan 10%? (Y/T) | Menyebut Batas 15 Menit? (Y/T) | Alasan Utama |
|---|---|---|---|---|---|
| B1–B10 | | | | | *(Isi 1 baris per kasus di catatan HP atau CSV)* |

---

## Log RAT #5 — Evaluasi Paket per Kapster Aktif & Titik Impas (BEP)

Rujukan model bisnis: `Starter Rp0/bln` (1 kapster aktif) vs `Pro Rp25.000/kapster aktif/bln` (min. `Rp50.000/bln` untuk 2 kapster; contoh Febrian 3 kapster = `Rp75.000/bln`). Biaya tetap kas pasca-Free Tier diperkirakan **`Rp500.000/bln`** (Supabase Pro `$25` ≈ `Rp400.000` + domain/ops `Rp100.000`, asumsi kurs `Rp16.000/USD`) `[Low confidence — verifikasi kurs saat upgrade]`. Target BEP: **7 toko Pro** (`7 × Rp75.000 = Rp525.000/bln`).

| Toko | Paket Uji Saat Ini | Angka Harga Nyaman (Van Westendorp) | Status Komitmen Level 4 | Syarat Fitur Wajib |
|---|---|---|---|---|
| Febrian Barbershop (`3` kapster) | `trial_pilot` | Rp `...........` / bln | `[ ] Ya  [ ] Syarat  [ ] Tidak` | |
| RR Barber Studio (`1` kapster) | `trial_pilot` | Rp `...........` / bln | `[ ] Ya  [ ] Syarat  [ ] Tidak` | |
| Stupid Culture (`1` kapster) | `trial_pilot` | Rp `...........` / bln | `[ ] Ya  [ ] Syarat  [ ] Tidak` | |

---

## Checklist Ketahanan Webhook `dompetku-webhook` di HP Android Kasir

Wajib dijalankan sebelum akhir pekan di HP yang menerima notifikasi mutasi QRIS. Penghemat baterai Android sering mematikan listener notifikasi saat layar terkunci lama `[Medium confidence]`.

1. **Xiaomi / Redmi / POCO (MIUI / HyperOS):**
   - [ ] Setelan -> Aplikasi -> Kelola Aplikasi -> aplikasi notifikasi/merchant -> **Penghemat baterai: Tanpa pembatasan**.
   - [ ] Aktifkan **Mulai otomatis (*Autostart*)**.
   - [ ] Buka daftar aplikasi terbaru (*Recents*) lalu **kunci (ikon gembok)** agar tidak tertutup saat *clear RAM*.
2. **Samsung (OneUI):**
   - [ ] Pengaturan -> Aplikasi -> aplikasi terkait -> Baterai -> pilih **Tidak dibatasi (*Unrestricted*)**.
   - [ ] Perawatan Perangkat -> Baterai -> Batas penggunaan latar belakang -> masukkan ke **Aplikasi yang tidak pernah tidur**.
3. **Oppo / Realme (ColorOS):**
   - [ ] Pengaturan -> Aplikasi -> Manajemen Aplikasi -> Penggunaan Baterai -> aktifkan **Izinkan aktivitas latar belakang** & **Izinkan mulai otomatis**.
   - [ ] Kunci aplikasi di layar *Recents*.
4. **Vivo (FuntouchOS):**
   - [ ] Pengaturan -> Baterai -> Penggunaan daya baterai latar belakang -> pilih **Penggunaan daya latar belakang tinggi**.
   - [ ] Aktifkan **Mulai otomatis** di Pengaturan -> Aplikasi.
5. **Uji Nyata Sebelum Jam Ramai Sabtu:**
   - [ ] Kunci layar HP kasir selama **10 menit** (jangan sentuh).
   - [ ] Lakukan 1 pembayaran QRIS uji nominal kecil (mis. kode unik aktif).
   - [ ] Catat selisih waktu antara notifikasi masuk dan status pesanan berubah `Lunas`: `______ detik` (target **`< 30 detik`**).
   - [ ] Pastikan kasir tahu tombol **verifikasi manual 1-ketuk** bila HP kehabisan baterai atau sinyal putus.

---

## Checklist Kebersihan Data Skripsi Bab 4

- [ ] Total transaksi riil selesai lintas 3 mitra mencapai **`n >= 60`** (`__` dari Febrian, `__` dari RR Studio, `__` dari Stupid Culture).
- [ ] Seluruh transaksi uji milik akun `@geges.test` atau demo founder sudah ditandai/disaring agar tidak merusak rata-rata.
- [ ] Ekspor CSV dari **Super Admin Console -> Lab Skripsi** berhasil diunduh dan disimpan di folder cadangan lokal.
- [ ] Perhitungan akhir diperiksa terhadap target proposal: **`MAE < 4,0 menit`**, **`MAPE < 15,0%`**, dan penurunan variansi beban kerja kapster (Febrian Barbershop) **`>= 30%`**.
- [ ] Data publikasi tidak memuat nomor HP, email, atau foto KTP pemilik toko.
