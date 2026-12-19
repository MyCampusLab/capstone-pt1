# Cetak Biru Visual, Alur UX, Domain 3 Mitra & Spesifikasi Skripsi V2
**Proyek:** Geges SmartBarber Multi-Tenant (`capstone-pt1`)  
**Cabang Pengembangan:** `v2-supabase-clean` (cabang `main` dan `archive/pre-supabase-v1` dikunci pada `d1b38ae6` sampai produksi disetujui)  
**Arsitektur Acuan:** ADR-014 (Supabase Free Tier SSOT + FCM Push-Only + Flutter `supabase_flutter` / `flutter_riverpod` / `go_router`)  
**Sumber Fakta:** Ekstraksi read-only 49 layar di `lib/screens/`, 11 widget di `lib/widgets/`, `docs/DESIGN.md`, `backend/src/database/schema.sql`, serta naskah UTS TTG (`Documents/proposal skripsi baru/build_uts_ttg.py` & `partner_letters_helper.py`).

---

## 1. DNA Visual, Sistem Desain & Komponen Inti

Seluruh pengembangan V2 wajib menjaga identitas **100% Dark Mode Warm Stone 950 + Amber Gold** dari `lib/config/app_colors.dart` dan `docs/DESIGN.md`. Pola kartu datar berbingkai tipis (`1px #44403C`) menggantikan seluruh gaya lama (`#000000`, `#1E1E1E`, `#B9976E`, drop-shadow berat) agar antarmuka seragam di seluruh 4 peran.

### 1.1 Palet Warna Kanonik (`AppColors`)

| Token | Hex | Peran Utama | Kontras / Catatan |
|---|---|---|---|
| `primary` | `#C3A47B` | CTA utama, tab aktif, border fokus, ikon hero, lencana tiket | Pasangan teks `#0C0A09` (`8.7:1` AAA) |
| `primaryLight` | `#D6BC97` | Subjudul tagline Splash, sorotan border aktif | `11.2:1` AAA di atas `#0C0A09` |
| `primaryDark` | `#A68558` | State tekan tombol emas (*pressed*) | Tidak boleh dipakai teks kecil di latar gelap |
| `background` | `#0C0A09` | Latar `Scaffold` global, `AppBar`, teks di atas lencana emas | Warm Stone 950 |
| `surface` | `#1C1917` | Kartu, `BottomNavigationBar`, input field, dialog dasar | Border standar `1px #44403C` |
| `surfaceElevated` | `#292524` | Bottom sheet, modal, chip tag layanan, kotak stopwatch | Lapis elevasi tanpa bayangan pekat |
| `border` | `#44403C` | Outline kartu (`1px`), divider, dot onboarding nonaktif | Hindari `Colors.white10`/`white12` |
| `textPrimary` | `#FAFAF9` | Judul layar, nama toko, isi teks utama | `18.5:1` AAA |
| `textSecondary` | `#E7E5E4` | Subjudul, alamat toko, deskripsi | `13.2:1` AAA |
| `textMuted` | `#9E9E9E` | Placeholder, hint input, label sekunder, tab nonaktif | `6.1:1` AA (menggantikan `grey.shade600` & `white38`) |
| `success` | `#10B981` | Badge Buka, status `in_service` / `completed` / QRIS valid | Selalu dampingi teks eksplisit (WCAG) |
| `warning` | `#F59E0B` | Status `waiting` / `on_hold`, peringatan H-10 & refund | Menggantikan `#FFCC00` / `Colors.amber` |
| `danger` | `#EF4444` | Badge Tutup, suspend, batas telat, tombol batal/hapus | Menggantikan `#FF3B30` / `#D32F2F` |
| `info` | `#3B82F6` | Status `checked_in` / `booked` / informasi sistem | Menggantikan `Colors.blue` |
| `heroGradient` | `#2E2419 -> #1C1917` | Kotak emblem Login & lingkaran hero Onboarding | Border `#C3A47B @ 0.45`, glow `alpha 0.18` |
| `activeTicketBg` | `#241E17` | Banner tiket aktif di `HomeScreen` | Border `1.5px #C3A47B @ 0.50` |

Native Splash (`pubspec.yaml`) tetap `#000000` agar transisi ke `SplashScreen` mulus.

### 1.2 Tipografi, Radius, Tombol & Chrome Navigasi

- **Font:** Gunakan font sistem platform (**Roboto** di Android, **SF Pro** di iOS) tanpa unduhan font web eksternal (selaras anggaran performa HP Android kelas terjangkau). Hapus deklarasi yatim `fontFamily: 'Poppins'` di `HomeScreen`. Gunakan `FontFeature.tabularFigures()` khusus untuk timer `MM:SS`, nomor tiket, nominal Rupiah, dan kode booking.
- **Skala Tipografi:**
  - Display Judul Layar: `24–28sp w800–w900` (`height: 1.15`, perbaiki `height: 0.7` pada `"Barbershop\ndi dekatmu"` menjadi `1.1`).
  - Wordmark Splash: `22sp w900`, `letterSpacing: 6.0`; Header PartnerGate: `16sp w900`, `letterSpacing: 2.0`.
  - Section / Card Title: `18–20sp w700–w800`; Item Title: `15–16sp w600–w700`.
  - CTA Utama: `15–16sp w800`, `letterSpacing: 0.5`.
  - Body / Input: `14–15sp w400–w500`, `height: 1.45`; Helper: `12–13sp`.
  - Micro Badge / Pill: `10–11sp w800`, `letterSpacing: 0.6–1.0`.
- **Border Radius Baku:** Kartu & hero `20dp`; dialog/modal/banner tiket `16dp`; tombol, input field, & tab pill dalam `12dp` (menyatukan `20dp` lama di `main.dart` dan `12dp` di `LoginScreen`); badge/chip `8dp` atau pill `20dp`.
- **Spacing (Grid 4/8dp):** `4`, `8`, `12` (jarak antar kartu), `16` (padding dalam kartu), `20–24` (margin horizontal layar), `32` (pemisah antar bagian).
- **Tombol:** Tinggi minimum `48–52dp` (aksi utama kasir/kapster `54–56dp` untuk ergonomi ibu jari). Primary: `#C3A47B` fill + `#0C0A09` bold text. Secondary: `#1C1917` fill + `1px #44403C` border + `#FAFAF9`. Destructive: outlined `#EF4444 @ 0.5` atau fill `#EF4444` untuk konfirmasi akhir.
- **AppBar:** Flat `#0C0A09`, `elevation: 0`, teks `#FAFAF9`. Hapus outlier AppBar emas pada `BarbershopSettingsScreen`, `BarbershopGalleryScreen`, dan `add_manual_booking_screen.dart`.
- **BottomNavigationBar (Customer):** `fixed`, `#1C1917`, `selectedItemColor: #C3A47B`, `unselectedItemColor: #9E9E9E`, label `12sp` selalu tampil.
- **Branding Copy Seragam:** Gunakan satu nama produk **`Geges SmartBarber`** (portal mitra: **`SmartBarber Partner`**) dan hapus variasi lama (`Geges Admin`, `GEGES SmartBarber`, `Geges Smart Barber`).

### 1.3 Daftar 8 Cacat Visual, Kontras WCAG AA & Bug Widget yang Wajib Dibereskan di V2

1. **`lib/widgets/app_image.dart:48` (Crash Fatal):** `(width! * 2).toInt()` memicu `UnsupportedError` ketika `width: double.infinity` untuk URL HTTP. Wajib guard `width != null && width!.isFinite` + kalikan `devicePixelRatio` + terapkan `borderRadius` juga pada error/placeholder.
2. **`lib/widgets/enterprise_error_widget.dart`:** Membungkus `MaterialApp` + `Scaffold` bersarang di dalam `ErrorWidget.builder` dan tombol retry kosong `() {}`. Ganti dengan `AppErrorView` ringan (`Material` + retry nyata).
3. **`lib/widgets/status_badge.dart` & `lib/widgets/admin/{booking_requests_screen,firestore_service}.dart`:** Berkas kosong `0 byte`. Bangun ulang `AppStatusBadge` bertipe semantik dan hapus dua stub admin.
4. **`lib/screens/auth/login_screen.dart`:** `focusNode.hasFocus` dibaca tanpa listener sehingga border fokus emas tidak pernah menyala; `_isLoading` lupa di-set pada reset password.
5. **`lib/screens/auth/register_screen.dart` vs `login_screen.dart`:** Perpindahan tab melompat antara dua generasi UI (`#0C0A09` vs `#000000`, radius `12` vs `20`, tinggi tombol `52` vs `55`, pemisah `'atau lanjutkan dengan'` vs `'or'`, legal footer hanya ada di Register). Satukan dalam satu shell desain `LoginScreen`.
6. **Kontras WCAG AA (< 4.5:1):**
   - `main.dart:320` hint/icon `#757575` di `#1C1917` (`~3.9:1`) -> ganti `AppColors.textMuted` `#9E9E9E` (`6.1:1`).
   - `offline_screen.dart:28,137` SnackBar teks putih di `#C3A47B` (`~2.2:1`) dan hint `white24` (`~1.7:1`) -> teks `#0C0A09` dan `textMuted`.
   - `tenant_guide_dialog.dart:121,207` & `queue_card.dart:154,209,239,298` `white38` (`~2.6:1`) -> `textMuted`.
   - `register_screen.dart:751` & `change_password_screen.dart:190` `white54` di `#1E1E1E` (`~4.0:1`) -> `textMuted`.
7. **`home_screen.dart:649` & `app_id.arb:75`:** Display judul `height: 0.7` bertumpuk pada Roboto -> `height: 1.15`; `termFooterPre` kurang spasi (`"denganSyarat Layanan"`) -> tambah spasi akhir.
8. **`offline_screen.dart` Global Tree Swap (`main.dart:211-222`):** Menukar seluruh navigasi menjadi layar hitam saat sinyal kedip, bertentangan dengan ADR-005. Ganti dengan **banner atas non-blokir** (*"Offline — Status antrean dijeda"*) agar tiket yang sudah terbuka tetap bisa ditunjukkan ke kasir.

### 1.4 Kit Komponen Bersama V2 & Kebersihan Aset

- **Shared Widgets (`lib/core/widgets/`):**
  - `AppNetworkImage` (pengganti `AppImage`, bebas crash `infinity`, dukungan Supabase Storage URL, zero Base64).
  - `AppStatusBadge` (varian `pill` & `compact`, warna semantik `AppColors`, selalu dengan teks eksplisit + titik opsional `LIVE`).
  - `AppCard` (`#1C1917`, `radius: 20/16`, `1px #44403C`, opsional `highlighted` border emas).
  - `AppShimmerBox` & `BarbershopCardSkeleton` (satu mekanisme shimmer memakai `surface -> surfaceElevated`).
  - `AppEmptyState` & `AppErrorView` (ikon, pesan jelas, tombol retry opsional — dipakai lintas Offline, Access Denied, List Kosong).
  - `AppFileUploadCard` (dark-first menggantikan `DocumentUploadWidget` default putih, menampilkan preview thumbnail/nama berkas & progres unggah).
  - `AppModalDialog` & `AppBottomSheet` (`#292524`, drag handle, `radius: 24`).
  - `AppLoadingIndicator` (inline, tombol, layar penuh).
  - `AdminQueueCard` (presentasional murni tanpa fetch internal, safe ID truncation).
- **Aset `assets/images/`:** Pertahankan `ivon_high.png` (Splash), `ivon.png` (Launcher Icon), dan tingkatkan `google.png` dari `26x27` ke aset vektor/resolusi 3x tajam. Hapus aset tidak terpakai: `geges.png`, `onboarding_bot.png`, `onboarding_clock.png`, `onboarding_pin.png`, dan `empty.png`.

---

## 2. Peta Lengkap Aplikasi Pelanggan B2C (`customer` flavor)

### 2.1 Entry, Gate, Auth & Legal

- **Flavor Entry (`main_customer.dart`):** `SplashScreen` -> `AuthGate`.
- **`AuthGate` (Ketat B2C):** Jika belum login -> cek `seen_onboarding` (`false` -> `OnboardingScreen`, `true` -> `LoginScreen`). Jika `is_suspended` -> sign out + SnackBar `#EF4444` -> `LoginScreen`. Jika login sebagai akun mitra/non-`customer` di APK Customer -> tampilkan pesan *"Akun ini khusus aplikasi SmartBarber Partner"* + tombol keluar (tidak mengizinkan masuk `AdminDashboardScreen` dari APK pelanggan).
- **`SplashScreen`:** Latar `#000000`, glow radial `#C3A47B @ 0.08`, emblem `ivon_high.png` (`90x90`, animasi scale+pulse), wordmark `SMARTBARBER` (`22sp w900 ls6`), subjudul `Ekosistem Antrean & Kasir Multi-Tenant`, spinner `20px` di bawah.
- **`OnboardingScreen`:** 3 slide (`BEBAS REPOT`, `JARINGAN KEMITRAAN`, `SISTEM CERDAS`) dengan lingkaran ikon espresso-gold `160x160`, dot pill animasi, tombol `Lewati` di kanan atas, CTA `LANJUTKAN` -> `MULAI SEKARANG`. Data nama 3 mitra diambil selaras dengan Tabel 1.1 proposal.
- **`LoginScreen` & `RegisterScreen` (Unified Shell):** Latar `#0C0A09`, emblem `76x76` `heroGradient`, pill tab switcher `Masuk` / `Daftar`, input `radius: 12` dengan FocusNode listener nyata, meter kekuatan kata sandi (tampil hanya saat field password tidak kosong), error banner `#EF4444 @ 0.1`, CTA `52dp`, pemisah `atau lanjutkan dengan`, tombol Google OAuth beresolusi tajam, footer syarat layanan (sudah diperbaiki spasi), dan badge portal.
- **`ChangePasswordScreen`:** Callout keamanan emas, 3 field password (lama, baru, konfirmasi; ikon toggle konsisten), CTA `UPDATE PASSWORD` `52dp`.
- **`TermsPage` & `PrivacyPage`:** Ganti teks placeholder Inggris dengan dokumen Bahasa Indonesia yang rapi dan sesuai ketentuan pembatalan 10%, H-10 check-in, dan penyimpanan bukti bayar 90 hari.

### 2.2 Shell Navigasi Bawah Customer (3 Tab Tetap)

| Tab | Ikon Default / Aktif | Label (`l10n`) | Layar |
|---|---|---|---|
| 0 | `Icons.home_filled` | `Beranda` | `HomeScreen` |
| 1 | `Icons.receipt_long_outlined` / `Icons.receipt_long` | `Antrean` | `MyBookingsScreen` |
| 2 | `Icons.person_outline` / `Icons.person` | `Profil` | `ProfileScreen` |

### 2.3 Rincian Layar Pelanggan (Top-to-Bottom)

1. **`HomeScreen` (Tab 0):**
   - Header GPS lokasi + tombol refresh lokasi + lonceng notifikasi dengan badge merah `9+`.
   - Search bar (`radius: 12–15`, debounce 100ms, menggantikan feed saat ada kueri).
   - **Banner Tiket Aktif Live (`#241E17`, border emas):** Membaca langsung dari Supabase Realtime (menggantikan cache mati `HttpQueueRepository`). Menampilkan badge emas `TIKET` + nomor (`S-01`), nama toko, kapster, estimasi menit, **badge urgensi H-10**, dan tombol cepat `QR Check-in` -> langsung membuka tiket di `BookingDetailScreen`.
   - **Promo Carousel (`160dp`, `radius: 20`):** Auto-slide 4 detik, **tambah dot indikator halaman**, **auto-collapse bila kosong** (hapus spinner abadi).
   - Judul bagian `"Barbershop\ndi dekatmu"` (perbaiki `height: 1.15`).
   - Feed kartu Barbershop (`#1C1917`, `radius: 20`, `1px #44403C`): `Hero` foto `180dp`, pill `Buka`/`Tutup`, nama + badge jarak GPS, alamat, wrap chip layanan (`#292524`), CTA emas `Pesan Sekarang` / disabled `Tutup`. Loading: 2x `BarbershopCardSkeleton`. Error: `AppErrorView` + `Coba Lagi`.

2. **`BarbershopDetailScreen`:**
   - `NestedScrollView` + `SliverAppBar` (`300dp`, `Hero` foto + tombol Favorit love merah/putih).
   - `TabBar` indikator emas 3px dengan label Bahasa Indonesia penuh: **`Tentang` | `Layanan` | `Album`**.
   - **Tentang:** Lokasi (klik ke Google Maps), Jam Operasional nyata dari database (termasuk info hari `OFF` rutin seperti Senin di RR Barber Studio), Fasilitas chip, tombol lingkaran Sosial Media.
   - **Layanan:** Daftar kartu layanan (`#1C1917`, `radius: 12`), nama, deskripsi, durasi dasar/rentang, dan harga resmi (penanda *"Mulai Rp..."* untuk layanan bervariasi dan info beda tarif kapster bila ada).
   - **Album:** Grid 2 kolom `AppNetworkImage`, ketuk -> dialog `InteractiveViewer` pinch-zoom.
   - Footer sticky `#1C1917`: nama toko + jam buka + CTA emas `Pesan Sekarang` / disabled `Tutup`.

3. **`AppointmentScreen` (Wizard 3 Langkah):**
   - Penjaga toko tutup: layar penuh `AppEmptyState` + `Kembali ke Beranda`.
   - Stepper 3 titik emas (`1 Layanan` — `2 Kapster` — `3 Jadwal`), `PopScope` mundur langkah.
   - **Langkah 1 — Layanan:** Multi-select kartu (`10%` gold tint + checkbox), catatan opsional per layanan, dukungan `initialStyleNote`. Tampilkan `AppEmptyState` bila katalog kosong.
   - **Langkah 2 — Kapster (`Smart Dispatch` Default):**
     - Kartu 1 (**Default, Rp 0**): `Icons.auto_awesome` — *"Dipilihkan Sistem (Adil & Cepat)"*.
     - Kartu 2: `Icons.stars` — *"Pilih Kapster Favorit"* (tampilkan info perbedaan tarif per kapster seperti Febrian Rp45rb/50rb vs Ferdi & Hakim Rp40rb/45rb).
     - Strip avatar kapster aktif (`is_on_duty = true` dan bukan jadwal `OFF` tanggal tersebut): foto lingkaran `70dp`, nama, rata-rata durasi `~XX mnt`, jumlah antrean aktif saat ini.
   - **Langkah 3 — Jadwal:** Strip 14 hari horizontal (tile `65x90`, label merah `LIBUR` jika toko/kapster `OFF`), grid waktu 4 kolom (interval 30 menit, coret slot lewat/bentrok), kartu ringkasan **Estimasi Fuzzy Sugeno (`~XX menit`)** + tombol cepat `Pilih Besok` bila hari ini penuh.
   - **Bottom Sheet Konfirmasi & Kebijakan:** Ringkasan tanggal, jam, kapster/Smart Dispatch, tarif aktual, estimasi selesai, peringatan **batas bayar QRIS 15 menit**, **hadir H-10 menit**, **potongan admin refund 10%**, checkbox persetujuan -> panggil Edge Function `book-queue` -> `pushReplacement` ke `PaymentScreen`.

4. **`PaymentScreen` Terpadu (Gabungan `payment_screen.dart` + keunggulan `_improved`):**
   - Diambil dari `payment_screen.dart`: Seluruh tema dark-gold, header countdown `40sp tabularFigures` (`15:00`, merah `< 5 menit`), rincian tagihan + kode unik hijau `+Rp N` (`1..999`) + tombol salin nominal presisi, kartu **QRIS Dinamis EMVCo** (`0% biaya admin`, `Tag 54` + `CRC16`, `qr_flutter` `180dp` di wadah putih, tombol `Salin String QRIS` + **`Simpan Gambar QRIS`**), kartu fallback transfer manual per-tenant (bukan nomor BCA hardcoded milik satu mitra), panduan 4 langkah.
   - Diambil dari `payment_screen_improved.dart`: Transaksi/RPC atomik dengan status `proof_locked` + banner eksplisit `"Bukti Terkirim — Menunggu Verifikasi"` / `"Pembayaran Diverifikasi"` / `"Ditolak — Unggah Ulang"`.
   - Upgrade V2: Kompresi foto bukti via `flutter_image_compress` (~80 KB) lalu unggah ke **Supabase Storage** (zero Base64!), dukung **Kamera + Galeri**, tombol manual `Cek Status`, subscription **Supabase Realtime** (menggantikan polling 4s), `PopScope` konfirmasi keluar, tombol pindah dari `bottomSheet` ke `bottomNavigationBar`, dan **izinkan unggah ulang bila status ditolak**.
   - Layar sukses penuh: ikon `Icons.verified_rounded` hijau `100dp` + tombol `Lihat Tiket Check-In` / `Kembali ke Beranda`.

5. **`MyBookingsScreen` Terpadu (Tab 1 — Gabungan `tabs/my_bookings_screen.dart` + kartu `_improved`):**
   - Diambil dari `tabs/my_bookings_screen.dart`: 5 tab terlokalisasi (`Belum Bayar`, `Terjadwal`, `Sedang Proses`, `Selesai`, `Dibatalkan`), `AutomaticKeepAliveClientMixin`, akses `Status Kemitraan` (`SpecialOrdersScreen`).
   - Diambil dari `my_bookings_screen_improved.dart`: Kartu 3 tingkat `#1C1917` `radius: 20` (badge tanggal emas `dd/MMM`, nama toko, nomor tiket `S-01`, status pill, avatar & nama kapster, ringkasan layanan `+N`, footer harga emas + tombol langsung `BAYAR` atau badge merah `KADALUARSA`, empty state berikon).
   - Upgrade V2: Satu query join dari Supabase (hapus N+1 query per kartu), `AppNetworkImage`, serta badge H-10 pada tab `Terjadwal`.

6. **`BookingDetailScreen` (+ Fitur Baru Tiket QR Check-In H-10):**
   - Kartu *boarding-pass* `#1C1917` `radius: 24` dengan garis potong putus-putus: nama toko, status pill, jam & tanggal, avatar kapster, rincian layanan + catatan + total bayar aktual.
   - **Bagian Baru — Tiket QR Check-In H-10 (khusus status `checked_in`/`booked`):** Kode tiket besar `S-01`, QR Check-In terenkripsi payload pendek (bukan QRIS pembayaran) di wadah putih `radius: 14`, pill status kedatangan langsung:
     - Belum waktunya: *"Check-in dibuka H-10 menit sebelum giliran"*
     - Rentang `[T-10m, T+10m]`: amber *"Waktunya Check-in! Tunjukkan QR ke kasir"*
     - Sudah dipindai kasir (`arrived_at != null`): hijau *"Sudah Check-in di lokasi"*
     - Lewat batas saat dipanggil: merah *"Dialihkan sementara — hubungi kasir"*
   - Timeline status vertikal 5 titik (`Dibuat -> Bayar -> Terkonfirmasi -> Sedang Dicukur -> Selesai` + cabang `Refund`).
   - Kartu refund bila berlaku (`InteractiveViewer` zoom bukti refund) + aksi sesuai status (`BAYAR SEKARANG`, `Batalkan`, `Minta Refund 10%`, `Tarik Pengajuan`, `Hubungi Admin WA`, dan setelah selesai: **`Beri Rating`** + **`Pesan Lagi`**).

7. **Layar Pendukung Customer:**
   - **`NotificationsScreen`:** Titik emas unread + surface sedikit terang, ikon kategori, tombol `Tandai Semua Dibaca`, pull-to-refresh, deep-link ke tiket maupun status kemitraan.
   - **`ProfileScreen` (Tab 2):** Header avatar + nama + email + gear ke `EditProfileScreen`; menu `Riwayat` (pindah ke Tab 1, bukan push duplikat), `Status Kemitraan` (`SpecialOrdersScreen`), `Bahasa` (`ID`/`EN`), `Barbershop Favorit`, `Ganti Password`, `Rating Aplikasi`, `Syarat Layanan`; tombol `Keluar` dengan **dialog konfirmasi**; kartu promo pendaftaran mitra.
   - **`EditProfileScreen`:** Avatar `140dp` + unggah ke Supabase Storage (zero Base64), edit nama & telepon, email read-only.
   - **`AppRatingScreen`:** 5 bintang emas + feedback (simpan ke Supabase).
   - **`FavoriteBarbershopsScreen`:** Paritas kartu dengan `HomeScreen` (`AppNetworkImage`, `Hero`, badge Buka/Tutup).
   - **`SpecialOrdersScreen` & `TenantOrderDetailScreen`:** Live stream status pendaftaran mitra, detail paket & pembayaran, kredensial login admin aman (setelah diaktifkan Super Admin lewat alur reset/set password, **bukan menyimpan plaintext `temp_password` di DB**), link bantuan WA dari konfigurasi pusat (hapus hardcoded `6281234567890`).
   - **`TenantRegistrationScreen` (Wizard 3 Langkah):** Memecah form panjang menjadi `1 Info Bisnis` -> `2 Dokumen & Syarat` (`AppFileUploadCard`, PDF/gambar max 1 MB ke bucket privat Supabase Storage) -> `3 Pilih Paket & Kirim`.

### 2.4 Graf Navigasi Customer

```text
SplashScreen -> AuthGate -> (OnboardingScreen ->) LoginScreen/RegisterScreen
  -> HomeScreen (BottomNav: Beranda | Antrean | Profil)
       ├── Beranda: Search (inline) | NotificationsScreen -> BookingDetailScreen
       │          | ActiveTicketBanner -> BookingDetailScreen (fokus QR Check-In)
       │          | BarbershopCard -> BarbershopDetailScreen -> AppointmentScreen (3-step)
       │                             -> PaymentScreen (pushReplacement) -> HomeScreen/BookingDetailScreen
       ├── Antrean: SpecialOrdersScreen -> TenantOrderDetailScreen -> PaymentScreen (tenant)
       │          | BookingCard -> PaymentScreen (unpaid) | BookingDetailScreen (QR H-10 / Refund / Rate)
       └── Profil : EditProfileScreen | Tab Antrean | SpecialOrdersScreen | FavoriteBarbershopsScreen
                  | ChangePasswordScreen | AppRatingScreen | TermsPage/PrivacyPage
                  | TenantRegistrationScreen (3-step) -> PaymentScreen (tenant)
```

---

## 3. Peta Lengkap Aplikasi Mitra B2B (`partner` flavor — 3 Peran Terpisah)

### 3.1 `PartnerGate` (Pemisahan Ketat 3 Peran)

`main_partner.dart` langsung membuka `PartnerGate` (tanpa Splash/Onboarding Customer):
- Belum login -> `LoginScreen(isPartnerFlavor: true)` (memblokir akun `customer` agar tidak bisa masuk `HomeScreen` dari APK Partner).
- `is_suspended` -> sign out + SnackBar `#EF4444` -> `LoginScreen`.
- `admin_owner` / `owner` / `cashier` -> **`AdminDashboardScreen`** (`cashier` hanya melihat tile operasional: Verifikasi Bayar, Antrean Live, Booking Manual, Request Batal, Akun Saya; menyembunyikan Karyawan, Layanan, Profil Toko, Galeri, Laporan).
- `barberman` -> **`BarbermanChairConsoleScreen`** (baru).
- `super_admin` -> **`SuperAdminConsoleScreen`** (baru).
- `customer` -> Layar `Akses Dibatasi` (`AppEmptyState` merah + tombol `Keluar & Ganti Akun Mitra`).

### 3.2 `AdminDashboardScreen` (Pemilik / Kasir)

Tata letak dipertahankan persis (hub-and-spoke tanpa BottomNav, `RefreshIndicator` + `ListView`):
1. **TopBar:** Nama toko huruf kapital (`22sp w900`) + subtitle peran (`Panel Kontrol Pemilik` / `Panel Kasir`) + pill hijau `LIVE` + tombol logout (dengan dialog konfirmasi).
2. **Switch Operasional Toko:** `OPERASIONAL BUKA` (`#10B981`) / `OPERASIONAL TUTUP` (`#EF4444`) dengan indikator titik + switch.
3. **Strip 6 KPI Hari Ini (filter tanggal hari ini server-side, perbaiki bug hitung lintas hari):** `Verifikasi` (`info`), `Terjadwal` (`primary`), `Aktif` (`success`), `Belum Bayar` (`warning`), `Selesai` (`textMuted`), `Batal` (`danger`).
4. **Kartu Sorotan Jadwal Berikutnya:** Gradien emas lembut (`#C3A47B @ 0.18 -> #1C1917`), jam `HH:mm` `24sp`, nama tamu, nomor tiket, status.
5. **Grid Menu Utama 2 Kolom (10 Tile untuk Pemilik, 5 Tile untuk Kasir):**
   1. `Verifikasi Bayar` (badge jumlah pending) -> `PaymentVerificationScreen` (3 tab)
   2. `Antrean Live` (badge aktif) -> `LiveQueueScreen` (+ tombol Scan QR Check-In)
   3. `Request Batal` (badge refund) -> `CancellationRequestsScreen`
   4. `Booking Manual` -> `ManualBookingScreen` (3 langkah, target `< 15 detik`)
   5. `Karyawan` -> `BarberManagementScreen` *(Pemilik)*
   6. `Layanan` -> `ServiceManagementScreen` *(Pemilik)*
   7. `Profil Toko` -> `BarbershopSettingsScreen` *(Pemilik)*
   8. `Galeri Album` -> `BarbershopGalleryScreen` *(Pemilik)*
   9. `Laporan Kas` -> `SalesReportScreen` *(Pemilik)*
   10. `Akun Saya` -> `AccountManagementScreen`

### 3.3 Matriks Konsolidasi Layar Duplikat & Rincian Layar Mitra Kanonik

| Grup Duplikat Lama | Layar Kanonik V2 | Fitur Terbaik yang Digabung | Berkas Lama Dipensiunkan |
|---|---|---|---|
| `payment_verification_screen.dart` vs `_improved` | **`PaymentVerificationScreen` (3 Tab)** | Tenant-scoped ketat, Tab 1 `Antrean QRIS Aktif`, Tab 2 `Uang Masuk Belum Cocok` (DompetKu), Tab 3 `Bukti Transfer Manual` (`InteractiveViewer` + catatan tolak wajib + aksi atomik). | `payment_verification_screen_improved.dart` |
| `barber_management_screen.dart` vs `barberman_management_screen.dart` | **`BarberManagementScreen`** | Real-time stream, tab `Aktif`/`Non-Aktif`, soft-delete & restore, libur massal + Undo, editor libur mingguan & cuti khusus + **foto, rata-rata durasi ($X_2$), jumlah potong bulan ini, dan tarif khusus per kapster**. | `barberman_management_screen.dart` |
| `_manual_booking_form.dart` vs `add_manual_booking_screen.dart` | **`ManualBookingScreen`** | Wizard 3 langkah cepat (`Layanan -> Kapster -> Jadwal`), Smart Dispatch & pilih manual, auto-nama `Walk-in #XXXX`, Tunai/QRIS/Transfer + **cek bentrok slot, catatan, estimasi durasi Fuzzy, dan audit kasir pembuat**. | `add_manual_booking_screen.dart` |
| `booking_confirmation_screen` & `booking_requests_screen` vs `live_queue_screen` | **`LiveQueueScreen`** + **`PaymentVerificationScreen`** | `LiveQueueScreen` sudah memuat filter chip status + chip per kursi + `AdminQueueCard`. | `booking_confirmation_screen.dart`, `booking_requests_screen.dart` |
| `barber_shops_list_screen` & `send_notification_screen` | **`SuperAdminConsoleScreen`** | Pindah toko & pengawasan semua mitra masuk Tab 2; broadcast notifikasi jadi modal bottom sheet dark-theme. | `barber_shops_list_screen.dart`, `send_notification_screen.dart` |

**Rincian Tambahan Layar Mitra Kanonik:**
- **`LiveQueueScreen`:** 2 baris `ChoiceChip` (Status: `Live`, `Menunggu`, `Selesai`, `Batal`, `Semua`; Kursi: `Semua Kursi` + tiap kapster aktif). **Tambahan V2:** tombol `Scan QR` (`mobile_scanner`) di AppBar untuk mencatat `arrived_at` check-in H-10 seketika; tombol `Tunda (Tamu Belum Hadir)` untuk mendahulukan tamu walk-in.
- **`CancellationRequestsScreen`:** Wajib filter `tenant_id` (tutup kebocoran lintas mitra!). Kartu + detail bottom sheet kalkulasi potongan admin 10% + catatan wajib + unggah bukti refund ke Supabase Storage.
- **`BarbershopSettingsScreen`:** Avatar (Supabase Storage), nama/alamat/Maps/jam buka/hari libur rutin, fasilitas, sosmed, validator QRIS statis EMVCo, dan tombol salin **URL Webhook DompetKu permanen Supabase Edge Function** (tanpa `?secret=` di query string dan tanpa `127.0.0.1`!).
- **`BarbershopGalleryScreen`:** Grid 2 kolom + unggah terkompresi ke Supabase Storage (hapus Base64 dari dokumen).
- **`SalesReportScreen`:** Filter `Harian`/`Mingguan`/`Bulanan` dihitung oleh view SQL server `v_daily_cash_recap` (tutup bug `limit: 200`!), pisahkan omzet `Tunai` vs `QRIS` vs `Transfer Manual`, tampilkan **pengeluaran operasional harian (`daily_expenses`)**, laba bersih, dan ekspor ringkasan.
- **`AccountManagementScreen`:** Avatar (Storage), nama, telepon, email read-only, `Ganti Password`.

### 3.4 Rancangan 2 Layar Peran Baru (Selaras 100% `AppColors`)

#### A. `BarbermanChairConsoleScreen` (`lib/screens/barberman/barberman_chair_console_screen.dart`)
Khusus kapster (hanya membaca dan mengubah antrean kursinya sendiri, tanpa menu omzet atau toko):
1. **TopBar Kursi:** Pill emas `KURSI #01`, nama kapster (`18sp w800`), nama toko + pill `LIVE`, avatar `Akun Saya`, tombol logout.
2. **Toggle Shift Pribadi (`#1C1917`, `radius: 16`):** `SHIFT AKTIF — SIAP MENCUKUR` (`#10B981`) atau `SEDANG OFF / ISTIRAHAT` (`#EF4444`); terkunci bila ada pelanggan `in_service`.
3. **Strip 3 Angka Hari Ini:** `Selesai` (`#10B981`), `Antrean Saya` (`#C3A47B`), `Rata Durasi` (`XX mnt`, `#3B82F6`).
4. **Hero Kursi Aktif (`1.5px #C3A47B`, `radius: 16`):**
   - *State `in_service`:* Tiket `#S-01`, nama tamu, chip layanan + catatan emas, **kotak stopwatch `#292524` (`MM:SS` `36sp tabularFigures`)**, label `Target Fuzzy: ~XX mnt`, progress bar (`#10B981` <=100%, `#F59E0B` 100–120%, `#EF4444` >120%), tombol 1-ketuk `56dp` emas **`SELESAI POTONG`** (mencatat `actual_duration_seconds` presisi + konfirmasi bila `< 2 menit`).
   - *State siap mulai (`checked_in`):* Info tamu berikutnya + tombol 1-ketuk `56dp` hijau **`MULAI POTONG`**.
   - *State kosong:* Kartu `Kursi Kosong — Menunggu Antrean`.
5. **Daftar Antrean Saya Berikutnya:** Urutan waktu naik, menu `Panggil Ulang` / `Tamu Belum Hadir`.

#### B. `SuperAdminConsoleScreen` (`lib/screens/super_admin/super_admin_console_screen.dart`)
3 tab terpusat untuk pemilik platform & penelitian skripsi:
- **TopBar:** `SMARTBARBER ECOSYSTEM`, subtitle `Super Admin Console`, pill `LIVE`, tombol broadcast notifikasi (sheet dark-theme), logout.
- **Tab 1 — `Onboarding`:** Filter `Menunggu`/`Disetujui`/`Ditolak`. Kartu pengajuan mitra -> bottom sheet review dokumen usaha & pajak (zoom `InteractiveViewer`), catatan wajib bila ditolak, tombol `TOLAK` / `SETUJUI & AKTIFKAN` (membuat `tenants` + undangan akun admin tanpa plaintext password).
- **Tab 2 — `Tenant`:** KPI `Total`, `Aktif`, `Disuspend` + search bar. Kartu tiap mitra (nama, slug monospace, status buka/tutup, kursi, antrean live, status QRIS), switch `Aktif/Suspend` (dialog konfirmasi dampak), tombol `Inspeksi Staff`.
- **Tab 3 — `Lab Skripsi`:** Filter `Semua Tenant` atau per mitra. Banner kelulusan otomatis (`MAPE < 15%` & `MAE < 4.0 mnt` hijau / perlu kalibrasi amber), 3 kartu metrik (`MAE`, `MAPE`, `Sampel n`), **grafik bar horizontal distribusi menit kerja per kapster + variansi ($\sigma^2$)** (bukti Smart Dispatch vs FCFS), metrik latensi `< 50 ms`, dan **tombol ekspor CSV** per tenant & gabungan (format Bab 4 Skripsi, tahan CSV formula injection).

---

## 4. Kunci Domain, Data Asli 3 Mitra & Spesifikasi Skripsi

Seluruh angka berikut disalin langsung dari `Tabel 1.1`, `Tabel 2.2`, `Tabel 3.3–3.4`, `Lampiran 2A–2C`, dan `Lampiran 3` pada `build_uts_ttg.py` (surat mitra bermeterai bertanggal **18 November 2026**).

### 4.1 Profil & Katalog Lengkap 3 Mitra (33 Layanan Resmi + 1 Item Arsip)

> Nilai **$X_2$ (Indeks Kecepatan Kapster)** belum dikunci sampai pengukuran *stopwatch* awal lapangan Tahap 1/4. Nilai **$X_1$ awal** mengikuti kelas `Ringan / Sedang / Rumit` resmi di proposal dan diselaraskan ke kurva Gambar 2.2.

#### Mitra 1: Febrian Barbershop (`tenant_id = 1`, slug: `febrian-barbershop`)
- **Pemilik / Surat:** Hanifan Qalbin Prasetyo (`001/SP-MITRA/FEBRIAN/XI/2026`)
- **Lokasi / Kontak / Jam:** Jl. Pala Raya, Kademangan, Mejasem Barat, Kec. Kramat, Kab. Tegal 52181 | WA `0878-9690-3760` | IG `@febrianbarbershop` | `09.00–21.00 WIB`
- **Kapasitas & Tim:** `4` kursi potong, `1` kursi keramas, `1` meja kasir (`Irma`), `3` kapster aktif: **Febrian (Febri)**, **Ferdi**, **Hakim**.
- **Aturan Libur `OFF`:** Rotasi bergilir per hari (wajib toggle `OFF` harian per kapster).
- **Perbedaan Tarif per Kapster (`barber_service_prices`):**
  - **Febrian (Febri):** `Cut Only` **Rp45.000**, `Full Service` **Rp50.000**.
  - **Ferdi & Hakim:** `Cut Only` **Rp40.000**, `Full Service` **Rp45.000**.

| # | Layanan | Tarif Resmi | Override Kapster | Kelas Proposal | $X_1$ Awal |
|---|---|---|---|---|---|
| 1 | Trim & Shav | Rp5.000–Rp15.000 | — | Ringan | 1.0–1.5 |
| 2 | Wash & Styling | Rp20.000 | — | Ringan | 1.5 |
| 3 | Cut Only | Rp40.000 | Febrian: Rp45.000 | Ringan–Sedang | 2.5 |
| 4 | Full Service | Rp45.000 | Febrian: Rp50.000 | Ringan–Sedang | 4.5 |
| 5 | Hair Mask Scalp | Rp50.000 | — | Sedang | 5.5 |
| 6 | Coloring Basic | Rp70.000–Rp100.000 | — | Sedang | 6.5 |
| 7 | Downperm & Rootlift | Rp100.000–Rp150.000 | — | Rumit | 8.0 |
| 8 | Fashion Color | Rp200.000–Rp400.000 | — | Rumit | 9.5 |
| 9 | Chemical Perming | Rp230.000–Rp300.000 | — | Rumit | 9.0 |
| 10 | Keratin | Rp230.000–Rp350.000 | — | Rumit | 9.5 |

#### Mitra 2: RR Barber Studio (`tenant_id = 2`, slug: `rr-barber-studio`)
- **Pemilik / Surat:** Riyanto / Ryan (`002/SP-MITRA/RR-STUDIO/XI/2026`)
- **Lokasi / Kontak / Jam:** Samping Big Laundry, Jl. Projosumarto 1, Kaladawa, Kec. Talang, Kab. Tegal 52193 | WA `0882-2632-3086` | IG `@rrbarberstudio4` | `10.00–21.00 WIB`
- **Kapasitas & Tim:** `2` kursi potong (`1` cadangan), `1` kursi keramas, `1` meja kasir, `1` kapster aktif: **Riyanto (Ryan)**.
- **Aturan Libur `OFF`:** Rutin **Senin** (dengan pengecualian toggle manual). Sudah punya QRIS statis.

| # | Grup | Layanan | Tarif Resmi | Kelas Proposal | $X_1$ Awal |
|---|---|---|---|---|---|
| 1 | Hair Cut | Trim | Rp5.000 | Ringan | 1.0 |
| 2 | Hair Cut | Wash + Styling | Rp20.000 | Ringan | 1.5 |
| 3 | Hair Cut | Reguler Haircut | Rp30.000 | Ringan | 2.5 |
| 4 | Hair Cut | Complete Haircut | Rp35.000 | Sedang | 4.5 |
| 5 | Hair Cut | CH + Masker | ≥ Rp50.000 | Sedang | 6.0 |
| 6 | Treatment | Hair Mask | ≥ Rp30.000 | Sedang | 5.0 |
| 7 | Treatment | Down Perm | ≥ Rp120.000 | Rumit | 8.0 |
| 8 | Treatment | Smoothing | ≥ Rp200.000 | Rumit | 9.0 |
| 9 | Treatment | Keratin | ≥ Rp220.000 | Rumit | 9.5 |
| 10 | Coloring | Basic Black | ≥ Rp55.000 | Sedang | 6.0 |
| 11 | Coloring | Dark Brown | ≥ Rp65.000 | Sedang | 6.5 |
| 12 | Coloring | Hairlight | ≥ Rp100.000 | Rumit | 8.5 |
| 13 | Coloring | Hairlight + Color | ≥ Rp150.000 | Rumit | 9.0 |
| 14 | Coloring | Full Color | ≥ Rp175.000 | Rumit | 9.5 |
| +1 | *Arsip* | Serum | Rp35.000 | *(Add-on)* | 1.5 |

#### Mitra 3: Stupid Culture Barbershop (`tenant_id = 3`, slug: `stupid-culture`)
- **Pemilik / Surat:** Dinar Sam Hilal (`003/SP-MITRA/STUPIDCULTURE/XI/2026`)
- **Lokasi / Kontak / Jam:** Jl. Kapten Ismail No. 20, Kota Tegal (Depan SJT Custom) | WA `0857-2756-6125` | IG `@stup.idculture` | `09.00–20.30 WIB`
- **Kapasitas & Tim:** `2` kursi potong (`1` cadangan), `1` kursi keramas, `1` kapster aktif saat survei: **Dinar Sam Hilal**.
- **Aturan Libur `OFF`:** Tidak menentu / ad-hoc (toggle `OFF` harian wajib).

| # | Grup | Layanan | Tarif Resmi | Kelas Proposal | $X_1$ Awal |
|---|---|---|---|---|---|
| 1 | Anak & Pangkas | Hanya Cukur Anak | Rp25.000 | Ringan | 2.0 |
| 2 | Anak & Pangkas | Hanya Cukur Dewasa | Rp30.000 | Ringan | 2.5 |
| 3 | Anak & Pangkas | Hanya Keramas | Rp20.000 | Ringan | 1.5 |
| 4 | Anak & Pangkas | Trim Kumis/Jenggot | Rp5.000–Rp15.000 | Ringan | 1.0 |
| 5 | Anak & Pangkas | Cukur + Keramas | Rp35.000 | Sedang | 4.5 |
| 6 | Perawatan & Semir | Perawatan Rambut Kusut | Rp50.000 | Sedang | 5.5 |
| 7 | Perawatan & Semir | Semir Uban Hitam | Rp45.000 | Sedang | 6.0 |
| 8 | Perawatan & Semir | Semir Coklat/Biru Gelap | Rp55.000 | Sedang | 6.5 |
| 9 | Perawatan & Semir | Semir Highlight | Rp170.000–Rp220.000 | Rumit | 9.0 |

### 4.2 Rumus Baku Algoritma Skripsi

#### A. Fuzzy Sugeno Orde-Nol (Eq. 2.1, Gambar 2.2–2.3, Tabel 2.2)
$$Z^* = \frac{\sum_{i=1}^{9} \alpha_i \cdot z_i}{\sum_{i=1}^{9} \alpha_i}, \qquad \alpha_i = \min(\mu_{X_1,i}, \mu_{X_2,i})$$

- **Guard wajib:** Tolak `NaN` / non-finite, clamp $X_1 \in [1.0, 10.0]$ dan $X_2 \in [15.0, 45.0]$, kembalikan fallback `30` hanya jika $\sum \alpha_i = 0$.
- **Fungsi Keanggotaan $X_1$ (Kerumitan Layanan):**
  - `Ringan [1.0, 2.5, 4.5]`: `1` ($x \le 2.5$), `(4.5 - x)/2.0` ($2.5 < x < 4.5$), `0` ($x \ge 4.5$).
  - `Sedang [2.5, 5.0, 7.5]`: `(x - 2.5)/2.5` ($2.5 < x \le 5.0$), `(7.5 - x)/2.5` ($5.0 < x < 7.5$), `0` lainnya.
  - `Rumit [5.5, 8.0, 10.0]`: `0` ($x \le 5.5$), `(x - 5.5)/2.5` ($5.5 < x < 8.0$), `1` ($x \ge 8.0$).
- **Fungsi Keanggotaan $X_2$ (Indeks Kecepatan Kapster, menit):**
  - `Cepat [15, 18, 25]`: `1` ($y \le 18$), `(25 - y)/7.0` ($18 < y < 25$), `0` ($y \ge 25$).
  - `Standar [20, 27.5, 35]`: `(y - 20)/7.5` ($20 < y \le 27.5$), `(35 - y)/7.5` ($27.5 < y < 35$), `0` lainnya.
  - `Teliti [30, 40, 45]`: `0` ($y \le 30$), `(y - 30)/10.0` ($30 < y < 40$), `1` ($y \ge 40$).
- **9 Aturan Konsekuen ($z_i$):** `[15, 20, 25, 25, 35, 45, 40, 50, 65]` (baris = Ringan, Sedang, Rumit; kolom = Cepat, Standar, Teliti).
- **Golden Test Vector (wajib lulus di unit test):** $X_1 = 6.5, X_2 = 32.0 \implies \mu_{\text{Sedang}} = 0.40, \mu_{\text{Rumit}} = 0.40, \mu_{\text{Standar}} = 0.40, \mu_{\text{Teliti}} = 0.20 \implies Z^* = 56.0 / 1.20 = \mathbf{46.67\text{ mnt}} \to \mathbf{47\text{ mnt}}$.

#### B. Smart Dispatch (Eq. 2.2)
$$\text{Backlog}(k) = \sum_{j \in Q_k} \text{Remaining}_j + (|Q_k| \times 5), \qquad k^* = \arg\min_{k \in K_{\text{aktif}}} \text{Backlog}(k)$$

- Syarat kapster layak: `is_on_duty = true`, tidak `OFF` pada tanggal booking (`barber_off_dates` & `default_off_day`), `is_reserve_chair = false` (kecuali diaktifkan pemilik).
- Hitung sisa menit langsung dari antrean aktif (`waiting`, `checked_in`, `in_service`) **tanpa penjumlahan kumulatif end-time kuadratik** yang merusak kode V1. Jika layanan `in_service` sudah lewat estimasi, sisakan minimum `5` menit proteksi kursi agar tidak dianggap kosong.
- Evaluasi durasi Fuzzy spesifik kapster (`fuzzy(X1, barber.speed_val)`).
- Pemecah seri 3 tingkat: (1) `Backlog(k)` terkecil, (2) jumlah antrean $|Q_k|$ terkecil, (3) `chair_number` terkecil.
- Rantai `estimated_start_time` wajib berlanjut dari selesainya antrean terakhir kapster tersebut (termasuk booking manual dan walk-in).

#### C. Siklus Status, QRIS 15 Menit & Aturan H-10
- **Status Inti (selaras Gambar 3.2):** `waiting` -> `checked_in` -> `in_service` -> `completed` | `cancelled` (+ dukungan opsional `on_hold` bila kasir mendahulukan tamu walk-in saat tamu daring terlambat hadir).
- **Pembayaran QRIS EMVCo Dinamis:** Statis `01=11` diubah ke `01=12`, sisip Tag `54` = `base_amount + unique_code` (`1..50`, fallback `51..999`, return error eksplisit bila habis), hitung ulang `CRC-16` UTF-8 Tag `63`. Validasi panjang Tag `<= 99` dan batas maksimal nominal BI QRIS.
- **TTL 15 Menit:** `expires_at = now() + 15 menit`. Scheduler otomatis mengubah `payments.status = 'expired'` sekaligus `queue_reservations.status = 'cancelled'`.
- **H-10 Check-In Fisik:** Catat `arrived_at` terpisah dari waktu lunas QRIS agar keterlambatan fisik tetap terpantau tanpa merusak state machine inti.

### 4.3 Target Uji Bab 3 & View Analitik Supabase Bab 4

| Target | Metrik & Ambang Kelulusan | View / Tabel Sumber Supabase |
|---|---|---|
| Fungsional & Keamanan | 100% lulus KF-01..KF-06; `0` kebocoran lintas tenant; `0` bentrok tiket pada `>= 10` booking serentak | `pgTAP` RLS suite, `uq_tenant_daily_ticket`, `idx_unique_pending_amount_per_tenant` |
| Kecepatan Sistem | Latensi booking `< 50 ms`; broadcast Realtime `< 200 ms`; UI `< 16 ms`; walk-in `< 15 detik` | `booking_latency_ms`, `v_skripsi_latency_stats`, laporan `k6` |
| Akurasi Fuzzy Sugeno | `MAE < 4.0 menit`, `MAPE < 15.0%` pada `n >= 60` transaksi riil 3 mitra | `complexity_score_snapshot`, `barber_speed_snapshot`, `fuzzy_crisp_duration`, `actual_duration_seconds`, `v_skripsi_mae_mape` |
| Pemerataan Smart Dispatch | Penurunan variansi menit kerja harian kapster ($\sigma^2$) `>= 30%` dibanding FCFS | `dispatch_backlog_snapshot`, `v_skripsi_workload_variance` |
| Kelayakan & Usabilitas | `SUS >= 70` (`n >= 30`), `ISO/IEC 25010 >= 80%` | `sus_responses`, `v_skripsi_sus_summary`, `iso25010_evaluations` |
| Rekap Kas & Ekspor | Rekap kas bersih harian + ekspor CSV aman dari formula injection | `daily_expenses`, `v_daily_cash_recap`, `v_skripsi_export_csv` |

---

## 5. Peta Urutan Kerja Mikro (Potongan 1.2 -> Tahap 5)

Setiap potongan dikerjakan berurutan, diuji oleh sub-agent terpisah (pembuat tidak menguji kodenya sendiri), dan hanya naik tahap setelah lulus kriteria objektif.

1. **Potongan 1.2 — Database Supabase, RLS & Data Asli 3 Mitra:** Skema SQL migrasi berversi (non-destruktif), tabel `barber_service_prices`, `barber_off_dates`, `daily_expenses`, `sus_responses`, `iso25010_evaluations`, 6 view analitik Bab 4, fungsi RPC atomik booking/check-in/transition, kebijakan RLS JWT `app_metadata.tenant_id` & `role`, tes keamanan `pgTAP`, dan seed 3 mitra (33 layanan resmi).
2. **Potongan 1.3 — Mesin Algoritma & Edge Functions (`deno`):** Implementasi murni `fuzzySugeno.ts` (kurva proposal + golden vector `46.67 -> 47`), `smartDispatch.ts` (bebas bug kuadratik + buffer 5 menit), `emvcoQris.ts` (UTF-8 + CRC16), serta Edge Functions (`book-queue`, `dompetku-webhook` HMAC tanpa `?secret=`, `expire-unpaid`, `send-push` FCM) lulus `deno test` + uji beban `k6`.
3. **Potongan 1.4 — Fondasi Bersih Flutter V2:** Bersihkan bloat `scripts/**/node_modules/` dari Git, perbaiki Gradle Wrapper `8.14` + AGP `8.11.1`, siapkan `pubspec.yaml` (`supabase_flutter`, `flutter_riverpod`, `go_router`, `very_good_analysis`, `mocktail`, `mobile_scanner`, `qr_flutter`, `flutter_image_compress`, `alchemist`, `firebase_messaging`), `AppColors`, `ThemeData`, shared widget kit V2, CI GitHub Actions + cron gratis anti-pause & backup Supabase.
4. **Tahap 2 — Antarmuka Auth & Pelanggan B2C (Per Modul Mikro):** `Splash/Onboarding/Auth`, `Home & Detail Toko`, `Appointment 3-Step`, `Payment QRIS Terpadu`, `MyBookings & BookingDetail QR H-10`, `Profile/Rating/Favorit/TenantRegistration 3-Step` + widget test tiap modul.
5. **Tahap 3 — Antarmuka Mitra B2B, Kapster & Super Admin (Per Modul Mikro):** `PartnerGate` ketat, `AdminDashboard`, `PaymentVerification 3-Tab`, `LiveQueue + QR Scanner`, `ManualBooking`, `Cancellation`, `Barber/Service/Settings/Gallery/SalesReport`, **`BarbermanChairConsole`**, **`SuperAdminConsole`** + widget test tiap modul.
6. **Tahap 4 — Audit Menyeluruh & Validasi Bab 4:** Full E2E, `pgTAP`, `k6`, `gitleaks`, audit kontras/visual golden, ekspor CSV & simulasi Smart Dispatch vs FCFS, serta penyelarasan teks Bab 2 proposal (`Riverpod` / `go_router`).
7. **Tahap 5 — Persetujuan Akhir & Rilis:** ACC Head of Idea -> merge `v2-supabase-clean` ke `main` -> build APK release bertanda tangan (`customer` & `partner`, ID paket non-`com.example`, App Check + R8 aktif).
