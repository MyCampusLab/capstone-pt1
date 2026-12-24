# Kit Standee QR Meja, Bio Instagram & SOP Onboarding 15 Menit

> **Status Domain:** Portal produksi sudah aktif gratis (`$0`) di `https://geges-smartbarber.pages.dev` (Cloudflare Pages). Gunakan selalu domain permanen tersebut (hindari URL snapshot ber-hash sekali deploy). Untuk uji awal Minggu 1–2, cetak di karton laminating murah dulu sebelum memesan standee akrilik permanen.

## 1. Daftar Tautan QR Resmi 3 Mitra Pilot

Semua tautan di bawah memakai domain produksi permanen `https://geges-smartbarber.pages.dev`.

| Barbershop | Slug Resmi Database | Tautan QR Antrean Browser |
|---|---|---|
| **Febrian Barbershop** | `febrian-barbershop` | `https://geges-smartbarber.pages.dev/antrean/?toko=febrian-barbershop` |
| **RR Barber Studio** | `rr-barber-studio` | `https://geges-smartbarber.pages.dev/antrean/?toko=rr-barber-studio` |
| **Stupid Culture Barbershop** | `stupid-culture` | `https://geges-smartbarber.pages.dev/antrean/?toko=stupid-culture` |

Catatan: halaman `/antrean/` langsung membuka papan antrean live milik toko sesuai parameter `?toko=...` tanpa mengharuskan pelanggan memasang APK. `[High confidence — diverifikasi di web_portal/assets/js/partner.js]`

## 2. Cara Ekspor Gambar QR PNG `960px` dari Portal Mitra (`/mitra/`)

Mengikuti antarmuka aktual di [web_portal/mitra/index.html](file:///home/mirsydfchrynto/Projects/capstone-pt1/web_portal/mitra/index.html#L92-L114):

1. Buka `https://geges-smartbarber.pages.dev/mitra/` di laptop atau HP.
2. Gulir ke panel **`Generator QR meja & bio IG`**.
3. Pada dropdown **`Pilih barbershop mitra`**, pilih nama toko (`Febrian Barbershop`, `RR Barber Studio`, atau `Stupid Culture Barbershop`).
4. Periksa alamat yang muncul di bawah pratinjau QR sudah memakai `https://geges-smartbarber.pages.dev` (bukan `localhost` atau URL ber-hash).
5. Klik **`Salin tautan`** untuk ditempel ke bio Instagram atau balasan cepat WhatsApp.
6. Klik **`Unduh QR (PNG 960px)`** -> file otomatis tersimpan sebagai `qr-meja-<slug>.png` siap dipasang ke template desain A5/A6 (Canva / percetakan).
7. **Uji scan wajib sebelum cetak banyak:** scan gambar QR di layar laptop dengan minimal 2 kamera HP berbeda (Android & iPhone jika ada) dan pastikan halaman antrean toko langsung terbuka.

---

## 3. Naskah Siap Cetak Standee Meja Kasir (A5) & Stiker Cermin (A6)

Gunakan huruf besar yang terbaca dari jarak 1 meter, ruang putih lega di sekitar kotak QR (*quiet zone*), dan hindari menaruh logo kecil di tengah kode QR agar kamera HP murah tetap cepat membaca.

### Varian A — Multi-Chair Barbershop (Febrian Barbershop)

**Ukuran A5 (148 × 210 mm) — Meja Kasir / Ruang Tunggu**
```text
[Nama Toko: FEBRIAN BARBERSHOP]

CEK ANTREAN & AMBIL GILIRAN
TANPA MENUNGGU LAMA

[ KOTAK QR: qr-meja-febrian-barbershop.png ]

1. Scan pakai kamera HP (buka langsung di browser).
2. Pilih layanan & kapster (atau otomatis tercepat).
3. Lihat estimasi jam duduk & bayar QRIS langsung ke toko.

Tamu datang langsung tetap dilayani kasir.
Tanpa biaya admin aplikasi.
```

**Ukuran A6 (105 × 148 mm) — Stiker Sudut Cermin Kursi**
```text
RAMAI SAAT SABTU SORE?
Cek jam kosong sebelum berangkat.

[ KOTAK QR: qr-meja-febrian-barbershop.png ]

Scan -> Lihat Antrean Live Febrian
@febrianbarbershop | 09.00–21.00 WIB
```

### Varian B — Solo Barber Studio (RR Barber Studio & Stupid Culture)

**Ukuran A5 (148 × 210 mm) — Meja / Rak Alat**
```text
[Nama Toko: RR BARBER STUDIO / STUPID CULTURE]

CEK JADWAL BUKA & ANTREAN
LANGSUNG DARI HP

[ KOTAK QR: qr-meja-<slug>.png ]

Biar tidak perlu menunggu balasan chat WA
saat tangan sedang cukur.

1. Scan untuk lihat status buka/libur hari ini.
2. Cek berapa orang sedang antre.
3. Pesan jadwal Anda sebelum berangkat.
```

**Ukuran A6 (105 × 148 mm) — Stiker Kaca Depan / Cermin**
```text
LAGI CUKUR? CEK ANTREAN DI SINI

[ KOTAK QR: qr-meja-<slug>.png ]

RR Barber Studio  : 10.00–21.00 WIB (Libur Senin)
Stupid Culture    : 09.00–20.30 WIB (Cek status buka live)
```
*(Saat mencetak, tampilkan hanya baris jam buka milik toko bersangkutan.)*

---

## 4. Naskah Siap Pakai Bio Instagram & Balasan Cepat WhatsApp

### Bio Instagram (Salin ke Profil Toko)
- **Febrian Barbershop (`@febrianbarbershop`):**
  `Cek antrean live & booking (tanpa antre lama):`
  `https://geges-smartbarber.pages.dev/antrean/?toko=febrian-barbershop`
- **RR Barber Studio (`@rrbarberstudio4`):**
  `Cek jadwal buka & antrean (libur rutin Senin):`
  `https://geges-smartbarber.pages.dev/antrean/?toko=rr-barber-studio`
- **Stupid Culture (`@stup.idculture`):**
  `Cek status buka & ambil antrean live:`
  `https://geges-smartbarber.pages.dev/antrean/?toko=stupid-culture`

### Balasan Cepat WhatsApp Business (Pintasan `/antre`)
```text
Halo Mas, terima kasih sudah chat [Nama Toko]. Biar cepat, cek jumlah antrean aktif dan status buka kami langsung di sini ya (tanpa perlu install aplikasi):
https://geges-smartbarber.pages.dev/antrean/?toko=<slug>

Kalau sudah sampai toko, langsung tunjukkan kode tiketnya.
```

---

## 5. SOP Concierge Onboarding 15 Menit di Lokasi

Ikuti urutan ini agar pemilik dan kasir langsung percaya diri memakai aplikasi pada kunjungan pertama. Urutan setup selaras dengan **Checklist Aktivasi 5 Langkah** di dasbor pemilik (`AdminDashboardScreen`) dan switch **Mode Solo** di `BarbershopSettingsScreen`.

| Menit | Aktivitas | Detail Konkret |
|---|---|---|
| **0–3** | Login & verifikasi peran | Masuk aplikasi **SmartBarber Partner** dengan akun pemilik (`owner`), lalu pastikan kasir (khusus Febrian: Irma) memakai akun `cashier` dan kapster memakai akun `barber` agar data omzet tetap terpisah rapi. |
| **3–6** | Lengkapi Checklist Aktivasi 5 Langkah | Di dasbor pemilik (`AdminDashboardScreen`), cek seluruh item aktif: layanan & tarif dasar (termasuk *override* Febrian Rp45k/Rp50k vs Ferdi/Hakim Rp40k/Rp45k), daftar kapster aktif, jam buka & jadwal libur `OFF`, foto/profil toko, serta QRIS statis toko. |
| **6–9** | Sesuaikan pengaturan kasir / Solo Mode | Buka **Pengaturan Barbershop** (`BarbershopSettingsScreen`):<br>- **Febrian:** aktifkan `Memiliki Meja Kasir` ON, `Mode Solo: Izinkan Bayar di Toko` OFF (uji QRIS/Transfer dulu).<br>- **RR Studio & Stupid Culture:** matikan `Memiliki Meja Kasir` bila tanpa staf kasir, nyalakan **`Mode Solo: Izinkan Bayar di Toko`** ON (untuk uji banding RAT #3). |
| **9–12** | Uji 1 transaksi nyata + `Selesai & Bayar` + `Jeda Cepat` | Lakukan 1 simulasi tiket walk-in (ukur waktu kasir pertama kali), 1 simulasi pemesanan lewat QR meja, contohkan tombol **`Selesai & Bayar`** (POS 2-ketuk: pilih Tunai/QRIS/Transfer) untuk tiket belum lunas, dan contohkan **`Jeda Cepat`** (`Shalat` / `Makan` / `Istirahat` / `Urusan Toko`) agar kapster tahu jeda ibadah tidak mengurangi penilaian kecepatan. Pastikan HP kasir sudah lolos checklist baterai webhook di dokumen `02`. |
| **12–15** | Pasang QR & sepakati aturan main | Taruh standee QR di sisi kanan meja kasir / cermin kursi yang terang, tempel tautan `/antrean/?toko=<slug>` di bio IG & pintasan WA `/antre`, lalu sepakati jadwal kunjungan evaluasi akhir pekan berikutnya. |

---

## 6. Estimasi Anggaran Cetak Fisik Pilot (3 Toko)

Angka di bawah ini adalah perkiraan pasar percetakan lokal untuk perencanaan kas kecil `[Low confidence — cek harga percetakan Tegal sebelum memesan]`.

| Item | Qty (3 Toko) | Estimasi Harga Satuan | Subtotal |
|---|---|---|---|
| Cetak art carton A5 + laminating doff (uji sementara Minggu 1–2) | 3–6 lembar | Rp5.000–Rp10.000 | Rp15.000–Rp60.000 |
| Tent card / standee akrilik A5 (cetak setelah domain tetap aktif) | 3 pcs | Rp20.000–Rp35.000 | Rp60.000–Rp105.000 |
| Stiker vinyl cermin A6 tahan air | 6 pcs (2/toko) | Rp5.000–Rp8.000 | Rp30.000–Rp48.000 |
| **Total skenario hemat (karton + stiker dulu)** | — | — | **Rp45.000–Rp108.000** |
| **Total skenario permanen (akrilik + stiker)** | — | — | **Rp90.000–Rp153.000** |

Saran hemat modal: pakai skenario karton laminating saat uji domain sementara, lalu naik ke akrilik hanya setelah RAT #1 membuktikan pelanggan aktif memindai QR meja.
