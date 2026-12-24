# Geges SmartBarber Web Portal ($0)

Portal statis tanpa framework untuk melengkapi Dual APK Geges SmartBarber dan SmartBarber Partner di atas backend Supabase `tnatlrsagnsebdbljxoy`.

## Rute Halaman

- `/` — Direktori barbershop aktif dengan jumlah antrean dan kapster bertugas real-time.
- `/antrean/?toko=<slug>` — Papan antrean live, booking online tanpa install APK (Fuzzy Sugeno + Smart Dispatch), QRIS dinamis / unggah bukti transfer manual, dan QR Check-In setelah pembayaran terverifikasi.
- `/mitra/` — Simulasi nilai toko (ilustratif) dan generator tautan QR meja / bio Instagram per barbershop aktif.
- `/hapus-akun/` — Halaman publik penghapusan akun permanen untuk kepatuhan Google Play Store (`Geges SmartBarber` & `SmartBarber Partner`) dan UU PDP.
- `/privasi/` — Kebijakan Privasi publik (UU No. 27 Tahun 2022, pengungkapan KTP/KYC, retensi 90 hari).
- `/syarat/` — Syarat Layanan publik multi-mitra (QRIS non-escrow 0% MDR, batas 15 menit, H-10 menit, refund manual 3x24 jam kerja).

## Menjalankan Lokal

```bash
cd web_portal
npm install
npm run build
npm test
npm run preview
```

Untuk pengujian lokal terhadap backend Supabase live, set environment variable publik sebelum `npm run build`:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY` (khusus kunci publik `anon`, bukan `service_role`)
- `SUPPORT_WHATSAPP` (opsional, format digit internasional mis. `62812...`)
- `CUSTOMER_APK_URL` (opsional, tautan `https://` rilis APK / Play Store)
- `PARTNER_APK_URL` (opsional, tautan `https://` rilis APK / Play Store)

File `dist/public-config.js` dihasilkan otomatis saat build dari env var tersebut. Jangan pernah commit file config yang berisi kunci proyek.

## Deploy Gratis ($0)

### Cloudflare Pages
1. Hubungkan repositori atau unggah folder `web_portal/dist`.
2. Root directory: `web_portal`.
3. Build command: `npm run build`.
4. Build output directory: `dist`.
5. Isi 5 environment variable publik di panel **Settings > Environment variables**.

### Vercel
1. Root directory: `web_portal`.
2. Build command: `npm run build`.
3. Output directory: `dist`.
4. Isi 5 environment variable publik di **Settings > Environment Variables**.

File `_headers` (Cloudflare Pages) dan `vercel.json` (Vercel) sudah memasang CSP ketat tanpa `unsafe-inline` serta header keamanan standar.

## URL Wajib Google Play Console

Ganti `<DOMAIN>` dengan domain produksi (mis. `https://geges-smartbarber.pages.dev`):

- Privacy Policy: `https://<DOMAIN>/privasi/`
- Account Deletion URL (Data Safety): `https://<DOMAIN>/hapus-akun/`
- Terms of Service: `https://<DOMAIN>/syarat/`
