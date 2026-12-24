# Naskah WhatsApp Pembuka & Checklist Saku Kunjungan Hari ke-1

Dokumen ini dipakai untuk menjadwalkan kunjungan 15 menit pertama ke 3 barbershop pilot di Tegal dengan gaya ngobrol santai (*The Mom Test*): tanya kebiasaan dan kendala nyata dulu, baru tunjukkan QR dan aplikasi di akhir sesi.

## 1. Tautan QR & Portal Resmi (Siap Pakai)

| Barbershop | Kontak WA | Tautan Antrean Live | File QR PNG (`945×945` px) |
|---|---|---|---|
| **Febrian Barbershop** | [0878-9690-3760](https://wa.me/6287896903760) | `https://geges-smartbarber.pages.dev/antrean/?toko=febrian-barbershop` | [qr-meja-febrian-barbershop.png](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/qr-meja-febrian-barbershop.png) |
| **RR Barber Studio** | [0882-2632-3086](https://wa.me/6288226323086) | `https://geges-smartbarber.pages.dev/antrean/?toko=rr-barber-studio` | [qr-meja-rr-barber-studio.png](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/qr-meja-rr-barber-studio.png) |
| **Stupid Culture Barbershop** | [0857-2756-6125](https://wa.me/6285727566125) | `https://geges-smartbarber.pages.dev/antrean/?toko=stupid-culture` | [qr-meja-stupid-culture.png](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/qr-meja-stupid-culture.png) |

---

## 2. Naskah Pesan WhatsApp Pembuka (Copy-Paste)

### 1) Mas Hanifan — Febrian Barbershop (`0878-9690-3760`)
```text
Assalamualaikum Mas Hanifan, izin mengganggu sebentar.
Saya Irsyad (Geges SmartBarber) yang kemarin koordinasi uji coba pilot di Febrian Barbershop.

Minggu ini saya mau izin mampir sekitar 15 menit di jam santai (bukan pas ramai) buat ngobrol singkat soal alur antrean di meja kasir Mbak Irma sama sekalian nyocokin data QR meja dan komisi kapster biar sesuai aturan toko.

Kira-kira enaknya mampir hari apa dan jam berapa ya Mas? Terima kasih sebelumnya.
```

### 2) Mas Riyanto (Ryan) — RR Barber Studio (`0882-2632-3086`)
*(Catatan: toko libur rutin hari **Senin**, jadwalkan Selasa–Minggu.)*
```text
Assalamualaikum Mas Ryan, izin mengganggu sebentar.
Saya Irsyad (Geges SmartBarber) yang kemarin koordinasi pilot di RR Barber Studio.

Minggu ini saya izin mampir sekitar 15 menit di jam sepi (selain hari Senin) buat dengar langsung gimana biasanya Mas ngatur antrean pas lagi pegang gunting, sekalian cek link QR antrean browser yang sudah online biar bisa langsung dites.

Kira-kira Mas luang hari apa dan jam berapa ya? Terima kasih Mas.
```

### 3) Mas Dinar — Stupid Culture Barbershop (`0857-2756-6125`)
```text
Assalamualaikum Mas Dinar, izin mengganggu sebentar.
Saya Irsyad (Geges SmartBarber) yang kemarin koordinasi pilot di Stupid Culture Barbershop.

Minggu ini saya izin mampir sekitar 15 menit pas jam santai buat ngobrol singkat soal cara atur tamu dan jadwal libur toko, sekalian nunjukin link QR antrean browser yang sudah aktif tanpa perlu install aplikasi.

Kira-kira hari apa dan jam berapa paling enak buat mampir ya Mas? Terima kasih sebelumnya.
```

---

## 3. Checklist Saku Sebelum Berangkat

- [ ] **HP Android terpasang APK terbaru** (`customer` & `partner`, `30,90 MB` `arm64-v8a`, build `80dba316` dengan `Selesai & Bayar` + `Jeda Cepat`).
- [ ] **3 gambar QR PNG** sudah disimpan di galeri HP atau dicetak sementara di kertas HVS tebal / art carton laminating (belum perlu akrilik permanen).
- [ ] **Panduan wawancara & tracker** siap dibuka di HP/laptop: [01_PANDUAN_WAWANCARA_MOM_TEST_DAN_HARGA.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/01_PANDUAN_WAWANCARA_MOM_TEST_DAN_HARGA.md) dan [04_TRACKER_RAT_DAN_UNIT_ECONOMICS.xlsx](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/04_TRACKER_RAT_DAN_UNIT_ECONOMICS.xlsx).
- [ ] **Buku catatan / rekaman suara (minta izin dulu)** untuk mencatat kutipan asli pemilik & kasir.
- [ ] **Pisahkan data uji:** bila mendemokan transaksi, catat jam & nomor tiketnya atau pakai akun `@geges.test` supaya tidak tercampur ke data riil `n >= 60`.

---

## 4. Data Database Live yang Wajib Dikumpulkan di Lokasi

Data berikut masih kosong atau perlu konfirmasi pada backend produksi `tnatlrsagnsebdbljxoy`:

| Toko | Data yang Perlu Diambil / Dipastikan |
|---|---|
| **Febrian Barbershop** | - Foto/string **QRIS statis** toko (saat ini `Belum QRIS`).<br>- Skema **komisi tiap kapster** (Febrian, Ferdi, Hakim) untuk diisi di profil karyawan.<br>- Konfirmasi **Mode Solo** tetap `OFF` karena ada kasir (Irma).<br>- Jumlah tamu manual rata-rata 7 hari terakhir (baseline). |
| **RR Barber Studio** | - Email/akun **pemilik atau staf asli** (saat ini `Staff (0)`).<br>- Foto/string **QRIS statis** toko (saat ini `Belum QRIS`, opsional bila aktif Mode Solo).<br>- Keputusan **Mode Solo: Izinkan Bayar di Toko** (`ON` disarankan untuk 1 kapster).<br>- Jumlah tamu manual rata-rata 7 hari terakhir. |
| **Stupid Culture Barbershop** | - Konfirmasi akun aktif di HP Dinar.<br>- Keputusan **Mode Solo: Izinkan Bayar di Toko** (`ON` disarankan untuk 1 kapster).<br>- Kebiasaan pengumuman libur *ad-hoc* (pastikan tombol `Toko Buka/Tutup` gampang diakses).<br>- Jumlah tamu manual rata-rata 7 hari terakhir. |

---

## 5. Urutan Demo 3 Menit di Akhir Kunjungan (Setelah Wawancara 10 Menit)

1. **Scan QR browser:** minta pemilik/kasir scan [QR toko](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/field_validation_kit/qr/) pakai kamera HP sendiri untuk melihat papan antrean live tanpa install APK.
2. **`Selesai & Bayar` (2 ketuk):** peragakan cara menyelesaikan antrean walk-in / Bayar di Toko dan memilih metode (`Tunai`, `QRIS`, atau `Transfer`) dari 1 layar.
3. **`Jeda Cepat` (`Shalat` / `Makan` / `Istirahat` / `Urusan Toko`):** tunjukkan bahwa kapster bisa menjeda kursi tanpa takut penilaian kecepatan turun, dan status langsung muncul di web pelanggan.
