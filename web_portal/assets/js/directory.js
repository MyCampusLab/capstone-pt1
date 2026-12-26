import { fetchDirectory, fetchShopSnapshot } from "./api.js";
import { buildWhatsAppUrl, isConfigured } from "./config.js";
import { clear, el, safeHttpsLink, setNotice } from "./dom.js";

const listEl = document.getElementById("directory-list");
const noticeEl = document.getElementById("directory-notice");
const refreshBtn = document.getElementById("refresh-directory-btn");
const updatedEl = document.getElementById("directory-updated");
const heroLiveSummaryEl = document.getElementById("hero-live-summary");
const waFooter = document.getElementById("footer-wa-link");

const deskTabsEl = document.getElementById("desk-shop-tabs");
const deskStatusBadgeEl = document.getElementById("desk-status-badge");
const deskStageEl = document.getElementById("desk-stage");
const deskWaitingEl = document.getElementById("desk-stat-waiting");
const deskReadyEl = document.getElementById("desk-stat-ready");
const deskChairsGridEl = document.getElementById("desk-chairs-grid");
const deskCtaLinkEl = document.getElementById("desk-cta-link");

const journeyShellEl = document.querySelector(".journey-shell");
const journeyStepBtns = [...document.querySelectorAll(".journey-step-btn")];
const journeyStageEl = document.getElementById("journey-stage");
const journeyArtEl = document.getElementById("journey-art");
const journeyBadgeEl = document.getElementById("journey-badge");
const journeyCaptionEl = document.getElementById("journey-caption");

const modeSwitchEl = document.getElementById("mode-switch");
const modeTabCustomer = document.getElementById("mode-tab-customer");
const modeTabPartner = document.getElementById("mode-tab-partner");
const ecosystemShellEl = document.getElementById("ecosystem-shell");
const modePanelCustomer = document.getElementById("mode-panel-customer");
const modePanelPartner = document.getElementById("mode-panel-partner");

const prefersReducedMotion =
  typeof window.matchMedia === "function" &&
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

const snapshotCache = new Map();
let loadedShops = [];
let activeShopIndex = 0;
let activeRequestToken = 0;

if (waFooter) {
  const href = buildWhatsAppUrl("Halo Geges SmartBarber, saya ingin bertanya tentang aplikasi antrean.");
  if (href) {
    waFooter.setAttribute("href", href);
    waFooter.classList.remove("hidden");
  }
}

function initScrollReveals() {
  const targets = [...document.querySelectorAll("[data-reveal]")];
  if (targets.length === 0) return;

  document.documentElement.classList.add("js-motion");

  if (prefersReducedMotion || typeof IntersectionObserver !== "function") {
    for (const node of targets) node.classList.add("is-visible");
    return;
  }

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) {
          entry.target.classList.add("is-visible");
          observer.unobserve(entry.target);
        }
      }
    },
    { threshold: 0.12, rootMargin: "0px 0px -24px 0px" },
  );

  for (const node of targets) observer.observe(node);

  window.setTimeout(() => {
    const vh = window.innerHeight || 800;
    for (const node of targets) {
      if (node.classList.contains("is-visible")) continue;
      const rect = node.getBoundingClientRect();
      if (rect.top < vh + 80) {
        node.classList.add("is-visible");
        observer.unobserve(node);
      }
    }
  }, 900);
}

function shortShopName(rawName) {
  const name = String(rawName || "").trim();
  const lower = name.toLowerCase();
  if (lower.includes("febrian")) return "Febrian";
  if (lower.includes("rr barber")) return "RR Studio";
  if (lower.includes("stupid culture")) return "S. Culture";
  const words = name.split(/\s+/).filter(Boolean).slice(0, 2).join(" ");
  return words.length > 14 ? `${words.slice(0, 13).trim()}` : words || "Toko";
}

function shortAddress(rawAddress) {
  const clean = String(rawAddress || "Tegal").trim();
  const segments = clean.split(",").map((s) => s.trim()).filter(Boolean);
  const street = segments.find((s) => /^jl\.?\s/i.test(s));
  return street || segments[0] || clean;
}

function formatHours(openTime, closeTime) {
  const open = String(openTime || "09:00").slice(0, 5).replace(":", ".");
  const close = String(closeTime || "21:00").slice(0, 5).replace(":", ".");
  return `${open}–${close} WIB`;
}

function formatBreakReason(reason) {
  switch (String(reason || "").trim().toLowerCase()) {
    case "shalat":
      return "Shalat";
    case "makan":
      return "Makan";
    case "istirahat":
      return "Istirahat";
    case "urusan_toko":
      return "Urusan Toko";
    default:
      return "";
  }
}

function triggerStageRefresh(node, className) {
  if (!node || prefersReducedMotion) return;
  node.classList.remove(className);
  void node.offsetWidth;
  node.classList.add(className);
  window.setTimeout(() => node.classList.remove(className), 320);
}

function renderDeskPlaceholder(message) {
  if (!deskChairsGridEl) return;
  clear(deskChairsGridEl);
  deskChairsGridEl.appendChild(
    el("div", { className: "desk-chair-tile desk-chair-empty" }, [
      el("span", { className: "desk-chair-status-text", text: message }),
    ]),
  );
}

function renderChairTiles(snapshot, shopIsOpen) {
  if (!deskChairsGridEl) return;
  clear(deskChairsGridEl);

  const barbers = Array.isArray(snapshot?.barbers) ? snapshot.barbers : [];
  if (barbers.length === 0) {
    renderDeskPlaceholder("Jadwal lengkap tersedia di halaman toko");
    return;
  }

  for (const barber of barbers.slice(0, 4)) {
    const breakLabel = formatBreakReason(barber.break_reason);
    const onDuty = barber.is_on_duty === true && shopIsOpen;
    const queueCount = Number(barber.active_queue_count || 0);

    let stateClass = "chair-ready";
    let statusText = "Siap";
    if (!shopIsOpen) {
      stateClass = "chair-off";
      statusText = "Tutup";
    } else if (barber.is_on_duty === false) {
      stateClass = breakLabel ? "chair-break" : "chair-off";
      statusText = breakLabel ? `Jeda · ${breakLabel}` : "Libur";
    }

    const queueLabel = onDuty ? (queueCount > 0 ? `${queueCount} antre` : "Kosong") : "—";
    const chairLabel = barber.chair_number ? `K${barber.chair_number}` : "K-";

    deskChairsGridEl.appendChild(
      el("div", { className: `desk-chair-tile ${stateClass}` }, [
        el("div", { className: "desk-chair-top" }, [
          el("span", { className: "desk-chair-code mono", text: chairLabel }),
          el("span", { className: "desk-chair-queue mono", text: queueLabel }),
        ]),
        el("div", { className: "desk-chair-name", text: barber.name || "Kapster" }),
        el("div", { className: "desk-chair-status" }, [
          el("span", { className: "status-dot", "aria-hidden": "true" }),
          el("span", { className: "desk-chair-status-text", text: statusText }),
        ]),
      ]),
    );
  }
}

async function selectDeskShop(index) {
  const shop = loadedShops[index];
  if (!shop || !deskTabsEl) return;

  activeShopIndex = index;
  deskTabsEl.dataset.active = String(index);

  const tabBtns = [...deskTabsEl.querySelectorAll('[role="tab"]')];
  for (let i = 0; i < tabBtns.length; i += 1) {
    tabBtns[i].setAttribute("aria-selected", i === index ? "true" : "false");
    tabBtns[i].setAttribute("tabindex", i === index ? "0" : "-1");
  }

  const isOpen = shop.is_open === true;
  if (deskStatusBadgeEl) {
    deskStatusBadgeEl.className = isOpen ? "badge badge-open" : "badge badge-closed";
    deskStatusBadgeEl.textContent = isOpen
      ? `Buka · ${formatHours(shop.open_time, shop.close_time)}`
      : "Tutup";
  }

  if (deskWaitingEl) deskWaitingEl.textContent = String(Number(shop.waiting_today || 0));
  if (deskReadyEl) deskReadyEl.textContent = String(Number(shop.active_barbers_on_duty || 0));

  const labelName = shortShopName(shop.name);
  if (deskCtaLinkEl) {
    deskCtaLinkEl.setAttribute("href", `/antrean/?toko=${encodeURIComponent(shop.slug)}`);
    deskCtaLinkEl.textContent = `Ambil Antrean di ${labelName}`;
  }

  triggerStageRefresh(deskStageEl, "is-switching");

  if (snapshotCache.has(shop.slug)) {
    const snap = snapshotCache.get(shop.slug);
    if (snap?.summary) {
      if (deskWaitingEl) deskWaitingEl.textContent = String(Number(snap.summary.total_waiting_count ?? shop.waiting_today ?? 0));
      if (deskReadyEl) deskReadyEl.textContent = String(Number(snap.summary.active_barbers_on_duty ?? shop.active_barbers_on_duty ?? 0));
    }
    renderChairTiles(snap, isOpen);
    return;
  }

  renderDeskPlaceholder("Memuat kursi kapster...");
  const reqToken = ++activeRequestToken;
  try {
    const snap = await fetchShopSnapshot(shop.slug);
    snapshotCache.set(shop.slug, snap);
    if (reqToken !== activeRequestToken) return;
    if (snap?.summary) {
      if (deskWaitingEl) deskWaitingEl.textContent = String(Number(snap.summary.total_waiting_count ?? shop.waiting_today ?? 0));
      if (deskReadyEl) deskReadyEl.textContent = String(Number(snap.summary.active_barbers_on_duty ?? shop.active_barbers_on_duty ?? 0));
    }
    renderChairTiles(snap, isOpen);
  } catch {
    if (reqToken !== activeRequestToken) return;
    renderDeskPlaceholder("Buka halaman toko untuk lihat daftar kapster");
  }
}

function renderDeskTabs(shops) {
  if (!deskTabsEl) return;
  const visible = shops.slice(0, 4);
  loadedShops = visible;

  const existingTabs = deskTabsEl.querySelectorAll('[role="tab"]');
  for (const node of existingTabs) node.remove();

  deskTabsEl.dataset.count = String(Math.max(1, visible.length));

  if (visible.length === 0) {
    deskTabsEl.classList.add("hidden");
    renderDeskPlaceholder("Belum ada toko aktif");
    return;
  }

  deskTabsEl.classList.remove("hidden");
  visible.forEach((shop, idx) => {
    const btn = el("button", {
      type: "button",
      className: "segmented-tab",
      role: "tab",
      id: `desk-tab-${idx}`,
      "aria-selected": idx === 0 ? "true" : "false",
      "aria-controls": "desk-stage",
      tabindex: idx === 0 ? "0" : "-1",
      text: shortShopName(shop.name),
      onClick: () => selectDeskShop(idx),
    });
    btn.addEventListener("keydown", (event) => {
      if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
      event.preventDefault();
      const dir = event.key === "ArrowRight" ? 1 : -1;
      const next = (idx + dir + visible.length) % visible.length;
      const nextBtn = deskTabsEl.querySelector(`#desk-tab-${next}`);
      selectDeskShop(next);
      nextBtn?.focus();
    });
    deskTabsEl.appendChild(btn);
  });

  const targetIdx = Math.min(activeShopIndex, visible.length - 1);
  selectDeskShop(targetIdx);
}

function renderShopCard(shop) {
  const open = shop.is_open === true;
  const statusBadge = el("span", {
    className: open ? "badge badge-open" : "badge badge-closed",
    text: open ? "Buka" : "Tutup",
  });

  const mapsUrl = safeHttpsLink(shop.google_maps_url);
  const igHandle = String(shop.instagram_handle || "").replace(/^@+/, "").trim();
  const igUrl =
    igHandle && /^[a-z0-9._]{1,30}$/i.test(igHandle)
      ? `https://instagram.com/${encodeURIComponent(igHandle)}`
      : "";

  const sublinks = [];
  if (mapsUrl) {
    sublinks.push(el("a", { href: mapsUrl, target: "_blank", rel: "noopener noreferrer", text: "Maps" }));
  }
  if (igUrl) {
    sublinks.push(el("a", { href: igUrl, target: "_blank", rel: "noopener noreferrer", text: `@${igHandle}` }));
  }

  return el("article", { className: "shop-bento-card" }, [
    el("div", { className: "shop-bento-top" }, [
      el("h3", { className: "shop-bento-name" }, [
        el("a", {
          href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
          text: shop.name,
        }),
      ]),
      statusBadge,
    ]),
    el("p", {
      className: "shop-bento-meta",
      text: `${shortAddress(shop.address)} · ${formatHours(shop.open_time, shop.close_time)}`,
    }),
    el("div", { className: "shop-bento-metrics" }, [
      el("div", { className: "metric-pair" }, [
        el("span", { className: "metric-value", text: String(Number(shop.waiting_today || 0)) }),
        el("span", { className: "metric-label", text: "Menunggu" }),
      ]),
      el("div", { className: "metric-pair" }, [
        el("span", { className: "metric-value", text: String(Number(shop.active_barbers_on_duty || 0)) }),
        el("span", { className: "metric-label", text: "Kapster siap" }),
      ]),
    ]),
    el("div", { className: "shop-bento-foot" }, [
      el("a", {
        className: open ? "btn btn-primary btn-block" : "btn btn-secondary btn-block",
        href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
        text: open ? "Cek Antrean" : "Lihat Layanan",
      }),
      sublinks.length > 0 ? el("div", { className: "shop-bento-links" }, sublinks) : null,
    ]),
  ]);
}

function updateHeroLiveSummary(shops) {
  if (!heroLiveSummaryEl) return;
  if (!Array.isArray(shops) || shops.length === 0) {
    heroLiveSummaryEl.textContent = "Belum ada barbershop mitra buka";
    return;
  }
  const openShops = shops.filter((s) => s.is_open === true).length;
  const activeBarbers = shops.reduce((sum, s) => sum + Number(s.active_barbers_on_duty || 0), 0);
  if (openShops === 0) {
    heroLiveSummaryEl.textContent = "Semua toko tutup sementara";
    return;
  }
  heroLiveSummaryEl.textContent = `${openShops} toko buka · ${activeBarbers} kapster siap`;
}

async function loadDirectory() {
  if (!isConfigured()) {
    clear(listEl);
    if (heroLiveSummaryEl) {
      heroLiveSummaryEl.textContent = "Mode pratinjau tanpa server";
    }
    if (deskStatusBadgeEl) {
      deskStatusBadgeEl.className = "badge badge-warn";
      deskStatusBadgeEl.textContent = "Offline";
    }
    renderDeskPlaceholder("Hubungkan Supabase untuk menampilkan kursi live");
    setNotice(
      noticeEl,
      "Portal belum terhubung ke server Supabase. Isi SUPABASE_URL dan SUPABASE_ANON_KEY pada environment build.",
      "warn",
    );
    return;
  }

  if (refreshBtn) refreshBtn.disabled = true;
  setNotice(noticeEl, "");
  snapshotCache.clear();

  try {
    const shops = await fetchDirectory();
    clear(listEl);
    updateHeroLiveSummary(shops);
    renderDeskTabs(shops);

    if (shops.length === 0) {
      setNotice(noticeEl, "Belum ada barbershop mitra aktif yang ditampilkan saat ini.");
      return;
    }

    for (const shop of shops) {
      listEl.appendChild(renderShopCard(shop));
    }

    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    if (updatedEl) updatedEl.textContent = `Diperbarui ${hh}.${mm} WIB`;
  } catch (err) {
    clear(listEl);
    if (heroLiveSummaryEl) {
      heroLiveSummaryEl.textContent = "Cek daftar toko di bawah";
    }
    if (deskStatusBadgeEl) {
      deskStatusBadgeEl.className = "badge badge-closed";
      deskStatusBadgeEl.textContent = "Gagal muat";
    }
    renderDeskPlaceholder("Gagal memuat pratinjau kursi. Tekan Segarkan.");
    setNotice(noticeEl, err.message || "Gagal memuat daftar barbershop.", "danger");
  } finally {
    if (refreshBtn) refreshBtn.disabled = false;
  }
}

function initJourney() {
  if (journeyStepBtns.length === 0 || !journeyStageEl) return;

  const steps = [
    {
      img: "/assets/visuals/onboarding_3d_customer_2.webp",
      alt: "Ilustrasi 3D tiga kursi barbershop aktif",
      badge: "Tanpa install aplikasi",
      caption: "Klik link bio IG atau scan QR di meja barbershop.",
    },
    {
      img: "/assets/visuals/onboarding_3d_customer_1.webp",
      alt: "Ilustrasi 3D stopwatch estimasi giliran cukur",
      badge: "Estimasi jam duduk",
      caption: "Pilih layanan dan kapster, lihat perkiraan waktu mulai.",
    },
    {
      img: "/assets/visuals/onboarding_3d_customer_3.webp",
      alt: "Ilustrasi 3D tiket antrean dan kode QR",
      badge: "Tiket tersimpan di HP",
      caption: "Masuk sebentar saat pesan, lalu tunjukkan QR ke kasir.",
    },
  ];

  let currentStep = 0;
  let cycleTimer = null;

  function stopAutoCycle() {
    if (cycleTimer) {
      window.clearInterval(cycleTimer);
      cycleTimer = null;
    }
  }

  function applyStep(idx) {
    const item = steps[idx];
    if (!item) return;
    currentStep = idx;
    journeyStepBtns.forEach((btn, i) => {
      const active = i === idx;
      btn.setAttribute("aria-selected", active ? "true" : "false");
      btn.setAttribute("tabindex", active ? "0" : "-1");
    });
    journeyStageEl.setAttribute("aria-labelledby", `journey-tab-${idx}`);
    if (journeyArtEl) {
      journeyArtEl.setAttribute("src", item.img);
      journeyArtEl.setAttribute("alt", item.alt);
    }
    if (journeyBadgeEl) journeyBadgeEl.textContent = item.badge;
    if (journeyCaptionEl) journeyCaptionEl.textContent = item.caption;
    triggerStageRefresh(journeyStageEl, "is-swapping");
  }

  journeyStepBtns.forEach((btn, idx) => {
    btn.addEventListener("click", () => {
      stopAutoCycle();
      applyStep(idx);
    });
    btn.addEventListener("keydown", (event) => {
      if (event.key !== "ArrowDown" && event.key !== "ArrowUp" && event.key !== "ArrowRight" && event.key !== "ArrowLeft") {
        return;
      }
      event.preventDefault();
      stopAutoCycle();
      const dir = event.key === "ArrowDown" || event.key === "ArrowRight" ? 1 : -1;
      const next = (idx + dir + steps.length) % steps.length;
      applyStep(next);
      journeyStepBtns[next]?.focus();
    });
  });

  if (journeyShellEl) {
    journeyShellEl.addEventListener("pointerenter", stopAutoCycle, { once: true });
    journeyShellEl.addEventListener("focusin", stopAutoCycle, { once: true });
  }

  if (!prefersReducedMotion) {
    cycleTimer = window.setInterval(() => {
      applyStep((currentStep + 1) % steps.length);
    }, 5500);
  }
}

function initEcosystemSwitch() {
  if (!modeSwitchEl || !modeTabCustomer || !modeTabPartner || !ecosystemShellEl || !modePanelCustomer || !modePanelPartner) {
    return;
  }

  function setMode(mode) {
    const isPartner = mode === "partner";
    modeSwitchEl.dataset.active = isPartner ? "1" : "0";
    ecosystemShellEl.dataset.mode = isPartner ? "partner" : "customer";

    modeTabCustomer.setAttribute("aria-selected", isPartner ? "false" : "true");
    modeTabCustomer.setAttribute("tabindex", isPartner ? "-1" : "0");
    modeTabPartner.setAttribute("aria-selected", isPartner ? "true" : "false");
    modeTabPartner.setAttribute("tabindex", isPartner ? "0" : "-1");

    if (isPartner) {
      modePanelCustomer.hidden = true;
      modePanelCustomer.classList.remove("is-active");
      modePanelPartner.hidden = false;
      triggerStageRefresh(modePanelPartner, "is-entering");
      modePanelPartner.classList.add("is-active");
    } else {
      modePanelPartner.hidden = true;
      modePanelPartner.classList.remove("is-active");
      modePanelCustomer.hidden = false;
      triggerStageRefresh(modePanelCustomer, "is-entering");
      modePanelCustomer.classList.add("is-active");
    }
  }

  modeTabCustomer.addEventListener("click", () => setMode("customer"));
  modeTabPartner.addEventListener("click", () => setMode("partner"));

  [modeTabCustomer, modeTabPartner].forEach((tab, idx) => {
    tab.addEventListener("keydown", (event) => {
      if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
      event.preventDefault();
      const next = idx === 0 ? "partner" : "customer";
      setMode(next);
      (next === "partner" ? modeTabPartner : modeTabCustomer).focus();
    });
  });
}

initScrollReveals();
initJourney();
initEcosystemSwitch();
refreshBtn?.addEventListener("click", loadDirectory);
loadDirectory();
