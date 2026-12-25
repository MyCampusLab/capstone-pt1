import { fetchDirectory } from "./api.js";
import { buildWhatsAppUrl, isConfigured } from "./config.js";
import { clear, el, safeHttpsLink, setNotice } from "./dom.js";
import { formatRupiah } from "./fuzzy-sugeno.js";

const listEl = document.getElementById("directory-list");
const noticeEl = document.getElementById("directory-notice");
const refreshBtn = document.getElementById("refresh-directory-btn");
const updatedEl = document.getElementById("directory-updated");
const heroLiveSummaryEl = document.getElementById("hero-live-summary");
const waFooter = document.getElementById("footer-wa-link");

if (waFooter) {
  const href = buildWhatsAppUrl("Halo Geges SmartBarber, saya ingin bertanya tentang aplikasi antrean.");
  if (href) {
    waFooter.setAttribute("href", href);
    waFooter.classList.remove("hidden");
  }
}

function renderShopRow(shop) {
  const open = shop.is_open === true;
  const statusBadge = el("span", {
    className: open ? "badge badge-open" : "badge badge-closed",
    text: open ? "Buka" : "Tutup",
  });

  const mapsUrl = safeHttpsLink(shop.google_maps_url);
  const igHandle = String(shop.instagram_handle || "").replace(/^@+/, "").trim();
  const igUrl = igHandle && /^[a-z0-9._]{1,30}$/i.test(igHandle)
    ? `https://instagram.com/${encodeURIComponent(igHandle)}`
    : "";

  const sublinks = [];
  if (mapsUrl) {
    sublinks.push(el("a", { href: mapsUrl, target: "_blank", rel: "noopener noreferrer", text: "Google Maps" }));
  }
  if (igUrl) {
    sublinks.push(el("a", { href: igUrl, target: "_blank", rel: "noopener noreferrer", text: `@${igHandle}` }));
  }

  return el("article", { className: "ledger-row" }, [
    el("div", { className: "ledger-row-main" }, [
      el("div", { className: "shop-title-row" }, [
        el("h2", { className: "shop-name" }, [
          el("a", {
            href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
            text: shop.name,
          }),
        ]),
        statusBadge,
      ]),
      el("p", {
        className: "shop-address",
        text: `${shop.address || "Tegal"} | Jam buka ${shop.open_time || "09:00"}–${shop.close_time || "21:00"} WIB`,
      }),
      el("div", { className: "shop-metrics" }, [
        el("div", { className: "metric-pair" }, [
          el("span", { className: "metric-label", text: "Antrean menunggu" }),
          el("span", { className: "metric-value", text: String(Number(shop.waiting_today || 0)) }),
        ]),
        el("div", { className: "metric-pair" }, [
          el("span", { className: "metric-label", text: "Sedang dilayani" }),
          el("span", { className: "metric-value", text: String(Number(shop.in_service_today || 0)) }),
        ]),
        el("div", { className: "metric-pair" }, [
          el("span", { className: "metric-label", text: "Kapster bertugas" }),
          el("span", { className: "metric-value", text: String(Number(shop.active_barbers_on_duty || 0)) }),
        ]),
        el("div", { className: "metric-pair" }, [
          el("span", { className: "metric-label", text: "Mulai dari" }),
          el("span", { className: "metric-value", text: formatRupiah(shop.min_price || 0) }),
        ]),
      ]),
    ]),
    el("div", { className: "ledger-row-actions" }, [
      el("a", {
        className: open ? "btn btn-primary" : "btn btn-secondary",
        href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
        text: open ? "Cek antrean & booking" : "Lihat layanan",
      }),
      sublinks.length > 0 ? el("div", { className: "ledger-sublinks" }, sublinks) : null,
    ]),
  ]);
}

function updateHeroLiveSummary(shops) {
  if (!heroLiveSummaryEl) return;
  if (!Array.isArray(shops) || shops.length === 0) {
    heroLiveSummaryEl.textContent = "Belum ada barbershop mitra yang buka saat ini.";
    return;
  }
  const openShops = shops.filter((s) => s.is_open === true).length;
  const activeBarbers = shops.reduce((sum, s) => sum + Number(s.active_barbers_on_duty || 0), 0);
  if (openShops === 0) {
    heroLiveSummaryEl.textContent = "Semua toko sedang tutup sementara. Lihat jadwal buka di bawah.";
    return;
  }
  heroLiveSummaryEl.textContent = `${openShops} barbershop buka, ${activeBarbers} kapster bertugas sekarang`;
}

async function loadDirectory() {
  if (!isConfigured()) {
    clear(listEl);
    if (heroLiveSummaryEl) {
      heroLiveSummaryEl.textContent = "Hubungkan konfigurasi Supabase untuk menampilkan antrean live.";
    }
    setNotice(
      noticeEl,
      "Portal belum terhubung ke server Supabase. Isi SUPABASE_URL dan SUPABASE_ANON_KEY pada environment build.",
      "warn",
    );
    return;
  }

  refreshBtn.disabled = true;
  setNotice(noticeEl, "");
  try {
    const shops = await fetchDirectory();
    clear(listEl);
    updateHeroLiveSummary(shops);
    if (shops.length === 0) {
      setNotice(noticeEl, "Belum ada barbershop mitra aktif yang ditampilkan saat ini.");
      return;
    }
    for (const shop of shops) {
      listEl.appendChild(renderShopRow(shop));
    }
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    updatedEl.textContent = `Diperbarui ${hh}.${mm} WIB`;
  } catch (err) {
    clear(listEl);
    if (heroLiveSummaryEl) {
      heroLiveSummaryEl.textContent = "Lihat status buka tiap toko di bawah.";
    }
    setNotice(noticeEl, err.message || "Gagal memuat daftar barbershop.", "danger");
  } finally {
    refreshBtn.disabled = false;
  }
}

refreshBtn?.addEventListener("click", loadDirectory);
loadDirectory();
