import { fetchDirectory } from "./api.js";
import { buildWhatsAppUrl, getConfig, isConfigured } from "./config.js";
import { clear, el, setNotice } from "./dom.js";
import { formatRupiah } from "./fuzzy-sugeno.js";
import { createQrSvgElement, downloadQrPng } from "./qr.js";

const chairsInput = document.getElementById("sim-chairs");
const chairsVal = document.getElementById("sim-chairs-val");
const priceInput = document.getElementById("sim-price");
const savedInput = document.getElementById("sim-saved-weekly");
const savedVal = document.getElementById("sim-saved-val");

const outGross = document.getElementById("sim-out-gross");
const outSub = document.getElementById("sim-out-sub");
const outRatio = document.getElementById("sim-out-ratio");
const outTier = document.getElementById("sim-out-tier");

const shopSelect = document.getElementById("qr-shop-select");
const qrNotice = document.getElementById("qr-gen-notice");
const qrPreview = document.getElementById("qr-preview-box");
const qrUrlText = document.getElementById("qr-url-preview");
const copyUrlBtn = document.getElementById("qr-copy-url-btn");
const downloadQrBtn = document.getElementById("qr-download-btn");
const partnerApkLink = document.getElementById("partner-apk-link");
const partnerWaLink = document.getElementById("partner-wa-link");
const waFooter = document.getElementById("footer-wa-link");

const cfg = getConfig();
if (partnerApkLink && cfg.partnerApkUrl) {
  partnerApkLink.setAttribute("href", cfg.partnerApkUrl);
  partnerApkLink.classList.remove("hidden");
}
const waDemoHref = buildWhatsAppUrl(
  "Halo Geges SmartBarber, saya pemilik barbershop dan ingin menjadwalkan demo sistem antrean.",
);
if (waDemoHref) {
  if (partnerWaLink) {
    partnerWaLink.setAttribute("href", waDemoHref);
    partnerWaLink.classList.remove("hidden");
  }
  if (waFooter) {
    waFooter.setAttribute("href", waDemoHref);
    waFooter.classList.remove("hidden");
  }
}

function updateSimulation() {
  const chairs = Math.max(1, Math.min(8, Number(chairsInput.value || 1)));
  const price = Math.max(15000, Number(priceInput.value || 35000));
  const savedWeekly = Math.max(1, Math.min(30, Number(savedInput.value || 5)));

  chairsVal.textContent = `${chairs} kapster`;
  savedVal.textContent = `${savedWeekly} tamu / minggu`;

  const monthlyGrossSaved = savedWeekly * 4.33 * price;
  const isStarter = chairs <= 1;
  const monthlySub = isStarter ? 0 : Math.max(50000, chairs * 25000);

  outGross.textContent = formatRupiah(monthlyGrossSaved);
  outSub.textContent = monthlySub === 0 ? "Rp0" : formatRupiah(monthlySub);
  outTier.textContent = isStarter ? "Starter (1 kapster)" : `Pro (${chairs} kapster)`;
  outRatio.textContent =
    monthlySub === 0 ? "Gratis" : `${(monthlyGrossSaved / monthlySub).toFixed(1)}x`;
}

function renderSelectedShopQr() {
  const slug = shopSelect.value;
  clear(qrPreview);
  if (!slug) {
    qrUrlText.textContent = "-";
    copyUrlBtn.disabled = true;
    downloadQrBtn.disabled = true;
    return;
  }
  const targetUrl = `${window.location.origin}/antrean/?toko=${encodeURIComponent(slug)}`;
  qrUrlText.textContent = targetUrl;
  qrPreview.appendChild(createQrSvgElement(targetUrl, { label: `QR Antrean ${slug}` }));
  const selectedLabel = shopSelect.options[shopSelect.selectedIndex]?.textContent || slug;
  qrPreview.appendChild(el("p", { className: "qr-caption", text: selectedLabel }));
  copyUrlBtn.disabled = false;
  downloadQrBtn.disabled = false;
}

async function loadPartnerShops() {
  if (!isConfigured()) {
    setNotice(
      qrNotice,
      "Hubungkan SUPABASE_URL dan SUPABASE_ANON_KEY untuk memuat daftar barbershop aktif secara otomatis.",
      "warn",
    );
    return;
  }
  try {
    const shops = await fetchDirectory();
    clear(shopSelect);
    if (shops.length === 0) {
      shopSelect.appendChild(el("option", { value: "", text: "Belum ada mitra aktif" }));
      renderSelectedShopQr();
      return;
    }
    for (const shop of shops) {
      shopSelect.appendChild(el("option", { value: shop.slug, text: shop.name }));
    }
    renderSelectedShopQr();
  } catch (err) {
    setNotice(qrNotice, err.message || "Gagal memuat mitra aktif.", "danger");
  }
}

chairsInput?.addEventListener("input", updateSimulation);
priceInput?.addEventListener("input", updateSimulation);
savedInput?.addEventListener("input", updateSimulation);
shopSelect?.addEventListener("change", renderSelectedShopQr);

copyUrlBtn?.addEventListener("click", async () => {
  const url = qrUrlText.textContent || "";
  if (!url || url === "-") return;
  try {
    await navigator.clipboard.writeText(url);
    setNotice(qrNotice, "Tautan QR meja disalin.", "success");
  } catch {
    setNotice(qrNotice, `Salin manual: ${url}`, "warn");
  }
});

downloadQrBtn?.addEventListener("click", () => {
  const url = qrUrlText.textContent || "";
  const slug = shopSelect.value || "geges";
  if (!url || url === "-") return;
  const ok = downloadQrPng(url, `qr-meja-${slug}.png`, { pixelSize: 960 });
  if (ok) {
    setNotice(qrNotice, "File PNG siap cetak untuk standee meja atau cermin.", "success");
  }
});

updateSimulation();
loadPartnerShops();
