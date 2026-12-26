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

const stageSliderEl = document.getElementById("stage-slider");
const stageStopBtns = [...document.querySelectorAll(".stage-stop-btn")];
const stageClauseEl = document.getElementById("stage-clause");
const stageCaptionEl = document.getElementById("stage-caption");
const stageArtEl = document.getElementById("stage-art");
const stageUiPreviewEl = document.getElementById("stage-ui-preview");

const demoCashierRowEl = document.getElementById("demo-cashier-row");
const demoCashierStatusEl = document.getElementById("demo-cashier-status");
const demoSettleBtnEl = document.getElementById("demo-settle-btn");

const faqBtns = [...document.querySelectorAll(".faq-q-btn")];
const faqBigAnswerEl = document.getElementById("faq-active-answer");
const faqInlineAnswers = [...document.querySelectorAll(".faq-mobile-answer")];

const quickLaunchForm = document.getElementById("quick-launch-form");
const quickShopSelect = document.getElementById("quick-shop-select");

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

function twoDigit(num) {
  return num < 10 ? `0${num}` : String(num);
}

function shortShopName(rawName) {
  const name = String(rawName || "").trim();
  const lower = name.toLowerCase();
  if (lower.includes("febrian")) return "Febrian";
  if (lower.includes("rr barber")) return "RR Studio";
  if (lower.includes("stupid culture")) return "S. Culture";
  const words = name.split(/\s+/).filter(Boolean).slice(0, 2).join(" ");
  return words.length > 14 ? words.slice(0, 13).trim() : words || "Toko";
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
  return `${open}-${close} WIB`;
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
  window.setTimeout(() => node.classList.remove(className), 280);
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
      statusText = breakLabel ? `Jeda: ${breakLabel}` : "Libur";
    }

    const queueLabel = onDuty ? (queueCount > 0 ? `${queueCount} antre` : "Kosong") : "-";
    const chairLabel = barber.chair_number ? `Kursi ${barber.chair_number}` : "Kursi";

    deskChairsGridEl.appendChild(
      el("div", { className: `desk-chair-tile ${stateClass}` }, [
        el("div", { className: "desk-chair-top" }, [
          el("span", { className: "desk-chair-code tabular", text: chairLabel }),
          el("span", { className: "desk-chair-queue tabular", text: queueLabel }),
        ]),
        el("div", { className: "desk-chair-name", text: barber.name || "Kapster" }),
        el("div", { className: "desk-chair-status-text", text: statusText }),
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
      ? `Buka ${formatHours(shop.open_time, shop.close_time)}`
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

  selectDeskShop(Math.min(activeShopIndex, visible.length - 1));
}

function renderAgendaRow(shop) {
  const open = shop.is_open === true;
  const mapsUrl = safeHttpsLink(shop.google_maps_url);
  const igHandle = String(shop.instagram_handle || "").replace(/^@+/, "").trim();
  const igUrl =
    igHandle && /^[a-z0-9._]{1,30}$/i.test(igHandle)
      ? `https://instagram.com/${encodeURIComponent(igHandle)}`
      : "";

  const links = [];
  if (mapsUrl) {
    links.push(el("a", { href: mapsUrl, target: "_blank", rel: "noopener noreferrer", text: "Maps" }));
  }
  if (igUrl) {
    links.push(el("a", { href: igUrl, target: "_blank", rel: "noopener noreferrer", text: `@${igHandle}` }));
  }

  return el("article", { className: "agenda-band", dataset: { move: "band" } }, [
    el("div", { className: "agenda-hours tabular", text: formatHours(shop.open_time, shop.close_time) }),
    el("div", { className: "agenda-main" }, [
      el("h3", { className: "agenda-name" }, [
        el("a", {
          href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
          text: shop.name,
        }),
      ]),
      el("p", {
        className: "agenda-address",
        text: `${shortAddress(shop.address)} ${open ? "sedang buka" : "sedang tutup"}`,
      }),
    ]),
    el("div", { className: "agenda-figures tabular" }, [
      el("span", { text: `${Number(shop.waiting_today || 0)} menunggu` }),
      el("span", { text: `${Number(shop.active_barbers_on_duty || 0)} kapster siap` }),
    ]),
    el("div", { className: "agenda-action" }, [
      el("a", {
        className: open ? "btn btn-primary btn-sm" : "btn btn-secondary btn-sm",
        href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
        text: open ? "Cek Antrean" : "Lihat Layanan",
      }),
      links.length > 0 ? el("div", { className: "agenda-links" }, links) : null,
    ]),
  ]);
}

function populateQuickLaunch(shops) {
  if (!quickShopSelect) return;
  clear(quickShopSelect);
  if (!Array.isArray(shops) || shops.length === 0) {
    quickShopSelect.appendChild(el("option", { value: "", text: "Belum ada toko aktif" }));
    return;
  }
  for (const shop of shops) {
    quickShopSelect.appendChild(el("option", { value: shop.slug, text: shop.name }));
  }
}

function updateHeroLiveSummary(shops) {
  if (!heroLiveSummaryEl) return;
  if (!Array.isArray(shops) || shops.length === 0) {
    heroLiveSummaryEl.textContent = "Belum ada barbershop mitra buka";
    return;
  }
  const openShops = shops.filter((s) => s.is_open === true).length;
  const activeBarbers = shops.reduce((sum, s) => sum + Number(s.active_barbers_on_duty || 0), 0);
  heroLiveSummaryEl.textContent =
    openShops === 0
      ? "Semua toko tutup sementara"
      : `${openShops} toko buka, ${activeBarbers} kapster siap`;
}

async function loadDirectory() {
  if (!isConfigured()) {
    clear(listEl);
    if (heroLiveSummaryEl) heroLiveSummaryEl.textContent = "Mode pratinjau tanpa server";
    if (deskStatusBadgeEl) {
      deskStatusBadgeEl.className = "badge badge-warn";
      deskStatusBadgeEl.textContent = "Offline";
    }
    renderDeskPlaceholder("Hubungkan Supabase untuk menampilkan kursi live");
    populateQuickLaunch([]);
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
    populateQuickLaunch(shops);

    if (shops.length === 0) {
      setNotice(noticeEl, "Belum ada barbershop mitra aktif yang ditampilkan saat ini.");
      return;
    }

    for (const shop of shops) {
      listEl.appendChild(renderAgendaRow(shop));
    }
    initChoreographedMotion();

    const now = new Date();
    if (updatedEl) {
      updatedEl.textContent = `Diperbarui ${twoDigit(now.getHours())}.${twoDigit(now.getMinutes())} WIB`;
    }
  } catch (err) {
    clear(listEl);
    if (heroLiveSummaryEl) heroLiveSummaryEl.textContent = "Cek daftar toko di bawah";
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

function initStageSlider() {
  if (!stageSliderEl || !stageClauseEl || !stageCaptionEl || !stageArtEl || !stageUiPreviewEl) return;

  const stages = [
    {
      clause: "Scan QR di meja",
      caption: "Klik link bio IG atau scan QR tanpa install aplikasi.",
      img: "/assets/visuals/onboarding_3d_customer_2.webp",
      alt: "Ilustrasi 3D tiga kursi barbershop aktif",
      uiLabel: "Tautan langsung",
      uiValue: "geges-smartbarber.pages.dev/antrean",
    },
    {
      clause: "Pilih layanan dan kapster",
      caption: "Perkiraan jam duduk dan tarif terlihat jelas sebelum pesan.",
      img: "/assets/visuals/onboarding_3d_customer_1.webp",
      alt: "Ilustrasi 3D stopwatch estimasi giliran cukur",
      uiLabel: "Estimasi giliran",
      uiValue: "Cut Only, 20 mnt, Rp40.000",
    },
    {
      clause: "Simpan QR dan check-in",
      caption: "Masuk sebentar saat jadi pesan, lalu tunjukkan QR ke kasir.",
      img: "/assets/visuals/onboarding_3d_customer_3.webp",
      alt: "Ilustrasi 3D tiket antrean dan kode QR",
      uiLabel: "Tiket tersimpan",
      uiValue: "Tiket S-01, Siap Check-In",
    },
  ];

  function applyStage(idx) {
    const safeIdx = Math.max(0, Math.min(stages.length - 1, Number(idx) || 0));
    const item = stages[safeIdx];
    stageSliderEl.value = String(safeIdx);
    stageClauseEl.textContent = item.clause;
    stageCaptionEl.textContent = item.caption;
    stageArtEl.setAttribute("src", item.img);
    stageArtEl.setAttribute("alt", item.alt);

    clear(stageUiPreviewEl);
    stageUiPreviewEl.appendChild(el("span", { className: "stage-ui-label", text: item.uiLabel }));
    stageUiPreviewEl.appendChild(el("span", { className: "stage-ui-value tabular", text: item.uiValue }));

    stageStopBtns.forEach((btn, i) => {
      btn.setAttribute("aria-pressed", i === safeIdx ? "true" : "false");
    });

    triggerStageRefresh(stageArtEl, "is-switching");
  }

  stageSliderEl.addEventListener("input", () => applyStage(stageSliderEl.value));
  stageStopBtns.forEach((btn, idx) => {
    btn.addEventListener("click", () => applyStage(idx));
  });
}

function initDemoCashierRow() {
  if (!demoCashierRowEl || !demoCashierStatusEl || !demoSettleBtnEl) return;

  demoSettleBtnEl.addEventListener("click", () => {
    const settled = demoCashierRowEl.dataset.settled === "true";
    if (!settled) {
      demoCashierRowEl.dataset.settled = "true";
      demoCashierStatusEl.textContent = "Lunas via QRIS Rp45.000 (0% potongan)";
      demoSettleBtnEl.textContent = "Ulangi demo";
    } else {
      demoCashierRowEl.dataset.settled = "false";
      demoCashierStatusEl.textContent = "Belum bayar";
      demoSettleBtnEl.textContent = "Selesai & Bayar";
    }
  });
}

function initFaqIndex() {
  if (faqBtns.length === 0 || !faqBigAnswerEl) return;

  const answers = [
    "Tidak perlu. Cek antrean, pilih layanan, dan simpan QR tiket langsung dari browser HP.",
    "Tidak ada. Harga sama seperti di toko, dan pembayaran QRIS 0% potongan untuk barbershop.",
    "Tetap dilayani. Kasir memasukkan namamu ke antrean yang sama lewat SmartBarber Partner agar giliran tetap adil.",
  ];

  function selectFaq(idx) {
    const safeIdx = Math.max(0, Math.min(answers.length - 1, Number(idx) || 0));
    faqBtns.forEach((btn, i) => {
      btn.setAttribute("aria-pressed", i === safeIdx ? "true" : "false");
    });
    faqBigAnswerEl.textContent = answers[safeIdx];
    faqInlineAnswers.forEach((node, i) => {
      node.hidden = i !== safeIdx;
    });
    triggerStageRefresh(faqBigAnswerEl, "is-switching");
  }

  faqBtns.forEach((btn, idx) => {
    btn.addEventListener("click", () => selectFaq(idx));
    btn.addEventListener("pointerenter", () => {
      if (window.matchMedia("(hover: hover) and (pointer: fine)").matches) {
        selectFaq(idx);
      }
    });
    btn.addEventListener("focus", () => selectFaq(idx));
  });
}

function initQuickLaunch() {
  if (!quickLaunchForm || !quickShopSelect) return;

  quickLaunchForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const chosen = quickShopSelect.value;
    window.location.href = chosen
      ? `/antrean/?toko=${encodeURIComponent(chosen)}`
      : "/antrean/";
  });
}

function initChoreographedMotion() {
  const nodes = [...document.querySelectorAll("[data-move]")];
  if (nodes.length === 0) return;
  if (prefersReducedMotion || typeof IntersectionObserver !== "function") {
    for (const node of nodes) node.classList.add("is-in");
    return;
  }
  const io = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) {
          entry.target.classList.add("is-in");
          io.unobserve(entry.target);
        }
      }
    },
    { threshold: 0.08, rootMargin: "0px 0px -8% 0px" },
  );
  for (const node of nodes) io.observe(node);
}

initChoreographedMotion();
initStageSlider();
initDemoCashierRow();
initFaqIndex();
initQuickLaunch();
refreshBtn?.addEventListener("click", loadDirectory);
loadDirectory();
