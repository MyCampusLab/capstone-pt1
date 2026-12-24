# Playbook Dasar Bisnis Startup & Audit Menyeluruh Geges SmartBarber

Dokumen ini disusun pada **24 Desember 2026** (branch `v2-supabase-clean`) dengan menerapkan enam kerangka kerja skill bisnis terkurasi (`startup-canvas`, `startup-metrics-framework`, `market-sizing-analysis`, `pricing`, `launch`, `lean-startup`) langsung pada data riil 3 mitra pilot Tegal dan arsitektur aplikasi Geges SmartBarber.

Seluruh klaim non-trivial diberi label keyakinan:
- `[High confidence]` — terverifikasi langsung dari kode sumber, konfigurasi, surat mitra di `BLUEPRINT_VISUAL_DAN_ALUR_V2.md`, atau kalkulasi matematis eksplisit.
- `[Medium confidence]` — bersumber dari benchmark pasar publik 2025/2026 atau praktik umum SaaS UMKM; tetap perlu uji lokal di Tegal.
- `[Low confidence]` — estimasi ilustratif untuk kerangka perhitungan; wajib diverifikasi lewat data lapangan sebelum dijadikan keputusan belanja/ekspansi.

---

## 1. Peta Dasar Ilmu Bisnis Startup (Glosarium Praktis Founder)

Bagian ini merangkum istilah inti dari keenam skill agar mudah dipakai saat berdiskusi dengan pemilik barbershop, dosen penguji, maupun calon investor.

| Konsep / Istilah | Arti Sederhana | Rumus / Bentuk Kerja | Kesalahan Pemula yang Harus Dihindari |
|---|---|---|---|
| **Startup Canvas** (`startup-canvas`) | Peta 11 blok yang memisahkan **Strategi Produk** (9 blok: misi, segmen, biaya relatif, nilai, kompromi, metrik, kanal, kapabilitas, benteng pertahanan) dari **Model Bisnis** (biaya & pemasukan). | 9 blok strategi + 2 blok ekonomi (`Cost` & `Revenue`). | Mencampur fitur produk dengan strategi bisnis, atau menulis daftar fitur tanpa menjelaskan apa yang **tidak** dikerjakan (*trade-offs*). |
| **ICP & JTBD** (`startup-canvas`) | **ICP** (*Ideal Customer Profile*) adalah tipe pembeli paling cocok. **JTBD** (*Jobs to Be Done*) adalah tugas nyata yang ingin diselesaikan pembeli saat memakai produk. | Segmen didefinisikan oleh masalah dan kendala, bukan sekadar umur atau kota. | Menganggap semua barbershop sama. Toko 1 kursi solo barber memiliki masalah berbeda dibanding toko 4 kursi dengan kasir. |
| **Can't / Won't Test** (`startup-canvas`) | Alasan menyeluruh mengapa pesaing **tidak bisa** (*can't*) atau **tidak mau** (*won't*) meniru kombinasi strategimu. | Kesatuan pilihan yang saling menguatkan (bukan satu fitur tunggal). | Mengklaim "fitur kami susah ditiru" padahal pesaing POS besar bisa menyalin satu fitur dalam 2 minggu jika pasarnya menggiurkan. |
| **3 Poros Pricing** (`pricing`) | Cara menentukan harga secara sistematis: **Packaging** (isi tiap paket), **Value Metric** (satuan tagihan), dan **Price Point** (angka Rupiah). | Harga diletakkan di antara **alternatif terdekat** (lantai) dan **nilai yang dirasakan** (plafon). Target rasio nilai:harga sekitar **10:1**. | Menentukan harga hanya dari biaya server (*cost-based*) atau menyalin harga kompetitor (*competitor-based*), atau memasang harga terlalu murah yang mengundang pelanggan mudah pindah (*churn*). |
| **Van Westendorp & Gabor-Granger** (`pricing`) | Metode wawancara untuk mencari rentang harga yang masuk akal. | 4 pertanyaan batas harga (`Terlalu murah`, `Murah/untung`, `Mulai mahal`, `Terlalu mahal`) -> titik potong `PMC`–`PME`. | Menganggap hasil survei 4 pertanyaan sebagai bukti pasti omzet. Metode ini hanya mengukur persepsi harga; konversi dan retensi wajib diuji lewat pembayaran nyata. |
| **Unit Economics** (`startup-metrics-framework`) | Perhitungan untung-rugi untuk **1 pelanggan/toko** sebelum skala besar. | `CAC = Biaya S&M / Pelanggan Baru`; `LTV = ARPU × Gross Margin% × (1 / Churn Bulanan)`; `Payback = CAC / (ARPU × Gross Margin%)`. Target sehat: `LTV:CAC >= 3x`, `Payback < 12 bln`. | Merayakan jumlah download/daftar (*vanity metric*) saat biaya mendapatkan 1 toko lebih mahal daripada uang yang dihasilkan toko tersebut selama berlangganan. |
| **MRR, ARR, NDR, Churn** (`startup-metrics-framework`) | Pendapatan rutin bulanan (`MRR`), tahunan (`ARR = MRR × 12`), persentase pelanggan yang berhenti tiap bulan (`Churn`), dan perubahan omzet dari pelanggan lama (`NDR`). | `Net New MRR = New + Expansion − Contraction − Churned`. | Mencampur omzet sekali bayar dengan `MRR`, atau tidak memisahkan `churn` toko kecil vs toko besar. |
| **AARRR & North Star Metric** (`startup-metrics-framework`, `lean-startup`) | **AARRR** melacak perjalanan pengguna: *Acquisition → Activation → Retention → Referral → Revenue*. **North Star** adalah 1 angka utama yang membuktikan produk benar-benar memberi nilai. | Pantau 5–7 metrik inti secara rutin tiap minggu, bukan 50 angka sekaligus. | Menggunakan metrik semu (*total akun terdaftar*, *total download*) yang selalu naik meski tidak ada yang memakai aplikasi lagi. |
| **TAM / SAM / SOM** (`market-sizing-analysis`) | **TAM**: seluruh pasar potensial. **SAM**: bagian pasar yang bisa dilayani produkmu saat ini. **SOM**: porsi realistis yang bisa diraih dalam 3–5 tahun. | Bottom-Up: `Jumlah Unit Pelanggan × ARPU Tahunan × Penetrasi`. | Menghitung pasar dari persentase laporan global raksasa (*top-down* sembarang, mis. "1% dari industri kecantikan Indonesia") tanpa hitungan jumlah toko riil. |
| **ORB Channels & SLC Gate** (`launch`) | **ORB**: kanal **Owned** (milik sendiri: daftar WA/app/web), **Rented** (platform orang: IG/TikTok/Play Store), **Borrowed** (audiens mitra/komunitas). **SLC**: syarat siap rilis (*Simple, Lovable, Complete*). | Semua perhatian dari *Rented* dan *Borrowed* wajib diarahkan masuk ke *Owned*. | Terjebak di mode sembunyi (*Stealth Mode*) atau menambah fitur terus (*Just One More Feature*) sebelum merilis satu alur inti yang benar-benar tuntas. |
| **Build-Measure-Learn & RAT** (`lean-startup`) | Siklus belajar tercepat: rancang **terbalik** (apa yang ingin dipelajari → metrik pembukti → versi uji terkecil). **RAT** (*Riskiest Assumption Test*) menguji asumsi paling mematikan terlebih dahulu. | *Validation Ladder* 5 tingkat: Opini (1) → Ucapan survei (2) → Daftar minat (3) → Bayar/komitmen (4) → Pemakaian aktif rutin (5). | Membangun fitur besar 6 bulan dulu lalu baru bertanya ke pemilik toko apakah mereka mau memakainya. |
| **3 Engine of Growth** (`lean-startup`) | Tiga mesin pertumbuhan: **Sticky** (retensi > churn), **Viral** (pengguna membawa pengguna, `K > 1`), **Paid** (iklan menghasilkan `LTV > 3× CAC`). | Pilih **1 mesin utama** terlebih dahulu di tahap awal. | Menjalankan iklan berbayar, program referral rumit, dan fitur retensi sekaligus sebelum ada *Product-Market Fit*. |

---

## 2. Audit Menyeluruh 5 Alur Bisnis Geges SmartBarber Saat Ini

Data acuan toko pilot dari [BLUEPRINT_VISUAL_DAN_ALUR_V2.md](file:///home/mirsydfchrynto/Projects/capstone-pt1/docs/BLUEPRINT_VISUAL_DAN_ALUR_V2.md#L260-L323) (`[High confidence]`):

| Mitra Pilot | Lokasi | Kursi Potong | Kapster Aktif | Kasir Khusus | Pola Libur | Tarif Dasar Cukur |
|---|---|---|---|---|---|---|
| **Febrian Barbershop** | Mejasem Barat, Kab. Tegal | 4 | 3 (Febrian, Ferdi, Hakim) | Ya (Irma) | Rotasi bergilir | Rp40.000–Rp50.000 |
| **RR Barber Studio** | Kaladawa, Kec. Talang, Kab. Tegal | 2 (1 cadangan) | **1 (Riyanto / solo)** | Tidak | Rutin Senin | Rp30.000–Rp35.000 |
| **Stupid Culture Barbershop** | Jl. Kapten Ismail, Kota Tegal | 2 (1 cadangan) | **1 (Dinar / solo)** | Tidak | Ad-hoc | Rp25.000–Rp35.000 |

### Alur 1: Pelanggan B2C (Penemuan → Booking → Bayar → Check-In)
- **Kondisi saat ini:** Pelanggan harus mengunduh APK Android **86,3 MB** (`com.example.geges_smartbarber`), memilih toko, membayar QRIS dinamis dengan batas waktu **15 menit** (`expires_at` / pembagi 900 detik di [payment_status_header.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/payment/presentation/widgets/payment_status_header.dart#L256)), hadir **H-10 menit**, dan dikenakan potongan admin refund **10%** jika membatalkan pesanan lunas ([terms_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/terms_page.dart#L26-L31)). `[High confidence]`
- **Celah bisnis:**
  1. **Friksi instalasi 86,3 MB.** Pelanggan baru di pinggir jalan Tegal yang hanya ingin potong rambut Rp25.000–Rp40.000 cenderung enggan mengunduh aplikasi besar di luar Play Store hanya untuk satu kunjungan. `[Medium confidence — pola umum adopsi aplikasi lokal; perlu uji lapangan]`
  2. **Hambatan kepercayaan di potongan refund 10%.** Pelanggan yang baru pertama kali mencoba aplikasi berpotensi ragu membayar di muka ketika melihat peringatan potongan 10% sebelum membuktikan bahwa estimasi jam potong toko memang akurat. `[Low confidence — perlu uji lapangan]`
  3. **Batas bayar 15 menit.** Baik untuk mencegah slot kursi dikunci orang iseng (*hoarding*), namun tanpa pengingat jelas bisa terasa ketat bagi pelanggan yang baru berpindah ke m-banking atau e-wallet. `[Medium confidence]`

### Alur 2: Operasional Toko B2B (Kasir, Antrean & Kapster)
- **Temuan Kritis Bisnis (`[High confidence]` — terverifikasi langsung dari data 3 mitra di blueprint):**
  **2 dari 3 mitra pilot (RR Barber Studio dan Stupid Culture Barbershop) hanya memiliki 1 kapster aktif (solo barber) tanpa kasir khusus.**
- **Dampak nyata di lapangan:**
  1. **Algoritma Smart Dispatch tidak terpakai pada 2 dari 3 mitra.** Pemerataan beban kerja antar-kapster (`Earliest Finish Time`) hanya bermakna jika toko punya **>= 2 kapster aktif secara bersamaan** (saat ini baru terjadi di **Febrian Barbershop**). Pada solo barber, nilai utama produk bergeser ke **kepastian jadwal agar pelanggan tidak menumpuk di ruang tunggu** dan **pencatatan omzet otomatis**. `[High confidence]`
  2. **Kemacetan verifikasi pembayaran manual saat tangan pegang gunting.** Apabila webhook `dompetku-webhook` belum aktif di suatu toko sehingga kasir/owner harus cek mutasi dan menekan setuju secara manual, pemilik solo barber harus melepas gunting/mesin cukur di tengah pelayanan hanya untuk memverifikasi QRIS pelanggan berikutnya. `[High confidence]`
  3. **Skor retensi harian rawan turun jika input walk-in > 15 detik.** Target PRD (`< 15 detik`) wajib diukur langsung saat jam sibuk Sabtu sore. Tanpa pencatatan komisi kapster dan kas harian anti-bocor, pemilik toko besar (seperti Febrian) punya insentif lemah untuk memaksa kasir menginput setiap tamu walk-in ke aplikasi. `[Medium confidence]`

### Alur 3: Akuisisi & Onboarding Mitra KYC
- **Kondisi saat ini:** Di [unified_auth_screen.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/auth/presentation/views/unified_auth_screen.dart#L432-L441), kotak di bawah tombol masuk Partner hanya teks statis tanpa tombol aksi. Rute `/register` diblokir pada APK Partner ([app_router.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/core/routing/app_router.dart#L165)), dan akun `customer` di APK Partner langsung diarahkan ke [access_denied_screen.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/auth/presentation/views/access_denied_screen.dart#L33-L38). `[High confidence]`
- **Celah bisnis:** Calon mitra barbershop yang mengunduh APK Partner mengalami jalan buntu (*conversion drop 100%*) sebelum sempat mengisi formulir kemitraan. Di sisi lain, aturan RLS di [20261219183000_harden_kyc_bucket_and_triggers.sql](file:///home/mirsydfchrynto/Projects/capstone-pt1/supabase/migrations/20261219183000_harden_kyc_bucket_and_triggers.sql#L92-L138) wajib tetap dijaga (`authenticated` saja) agar kuota gratis storage 1 GB tidak diserang spam. `[High confidence]`

### Alur 4: Aliran Uang, QRIS EMVCo, Webhook & Risiko Refund
- **Kondisi saat ini:** Uang pelanggan masuk langsung ke rekening/QRIS statis toko masing-masing (bukan escrow rekening platform) dengan modifikasi Tag `54` + kode unik `1..999` + CRC-16, didukung Edge Function `dompetku-webhook` dan `expire-unpaid`. Pengembalian dana (refund) dikerjakan manual oleh mitra disertai bukti transfer ([terms_page.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/legal/presentation/views/terms_page.dart#L31)). `[High confidence]`
- **Kelebihan bisnis:** Biaya *payment gateway MDR* **0%**, tidak memegang dana pihak ketiga (menghindari beban regulasi PJP/escrow Bank Indonesia pada fase awal). `[Medium confidence — tetap perlu tinjauan legal jika kelak memungut komisi transaksi]`
- **Risiko bisnis:**
  1. **Risiko sengketa refund.** Karena uang sudah langsung di toko, jika mitra lambat mengembalikan 90% dana setelah pembatalan, pelanggan akan menyalahkan merek Geges (reputasi platform rusak).
  2. **Risiko bukti transfer palsu** pada toko yang masih memakai verifikasi manual (tanpa webhook otomatis).
  3. **Ketergantungan pihak ketiga Dompetku** pada stabilitas notifikasi mutasi HP/merchant untuk otomasi webhook; bila HP kasir mati atau notifikasi tertahan sistem penghemat baterai Android, verifikasi otomatis gagal berjalan. `[Medium confidence]`

### Alur 5: Tata Kelola Platform, Super Admin & Ekonomi Infrastruktur Rp0
- **Kondisi saat ini:** Konsol Super Admin sudah tersedia penuh di dalam APK Partner (`SuperAdminConsoleScreen` — tinjau KYC, suspend toko, ekspor CSV Lab Skripsi, broadcast). Folder `web/` belum dibuat. Backend berjalan di Supabase Free Tier (`tnatlrsagnsebdbljxoy`: `500 MB` DB, `1 GB` Storage, `50.000 MAU`, **auto-pause jika 7 hari tanpa aktivitas**). `[High confidence]`
- **Implikasi bisnis:**
  - **APK-only Super Admin tepat untuk Fase 1 (3–5 mitra & sidang skripsi):** nol biaya tambahan dan nol pemecahan fokus kode.
  - **Batas pindah ke Web Super Admin:** begitu mitra aktif melewati **5–10 barbershop** (atau pengajuan KYC > 10/bulan), audit dokumen KTP/PDF dan rekonsiliasi tagihan jauh lebih cepat di layar laptop memakai web admin gratis (Cloudflare Pages / Vercel) di atas backend Supabase yang sama.
  - **Jebakan Supabase Free Tier:** proyek gratis tidur otomatis setelah 7 hari tanpa trafik. Wajib ada pemantauan rutin atau aktivitas mingguan nyata dari 3 toko pilot.
  - **Jurang biaya pertama (*scaling cliff*):** begitu kebutuhan melebihi batas gratis (mis. backup harian otomatis, bebas pause, storage > 1 GB, atau trafik padat), biaya server langsung melompat dari **$0/bln** ke Supabase Pro **$25/bln (~Rp400.000/bln pada kurs asumsi Rp16.000/USD)**.

---

## 3. Startup Canvas (11 Blok) & Pemetaan 3 Segmen ICP

Mengikuti metodologi **Startup Canvas** (Paweł Huryn — memisahkan Strategi Produk dari Model Bisnis):

### Bagian A: Strategi Produk (9 Blok)

1. **Vision (Visi)**
   Menghapus waktu tunggu buta dan bentrok antrean di barbershop UMKM daerah Indonesia melalui sistem antrean dan kasir ringan yang terjangkau.

2. **Market Segments & JTBD (3 Segmen Berbeda)**

   | Segmen | Profil & Contoh Nyata | JTBD Utama (Tugas yang Ingin Diselesaikan) | Kecocokan dengan Geges v2 |
   |---|---|---|---|
   | **Segmen 1 — Multi-Chair Barbershop (Core Revenue ICP)** | 3–6 kursi, 2–5 kapster aktif, ada meja kasir. Contoh: **Febrian Barbershop** (4 kursi, 3 kapster, kasir Irma). | Menghindari bentrok WA vs walk-in, meratakan beban kerja antar-kapster di jam ramai, mengurangi 15–25% tamu kabur (*walk-in drop-off*), dan merekap uang kas + komisi kapster harian. | **Sangat tinggi** (seluruh fitur Smart Dispatch, Fuzzy Sugeno, kasir cepat, dan laporan bekerja penuh). |
   | **Segmen 2 — Solo Barber Studio (Entry / Freemium ICP)** | 1–2 kursi, 1 kapster sekaligus pemilik, tanpa kasir. Contoh: **RR Barber Studio** & **Stupid Culture**. | Mengatur giliran tamu tanpa harus terus membalas chat WA di sela cukur, mengingatkan jadwal libur, dan punya tautan booking rapi untuk bio Instagram. | **Sedang** (butuh alur otomatis penuh tanpa verifikasi manual dan tidak butuh Smart Dispatch). |
   | **Segmen 3 — Barbershop Multi-Cabang / Franchise (Tahap Ekspansi)** | >= 2 outlet atau >= 7 kursi total di kota tingkat 2/3. | Memantau omzet, performa kapster, dan tingkat antrean seluruh cabang dari satu layar pemilik. | **Belum siap di v2** (butuh Web Owner Dashboard & laporan konsolidasi lintas cabang). |

   **Segmen pertama untuk dioptimalkan:** **Segmen 1 (Multi-Chair 3–6 kursi)** sebagai target pendapatan utama, sementara Segmen 2 masuk lewat paket gratis atau mode otomatis ringan sebagai penambah kepadatan pengguna lokal.

3. **Relative Costs (Posisi Biaya)**
   **Low-cost operations & high-precision vertical value.** Geges tidak membangun payment gateway sendiri dan memakai arsitektur serverless multi-tenant ($0 saat pilot) agar biaya per toko sangat rendah dibanding aplikasi POS umum yang memelihara fitur ritel gudang/F&B besar.

4. **Value Proposition (Per Segmen Utama — Multi-Chair)**
   - **What before:** Pelanggan datang lalu pergi karena kursi penuh tanpa kejelasan jam giliran; chat WA bentrok dengan tamu walk-in; 1 kapster favorit kelelahan sementara kapster lain menganggur; software POS besar memakan biaya Rp249.000–Rp299.000/bln (Majoo/Moka) tanpa antrean dinamis multi-kapster.
   - **How:** Dual APK (Customer & Partner), estimasi durasi **Fuzzy Sugeno** otomatis dari katalog layanan + kecepatan kapster, alokasi **Smart Dispatch** otomatis, QRIS dinamis 0% MDR, dan input walk-in kasir cepat.
   - **What after:** Pelanggan tahu kapan harus berangkat dari rumah, beban menit kerja kapster lebih merata (target `>= 30%` penurunan variansi), nol bentrok tiket, dan biaya langganan jauh di bawah POS ritel kelas atas.
   - **Alternatives:** Buku nota + WhatsApp (gratis tapi rawan bentrok & tidak terukur), Kasir Pintar Pro (~Rp55.500/bln, bagus untuk struk tapi tanpa Smart Dispatch multi-kapster), Majoo/Moka (Rp249.000–Rp299.000/bln, fitur berlebih & mahal untuk UMKM daerah), Zenwel (gratis/terjangkau tapi fokus luas salon/spa), Fresha (gratis langganan tapi komisi klien baru marketplace ~20%).

5. **Trade-offs (Yang Sengaja TIDAK Dikerjakan Sekarang)**
   - Tidak menjual produk ritel/pomade fisik dulu (jaga ruang lingkup 100% jasa cukur).
   - Tidak membuat chatbot AI generatif atau kamera deteksi wajah.
   - Tidak membangun *payment gateway* atau menampung uang pelanggan di rekening platform.
   - Tidak mengejar pasar salon kecantikan/spa/klinik sebelum barbershop Tegal benar-benar mencapai *Product-Market Fit*.
   - Tidak membangun Web Super Admin sebelum mitra aktif melewati 5 toko.

6. **Key Metrics (Metrik Kunci)**
   - **North Star Metric:** Jumlah booking selesai (*completed cuts*) per barbershop aktif per minggu.
   - **OMTM Kuartal Ini (Tahap Pilot):** Persentase transaksi yang dicatat konsisten di aplikasi oleh 3 mitra pilot selama 4 minggu berturut-turut (target awal: >= 70% dari total potong harian; perlu baseline buku catatan manual dulu).

7. **Growth (Mesin Pertumbuhan)**
   - **Tahap awal:** *Sales-Led* langsung (B2B door-to-door di Tegal) -> lalu **B2B2C Loop** lewat standee QR fisik di meja kasir dan cermin mitra (biaya akuisisi pelanggan akhir mendekati Rp0).
   - **Engine of Growth pilihan:** **Sticky Engine** (retensi toko bulanan lebih kuat dari churn), bukan Viral atau Paid.

8. **Capabilities (Kapabilitas Wajib)**
   - Yang dibangun sendiri: mesin Fuzzy Sugeno & Smart Dispatch, UX kasir super cepat (< 15 detik), alur QRIS dinamis + webhook yang tahan banting, laporan komisi kapster (tahap lanjut).
   - Yang memakai mitra/pihak ketiga: Supabase (Auth, Postgres, Storage, Realtime), Dompetku (notifikasi mutasi webhook), Google Maps/WA (komunikasi langsung).

9. **Can't / Won't Test (Benteng Pertahanan / Moat)**
   - **Mengapa pesaing POS besar (Majoo/Moka) kemungkinan *won't*:** fokus mereka di F&B/ritel dengan ARPU Rp250.000+; barbershop daerah berkapasitas 2–4 kursi terlalu kecil untuk menutup biaya tim sales lapangan mereka.
   - **Mengapa kompetitor baru *can't* menyalin cepat (saat sudah berjalan):** kombinasi **data empiris durasi potong riil per kapster per layanan** di kota tersebut (kalibrasi lokal Fuzzy Sugeno) + **kebiasaan pelanggan lokal** yang sudah terbiasa membuka satu aplikasi/QR untuk beberapa barbershop Tegal sekaligus + **catatan riwayat potongan rambut pelanggan**. Catatan jujur: *moat ini baru aktif setelah >= 10–15 toko aktif bertransaksi rutin; saat baru 3 toko pilot, benteng pertahanan masih tipis.* `[High confidence]`

### Bagian B: Model Bisnis (2 Blok)

10. **Cost Structure (Struktur Biaya)**
    - **Tahap Pilot (<= 100 user, 3 toko):** Supabase Free (`$0`), APK sideload (`$0`). Opsional domain `~Rp180.000/thn` (`~Rp15.000/bln`), cetak 3 standee QR akrilik/karton (`~Rp60.000–Rp150.000` sekali beli).
    - **Tahap Komersial Awal (> 5–10 toko):** Supabase Pro (`$25/bln` ≈ `Rp400.000/bln` pada asumsi Rp16.000/USD), Google Play Developer (`$25` sekali bayar ≈ `Rp400.000`), domain + pemantauan/WA notifikasi opsional (`~Rp100.000/bln`). Total tetap operasional **~Rp500.000/bln** (di luar biaya hidup/gaji founder).
    - **Biaya Variabel per Toko Baru:** cetak kit QR standee (`~Rp50.000`), kunjungan onboarding + pelatihan kasir (`~Rp50.000–Rp100.000` bensin/cetak/waktu).

11. **Revenue Streams (Sumber Pendapatan)**
    - **Saat ini (di kode):** `free_partner` (Rp0), `monthly` (Rp99.000/bln), `yearly` (Rp990.000/thn) di [tenant_application.dart](file:///home/mirsydfchrynto/Projects/capstone-pt1/lib/features/partnership/domain/tenant_application.dart#L5-L7) dan trigger server [20261220113000_harden_super_admin_console.sql](file:///home/mirsydfchrynto/Projects/capstone-pt1/supabase/migrations/20261220113000_harden_super_admin_console.sql#L193-L196).
    - **Usulan evolusi (dirinci di Bagian 5):** berlangganan bertingkat berbasis **kapasitas kursi/kapster aktif** (`Starter Rp0` -> `Pro Rp25.000/kursi aktif/bln` atau paket flat setara) + add-on masa depan (reminder WhatsApp otomatis, analitik multi-cabang, etalase pencarian lokal unggulan).

---

## 4. Analisis Ukuran Pasar Bottom-Up: TAM / SAM / SOM

Metode utama memakai **Bottom-Up** (paling jujur dan dapat diuji untuk B2B SaaS vertikal lokal) ditambah validasi silang **Value Theory**.

> **Transparansi data:** Hanya 3 toko pilot Tegal yang sudah terverifikasi langsung (`[High confidence]`). Jumlah total barbershop di Tegal Raya, Jawa Tengah, dan Indonesia di bawah ini adalah **asumsi ilustratif untuk latihan perhitungan** (`[Low confidence — perlu verifikasi sensus BPS / Kemenkop UKM / survei Google Maps terstruktur]`). Jangan kutip angka pasar ini ke sidang skripsi sebagai fakta resmi sebelum diganti data sumber primer.

### A. Perhitungan Bottom-Up (Basis ACV Asumsi = Rp900.000/toko/thn atau Rp75.000/bln untuk 3 kursi)

| Tingkat Pasar | Definisi & Filter | Konservatif | Moderat | Optimistis |
|---|---|---|---|---|
| **TAM** (Indonesia) | Barbershop & pangkas rambut modern siap digital di Indonesia (di luar tukang cukur tradisional tanpa smartphone) | `25.000` toko × `Rp900.000` = **Rp22,5 M/thn** | `40.000` toko × `Rp900.000` = **Rp36,0 M/thn** | `60.000` toko × `Rp900.000` = **Rp54,0 M/thn** |
| **SAM** (Jawa Tengah) | Barbershop modern 2–6 kursi di kota/kabupaten utama Jawa Tengah yang memakai QRIS & IG | `2.000` toko × `Rp900.000` = **Rp1,80 M/thn** | `3.500` toko × `Rp900.000` = **Rp3,15 M/thn** | `5.000` toko × `Rp900.000` = **Rp4,50 M/thn** |
| **SOM 3 Tahun** (Tegal Raya + Sekitar) | Dari populasi asumtif `50 / 100 / 150` barbershop di Kota/Kab. Tegal, Brebes, Pemalang — pangsa realistis `15% / 20% / 25%` | `8` toko = **Rp7,2 jt/thn** (`Rp600rb/bln`) | `20` toko = **Rp18,0 jt/thn** (`Rp1,5jt/bln`) | `38` toko = **Rp34,2 jt/thn** (`Rp2,85jt/bln`) |

### B. Validasi Silang Value Theory (Studi Kasus Febrian Barbershop)
Mengacu pada `PRD_v2_MULTI_TENANT_ECOSYSTEM.md` (hipotesis 15–25% *walk-in drop-off* saat ruang tunggu penuh) dan tarif resmi Febrian (`Cut Only` Rp40.000–Rp45.000):
- Jika aplikasi menyelamatkan minimal **1 pelanggan batal per hari kerja** (`26 hari/bln`, asumsi ilustratif — perlu verifikasi di lapangan):
  `Nilai tambah kotor = 1 × Rp40.000 × 26 = Rp1.040.000/bln`.
- Jika harga langganan Febrian adalah **4 kursi × Rp25.000 = Rp100.000/bln**:
  `Rasio Value : Price = Rp1.040.000 : Rp100.000 ≈ 10,4 : 1`.
- Angka ini selaras dengan aturan praktis **10:1** dari skill `pricing` (`references/pricing-models.md`). Namun **catatan jujur**: jika di lapangan ternyata yang terselamatkan hanya 3 pelanggan/bulan (`Rp120.000/bln`), maka harga Rp100.000/bln tidak akan pernah bertahan karena nilainya nyaris 1:1.

### C. Implikasi Strategis Ukuran Pasar
- Pasar barbershop saja di **Tegal Raya** cukup untuk **validasi skripsi, profitabilitas kas kecil (BEP 6–7 toko), dan studi kasus nyata**, tetapi **terlalu kecil untuk skala startup besar/VC** (`Rp18 jt/thn` di skenario moderat). `[High confidence — dari aritmetika tabel di atas]`
- Jalur pertumbuhan jika ingin menjadi bisnis penuh waktu yang layak hidup: (1) ekspansi geografis koridor **Pantura & Jawa Tengah** (`150–250` toko berbayar = `MRR Rp11–21 jt/bln`), **atau** (2) perluasan *TAM* ke bisnis jasa berbasis kursi/giliran serupa (salon pria/wanita, klinik kecantikan mini, cuci mobil antrean) **setelah** barbershop terbukti kuat.

---

## 5. Desain Ulang Monetisasi & Strategi Harga 3 Poros

### Mengapa Harga Flat `Rp99.000/bln` Saat Ini Kurang Tepat?
1. **Terlalu berat bagi Solo Barber** (RR Barber Studio & Stupid Culture: 1 kapster, tarif Rp25.000–Rp35.000). Bagi mereka Rp99.000 = biaya 3–4 kepala potong penuh tanpa manfaat Smart Dispatch. Dibanding `Kasir Pintar Pro (~Rp55.500/bln)` atau `Zenwel gratis`, paket flat Rp99.000 mudah ditolak. `[Medium confidence]`
2. **Terlalu murah bagi Toko Besar** (6–10 kursi dengan omzet puluhan juta/bulan) yang memperoleh manfaat terbesar dari Smart Dispatch dan laporan kas/komisi.

### Peta Harga Kompetitor Indonesia (Referensi Pasar, Bukan Target)
Berdasarkan penelusuran harga publik 2025/2026 (`[Medium confidence — promo/PPN dapat berubah sewaktu-waktu]`):
- **Kasir Pintar:** Gratis (batas 1.000 item, single user) / Pro **~Rp55.500/bln** (multi-user hingga 5 staf; manajemen staf lanjut via add-on).
- **Majoo:** Starter **Rp249.000/outlet/bln**, Advance **Rp499.000/outlet/bln**.
- **Moka POS:** Basic **Rp299.000/outlet/bln**, Pro **Rp499.000/outlet/bln**.
- **Zenwel:** model gratis/terjangkau lokal khusus kecantikan & barbershop Indonesia.
- **Fresha (Global):** `$0` langganan dasar, komisi ~`20%` satu kali untuk klien baru dari marketplace.

### Usulan Model Harga Baru (3 Poros)
- **Poros 1 — Value Metric (Satuan Tagihan):** **Per Kursi Potong / Kapster Aktif** (karena makin banyak kapster aktif, makin besar nilai Smart Dispatch, pencatatan komisi, dan risiko bentrok antrean yang dihilangkan — memenuhi 4 syarat *value metric* skill `pricing`).
- **Poros 2 — Packaging (Good–Better–Best):**

| Paket | Target ICP | Harga Hipotesis (Untuk Diuji) | Isi & Batasan Fitur |
|---|---|---|---|
| **Starter (Rp0)** | Solo Barber (1 kapster aktif) & Uji Coba Awal | **Rp0 / bln** *(kuota terbatas, mis. maks. 1 kapster aktif / 2 kursi)* | Katalog, booking online + QRIS statis/otomatis, walk-in dasar, status buka/libur `OFF`, **watermarked standee QR Geges**. |
| **Pro *(Rekomendasi)*** | Multi-Chair Barbershop (2–6 kapster) | **Rp25.000 / kapster aktif / bln** *(min. Rp50.000/bln utk 2 kapster; contoh Febrian 3 kapster = **Rp75.000/bln**)* — tahunan bayar 10 bulan (hemat ~17%). | Semua di Starter + **Fuzzy Sugeno**, **Smart Dispatch**, tarif override per kapster, rekap kas harian, ekspor laporan, **komisi kapster otomatis** *(roadmap)*, tanpa watermark. |
| **Ekspansi / Multi-Cabang** | Pemilik >= 2 outlet atau > 6 kapster | **Rp199.000 / bln** *(hingga 2 cabang; +Rp79.000/cabang tambahan)* | Semua di Pro + dasbor pemilik lintas cabang, manajemen peran lanjutan, dukungan prioritas WA & bantuan setup. |

> **Peringatan Jebakan Harga Murah (`pricing/references/pricing-models.md`):** Jangan menurunkan paket Pro di bawah Rp50.000/bln demi "cepat dapat mitra". Pelanggan yang memilih hanya karena murah dan selalu meminta diskon rata-rata *churn* **~2x lebih tinggi** dibanding pelanggan harga penuh. Beri **nilai tambah (*value stacking*)** — misal gratis cetak standee QR akrilik + sesi setup langsung di toko untuk langganan tahunan — alih-alih memangkas harga bulanan.

*(Catatan: Untuk menguji harga baru di kode nantinya, perlu perubahan enum `TenantPackageCode`, kolom `active_seats` / tier, dan trigger SQL `package_price`. Jangan ubah kode dulu sebelum lulus wawancara harga 3 mitra pilot!)*

### Skrip Wawancara Harga Van Westendorp (Siap Pakai untuk 3 Pemilik Toko Tegal)
*Pengantar:* "Mas, anggap sistem Geges sudah aktif 3 bulan, booking lancar tanpa bentrok, dan kas harian plus komisi kapster otomatis terekap rapi tiap malam. Saya mau minta patokan harga yang jujur untuk langganan per bulan di toko Mas."

1. **Terlalu mahal:** *"Di harga berapa per bulan Mas langsung menolak dan merasa tidak masuk akal untuk dipakai?"*
2. **Terlalu murah:** *"Di harga berapa per bulan Mas malah curiga aplikasi ini murahan, tidak dirawat, atau bakal mati di tengah jalan?"*
3. **Mulai mahal tapi masih dipertimbangkan:** *"Di harga berapa per bulan mulai terasa cukup mahal, tapi Mas masih mau mempertimbangkan karena manfaatnya jelas?"*
4. **Terasa untung (*bargain*):** *"Di harga berapa per bulan Mas merasa itu murah banget dan langsung oke?"*

**Wajib tambah 1 pertanyaan uji niat nyata** (karena Van Westendorp saja tidak mengukur konversi!):
5. *"Kalau nanti masa gratis 3 bulan selesai, dengan kondisi fitur hari ini, apakah Mas bersedia lanjut bayar di angka [angka jawaban #4/#3] mulai bulan ke-4? Kalau tidak, fitur apa yang wajib ada dulu?"*

*(Minimal validasi statistik Van Westendorp idealnya 100–300 responden; dengan 3 pemilik pilot + 10–15 barbershop Tegal lainnya, perlakukan hasil sebagai arah kualitatif awal untuk menentukan harga uji, bukan kepastian statistik.)*

---

## 6. Unit Economics, BEP Infrastruktur & Dasbor Metrik

### A. Hitungan Break-Even Point (BEP) Infrastruktur Berbayar
Asumsi biaya tetap kas begitu keluar dari Supabase Free Tier:
- Supabase Pro `$25/bln` ≈ **`Rp400.000/bln`** (asumsi kurs `Rp16.000/USD` — `[Low confidence]`).
- Domain + cadangan monitoring/notifikasi ringan ≈ **`Rp100.000/bln`**.
- **Total biaya tetap kas = `Rp500.000/bln`** (di luar gaji founder & pajak).

| Skenario Harga ARPU Toko Berbayar | BEP Murni Supabase Pro (`Rp400.000`) | BEP Total Ops Kas (`Rp500.000`) |
|---|---|---|
| **Rp59.000 / bln** (flat entry) | `7` toko berbayar (`Rp413.000`) | `9` toko berbayar (`Rp531.000`) |
| **Rp75.000 / bln** (Pro 3 kapster @Rp25rb) | `6` toko berbayar (`Rp450.000`) | `7` toko berbayar (`Rp525.000`) |
| **Rp99.000 / bln** (flat lama di kode) | `5` toko berbayar (`Rp495.000`) | `6` toko berbayar (`Rp594.000`) |

### B. Simulasi Unit Economics 3 Tahap (`startup-metrics-framework`)

Asumsi `Gross Margin SaaS = 80%` (menyisakan 20% untuk support, selisih kurs, dan cadangan infrastruktur variabel), `CAC tunai B2B` mencakup cetak kit standee QR + ongkos kunjungan langsung.

| Metrik | Tahap 1: Pilot (3 Toko Tegal) | Tahap 2: Tahun 1 (15 Toko: 10 Berbayar + 5 Starter) | Tahap 3: Tahun 2 (60 Toko: 45 Berbayar + 15 Starter) |
|---|---|---|---|
| **ARPU (Toko Berbayar)** | Rp0 | Rp75.000 / bln | Rp85.000 / bln |
| **MRR / ARR** | Rp0 / Rp0 | **Rp750.000** / **Rp9.000.000** | **Rp3.825.000** / **Rp45.900.000** |
| **Biaya Tetap Kas Infra** | Rp0 (Free Tier) | Rp500.000 / bln | Rp500.000–Rp800.000 / bln |
| **Arus Kas Ops Pra-Gaji** | Rp0 (N/A burn) | **+Rp250.000 / bln** | **+Rp3.025.000 – Rp3.325.000 / bln** |
| **Asumsi CAC / Toko Berbayar** | Rp50.000 (kit QR) | Rp150.000 tunai *(atau Rp300.000 dgn nilai waktu)* | Rp450.000 *(+ komisi sales/referral)* |
| **Asumsi Monthly Churn** | — (pilot) | `5%` *(umur rata-rata 20 bln)* | `4%` *(umur rata-rata 25 bln)* |
| **LTV (`ARPU × 0,80 / Churn`)** | — | **Rp1.200.000** | **Rp1.700.000** |
| **LTV : CAC** *(target > 3,0x)* | — | **8,0x** tunai *(**4,0x** penuh)* | **3,78x** penuh |
| **CAC Payback** *(target < 12 bln)* | — | **2,5 bln** tunai *(**5,0 bln** penuh)* | **6,6 bln** penuh |

### C. Sensitivitas Churn (Dampak Jika Toko Berhenti Tiap Bulan)
Pada `ARPU = Rp75.000` dan `Gross Margin = 80%` (laba kotor `Rp60.000/toko/bln`):
- **Churn `10%/bln`** (rata-rata toko pergi di bulan ke-10) -> `LTV = Rp600.000` (berbahaya bila CAC naik).
- **Churn `5%/bln`** (rata-rata 20 bln) -> `LTV = Rp1.200.000`.
- **Churn `3%/bln`** (rata-rata 33,3 bln) -> `LTV = Rp2.000.000`.
- **Churn `2%/bln`** (rata-rata 50 bln) -> `LTV = Rp3.000.000`.

### D. Dasbor 7 Metrik Inti (`AARRR`) yang Wajib Dipantau Mingguan
1. **Acquisition (B2B):** jumlah barbershop yang didatangi vs yang bersedia mencoba 14 hari.
2. **Activation (B2B):** % toko yang mencatat **>= 10 transaksi riil** dalam 7 hari pertama pasca-setup (indikator melewati hambatan awal).
3. **Engagement / North Star:** jumlah *completed cuts* per toko aktif per minggu.
4. **Retention (B2B & B2C):** % toko yang masih aktif mencatat transaksi di minggu ke-4 dan ke-8; % pelanggan yang kembali potong ke-2 dalam 45 hari (*repeat rate*).
5. **Conversion (B2C):** rasio pelanggan yang scan/buka layar pembayaran vs yang benar-benar lunas (*payment completion rate*).
6. **Operational Health:** % pesanan yang dibatalkan karena TTL 15 menit habis, dan rata-rata waktu verifikasi QRIS oleh kasir.
7. **Skripsi / Product Proof:** `MAE` (< 4,0 menit), `MAPE` (< 15,0%), dan % penurunan variansi beban kapster (`>= 30%`).

*(Pada tahap pilot sekarang, jangan terobsesi mengejar MRR. Ikuti panduan Pre-Seed di `startup-metrics-framework`: kunci aktivasi, retensi mingguan, dan bukti pemakaian nyata terlebih dahulu.)*

---

## 7. Strategi Go-To-Market (GTM) & Flywheel B2B2C CAC Rp0

### A. Readiness Gate — `SLC` (*Simple, Lovable, Complete*)
Sebelum mengajak toko baru di luar 3 mitra pilot:
- **Simple:** satu janji utama -> *"Pelanggan tahu jam potong pasti tanpa nunggu, kasir catat walk-in dalam 10 detik."*
- **Lovable:** antarmuka bersih yang sudah terpasang + tidak bikin kasir panik saat jam ramai Sabtu sore.
- **Complete:** tutup jalan buntu **"Gabung Jadi Mitra Geges"** di halaman login Partner dan siapkan **fallback cepat** jika webhook QRIS terlambat (mis. verifikasi 1-ketuk + tombol *Bayar di Kasir*).

### B. 3 Fase Peluncuran
1. **Fase 1 — Internal & Pilot Terkendali (Bulan 1–2, 3 Mitra Tegal):**
   Pendampingan langsung 1-on-1 (*concierge onboarding*), pasang standee QR di meja kasir/cermin Febrian, RR Studio, dan Stupid Culture. Kumpulkan `n >= 60` transaksi untuk validasi skripsi dan evaluasi hambatan kasir.
2. **Fase 2 — Ekspansi Lokal Tegal Raya (Bulan 3–6, Target 10–15 Toko):**
   Pakai **hasil nyata terukur dari Febrian Barbershop** (studi kasus tertulis: durasi tunggu, kerapian jadwal, rekap kas) untuk mendekati barbershop 3–6 kursi lain di Mejasem, Tegal Kota, Slawi, dan Adiwerna. Mulai uji tagihan berbayar pada mitra ke-4 ke atas (atau setelah masa gratis selesai).
3. **Fase 3 — Koridor Pantura / Jateng (Bulan 6–18, Target 40–60 Toko):**
   Tambahkan **Web Booking ringan** (scan QR -> buka browser -> ambil antrean tanpa unduh 86 MB), otomatisasi **rekap komisi kapster**, dan buka **Web Super Admin** saat mitra > 5–10 toko.

### C. Kanal ORB (Owned / Rented / Borrowed)
| Jenis Kanal | Wujud Konkret untuk Geges | Tugas Utama |
|---|---|---|
| **Owned** *(Tujuan Akhir)* | Daftar WhatsApp pemilik mitra, akun di aplikasi Geges, grup komunitas mitra Tegal, katalog studi kasus. | Menjaga hubungan langsung tanpa tergantung algoritma platform. |
| **Rented** *(Mesin Penemu)* | Instagram Reels / TikTok pendek (membandingkan "ruang tunggu penuh vs antrean HP"), Google Business Profile mitra. | Menarik pemilik barbershop dan pelanggan lokal -> arahkan ke WA/QR/Aplikasi. |
| **Borrowed** *(Jalan Pintas Kepercayaan)* | Komunitas/paguyuban barbershop Tegal, supplier alat cukur lokal, akun IG 3 mitra pilot (*co-posting* standee QR), kampus Universitas Harkat Negeri. | Mendapat kepercayaan instan dari audiens pemilik toko yang sudah ada. |

### D. Flywheel B2B2C (CAC Pelanggan Akhir ≈ Rp0)
Berhenti membakar tenaga/iklan mempromosikan APK Customer langsung ke publik umum. Gunakan loop satu arah:
`Akuisisi 1 Barbershop -> Pasang Standee QR di Meja Kasir & Cermin -> Pelanggan Toko Scan Saat Antre -> Daftar & Terima Notifikasi -> Pelanggan Kembali Pakai Aplikasi -> Omzet Toko Naik & Owner Merekomendasikan ke Sesama Pemilik Barber`.

### E. Skrip Pitch B2B 60 Detik (Siap Dipakai ke Pemilik Barbershop)
> *"Assalamualaikum / Halo Mas [Nama]. Saya Irsyad dari Geges SmartBarber, mahasiswa Tegal yang lagi bantu 3 barbershop lokal — Febrian di Mejasem, RR Studio, dan Stupid Culture — biar nggak kehilangan pelanggan pas kursi penuh. Biasanya kalau Sabtu sore ramai, pelanggan baru lihat kursi penuh terus langsung pergi, dan chat WA sering bentrok sama tamu yang sudah duduk. Pakai Geges, pelanggan bisa lihat antrean langsung dari HP dan booking, kasir tinggal input tamu datang di bawah 15 detik, dan uang tetap masuk langsung ke QRIS toko Mas tanpa potongan gateway. Untuk 3 bulan pertama gratis penuh dan saya sendiri yang bantu setting + pasang QR meja. Boleh saya tunjukkan demonya 3 menit di HP Mas?"*

### F. Matriks Jawaban untuk 5 Penolakan Umum Pemilik Toko
| Penolakan Pemilik Toko | Akar Kekhawatiran | Jawaban Ringkas Tanpa Memaksa |
|---|---|---|
| *"Ah ribet, pakai buku tulis saja sudah jalan."* | Takut kasir lambat saat ramai & malas belajar hal baru. | *"Betul Mas, buku memang cepat. Biar nggak ganggu, kita uji 1 minggu di jam ramai dulu, saya temani kasir langsung. Kalau terasa lebih lambat dari buku, silakan langsung dilepas."* |
| *"Pelanggan sini jarang mau download aplikasi."* | **Keberatan paling valid (86,3 MB).** | *"Nggak harus semua download dulu Mas. Yang paling sering kabur itu pelanggan jam ramai — kita taruh QR di kasir khusus untuk yang langganan & mau cek antrean dari rumah, sambil saya catat berapa banyak yang benar-benar mau pakai."* |
| *"Uang pelanggan masuk ke rekening siapa?"* | Takut uang tertahan atau ditipu aplikasi baru. | *"100% langsung ke QRIS rekening toko Mas sendiri. Geges nggak pegang dan nggak potong uang transaksi."* |
| *"Saya kan cukur sendiri, nggak ada kasir."* | Tidak punya tangan kosong saat pegang gunting. | *"Untuk toko 1 kapster memang nggak perlu pembagian kapster. Kita tes dulu apakah jadwal online bikin chat WA Mas lebih sepi, tanpa ribet pencatatan berlebih."* |
| *"Nanti kalau sudah ramai pasti disuruh bayar mahal."* | Trauma biaya SaaS Rp250rb–Rp300rb/bln. | *"Harga kita ikuti jumlah kursi aktif, jadi toko kecil nggak bayar sama dengan toko 6 kursi. Selama masa uji coba ini gratis penuh dan harga resmi baru kita kunci setelah Mas lihat sendiri hasilnya."* |

---

## 8. Rencana Eksperimen Validasi 30 Hari (`Lean Startup` / RAT)

Mengikuti prinsip **Build-Measure-Learn terbalik** dan **Validation Ladder** (target bukti minimal Level 4–5: bayar atau dipakai aktif rutin, bukan sekadar "katanya bagus"):

| # | Asumsi Paling Berisiko (*Leap of Faith*) | Uji Murah di 3 Mitra Tegal (Minggu 1–4) | Ambang Lulus (*Pass*) vs Gagal (*Fail*) | Keputusan Jika Gagal (*Pivot*) |
|---|---|---|---|---|
| **1** | **Friksi APK 86,3 MB (Growth):** Pelanggan Tegal mau mengunduh APK langsung demi cek antrean & booking. | Taruh standee QR download di meja kasir Febrian & RR Studio selama 14 hari; catat `Total Scan` vs `Install Selesai` vs `Booking Lunas`. | **Lulus:** `>= 25%` pengunjung yang ditawari mau install & selesai 1 booking. **Gagal:** `< 10%` setelah 50 penawaran nyata. | **Pivot Channel/Tech:** Prioritaskan halaman **Web Booking ringan** (QR -> browser -> booking tanpa install APK). |
| **2** | **Disiplin Input Kasir (Value/Retention):** Kasir Febrian (Irma) mau input semua tamu walk-in + verifikasi QRIS tanpa kembali ke buku tulis. | Observasi langsung 2 hari akhir pekan (Sabtu/Minggu); ukur rata-rata detik per tiket walk-in dan % transaksi harian yang tercatat. | **Lulus:** rata-rata `< 15 detik` dan `>= 80%` potong harian tercatat di minggu ke-2 tanpa diingatkan. **Gagal:** `< 50%` atau kasir balik ke buku. | **Pivot Product/Feature:** Pangkas langkah input menjadi 1-layar kilat & tambahkan **rekap komisi kapster harian** agar pemilik wajib memakainya. |
| **3** | **Kecocokan Solo Barber (Segment):** RR Studio & Stupid Culture (1 kapster tanpa kasir) tetap mampu memverifikasi pembayaran tanpa mengganggu potong rambut. | Uji nyata 10 pesanan daring di RR Studio/Stupid Culture selama 2 minggu; ukur waktu respons konfirmasi dan keluhan pemilik. | **Lulus:** pemilik nyaman & konfirmasi rata-rata `< 2 menit`. **Gagal:** sering terlewat/ditunda sampai tamu duduk. | **Pivot Segment:** Fokuskan fitur bayar-di-muka hanya untuk toko berkasir (`>= 3 kursi`), atau aktifkan mode **"Bayar di Toko / Webhook Otomatis Saja"** untuk solo barber. |
| **4** | **Denda Refund 10% (Trust):** Peringatan potongan 10% tidak menggagalkan niat pelanggan membayar QRIS di muka. | Pantau rasio `Masuk Layar Konfirmasi` vs `Lanjut ke QRIS` + tanyakan 10 pelanggan yang batal. | **Lulus:** konversi `>= 50%` & `< 2` dari 10 pelanggan menyebut potongan 10% sebagai alasan batal. **Gagal:** `>= 5` dari 10 menolak karena aturan 10%. | **Pivot Policy:** Terapkan **1x reschedule gratis** (alih-alih potongan langsung) untuk pembatalan >= 2 jam sebelumnya. |
| **5** | **Kesediaan Bayar (Monetization):** Minimal 2 dari 3 mitra bersedia lanjut membayar setelah masa gratis. | Jalankan wawancara Van Westendorp + uji komitmen langsung (**surat kesediaan/deposit simbolis bulan ke-4** — Level 4 Ladder). | **Lulus:** >= 2 mitra menyepakati harga realistis (mis. Rp50k–Rp100k/bln) dengan syarat jelas. **Gagal:** 0 dari 3 mau membayar walau Rp35rb/bln. | **Pivot Value Capture / Feature:** Identifikasi 1 fitur "wajib bayar" (biasanya komisi kapster/pengingat WA) atau ubah model (biaya kecil per booking terverifikasi). |

### 5 Pertanyaan Anti-Bias (Gaya *The Mom Test*) untuk Menggali Fakta Nyata
Hindari pertanyaan jebakan seperti *"Apakah Mas suka aplikasi ini?"* (orang Indonesia cenderung menjawab sopan "bagus"). Tanyakan **kejadian masa lalu yang nyata**:
1. *"Kemarin pas hari Sabtu ramai, kira-kira berapa orang yang datang lalu balik kanan karena kursi penuh?"*
2. *"Selama 1 minggu terakhir, pernah nggak terjadi bentrok chat WA dengan tamu yang sudah duduk? Ceritakan kejadian terakhirnya."*
3. *"Bagaimana cara Mas menghitung uang bagi hasil/komisi kapster setiap malam sekarang, dan pernah ada selisih nggak?"*
4. *"Mas pernah coba aplikasi kasir lain sebelumnya? Kenapa sekarang masih dipakai atau malah berhenti?"*
5. *"Dari 10 pelanggan yang biasanya booking lewat WA, berapa yang pernah bayar duluan sebelum datang?"*

---

## 9. Audit Kritis Menyeluruh (Struktur Evaluasi 6 Bagian) & Roadmap Prioritas

### Main concern
Tiga risiko bisnis terbesar yang dapat menggagalkan Geges SmartBarber di dunia nyata (di luar kualitas kode):
1. **Friksi unduh APK 86,3 MB** bagi pelanggan sekali lewat di Tegal `[High confidence — ukuran file APK rilis terukur 86,3 MB]`.
2. **Ketidaksesuaian produk dengan segmen solo barber** (2 dari 3 mitra pilot tidak punya kasir dan hanya punya 1 kapster aktif, sehingga Smart Dispatch tidak bekerja dan verifikasi QRIS manual berisiko macet) `[High confidence — data blueprint]`.
3. **Jalan buntu onboarding di APK Partner** yang menggagalkan calon mitra baru sebelum mengisi formulir KYC `[High confidence — terverifikasi di unified_auth_screen.dart:433]`.

### Weakest assumption
Mengasumsikan pemilik barbershop UMKM Tegal bersedia membayar flat **Rp99.000/bulan** dan pelanggan bersedia memasang APK 86,3 MB + membayar QRIS dengan aturan potong refund 10% sebelum ada bukti nyata penghematan waktu/tambahan omzet `[Medium confidence — perlu hasil eksperimen RAT 1, 4, dan 5]`.

### Strongest counterargument
Menambah Web Booking, Web Super Admin, dan sistem harga per-kursi yang rumit **hari ini** justru merusak jadwal sidang D4 TTG dan memecah fokus sebelum 3 mitra pilot benar-benar menghasilkan data empiris 30 hari. Arsitektur dua APK + Super Admin dalam APK Partner + Rp0 Supabase Free Tier yang sudah jadi sekarang cukup untuk membuktikan hipotesis inti di dunia nyata `[High confidence]`.

### What I should verify
1. Jumlah pasti barbershop modern di Kota/Kab. Tegal (target awal `50/100/150` masih asumsi). *This needs verification.*
2. Nilai `walk-in drop-off` riil di Febrian Barbershop (apakah benar 15–25% atau lebih kecil). *This needs verification.*
3. Rasio pelanggan yang mau mengunduh APK 86,3 MB saat ditawari lewat QR meja kasir. *This needs verification.*
4. Apakah **rekap komisi kapster otomatis** lebih mendorong retensi harian daripada estimasi antrean Fuzzy Sugeno. *This needs verification.*
5. Stabilitas `dompetku-webhook` di HP Android nyata selama jam sibuk tanpa tertahan *battery optimization*. *This needs verification.*

### Better version of the idea
1. Pisahkan strategi **Multi-Chair ICP (Febrian dkk., sumber pendapatan utama)** dari **Solo Barber (RR/Stupid Culture, mode ringan/gratis)**.
2. Ubah paket harga dari flat `Rp99.000/bln` menjadi **berbasis kapster/kursi aktif** (`Starter Rp0` -> `Pro Rp25.000/kapster/bln`) setelah diuji lewat wawancara Van Westendorp + komitmen Level 4.
3. Jadikan **standee QR fisik + B2B2C** sebagai kanal akuisisi utama (bukan iklan B2C).
4. Perbaiki satu jalur onboarding B2B yang buntu (`Daftar Jadi Mitra Geges` di login Partner) sekarang tanpa menurunkan keamanan RLS `authenticated`.

### Final recommendation (Urutan Prioritas Bisnis vs Teknis)

| Urutan | Aksi | Mengapa Sekarang / Nanti |
|---|---|---|
| **Sekarang (Wajib sebelum uji lapangan penuh)** | (1) Rapikan 5 akun uji `@geges.test` aman; (2) Tambah alur interaktif **"Gabung Jadi Mitra Geges"** di login Partner; (3) Siapkan kit standee QR cetak murah untuk 3 mitra pilot. | Menutup jalan buntu onboarding & membuka pintu uji coba nyata di HP dan 3 toko. |
| **Bulan 1–2 (Bersamaan dengan pengumpulan data skripsi)** | Jalankan 5 eksperimen RAT Bagian 8 + wawancara Van Westendorp & *Mom Test* ke Febrian, RR Studio, dan Stupid Culture. | Menghasilkan data bukti Level 4–5 (bukan tebakan) sekaligus data Bab 4 (`n >= 60`). |
| **Setelah Bukti Pilot Lulus (Pasca-Sidang / > 5 Toko)** | (1) Ubah pricing engine ke per-kapster aktif; (2) Tambah **rekap komisi kapster** + **reschedule 1x gratis**; (3) Buat **Web Booking ringan** (QR -> browser) jika RAT #1 gagal; (4) Buat **Web Super Admin `$0`** saat mitra > 5–10 toko. | Hanya membangun fitur mahal ketika data lapangan membuktikan kebutuhan dan pendapatan mendekati BEP Supabase Pro (6–7 toko berbayar). |
| **Jangan Dikerjakan Sekarang** | Payment gateway/escrow sendiri, AI chatbot, fitur stok ritel/pomade, ekspansi ke salon/spa, iklan berbayar B2C, atau aplikasi iOS native. | Menguras modal, waktu, dan fokus sebelum *Product-Market Fit* tercapai. |
