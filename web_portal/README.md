# Geges SmartBarber Web Portal ($0)

Portal statis tanpa framework untuk melengkapi Dual APK Geges SmartBarber dan SmartBarber Partner di atas backend Supabase `tnatlrsagnsebdbljxoy`.

## Rute Halaman

- `/` — Direktori barbershop aktif dengan jumlah antrean dan kapster bertugas real-time.
- `/antrean/?toko=<slug>` — Papan antrean live, booking online tanpa install APK (Fuzzy Sugeno + Smart Dispatch), QRIS dinamis / unggah bukti transfer manual, dan QR Check-In setelah pembayaran terverifikasi.
- `/mitra/` — Simulasi nilai toko (ilustratif) dan generator tautan QR meja / bio Instagram (PNG `960px`) per barbershop aktif.
- `/hapus-akun/` — Halaman publik penghapusan akun permanen untuk kepatuhan Google Play Store (`Geges SmartBarber` & `SmartBarber Partner`) dan UU PDP.
- `/privasi/` — Kebijakan Privasi publik (UU No. 27 Tahun 2022, pengungkapan KTP/KYC, retensi 90 hari).
- `/syarat/` — Syarat Layanan publik multi-mitra (QRIS non-escrow 0% MDR, batas 15 menit, H-10 menit, refund manual 3×24 jam kerja).
- `404.html` — Halaman status tidak ditemukan dengan navigasi kembali ke direktori dan antrean.

## Menjalankan Lokal & Guard Build

```bash
cd web_portal
npm install
npm run build
npm test
npm run preview
```

Untuk build produksi gunakan:

```bash
npm run build:prod
```

Perintah `build:prod` (alias `node scripts/build.mjs --require-config`) memvalidasi:
- `SUPABASE_URL` wajib diisi dan menggunakan `https://`.
- `SUPABASE_ANON_KEY` wajib diisi (> 20 karakter) dan ditolak otomatis apabila berisi kunci privat `sb_secret_` atau JWT dengan `role: "service_role"`.
- Build lokal biasa (`npm run build`) tetap membolehkan env var kosong agar repositori dan tes berjalan tanpa rahasia, sambil tetap memblokir kunci privat jika terisi.

Daftar 5 environment variable publik:

- `SUPABASE_URL` (contoh: `https://tnatlrsagnsebdbljxoy.supabase.co`)
- `SUPABASE_ANON_KEY` (khusus kunci publik `anon`, dilarang memakai `service_role`)
- `SUPPORT_WHATSAPP` (opsional, digit internasional mis. `62812...`)
- `CUSTOMER_APK_URL` (opsional, tautan `https://` rilis APK / Play Store)
- `PARTNER_APK_URL` (opsional, tautan `https://` rilis APK / Play Store)

File `dist/public-config.js` dibuat otomatis saat build dan tidak di-commit ke Git.

## Deploy Gratis ($0)

### Jalur 1 — Cloudflare Pages Direct Upload (Tercepat, Tanpa Push GitHub)
1. Siapkan 5 env var publik di terminal lokal (jangan pernah tulis `service_role`).
2. Jalankan `npm run build:prod` di dalam `web_portal/` sehingga `web_portal/dist/public-config.js` terisi konfigurasi publik live.
3. Unggah isi folder `web_portal/dist/` lewat **Cloudflare Dashboard -> Workers & Pages -> Create -> Pages -> Upload assets**, atau melalui CLI:
   ```bash
   npx wrangler@latest pages deploy dist --project-name=geges-smartbarber
   ```
4. Setelah selesai diunggah, jalankan kembali `npm run build` tanpa env var di lokal agar `web_portal/dist/public-config.js` kembali kosong.

### Jalur 2 — Cloudflare Pages dari GitHub (Otomatis)
1. Hubungkan repositori `MyCampusLab/capstone-pt1` pada branch target.
2. Root directory: `web_portal`.
3. Build command: `npm run build:prod`.
4. Build output directory: `dist`.
5. Isi 5 environment variable publik di **Settings > Environment variables**.

### Jalur 3 — Vercel (Alternatif)
1. Root directory: `web_portal` (`vercel.json` otomatis mengatur `buildCommand: "npm run build:prod"`, `outputDirectory: "dist"`, dan header CSP).
2. Wajib aktifkan opsi **"Include files outside the root directory in the Build Step"** di **Settings > General** karena `scripts/build.mjs` menyalin font dan SVG dari `../assets/fonts` dan `../assets/brand`.
3. Isi 5 environment variable publik di **Settings > Environment Variables**.

File `_headers` (Cloudflare Pages) dan `vercel.json` (Vercel) memasang CSP ketat tanpa `unsafe-inline` serta header keamanan standar.

## Wajib Pasca-Deploy

1. **Supabase Auth Redirect URLs:** Tambahkan `https://<DOMAIN>/**` di **Supabase Dashboard -> Authentication -> URL Configuration -> Redirect URLs** agar tautan konfirmasi email akun baru dari web kembali ke portal produksi, bukan `localhost`.
2. **Smoke Test 7 Halaman:** Buka `/`, `/antrean/?toko=febrian-barbershop`, `/mitra/`, `/hapus-akun/`, `/privasi/`, `/syarat/`, dan `/halaman-tidak-ada` (verifikasi `404.html`). Cek DevTools Console: `0` error CSP.
3. **Unduh QR Final Sebelum Cetak Permanen:** Buka `https://<DOMAIN>/mitra/`, pilih masing-masing mitra (`febrian-barbershop`, `rr-barber-studio`, `stupid-culture`), lalu unduh PNG `960px` sebelum memesan standee akrilik.
4. **Google Play Console (ganti `<DOMAIN>` dengan domain produksi):**
   - Privacy Policy: `https://<DOMAIN>/privasi/`
   - Account Deletion URL (Data Safety): `https://<DOMAIN>/hapus-akun/`
   - Terms of Service: `https://<DOMAIN>/syarat/`
