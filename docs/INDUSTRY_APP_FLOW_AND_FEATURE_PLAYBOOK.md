# Playbook Arsitektur Alur Aplikasi, Prioritas Fitur & Kepatuhan Industri Geges SmartBarber

Dokumen pendamping [BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md) (24 Desember 2026, branch `v2-supabase-clean`). Menerapkan empat skill produk tambahan (`onboarding`, `churn-prevention`, `customer-journey-map`, `prioritization-frameworks`) serta benchmark industri barbershop global (Squire, Fresha, Booksy), siklus tagihan SaaS B2B SMB, regulasi Indonesia (UU PDP & PSE Komdigi), dan syarat rilis Google Play Store.

Tag keyakinan fakta:
- `[High confidence]` — terverifikasi langsung dari berkas kode (`19` modul di `lib/features/`, `37` berkas view, `36` migrasi SQL), ukuran byte APK (`86.252.958` & `86.252.510` byte), atau teks kebijakan resmi yang ditinjau.
- `[Medium confidence]` — bersumber dari dokumentasi publik industri, standar SaaS SMB, dan regulasi nasional 2025/2026.
- `[Low confidence]` — estimasi skor awal untuk diskusi prioritas (`RICE`/waktu pengembangan) sebelum diukur dari data pengguna nyata.

---

## 1. Cara Industri Profesional Merancang Alur Aplikasi dari Nol (7 Tahap)

Perusahaan aplikasi profesional tidak mulai dengan menggambar layar login lalu menambah fitur satu per satu. Urutan kerjanya mengikuti 7 tahap **Product Flow Engineering**:

| Tahap | Pertanyaan Kunci | Artefak Keluaran | Jebakan yang Dicegah |
|---|---|---|---|
| **1. JTBD & Opportunity** | Masalah nyata apa yang sedang dikerjakan pengguna (pelanggan & pemilik toko)? | Daftar masalah prioritas berbasis `Opportunity Score = Importance × (1 − Satisfaction)`. | Membuat fitur keren yang sebenarnya tidak dibutuhkan siapa pun. |
| **2. Customer Journey Map** (`customer-journey-map`) | Apa tahapan dari kenal produk → pakai → ulang → merekomendasikan, termasuk emosi & titik batalnya? | Tabel `Stage / Touchpoint / User Action / Emotion / Pain Point / Opportunity`. | Mengabaikan pengalaman di luar layar HP (mis. antrean fisik di kursi, cetak QR di meja). |
| **3. Service Blueprint** | Apa yang dilihat pengguna (*frontstage*), apa yang terjadi di sistem/server (*backstage*), dan apa tugas tim pendukung (*support*)? | Diagram alur lintas peran (Pelanggan ↔ Kasir ↔ Kapster ↔ Webhook/DB ↔ Super Admin). | Alur terlihat mulus di mockup UI, tetapi macet di dunia nyata (mis. solo barber tidak sempat cek mutasi). |
| **4. Complete Flow & Edge States** | Selain jalur mulus (*happy path*), apa yang terjadi saat gagal bayar, sinyal putus, data kosong, terlambat datang, atau salah pencet? | 5 status wajib tiap layar: **Loading, Empty, Error, Offline/Retry, Recovery**. | Aplikasi berhenti atau pengguna bingung saat dihadapkan pada layar kosong atau error. |
| **5. Onboarding & *Aha! Moment*** (`onboarding`) | Jalur terpendek (*Minimum Path to Value / MPTV*) agar pengguna merasakan manfaat inti secepat mungkin? | Definisi *Activation Event* terukur + checklist setup 3–7 langkah + *empty state* aktif. | Memasang tur modal panjang yang tidak mengantar pengguna ke hasil nyata. |
| **6. Subscription & Entitlements** | Bagaimana sistem mengikat status bayar paket dengan fitur yang boleh diakses tanpa menghapus data toko? | Mesin status tagihan terpisah dari hak akses (`Trialing → Active → Past_Due → Grace → Suspended → Cancelled`). | Mengunci toko secara mendadak saat gagal bayar atau memaksa admin mengubah flag manual. |
| **7. Event Analytics & Retention Loop** (`churn-prevention`) | Kejadian apa yang menandakan pengguna hampir berhenti (*churn*), dan apa pemicu untuk kembali? | Skema *event tracking* + *health score* + pengingat balik + alur berhenti beradab (*cancel save flow*). | Hanya mengecek total download tanpa tahu di langkah mana pengguna menghilang. |

### Arsitektur Aplikasi Dual-App + Web Companion (Pola Squire / Booksy)
Geges SmartBarber sudah meniru pola industri **Dual-App** seperti **Squire** (`Squire` untuk pelanggan, `Squire Commander` untuk staf/owner). Celahnya berada di pintu masuk ketiga: **Web Booking Companion ringan** (klik tautan dari bio Instagram / scan QR meja kasir / Google Maps → langsung pesan di browser tanpa mengunduh aplikasi 86,3 MB). Di industri modern, kombinasi terbaiknya adalah:
- **Web Booking ringan** → akuisisi pelanggan baru berfriksi rendah (sekali tap dari QR/IG/Maps).
- **APK Customer** → tempat pelanggan langganan menyimpan riwayat cukur, menerima notifikasi antrean real-time, dan memesan ulang dalam 2 ketukan.
- **APK Partner** → alat kerja harian kasir, kapster, dan owner di meja toko.

---

## 2. Service Blueprint & 4 Alur Inti Geges SmartBarber

### A. Alur Pelanggan B2C (Penemuan → Booking → Rebooking)

```mermaid
flowchart TD
    A["Scan QR meja / IG / Cari toko"] --> B["Buka APK Customer (86,3 MB - titik friksi)"]
    B --> C["Pilih Barbershop, Layanan & Kapster"]
    C --> D{"Pilih Kapster Spesifik?"}
    D -- "Ya (+barber_selection_fee jika aktif)" --> E["Cek estimasi Fuzzy Sugeno"]
    D -- "Bebas (Smart Dispatch)" --> E
    E --> F["Konfirmasi: batas bayar 15m, H-10, refund 10%"]
    F --> G["QRIS EMVCo Dinamis + Kode Unik"]
    G --> H{"Terbayar dalam 15 menit?"}
    H -- "Tidak (expire-unpaid)" --> I["Tiket otomatis batal & slot terbuka"]
    H -- "Ya (Webhook / Cek Manual)" --> J["Tiket QR Check-In H-10 aktif"]
    J --> K{"Datang tepat waktu?"}
    K -- "Telat saat dipanggil" --> L["Kasir set on_hold sementara"]
    K -- "Hadir & QR discan kasir" --> M["Potong rambut & Selesai"]
    M --> N["Celah: Belum ada pengingat rebooking 28 hari"]
    M --> O["Celah: Belum ada dorongan ulasan Google Maps"]
```

### B. Alur Mitra B2B (Akuisisi → Aktivasi → Operasional Harian)

```mermaid
flowchart TD
    A["Pemilik unduh APK Partner"] --> B["Layar Login Partner (saat ini buntu!)"]
    B --> C["Usulan: Tombol Gabung Jadi Mitra Geges"]
    C --> D["Daftar akun & Isi form + unggah KTP/KYC"]
    D --> E["Status: Menunggu Tinjauan (hindari Akses Ditolak)"]
    E --> F{"Keputusan Super Admin"}
    F -- "Ditolak" --> G["Notifikasi alasan + perbaiki & kirim ulang"]
    F -- "Disetujui" --> H["Role naik ke admin_owner & tenant aktif"]
    H --> I["Checklist Aktivasi 5 Langkah (celah baru)"]
    I --> J{"Tipe Operasional Toko"}
    J -- "Multi-Chair (Febrian: 3 kapster + kasir)" --> K["Smart Dispatch + Kasir input walk-in <15 dtk"]
    J -- "Solo Barber (RR/Stupid Culture: 1 kapster)" --> L["Booking jadwal + perlu webhook otomatis penuh"]
    K --> M["Rekap Kas Harian"]
    L --> M
    M --> N["Celah: Rekap bayar komisi kapster belum dihitung"]
```

### C. Alur Uang, Pembatalan & Sengketa Refund 10%

```mermaid
flowchart TD
    A["Pelanggan bayar QRIS dinamis"] --> B["Dana masuk langsung ke rekening/QRIS toko"]
    B --> C{"Sumber Verifikasi"}
    C -- "Webhook Dompetku otomatis" --> D["Status lunas instan"]
    C -- "Manual (unggah bukti)" --> E["Kasir cek mutasi & setujui (rawan macet di solo barber)"]
    D --> F{"Pelanggan minta batal?"}
    E --> F
    F -- "Ya" --> G["Potongan admin 10% -> Refund 90% manual oleh toko"]
    G --> H["Toko unggah bukti transfer refund"]
    H --> I["Celah: Belum ada batas SLA refund & jalur eskalasi sengketa"]
```

### D. Mesin Status Langganan SaaS B2B (*Subscription & Entitlements State Machine*)

Di `supabase/migrations/20261219083450_core_multitenant_schema.sql:24-56`, tabel `public.tenants` saat ini hanya memiliki `is_open` dan `is_active` `[High confidence]`. Sistem produksi industri **memisahkan** status tagihan dari hak akses fitur dan memakai alur tahan banting berikut:

```mermaid
stateDiagram-v2
    [*] --> Trialing: "Tenant disetujui (uji coba 30-90 hari)"
    Trialing --> Active: "Bayar paket pertama berhasil"
    Trialing --> StarterFree: "Turun ke paket gratis (1 kapster)"
    Active --> Past_Due: "Tagihan jatuh tempo belum lunas"
    Past_Due --> Grace_Period: "Masa tenggang B2B (7-14 hari, akses tetap jalan)"
    Grace_Period --> Active: "Pelanggan melunasi tagihan"
    Grace_Period --> Suspended: "Tenggang habis (mode Baca-Saja, data utuh)"
    Suspended --> Active: "Pelunasan diterima (akses pulih otomatis)"
    Active --> Paused: "Jeda musiman (1-3 bulan)"
    Paused --> Active: "Aktif kembali"
    Suspended --> Cancelled: "Berhenti permanen (simpan arsip 30-90 hari)"
    Active --> Cancelled: "Minta batal lewat exit survey + save offer"
```

Aturan rekayasa penting untuk mesin status di atas:
1. **Jangan langsung hapus data saat gagal bayar.** Status `Suspended` hanya menutup pembuatan booking baru (mode *read-only*) dan tetap mengizinkan pemilik login untuk melunasi tagihan atau mengekspor laporan.
2. **Idempotensi webhook & tabel audit.** Setiap perubahan status wajib mencatat `previous_state`, `new_state`, `trigger_event_id`, dan `timestamp` agar tidak terjadi aktivasi ganda saat webhook terkirim dua kali.

---

## 3. Rekayasa Onboarding, *Aha! Moment* & Aktivasi (`onboarding`)

Berdasarkan prinsip `onboarding` (**Time-to-Value**, **MPTV**, **BJ Fogg `B = M × A × P`**, **Default: tanpa tur modal otomatis**):

### A. Definisi *Aha! Moment* & Jendela Pengukuran

| Sisi | *Aha! Moment* (Aksi Awal yang Diprediksi Mengunci Retensi) | Jendela Aktivasi | Hasil Retensi yang Dipantau |
|---|---|---|---|
| **Pelanggan B2C** | Menyelesaikan **1 booking + QR Check-In** dengan waktu tunggu sesuai estimasi (±5 menit). | 7 hari sejak daftar | Kembali memesan potong rambut ke-2 dalam 21–45 hari (kohort matang). |
| **Pemilik / Kasir B2B** | Mencatat **>= 10 transaksi riil** (walk-in atau online) dan melihat rekap kas malam yang cocok dengan laci uang. | 7 hari sejak akun disetujui | Masih aktif mencatat transaksi di minggu ke-4 dan ke-8. |

*(Catatan penting dari skill `onboarding`: korelasi awal belum membuktikan sebab-akibat. Catat kohort daftar secara penuh — jangan menghitung pengguna baru yang belum sampai minggu ke-4 sebagai pengguna yang berhenti.)*

### B. Audit Hambatan Aktivasi Geges Saat Ini (*Finding → Impact → Fix*)

| Temuan Saat Ini | Dampak | Rekomendasi | Prioritas |
|---|---|---|---|
| **APK universal `86,3 MB`** (`86.252.958` byte Customer; `86.252.510` byte Partner) `[High confidence]` | Lambat diunduh di data seluler, memakan ruang HP murah pelanggan & staf. | Untuk sideload pilot: bangun dengan `--split-per-abi` (`arm64-v8a`). Untuk Play Store: unggah **Android App Bundle (`.aab`)** agar ukuran unduhan turun sekitar 55–65% `[Medium confidence — perlu diukur saat build nyata]`. | **Tinggi** |
| **Jalan buntu di login Partner** (`unified_auth_screen.dart:432-441`) `[High confidence]` | Calon mitra berhenti total sebelum daftar. | Ganti kartu pasif menjadi CTA **"Gabung Jadi Mitra Geges"** → daftar → KYC → layar status menunggu tinjauan. | **Kritis** |
| **Belum ada checklist setup pasca-persetujuan** `[High confidence]` | Pemilik toko baru tidak tahu urutan wajib (jam buka → layanan → kapster → QRIS → uji 1 booking). | Tambahkan kartu checklist **5 langkah** di atas dasbor pemilik (*Endowed Progress*: 1 langkah "Akun Disetujui" sudah tercentang; boleh ditutup/disembunyikan): (1) Jam buka & libur, (2) Minimal 3 layanan, (3) Tambah kapster & tarif, (4) Unggah QRIS statis, (5) Catat 1 tiket uji. | **Tinggi** |
| **Empty state pasif** | Layar kosong pada daftar antrean atau laporan membuat staf baru mengira aplikasi rusak. | Isi setiap *empty state* dengan 1 kalimat penjelasan manfaat + 1 tombol aksi langsung (mis. *"Belum ada antrean hari ini. Catat tamu walk-in pertama."*). | **Sedang** |

---

## 4. Benchmark Industri Vertikal Barbershop

Perbandingan objektif berdasarkan kode Geges saat ini `[High confidence]` dan dokumentasi publik 2025/2026 (`Squire`, `Fresha`, `Booksy`, `Zenwel`, `Majoo/Moka`) `[Medium confidence]`:

| Dimensi Fitur & Bisnis | Geges SmartBarber v2 | Squire (Global Leader) | Fresha (Global) | Booksy (Global) | Zenwel (ID Lokal) | Majoo / Moka (POS Umum ID) |
|---|---|---|---|---|---|---|
| **Model Aplikasi** | Dual APK Android (Customer + Partner) | Dual App + Web Widget + Book w/ Google | Dual App + Web Marketplace | Dual App + Web | App + Link booking IG/Google | POS Kasir (tanpa marketplace antrean barber) |
| **Estimasi Antrean Cerdas** | **Ya (Fuzzy Sugeno + Smart Dispatch)** | Tidak (slot kalender tetap) | Tidak (slot kalender) | Tidak (slot kalender) | Tidak (slot kalender) | Tidak |
| **Tarif Beda per Kapster** | **Ya (`barber_service_prices` + `barber_selection_fee`)** | Ya | Ya | Ya | Ya | Terbatas |
| **Biaya Payment Gateway** | **0% (QRIS statis dinamis EMVCo)** | Ada MDR kartu/instant payout | Ada biaya transaksi & 20% klien baru marketplace | Biaya langganan tinggi + opsi kartu | Bervariasi | MDR gateway/EDC |
| **Harga Langganan Bulanan** | Flat Rp99rb *(usulan: Rp0 / Rp25rb per kursi)* | ~$30 solo / $100–$150 Pro / $250 Titan | $0 dasar + komisi marketplace | ~$30–$35 + ~$20/staf tambahan | Tersedia paket gratis/terjangkau | Rp249rb–Rp299rb/outlet |
| **Web Booking Tanpa Install** | **Belum ada** | Ya | Ya | Ya | Ya (link web) | Tidak |
| **Rekap Komisi Kapster Otomatis** | **Sebagian** *(input `%` sudah ada; laporan bayar komisi belum ada)* | Ya (split otomatis + payout) | Ya | Ya | Ya | Ya (Majoo/add-on) |
| **CRM Riwayat Gaya Rambut** | **Belum ada** *(hanya catatan per tiket)* | Ya (foto + formula/catatan klien) | Ya | Ya | Ya | Dasar |
| **Pengingat Rebooking Otomatis (28 hari)** | **Belum ada** | Ya (SMS/Email) | Ya | Ya | Ya | Terbatas |
| **Perlindungan No-Show** | Bayar di muka + potongan refund 10% | Deposit/kartu tersimpan + denda telat | Deposit/kartu | Deposit + waitlist | Opsional | Tidak |
| **Siklus Tagihan & Grace Period** | **Belum ada** (`is_active` saja) | Ya (penuh) | Ya | Ya | Ya | Ya |
| **Alur Hapus Akun (Play Store)** | **Belum ada** | Ya | Ya | Ya | Ya | Ya |
| **Mode Solo Barber (Tanpa Kasir)** | Kurang optimal bila manual | Sangat kuat (`Independent`) | Kuat | Sangat kuat | Kuat | Kurang relevan |
| **Konsol Riset Skripsi (CSV MAE/MAPE)** | **Ya (`SuperAdminConsoleScreen`)** | Tidak | Tidak | Tidak | Tidak | Tidak |

**Posisi strategis Geges:** Keunggulan paling tajam hari ini ada di **estimasi antrean dinamis multi-kapster (Fuzzy Sugeno + Smart Dispatch)**, **biaya QRIS 0% MDR**, dan **harga ramah UMKM Indonesia**. Kekurangan terbesarnya ada di **pintu masuk tanpa install (Web Booking)**, **penghitung komisi otomatis**, **CRM riwayat gaya**, dan **kelengkapan kepatuhan produk produksi**.

---

## 5. Audit Maturitas 19 Modul Fitur & Prioritas Fitur (Kano + RICE)

### A. Skor Maturitas 19 Modul di `lib/features/` (1 = Dasar/Belum Ada, 5 = Standar Industri Siap Skala)
Total aset kode saat ini: **19 modul fitur**, **37 berkas view**, **36 migrasi SQL** `[High confidence]`.

| Modul (`lib/features/*`) | Peran | Skor | Catatan Jujur Berbasis Kode |
|---|---|---|---|
| `auth` | Bersama | `3/5` | Flavor guard sudah aman (`bea06a53`), namun login Partner buntu tanpa tombol daftar mitra. |
| `customer` | B2C | `4/5` | Discovery, peta/jarak, favorit, banner tiket aktif sudah bersih dan teruji. |
| `booking` | B2C | `4/5` | Multi-service, override tarif per kapster, `barber_selection_fee`, dan konfirmasi sudah jalan. |
| `payment` | B2C | `4/5` | QRIS EMVCo dinamis, TTL 15 menit, unggah bukti, webhook siap (uji lapangan ketahanan baterai masih wajib). |
| `bookings` | B2C | `4/5` | Tiket QR H-10, riwayat, pengajuan refund 10%. Perlu opsi *reschedule* 1x gratis jika RAT #4 gagal. |
| `notifications` | B2C | `3/5` | Notifikasi in-app + `send-push` siap; belum ada pengingat otomatis rebooking 28 hari atau ulasan Maps. |
| `profile` | B2C | `3/5` | Edit profil/favorit/rating ada; **belum ada tombol Hapus Akun permanen (wajib Play Store)**. |
| `partnership` | B2B | `3/5` | Form KYC 2 langkah & pelacakan status sudah kuat; terputus karena belum bisa diakses dari login Partner. |
| `legal` | Bersama | `2/5` | Ada `terms_page` & `privacy_page`, tapi KTP/KYC belum disebut di Kebijakan Privasi dan nama 3 toko masih *hardcoded*. |
| `partner` | B2B | `3/5` | Pemisahan peran `PartnerGate` rapi; belum ada checklist aktivasi 5 langkah bagi toko baru. |
| `partner_queue` | B2B | `4/5` | Live Queue & Manual Booking walk-in sudah rapi; waktu nyata `< 15 dtk` perlu diukur saat Sabtu sore. |
| `partner_payments` | B2B | `3/5` | Verifikasi bukti pembayaran jalan; berisiko jadi beban di solo barber bila webhook belum aktif. |
| `partner_cancellations` | B2B | `3/5` | Refund manual + unggah bukti jalan; belum ada SLA batas waktu & eskalasi sengketa. |
| `partner_catalog` | B2B | `4/5` | Kelola kapster, layanan, tarif override, dan kolom `commission_rate` (%) sudah tersedia. |
| `partner_store` | B2B | `4/5` | Jam buka, hari libur, galeri, `barber_selection_fee`, QRIS statis lengkap. |
| `partner_reports` | B2B | `3/5` | Laporan penjualan & kas bersih harian ada; **belum menghitung laporan komisi bayar kapster otomatis**. |
| `partner_account` | B2B | `3/5` | Profil/avatar staf lengkap; belum ada *subscription/billing status* atau alur hapus akun. |
| `partner_barberman` | B2B | `4/5` | Konsol kursi terisolasi tanpa bocor omzet/nomor HP pelanggan/token QR. |
| `super_admin` | Platform | `4/5` | Tinjau KYC, suspend toko, Lab Skripsi CSV MAE/MAPE, broadcast sudah lengkap di APK. |

### B. Pemisahan Kano (Memahami Ekspektasi) vs RICE (Urutan Pengerjaan)
Sesuai `prioritization-frameworks`: **Model Kano** dipakai untuk memahami jenis ekspektasi pelanggan (bukan untuk merangking langsung), sedangkan **RICE** = `(Reach × Impact × Confidence) / Effort` dipakai untuk mengurutkan pengerjaan. *(Skala Impact: `3` = sangat besar, `2` = besar, `1` = sedang, `0.5` = rendah; Reach = estimasi jumlah user/toko terdampak per kuartal; Effort = person-months perkiraan `[Low confidence — estimasi awal untuk 1 developer dibantu agen AI]`.)*

| Peringkat | Kandidat Fitur / Perbaikan | Kategori Kano | Reach | Impact | Conf. | Effort (bln) | Skor RICE | Kapan Dikerjakan |
|---|---|---|---|---|---|---|---|---|
| **1** | Tombol **Gabung Jadi Mitra** + alur daftar KYC dari Login Partner | *Must-Be* | 30 toko/calon | 3 | 95% | 0,10 | **855** | **Sekarang (Sprint 1)** |
| **2** | Build **`.aab` / `--split-per-abi`** (pangkas ukuran APK 86,3 MB) | *Performance* | 150 user | 2 | 90% | 0,05 | **5.400** *(quick win teknis)* | **Sekarang (Sprint 1)** |
| **3** | Perbarui `privacy_page` (cantumkan KTP/KYC) + `terms_page` (hapus hardcode + SLA refund) | *Must-Be* | 150 user | 2 | 95% | 0,08 | **3.563** *(kepatuhan)* | **Sebelum rilis publik** |
| **4** | Alur **Hapus Akun In-App + URL Web Penghapusan** (Play Store & UU PDP) | *Must-Be* | 150 user | 3 | 95% | 0,25 | **1.710** | **Wajib sebelum Play Store** |
| **5** | **Laporan Rekap Komisi Kapster Otomatis** (hitung dari `commission_rate` yang sudah ada) | *Performance* | 20 toko | 3 | 80% | 0,20 | **240** | **Bulan 1–2 (pengunci retensi B2B)** |
| **6** | **Checklist Aktivasi 5 Langkah** pada dasbor toko baru | *Performance* | 20 toko | 2 | 80% | 0,15 | **213** | **Bulan 2** |
| **7** | **Opsi 1x Reschedule Gratis** (pengganti potong 10% bila >= 2 jam sebelum jadwal) | *Attractive* | 120 user | 1 | 70% | 0,20 | **420** | **Jika RAT #4 gagal** |
| **8** | **Web Booking Ringan** (scan QR → browser → pesan tanpa install APK) | *Performance* | 300 user | 3 | 80% | 1,50 | **480** | **Jika RAT #1 gagal / pasca-sidang** |
| **9** | **Skema Harga per Kapster Aktif + State Machine Langganan & Grace Period** | *Must-Be* (skala) | 25 toko | 3 | 85% | 0,75 | **85** | **Saat > 5 toko berbayar** |
| **10** | **CRM Riwayat Gaya Rambut** + **Pengingat Rebooking 28 Hari** | *Attractive / Delighter* | 120 user | 2 | 70% | 0,60 | **280** | **Fase Ekspansi (Bulan 4+)** |

*(Catatan cara membaca skor: item #1–#4 adalah gerbang kelayakan dan quick win ber-effort sangat kecil; item #8 memiliki potensi Reach tertinggi namun ditunda sampai RAT #1 membuktikan berapa % pengunjung yang menolak install APK 86,3 MB.)*

---

## 6. Mesin Retensi, *Habit Loop* & Anti-Churn (`churn-prevention`)

### A. Loop Kebiasaan Pelanggan B2C (Siklus Potong 21–35 Hari)
- **Pemicu (*Trigger*):** notifikasi lembut pada **H+25 atau H+30** sejak potong terakhir (*"Sudah 4 minggu sejak terakhir potong di Febrian Barbershop. Cek slot kosong akhir pekan ini?"*).
- **Aksi Minimal (*Action*):** 1 ketuk langsung membuka layanan & kapster favorit terakhir.
- **Imbalan (*Reward*):** kepastian jam duduk tanpa antre + catatan preferensi gaya tersimpan (roadmap item #10).
- **Loop Ulasan H+2 Jam:** dorongan ringan 1-ketuk untuk meninggalkan ulasan Google Maps toko mitra setelah transaksi selesai (menaikkan visibilitas toko di pencarian lokal → menambah nilai yang dirasakan pemilik toko → menekan churn B2B).

### B. Anti-Churn B2B & *Dunning Stack* yang Manusiawi
Mengacu pada `churn-prevention` (churn sukarela biasanya 50–70%; churn tak sengaja akibat gagal bayar 30–50% dan paling mudah dipulihkan):

1. **Tanda Peringatan Dini (*Health Score* Sederhana per Toko, 0–100):**
   *Jangan menunggu toko berhenti bayar.* Tandai toko berisiko jika:
   - Frekuensi input transaksi turun **>= 50%** selama 14 hari berturut-turut.
   - Tidak ada login kasir/owner selama **7–14 hari**.
   - Jumlah kursi aktif dikurangi atau pemilik meminta ekspor seluruh data.
   *(Prinsip `churn-prevention`: bila satu sinyal belum tersedia, jangan dianggap `0` atau `100` — tandai `data belum cukup`.)*

2. **Dunning Ramah B2B (untuk tagihan manual QRIS/transfer bulanan di Indonesia):**
   - **H-3 sebelum jatuh tempo:** kirim rekap manfaat 1 bulan (*"Bulan ini 84 booking tercatat rapi lewat Geges"*) + tautan bayar perpanjangan.
   - **H+0 (jatuh tempo):** pengingat ramah lewat WA ke pemilik (bukan kasir/kapster!).
   - **H+3 & H+7 (Masa Tenggang / `Grace_Period` 7–14 hari):** akses penuh tetap jalan agar operasional Sabtu sore tidak mati mendadak; tampilkan banner tipis khusus `admin_owner`.
   - **H+14 (`Suspended` Baca-Saja):** blokir booking baru, tetap izinkan lihat riwayat & tombol bayar perpanjangan. **Jangan pernah langsung menghapus data toko.**

3. **Alur Pembatalan Beradab (*Cancel Flow* — Tanpa *Dark Pattern*):**
   `Klik Berhenti → Survei 1 Pertanyaan (5–7 alasan) → 1 Penawaran Relevan + 1 Alternatif → Konfirmasi Jelas → Akses Kembali Mudah`.
   - Alasan *"Terlalu mahal"* → tawarkan turun ke paket **Starter Rp0 (1 kapster)** (jangan biasakan diskon > 50% yang mendidik pelanggan membatalkan demi promo).
   - Alasan *"Sedang sepi / renovasi"* → tawarkan **Jeda 1–3 bulan (`Paused`)** (data aman, batas maks. 3 bulan agar tetap punya peluang aktif kembali).
   - Alasan *"Kurang fitur"* atau *"Ada bug"* → eskalasi langsung ke WA founder dalam 24 jam.
   - Alasan *"Toko tutup permanen"* → jangan tawarkan promo; terima dengan sopan dan tetap berikan tombol ekspor riwayat CSV.

---

## 7. Kepatuhan Hukum Indonesia (UU PDP, PSE Komdigi) & Gerbang Google Play Store

Bagian ini mengaudit kesenjangan hukum dan rilis yang ditemukan langsung di kode sumber `[High confidence]` terhadap ketentuan publik terbaru 2025/2026 `[Medium confidence — konsultasikan ke konsultan hukum/notaris saat membentuk PT/CV komersial]`:

### A. 3 Temuan Kepatuhan di Kode Sumber Geges Hari Ini
1. **Belum ada alur Hapus Akun permanen.** Pencarian di seluruh `lib/` menghasilkan nol fungsi penghapusan akun. [privacy_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/privacy_page.dart#L34-L36) hanya menyuruh pengguna *"menghubungi kontak dukungan resmi"* tanpa email, nomor WA, atau URL aktif.
2. **KTP / Dokumen KYC belum tertulis di Kebijakan Privasi.** [privacy_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/privacy_page.dart#L17-L20) hanya mencatat nama, email, telepon, riwayat booking, dan token FCM — belum menyebutkan pemrosesan foto KTP/dokumen usaha di bucket `kyc-documents` serta batas retensi penghapusannya.
3. **Nama 3 toko pilot ter-hardcode & tanpa SLA refund.** [terms_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/terms_page.dart#L18-L20) hanya menyebut 3 toko awal (usang begitu toko ke-4 masuk), dan bagian refund [terms_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/terms_page.dart#L30-L32) belum menetapkan batas maksimal waktu pengembalian dana (mis. 3×24 jam kerja) atau prosedur komplain jika mitra tidak mengembalikan uang.

### B. Checklist UU PDP (UU No. 27/2022) & PSE Lingkup Privat Komdigi
- **NIB & KBLI:** saat beralih dari proyek skripsi ke startup komersial berbadan usaha, urus NIB melalui OSS dengan KBLI yang sesuai (pengembangan/portal aplikasi digital).
- **Pendaftaran PSE Lingkup Privat Komdigi (PP 71/2019 & Permenkominfo 5/2020):** wajib bagi aplikasi yang melayani transaksi/memproses data pribadi di Indonesia. *Catatan penting:* **aplikasi mobile dan website wajib didaftarkan terpisah** sebagai sistem elektronik berbeda.
- **Prinsip Minimalisasi Data & Data Pribadi Spesifik (UU PDP):**
  - Foto KTP/identitas pemilik toko untuk KYC termasuk data sensitif berisiko tinggi: pastikan akses dibatasi khusus `super_admin`, simpan terenkripsi di bucket privat (`kyc-documents`, sudah terisolasi RLS), dan tetapkan jadwal hapus/anonimisasi bila pengajuan ditolak atau mitra berhenti.
  - Wajib ada persetujuan eksplisit (*checkbox* tidak tercentang otomatis) sebelum mengumpulkan data pendaftaran & dokumen KYC.
  - Sediakan hak subjek data untuk melihat, memperbaiki, dan **menghapus data pribadi** (dengan catatan transparan bila log transaksi keuangan wajib diarsip/dianonimkan untuk keperluan pajak/akuntansi).

### C. Checklist Rilis Google Play Store (Akun Personal Baru)
1. **Biaya pendaftaran developer:** `$25` USD sekali bayar.
2. **Syarat uji tertutup wajib (akun personal baru pasca Nov 2023):** **minimal 12 penguji (*testers*) berbeda** bergabung aktif (*opt-in*) selama **14 hari berturut-turut** di jalur *Closed Testing* sebelum tombol ajukan rilis *Production* terbuka. (Akun organisasi/PT umumnya dikecualikan dari syarat ini.)
3. **Kewajiban Account Deletion ganda:** jika aplikasi menyediakan pendaftaran akun, Google Play mewajibkan:
   - Tombol **Hapus Akun & Data** langsung di dalam aplikasi (menonaktifkan atau membekukan akun saja **ditolak**).
   - **Tautan halaman Web publik** agar pengguna tetap bisa meminta penghapusan akun tanpa harus menginstal ulang aplikasi, lalu tautan tersebut wajib diisi pada formulir **Data Safety** di Play Console.
4. **Format file rilis:** unggah `.aab` (*Android App Bundle*) dan target API level terbaru yang diwajibkan Play Console saat tanggal unggah.
5. **Dual-App Review:** siapkan 2 akun demo reviewer khusus (1 Customer, 1 Partner) + panduan akses singkat agar tim review Google tidak menolak APK Partner karena terkunci halaman login.

---

## 8. Checklist 6 Pertanyaan Sebelum Menulis Fitur Baru + Evaluasi Kritis 6 Bagian

### Checklist Gerbang Keputusan Fitur (Agar Tidak Jadi *Feature Factory*)
Sebelum menghabiskan waktu membuat fitur apa pun, jawab 6 pertanyaan ini:
1. Bukti lapangan atau skor `Opportunity Score` apa yang membenarkan masalah ini benar-benar menyakitkan?
2. Untuk segmen mana fitur ini dibuat: **Multi-Chair ICP**, **Solo Barber**, atau **Customer**?
3. Apakah fitur ini menggerakkan **North Star** (*completed cuts/toko/minggu*), aktivasi, retensi, atau kepatuhan hukum?
4. Apa versi uji terkecil (*MVP*) yang bisa membuktikan hipotesis dalam <= 1 minggu?
5. Status gagal apa saja (*empty, error, offline, unauthorized, refund/dispute*) yang harus ditangani?
6. Metrik lulus/gagal apa yang menentukan fitur ini dipertahankan atau dihapus?

---

### Main concern
Dari sudut pandang industri profesional, Geges SmartBarber sudah kuat secara fondasi teknis (`19` modul, `36` migrasi SQL ber-RLS, algoritma inti terukur), namun masih memiliki **4 celah standar industri sebelum layak rilis publik**: (1) jalan buntu onboarding di APK Partner, (2) ketiadaan alur Hapus Akun in-app + web beserta celah KTP/KYC di `privacy_page.dart`, (3) ketiadaan `Subscription & Entitlements State Machine` pada `public.tenants`, dan (4) ketiadaan laporan perhitungan bayar komisi kapster walau kolom `commission_rate` (%) sudah tersedia `[High confidence]`.

### Weakest assumption
Menganggap aplikasi mobile dengan arsitektur teknis rapi dan fitur lengkap otomatis siap diadopsi pasar tanpa **Web Booking tanpa install**, **alur penghapusan/privasi sesuai UU PDP & Play Store**, dan **rekapan komisi otomatis** yang dibutuhkan pemilik toko setiap malam `[Medium confidence]`.

### Strongest counterargument
Untuk sidang skripsi D4 TTG dan uji coba privat 3 mitra Tegal (sideload, bukan Play Store), belum semua standar industri (PSE Komdigi, Dunning otomatis, Web Booking, Multi-Cabang) perlu dibangun sekarang. Memaksakan seluruh item RICE #5–#10 sebelum lulus eksperimen 30 hari di Febrian, RR Studio, dan Stupid Culture justru membuang waktu pada fitur yang belum teruji `[High confidence]`.

### What I should verify
1. Ukuran riil hasil build `--split-per-abi` (`arm64-v8a`) dan `.aab` dibanding APK universal `86,3 MB`. *This needs verification.*
2. Apakah pemilik Febrian Barbershop benar-benar memakai kolom `commission_rate` (%) jika laporan bayar komisi mingguan ditambahkan. *This needs verification.*
3. Apakah pengingat H+2 jam ulasan Google Maps melanggar kebijakan insentif Google Business Profile bila digabung promo (minta ulasan jujur tanpa imbalan aman; jangan memberi diskon bersyarat rating bintang 5). *This needs verification.*
4. Syarat KBLI, NIB, dan pendaftaran PSE Komdigi terbaru saat nanti mendaftarkan badan usaha resmi. *This needs verification.*

### Better version of the idea
Gunakan **dua playbook berdampingan** sebagai SOP produk:
- [BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/BUSINESS_MODEL_AND_STARTUP_PLAYBOOK.md) mengatur **mengapa dan bagaimana bisnis menghasilkan uang** (ICP, pricing per kapster, BEP 7 toko, RAT 30 hari).
- Dokumen ini mengatur **bagaimana aplikasi dirancang dan dijalankan secara profesional** (Service Blueprint, onboarding MPTV, RICE top-10, anti-churn dunning, UU PDP, dan Play Store).

### Final recommendation
Jangan bangun fitur #8–#10 dulu. Kunci 3 langkah berdampak tertinggi secara berurutan:
1. **Quick win sekarang:** 5 akun uji `@geges.test` + alur **"Gabung Jadi Mitra Geges"** di login Partner + uji ukuran APK `--split-per-abi`.
2. **Pengunci retensi bulan 1–2 (sambil kumpulkan data skripsi):** bangun **Laporan Rekap Komisi Kapster** dari kolom `commission_rate` yang sudah ada + uji 5 RAT di 3 mitra Tegal.
3. **Gerbang rilis publik Play Store:** lengkapi tombol **Hapus Akun in-app + halaman web**, perbarui `privacy_page.dart` (KTP/KYC) & `terms_page.dart` (SLA refund & hapus hardcode 3 toko), lalu siapkan 12 penguji × 14 hari di *Closed Testing*.
