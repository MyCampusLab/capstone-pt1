import {
  buildGoogleOAuthUrl,
  clearSession,
  completeOAuthCallbackFromUrl,
  createOnlineBooking,
  createPkceChallenge,
  fetchAuthProviders,
  fetchDirectory,
  fetchMyBookings,
  fetchPaymentAndReservation,
  fetchShopSnapshot,
  fetchTenantBankInfo,
  getSession,
  refreshAuthSession,
  saveOAuthPkceState,
  signIn,
  signUp,
  uploadPaymentProof,
} from "./api.js";
import { buildWhatsAppUrl, getConfig, isConfigured } from "./config.js";
import { clear, el, safeHttpsLink, setNotice } from "./dom.js";
import {
  buildNext14JakartaDates,
  computeSelectionSummary,
  formatIndonesianDateLong,
  formatJakartaDateKey,
  formatRupiah,
  formatShortDateChip,
  formatWibTime,
  generateBookingTimeSlots,
  groupServicesPrioritizingHaircut,
  isBarberEligibleOnDate,
  selectPrimaryAndAdditional,
  servicePriceForBarber,
} from "./fuzzy-sugeno.js";
import { createQrSvgElement, downloadQrPng } from "./qr.js";

const slug = new URLSearchParams(window.location.search).get("toko")?.trim().toLowerCase() || "";

const state = {
  snapshot: null,
  selectedDate: formatJakartaDateKey(new Date()),
  selectedServiceIds: new Set(),
  isSmartDispatch: true,
  selectedBarberId: null,
  selectedSlotLabel: "",
  paymentMethod: "qris",
  paymentMethodUserTouched: false,
  authProviders: { loaded: false, google: false },
  authMode: "login",
  idempotencyKey: null,
  bookingFingerprint: "",
  activeTicket: null,
  activePayment: null,
  myBookings: [],
  pendingBookingAfterAuth: false,
  bankInfo: null,
  countdownTimer: null,
  pollTimer: null,
  liveRefreshTimer: null,
};

const pickerSection = document.getElementById("shop-picker-section");
const pickerList = document.getElementById("shop-picker-list");
const workspaceSection = document.getElementById("booking-workspace");
const myTicketsSection = document.getElementById("my-tickets-section");
const ticketSection = document.getElementById("ticket-section");
const pageNotice = document.getElementById("booking-notice");

const accountBarCopy = document.getElementById("account-bar-copy");
const openAuthBtn = document.getElementById("open-auth-btn");
const myTicketsBtn = document.getElementById("my-tickets-btn");
const activeTicketBanner = document.getElementById("active-ticket-banner");
const activeTicketBannerTitle = document.getElementById("active-ticket-banner-title");
const activeTicketBannerMeta = document.getElementById("active-ticket-banner-meta");
const openActiveTicketBtn = document.getElementById("open-active-ticket-btn");
const loginHintUnderCta = document.getElementById("login-hint-under-cta");

const shopTitleEl = document.getElementById("shop-title");
const shopMetaEl = document.getElementById("shop-meta");
const shopStatusBadge = document.getElementById("shop-status-badge");
const shopMapsLink = document.getElementById("shop-maps-link");
const refreshQueueBtn = document.getElementById("refresh-queue-btn");

const statWaiting = document.getElementById("stat-waiting");
const statInService = document.getElementById("stat-in-service");
const statBarbers = document.getElementById("stat-barbers");

const dateStripEl = document.getElementById("date-strip");
const serviceListEl = document.getElementById("service-list");
const barberListEl = document.getElementById("barber-list");
const slotGridEl = document.getElementById("slot-grid");
const slotHintEl = document.getElementById("slot-hint");

const summaryDateEl = document.getElementById("summary-date");
const summaryServicesEl = document.getElementById("summary-services");
const summaryBarberEl = document.getElementById("summary-barber");
const summaryDurationEl = document.getElementById("summary-duration");
const summaryTotalEl = document.getElementById("summary-total");
const submitNotice = document.getElementById("submit-notice");
const submitBtn = document.getElementById("submit-booking-btn");

const phoneInput = document.getElementById("booking-phone");
const notesInput = document.getElementById("booking-notes");
const payQrisBtn = document.getElementById("pay-qris-radio");
const payManualBtn = document.getElementById("pay-manual-radio");
const payCashOption = document.getElementById("pay-cash-option");
const payCashBtn = document.getElementById("pay-cash-radio");
const summaryPolicyHint = document.getElementById("summary-policy-hint");

const authDialog = document.getElementById("auth-dialog");
const authDialogClose = document.getElementById("auth-dialog-close");
const authDialogTitle = document.getElementById("auth-dialog-title");
const authDialogDesc = document.getElementById("auth-dialog-desc");
const googleSigninBtn = document.getElementById("google-signin-btn");
const googleAuthHint = document.getElementById("google-auth-hint");
const emailAuthDetails = document.getElementById("email-auth-details");
const logoutBtn = document.getElementById("auth-logout-btn");
const authTabBar = document.getElementById("auth-tab-bar");
const tabLoginBtn = document.getElementById("tab-login-btn");
const tabSignupBtn = document.getElementById("tab-signup-btn");
const signupNameWrap = document.getElementById("signup-name-wrap");
const authForm = document.getElementById("inline-auth-form");
const authNameInput = document.getElementById("auth-name");
const authEmailInput = document.getElementById("auth-email");
const authPasswordInput = document.getElementById("auth-password");
const authTogglePwBtn = document.getElementById("auth-toggle-pw-btn");
const authSubmitBtn = document.getElementById("auth-submit-btn");
const authNotice = document.getElementById("auth-notice");
const waFooter = document.getElementById("footer-wa-link");

if (waFooter) {
  const href = buildWhatsAppUrl("Halo Geges SmartBarber, saya ingin bertanya tentang antrean.");
  if (href) {
    waFooter.setAttribute("href", href);
    waFooter.classList.remove("hidden");
  }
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

function makeIdempotencyKey() {
  if (globalThis.crypto && typeof globalThis.crypto.randomUUID === "function") {
    return `web-${globalThis.crypto.randomUUID()}`;
  }
  const rand = Math.random().toString(16).slice(2, 12);
  return `web-${Date.now()}-${rand}`;
}

function getSelectedServices() {
  const services = state.snapshot?.services || [];
  return services.filter((svc) => state.selectedServiceIds.has(svc.id));
}

function getSummary() {
  if (!state.snapshot) return null;
  return computeSelectionSummary({
    tenant: state.snapshot.tenant,
    barbers: state.snapshot.barbers,
    selectedServices: getSelectedServices(),
    dateKey: state.selectedDate,
    isSmartDispatch: state.isSmartDispatch,
    selectedBarberId: state.selectedBarberId,
  });
}

const ACTIVE_TICKET_STATUSES = new Set(["waiting", "checked_in", "on_hold", "in_service"]);

function plainTicketStatusLabel(status, paymentStatus, paymentMethod) {
  if (status === "in_service") return { cls: "badge-open", label: "Sedang cukur" };
  if (status === "checked_in" && paymentMethod === "cash" && paymentStatus !== "verified") {
    return { cls: "badge-open", label: "Siap hadir · Bayar di Toko" };
  }
  if (status === "checked_in") return { cls: "badge-open", label: "Siap Check-In" };
  if (status === "on_hold") return { cls: "badge-warn", label: "Ditunda sementara" };
  if (status === "waiting") {
    if (paymentStatus === "proof_submitted") return { cls: "badge-info", label: "Dicek kasir" };
    if (paymentStatus === "rejected") return { cls: "badge-closed", label: "Bukti ditolak" };
    return { cls: "badge-warn", label: "Menunggu bayar" };
  }
  if (status === "cancellation_requested") return { cls: "badge-warn", label: "Proses batal" };
  if (status === "completed") return { cls: "badge-neutral", label: "Selesai" };
  if (status === "cancelled") return { cls: "badge-closed", label: "Dibatalkan" };
  return { cls: "badge-neutral", label: status || "-" };
}

function renderActiveTicketBanner() {
  if (!activeTicketBanner) return;
  const active = state.myBookings.find((b) => ACTIVE_TICKET_STATUSES.has(b.status));
  const session = getSession();
  if (!session?.accessToken || !active || !ticketSection.classList.contains("hidden")) {
    activeTicketBanner.classList.add("hidden");
    return;
  }
  const meta = plainTicketStatusLabel(active.status, active.payment_status, active.payment_method);
  activeTicketBannerTitle.textContent = `Tiket aktif: ${active.ticket_number || "-"} · ${meta.label}`;
  activeTicketBannerMeta.textContent = `${active.tenant_name || "Barbershop"} | ${active.service_name || "Layanan"} | ${formatWibTime(active.estimated_start_time)}`;
  activeTicketBanner.classList.remove("hidden");
}

function renderAuthBox() {
  const session = getSession();
  if (session?.accessToken) {
    const email = session.user?.email || "Pelanggan";
    const activeCount = state.myBookings.filter((b) => ACTIVE_TICKET_STATUSES.has(b.status)).length;
    if (accountBarCopy) {
      accountBarCopy.textContent = `Masuk sebagai ${email}`;
    }
    openAuthBtn?.classList.add("hidden");
    myTicketsBtn?.classList.remove("hidden");
    if (myTicketsBtn) {
      myTicketsBtn.textContent = activeCount > 0 ? `Tiket Saya (${activeCount})` : "Tiket Saya";
    }
    logoutBtn?.classList.remove("hidden");
    loginHintUnderCta?.classList.add("hidden");
  } else {
    if (accountBarCopy) {
      accountBarCopy.textContent = "Bebas cek antrean · Masuk saat pesan";
    }
    openAuthBtn?.classList.remove("hidden");
    myTicketsBtn?.classList.add("hidden");
    logoutBtn?.classList.add("hidden");
    loginHintUnderCta?.classList.remove("hidden");
  }
  renderActiveTicketBanner();
}

async function ensureAuthProvidersLoaded() {
  if (state.authProviders.loaded) return state.authProviders;
  if (!isConfigured()) {
    state.authProviders = { loaded: true, google: false };
    return state.authProviders;
  }
  try {
    const providers = await fetchAuthProviders();
    state.authProviders = { loaded: true, google: Boolean(providers.google) };
  } catch {
    state.authProviders = { loaded: true, google: false };
  }
  syncGoogleAuthHint();
  return state.authProviders;
}

function syncGoogleAuthHint() {
  if (!googleAuthHint) return;
  if (state.authProviders.loaded && !state.authProviders.google) {
    googleAuthHint.textContent =
      "Menunggu aktivasi Google OAuth di Supabase. Gunakan email di bawah sementara.";
  } else {
    googleAuthHint.textContent = "Paling cepat, tidak perlu buat kata sandi baru.";
  }
}

function openAuthModal({ forBooking = false } = {}) {
  state.pendingBookingAfterAuth = forBooking;
  setNotice(authNotice, "");
  syncGoogleAuthHint();
  if (emailAuthDetails) {
    emailAuthDetails.open = state.authProviders.loaded && !state.authProviders.google;
  }
  if (authDialogTitle) {
    authDialogTitle.textContent = forBooking ? "Masuk untuk lanjut buat tiket" : "Masuk / Tiket Saya";
  }
  if (authDialogDesc) {
    authDialogDesc.textContent = forBooking
      ? "Pilihanmu tersimpan. Masuk sebentar agar QR tiket langsung terbit."
      : "Masuk agar QR tiket dan riwayat booking selalu tersimpan.";
  }
  if (authDialog && typeof authDialog.showModal === "function") {
    if (!authDialog.open) authDialog.showModal();
  }
  ensureAuthProvidersLoaded().then((providers) => {
    if (emailAuthDetails && authDialog?.open) {
      if (!providers.google) emailAuthDetails.open = true;
    }
  });
  googleSigninBtn?.focus();
}

function closeAuthModal({ clearPending = true } = {}) {
  if (clearPending) state.pendingBookingAfterAuth = false;
  if (authDialog?.open && typeof authDialog.close === "function") {
    authDialog.close();
  }
}

function setAuthMode(mode) {
  state.authMode = mode;
  if (authTabBar) authTabBar.dataset.active = mode === "signup" ? "1" : "0";
  tabLoginBtn.setAttribute("aria-selected", mode === "login" ? "true" : "false");
  tabSignupBtn.setAttribute("aria-selected", mode === "signup" ? "true" : "false");
  signupNameWrap.classList.toggle("hidden", mode !== "signup");
  authSubmitBtn.textContent = mode === "login" ? "Masuk & lanjutkan" : "Daftar & lanjutkan";
  if (authPasswordInput) {
    authPasswordInput.setAttribute("autocomplete", mode === "login" ? "current-password" : "new-password");
  }
  setNotice(authNotice, "");
}

async function loadMyBookings() {
  const session = getSession();
  const userId = session?.user?.id;
  if (!session?.accessToken || !userId) {
    state.myBookings = [];
    renderAuthBox();
    return;
  }
  try {
    state.myBookings = await fetchMyBookings(userId, session.accessToken);
  } catch (err) {
    if (err?.status === 401) {
      clearSession();
      state.myBookings = [];
    }
  }
  renderAuthBox();
}

async function openStoredTicket(booking) {
  const session = getSession();
  if (!session?.accessToken || !booking?.id) return;
  try {
    const { reservation, payment } = await fetchPaymentAndReservation(booking.id, session.accessToken);
    state.activeTicket = {
      ...booking,
      ...(reservation || {}),
      reservation_id: booking.id,
      expected_amount: payment?.amount ?? booking.payment_amount ?? booking.charged_price,
      unique_code: payment?.unique_code ?? booking.unique_code ?? 0,
      payment_method: payment?.payment_method || booking.payment_method,
      payment_status: payment?.status || booking.payment_status,
      qris_dynamic_payload: payment?.qris_dynamic_payload || "",
      service_name: booking.service_name || "Layanan",
    };
    state.activePayment = payment || {
      id: booking.payment_id,
      status: booking.payment_status || "pending",
      payment_method: booking.payment_method,
      amount: booking.payment_amount ?? booking.charged_price,
      unique_code: booking.unique_code ?? 0,
      expires_at: booking.payment_expires_at || booking.expires_at,
    };
    state.bankInfo = null;
    if (
      booking.tenant_id &&
      (state.activePayment?.payment_method === "transfer_manual" ||
        (state.activePayment?.payment_method === "qris" && !state.activeTicket.qris_dynamic_payload))
    ) {
      state.bankInfo = await fetchTenantBankInfo(booking.tenant_id, session.accessToken);
    }
    myTicketsSection?.classList.add("hidden");
    pickerSection?.classList.add("hidden");
    renderTicketView();
    renderActiveTicketBanner();
  } catch (err) {
    setNotice(pageNotice, err.message || "Gagal membuka detail tiket.", "danger");
  }
}

async function renderMyTicketsView() {
  stopTicketTimers();
  const session = getSession();
  if (!session?.accessToken) {
    openAuthModal({ forBooking: false });
    return;
  }
  await loadMyBookings();
  workspaceSection?.classList.add("hidden");
  ticketSection?.classList.add("hidden");
  pickerSection?.classList.add("hidden");
  activeTicketBanner?.classList.add("hidden");
  myTicketsSection.classList.remove("hidden");
  window.scrollTo(0, 0);
  clear(myTicketsSection);

  const header = el("div", { className: "shop-header-bar" }, [
    el("div", {}, [
      el("h1", { text: "Tiket Saya" }),
      el("p", { className: "muted", text: "QR Check-In dan status antrean tersimpan aman selama kamu masuk." }),
    ]),
    el("div", { className: "action-row" }, [
      el("button", {
        type: "button",
        className: "btn btn-secondary btn-sm",
        text: "Muat ulang",
        onClick: renderMyTicketsView,
      }),
      el("button", {
        type: "button",
        className: "btn btn-ghost btn-sm",
        text: "Kembali ke Antrean",
        onClick: returnToWorkspace,
      }),
    ]),
  ]);
  myTicketsSection.appendChild(header);

  if (state.myBookings.length === 0) {
    myTicketsSection.appendChild(
      el("div", { className: "panel" }, [
        el("h3", { text: "Belum ada tiket" }),
        el("p", { className: "muted", text: "Pilih barbershop dan layanan cukur dulu untuk mengambil antrean." }),
      ]),
    );
    return;
  }

  const list = el("div", { className: "ticket-list" });
  for (const booking of state.myBookings) {
    const isActive = ACTIVE_TICKET_STATUSES.has(booking.status);
    const meta = plainTicketStatusLabel(booking.status, booking.payment_status, booking.payment_method);
    const card = el("article", { className: isActive ? "ticket-list-card is-active" : "ticket-list-card" }, [
      el("div", { className: "ticket-list-main" }, [
        el("div", { className: "ticket-list-title" }, [
          el("strong", { className: "tabular", text: `Tiket ${booking.ticket_number || "-"}` }),
          el("span", { className: `badge ${meta.cls}`, text: meta.label }),
        ]),
        el("p", {
          text: `${booking.tenant_name || "Barbershop"} · ${booking.service_name || "Layanan"}`,
        }),
        el("p", {
          className: "muted",
          text: `${formatIndonesianDateLong(booking.queue_date)} | ${formatWibTime(booking.estimated_start_time)} | ${booking.barber_name || "Kapster"}`,
        }),
      ]),
      el("button", {
        type: "button",
        className: isActive ? "btn btn-primary btn-sm" : "btn btn-secondary btn-sm",
        text: "Buka QR & Detail",
        onClick: () => openStoredTicket(booking),
      }),
    ]);
    list.appendChild(card);
  }
  myTicketsSection.appendChild(list);
}

async function returnToWorkspace() {
  stopTicketTimers();
  state.activeTicket = null;
  state.activePayment = null;
  myTicketsSection?.classList.add("hidden");
  ticketSection?.classList.add("hidden");
  if (slug) {
    workspaceSection?.classList.remove("hidden");
    await loadSnapshot(state.selectedDate);
  } else {
    await showShopPicker();
  }
  renderActiveTicketBanner();
}

function renderDateStrip() {
  clear(dateStripEl);
  const dates = buildNext14JakartaDates(state.snapshot?.server_now ? new Date(state.snapshot.server_now) : new Date());
  for (const dateKey of dates) {
    const chip = formatShortDateChip(dateKey);
    const btn = el(
      "button",
      {
        type: "button",
        className: "date-chip",
        "aria-pressed": dateKey === state.selectedDate ? "true" : "false",
        onClick: async () => {
          if (dateKey === state.selectedDate) return;
          state.selectedDate = dateKey;
          state.selectedSlotLabel = "";
          await loadSnapshot(dateKey);
        },
      },
      [
        el("span", { text: chip.weekday }),
        el("strong", { text: chip.day }),
        el("span", { text: chip.month }),
      ],
    );
    dateStripEl.appendChild(btn);
  }
}

function renderServices() {
  clear(serviceListEl);
  const services = state.snapshot?.services || [];
  const barbers = state.snapshot?.barbers || [];
  const eligible = barbers.filter((b) =>
    isBarberEligibleOnDate(b, state.selectedDate, state.snapshot?.tenant?.default_off_day),
  );
  const pool = eligible.length > 0 ? eligible : barbers;

  if (services.length === 0) {
    serviceListEl.appendChild(el("p", { className: "muted", text: "Belum ada layanan aktif." }));
    return;
  }

  const grouped = groupServicesPrioritizingHaircut(services);
  for (const bucket of grouped) {
    serviceListEl.appendChild(
      el("h3", { className: "service-group-heading", text: bucket.group }),
    );
    for (const svc of bucket.items) {
      const selected = state.selectedServiceIds.has(svc.id);
      let priceLabel = formatRupiah(svc.price);
      if (!state.isSmartDispatch && state.selectedBarberId) {
        priceLabel = formatRupiah(servicePriceForBarber(svc, state.selectedBarberId));
      } else if (pool.length > 0) {
        const prices = pool.map((b) => servicePriceForBarber(svc, b.id));
        const minP = Math.min(...prices);
        const maxP = Math.max(...prices);
        priceLabel = maxP > minP ? `${formatRupiah(minP)}–${formatRupiah(maxP)}` : formatRupiah(minP);
      }
      if (svc.is_starting_price) {
        priceLabel = `Mulai ${priceLabel}`;
      }

      const input = el("input", {
        type: "checkbox",
        checked: selected,
        onChange: () => {
          if (state.selectedServiceIds.has(svc.id)) {
            state.selectedServiceIds.delete(svc.id);
          } else {
            state.selectedServiceIds.add(svc.id);
          }
          state.selectedSlotLabel = "";
          renderAllSelection();
        },
      });

      const row = el("label", { className: selected ? "option-row is-selected" : "option-row" }, [
        el("span", { className: "option-row-left" }, [
          input,
          el("span", {}, [
            el("span", { className: "option-title", text: svc.name }),
            el("span", {
              className: "option-desc",
              text: svc.description
                ? `${svc.description} (~${svc.base_duration_min} mnt)`
                : `Perkiraan ~${svc.base_duration_min} mnt`,
            }),
          ]),
        ]),
        el("span", { className: "option-price", text: priceLabel }),
      ]);
      serviceListEl.appendChild(row);
    }
  }
}

function formatBreakReasonLabel(reason) {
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

function renderBarbers() {
  clear(barberListEl);
  const tenant = state.snapshot?.tenant;
  const barbers = state.snapshot?.barbers || [];
  const fee = Number(tenant?.barber_selection_fee || 0);

  const smartRow = el(
    "label",
    { className: state.isSmartDispatch ? "option-row is-selected" : "option-row" },
    [
      el("span", { className: "option-row-left" }, [
        el("input", {
          type: "radio",
          name: "barber-choice",
          checked: state.isSmartDispatch,
          onChange: () => {
            state.isSmartDispatch = true;
            state.selectedBarberId = null;
            state.selectedSlotLabel = "";
            renderAllSelection();
          },
        }),
        el("span", {}, [
          el("span", { className: "option-title", text: "Pilihkan Kapster Tercepat (Otomatis · Gratis)" }),
          el("span", {
            className: "option-desc",
            text: "Sistem mencarikan kursi kosong paling cepat tanpa biaya tambahan.",
          }),
        ]),
      ]),
      el("span", { className: "option-price", text: "Gratis" }),
    ],
  );
  barberListEl.appendChild(smartRow);

  for (const barber of barbers) {
    const eligible = isBarberEligibleOnDate(barber, state.selectedDate, tenant?.default_off_day);
    const selected = !state.isSmartDispatch && state.selectedBarberId === barber.id;
    const isPaused = barber.is_on_duty === false;
    const breakLabel = isPaused ? formatBreakReasonLabel(barber.break_reason) : "";
    const rowDesc = eligible
      ? `${Number(barber.active_queue_count || 0)} antrean aktif`
      : breakLabel
        ? `Sedang jeda (${breakLabel}), kembali sebentar lagi`
        : "Libur atau sedang tidak bertugas pada tanggal ini";
    const badgeText = eligible
      ? fee > 0
        ? `+${formatRupiah(fee)}`
        : "Normal"
      : breakLabel
        ? `Jeda · ${breakLabel}`
        : "Libur";
    const row = el(
      "label",
      { className: selected ? "option-row is-selected" : "option-row" },
      [
        el("span", { className: "option-row-left" }, [
          el("input", {
            type: "radio",
            name: "barber-choice",
            checked: selected,
            disabled: !eligible,
            onChange: () => {
              state.isSmartDispatch = false;
              state.selectedBarberId = barber.id;
              state.selectedSlotLabel = "";
              renderAllSelection();
            },
          }),
          el("span", {}, [
            el("span", {
              className: "option-title",
              text: `${barber.name} (Kursi ${barber.chair_number})`,
            }),
            el("span", {
              className: "option-desc",
              text: rowDesc,
            }),
          ]),
        ]),
        el("span", {
          className: eligible ? "option-price" : "badge badge-closed",
          text: badgeText,
        }),
      ],
    );
    barberListEl.appendChild(row);
  }
}

function renderSlots(summary) {
  clear(slotGridEl);
  if (!state.snapshot || !summary) return;
  const selectedServices = getSelectedServices();
  if (selectedServices.length === 0) {
    slotHintEl.textContent = "Pilih minimal satu layanan untuk melihat perkiraan slot jam.";
    return;
  }

  const slots = generateBookingTimeSlots({
    dateKey: state.selectedDate,
    openTime: state.snapshot.tenant.open_time,
    closeTime: state.snapshot.tenant.close_time,
    estimatedDurationMinutes: summary.previewDurationMinutes || 30,
    nowInput: state.snapshot.server_now ? new Date(state.snapshot.server_now) : new Date(),
    eligibleBarbers: summary.eligibleBarbers,
    preferredBarberId: state.isSmartDispatch ? null : state.selectedBarberId,
  });

  if (slots.length === 0) {
    slotHintEl.textContent = "Tidak ada slot jam tersedia untuk tanggal ini.";
    return;
  }

  slotHintEl.textContent =
    "Opsional. Pilih perkiraan jam hadir; jadwal pasti dihitung otomatis server saat tiket terbit.";
  for (const slot of slots) {
    const btn = el("button", {
      type: "button",
      className: "slot-btn",
      disabled: !slot.isAvailable,
      "aria-pressed": state.selectedSlotLabel === slot.label ? "true" : "false",
      text: slot.label,
      onClick: () => {
        state.selectedSlotLabel = state.selectedSlotLabel === slot.label ? "" : slot.label;
        renderSlots(summary);
      },
    });
    slotGridEl.appendChild(btn);
  }
}

function renderSummary(summary) {
  const selectedServices = getSelectedServices();
  summaryDateEl.textContent = formatIndonesianDateLong(state.selectedDate);
  summaryServicesEl.textContent =
    selectedServices.length > 0 ? selectedServices.map((s) => s.name).join(", ") : "Belum dipilih";

  if (state.isSmartDispatch) {
    summaryBarberEl.textContent = "Antrean Tercepat";
  } else {
    const barber = state.snapshot?.barbers?.find((b) => b.id === state.selectedBarberId);
    summaryBarberEl.textContent = barber ? `${barber.name} (Kursi ${barber.chair_number})` : "Belum dipilih";
  }

  if (!summary || selectedServices.length === 0) {
    summaryDurationEl.textContent = "-";
    summaryTotalEl.textContent = "Rp0";
    submitBtn.disabled = true;
    return;
  }

  const durText =
    summary.fuzzyMaxMinutes > summary.fuzzyMinMinutes
      ? `~${summary.fuzzyMinMinutes}–${summary.fuzzyMaxMinutes} mnt`
      : `~${summary.previewDurationMinutes} mnt`;
  const priceText =
    summary.maxPrice - summary.minPrice > 0.01
      ? `${formatRupiah(summary.minPrice)}–${formatRupiah(summary.maxPrice)}`
      : formatRupiah(summary.minPrice);

  summaryDurationEl.textContent = durText;
  summaryTotalEl.textContent = priceText;

  const isClosed = state.snapshot.tenant.is_open !== true;
  const blocked = isClosed || summary.isDateOff || selectedServices.length === 0;
  submitBtn.disabled = blocked;
  if (isClosed) {
    setNotice(submitNotice, "Barbershop sedang tutup sementara dan belum menerima booking online.", "warn");
  } else if (summary.isDateOff) {
    setNotice(submitNotice, "Tidak ada kapster aktif pada tanggal yang dipilih. Silakan ganti tanggal.", "warn");
  } else {
    setNotice(submitNotice, "");
  }
}

function renderAllSelection() {
  const summary = getSummary();
  renderDateStrip();
  renderServices();
  renderBarbers();
  renderSlots(summary);
  renderSummary(summary);
}

function syncPaymentMethodUi() {
  const allowPayAtShop = state.snapshot?.tenant?.allow_pay_at_shop === true;
  payCashOption?.classList.toggle("hidden", !allowPayAtShop);
  if (allowPayAtShop && !state.paymentMethodUserTouched) {
    state.paymentMethod = "cash";
    if (payCashBtn) payCashBtn.checked = true;
  } else if (!allowPayAtShop && state.paymentMethod === "cash") {
    state.paymentMethod = "qris";
    if (payQrisBtn) payQrisBtn.checked = true;
  }
  const isCash = state.paymentMethod === "cash";
  if (summaryPolicyHint) {
    summaryPolicyHint.textContent = isCash
      ? "Tiket langsung terjadwal tanpa batas bayar 15 menit. Bayar langsung saat tiba di barbershop."
      : "Batas bayar 15 menit setelah tiket terbit. Potongan biaya admin 10% berlaku untuk pembatalan pesanan yang sudah lunas.";
  }
  if (submitBtn) {
    submitBtn.textContent = isCash ? "Buat tiket (Bayar di Toko)" : "Buat tiket & lanjut bayar";
  }
}

function renderShopHeader() {
  const snap = state.snapshot;
  if (!snap) return;
  const tenant = snap.tenant;
  syncPaymentMethodUi();
  shopTitleEl.textContent = tenant.name;
  document.title = `${tenant.name} | Antrean & Booking | Geges SmartBarber`;
  shopMetaEl.textContent = `${shortAddress(tenant.address)}, buka ${formatHours(tenant.open_time, tenant.close_time)}`;

  const open = tenant.is_open === true;
  shopStatusBadge.className = open ? "badge badge-open" : "badge badge-closed";
  shopStatusBadge.textContent = open ? "Buka" : "Tutup";

  const mapsUrl = safeHttpsLink(tenant.google_maps_url);
  if (mapsUrl) {
    shopMapsLink.setAttribute("href", mapsUrl);
    shopMapsLink.classList.remove("hidden");
  } else {
    shopMapsLink.classList.add("hidden");
  }

  statWaiting.textContent = String(Number(snap.summary?.total_waiting_count || 0));
  statInService.textContent = String(Number(snap.summary?.in_service_count || 0));
  statBarbers.textContent = String(Number(snap.summary?.active_barbers_on_duty || 0));
}

function stopTicketTimers() {
  if (state.countdownTimer) {
    clearInterval(state.countdownTimer);
    state.countdownTimer = null;
  }
  if (state.pollTimer) {
    clearInterval(state.pollTimer);
    state.pollTimer = null;
  }
}

function renderFormattedAmountWithUniqueCode(amount, uniqueCode) {
  const formatted = formatRupiah(amount);
  const code = Number(uniqueCode || 0);
  const wrap = el("div", { className: "ticket-amount" });
  if (code > 0 && formatted.length > 3) {
    wrap.appendChild(document.createTextNode(formatted.slice(0, -3)));
    wrap.appendChild(el("span", { className: "unique-code-highlight", text: formatted.slice(-3) }));
  } else {
    wrap.textContent = formatted;
  }
  return wrap;
}

function renderTicketView() {
  stopTicketTimers();
  const ticket = state.activeTicket;
  const payment = state.activePayment;
  if (!ticket) return;

  workspaceSection.classList.add("hidden");
  ticketSection.classList.remove("hidden");
  window.scrollTo(0, 0);
  clear(ticketSection);

  const payStatus = String(payment?.status || ticket.payment_status || "pending");
  const payMethod = payment?.payment_method || ticket.payment_method || state.paymentMethod;
  const isVerified = payStatus === "verified";
  const isExpired = payStatus === "expired" || ticket.status === "cancelled";
  const isPayAtShop = payMethod === "cash" && !isExpired;
  const isRejected = payStatus === "rejected";
  const isProofSubmitted = payStatus === "proof_submitted";

  const statusMeta = isVerified
    ? { cls: "badge-open", label: "Pembayaran terverifikasi" }
    : isExpired
      ? { cls: "badge-closed", label: "Kedaluwarsa / dibatalkan" }
      : isPayAtShop
        ? { cls: "badge-open", label: "Tiket terjadwal · Bayar di Toko" }
        : isRejected
          ? { cls: "badge-closed", label: "Bukti ditolak" }
          : isProofSubmitted
            ? { cls: "badge-info", label: "Menunggu verifikasi kasir" }
            : { cls: "badge-warn", label: "Menunggu pembayaran" };

  const countdownEl = el("span", { className: "tabular", text: "--:--" });
  const feedbackEl = el("div", { className: "notice hidden", role: "status", "aria-live": "polite" });

  const headerPanel = el("div", { className: "panel panel-accent" }, [
    el("div", { className: "shop-title-row" }, [
      el("h2", { text: `Tiket ${ticket.ticket_number || "-"}` }),
      el("span", { className: `badge ${statusMeta.cls}`, text: statusMeta.label }),
    ]),
    el("p", {
      className: "muted",
      text: `${ticket.tenant_name || state.snapshot?.tenant?.name || "Barbershop"} | ${ticket.barber_name || "Kapster"} (Kursi ${ticket.chair_number || 1})`,
    }),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Layanan utama" }),
      el("strong", { text: ticket.service_name || "Layanan" }),
    ]),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Perkiraan mulai" }),
      el("span", { className: "tabular", text: formatWibTime(ticket.estimated_start_time) }),
    ]),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Perkiraan lama cukur" }),
      el("span", { className: "tabular", text: `~${ticket.estimated_duration || 30} mnt` }),
    ]),
  ]);

  if (!isVerified && !isExpired && !isPayAtShop && (payment?.expires_at || ticket.expires_at)) {
    headerPanel.appendChild(
      el("div", { className: "summary-line" }, [
        el("span", { text: "Batas waktu bayar" }),
        countdownEl,
      ]),
    );
  }

  ticketSection.appendChild(headerPanel);

  if (isVerified || isPayAtShop) {
    const tokenValue = ticket.checkin_qr_token || "";
    const checkinPanel = el("div", { className: "panel" }, [
      el("h3", { text: isPayAtShop && !isVerified ? "QR Check-In · Bayar di Toko" : "QR Check-In di meja kasir" }),
      el("p", {
        className: "muted",
        text:
          isPayAtShop && !isVerified
            ? "Hadir minimal 10 menit sebelum giliran dan tunjukkan kode QR ini kepada kapster/kasir."
            : "Hadir minimal 10 menit sebelum giliran dan tunjukkan kode QR ini kepada kasir.",
      }),
    ]);
    if (isPayAtShop && !isVerified) {
      checkinPanel.appendChild(
        el("div", {
          className: "notice",
          text: `Perkiraan bayar di toko: ${formatRupiah(Number(payment?.amount ?? ticket.expected_amount ?? 0))} (tunai atau QRIS saat tiba).`,
        }),
      );
    }
    if (tokenValue) {
      const qrBox = el("div", { className: "qr-paper" });
      qrBox.appendChild(createQrSvgElement(tokenValue, { label: `QR Check-In ${ticket.ticket_number}` }));
      qrBox.appendChild(el("p", { className: "qr-caption", text: `Tiket ${ticket.ticket_number}` }));
      checkinPanel.appendChild(qrBox);
    }
    ticketSection.appendChild(checkinPanel);
  } else if (!isExpired) {
    const amount = Number(payment?.amount ?? ticket.expected_amount ?? 0);
    const uniqueCode = Number(payment?.unique_code ?? ticket.unique_code ?? 0);
    const qrisPayload = payment?.qris_dynamic_payload || ticket.qris_dynamic_payload || "";

    const payPanel = el("div", { className: "panel" }, [
      el("h3", { text: payMethod === "qris" ? "Bayar dengan QRIS Dinamis" : "Transfer Manual ke Rekening Toko" }),
      el("p", {
        className: "muted",
        text: "Transfer nominal persis hingga 3 digit kode unik agar kasir/webhook mengenali tiket otomatis.",
      }),
      renderFormattedAmountWithUniqueCode(amount, uniqueCode),
      el("div", { className: "action-row" }, [
        el("button", {
          type: "button",
          className: "btn btn-secondary btn-sm",
          text: "Salin nominal persis",
          onClick: async () => {
            try {
              await navigator.clipboard.writeText(String(Math.round(amount)));
              setNotice(feedbackEl, `Nominal ${formatRupiah(amount)} disalin.`, "success");
            } catch {
              setNotice(feedbackEl, `Nominal tepat: ${Math.round(amount)}`, "warn");
            }
          },
        }),
      ]),
    ]);

    const b = state.bankInfo?.bank_account_info;
    const bankText = b
      ? [
          b.bank_name || b.bank || "",
          b.account_number || b.number || "",
          b.account_holder || b.holder_name || b.name || "",
        ]
          .filter(Boolean)
          .join(" | ")
      : "";

    if (payMethod === "qris" && qrisPayload) {
      const qrBox = el("div", { className: "qr-paper" });
      qrBox.appendChild(createQrSvgElement(qrisPayload, { label: `QRIS Tiket ${ticket.ticket_number}` }));
      qrBox.appendChild(el("p", { className: "qr-caption", text: formatRupiah(amount) }));
      payPanel.appendChild(qrBox);
      payPanel.appendChild(
        el("div", { className: "action-row" }, [
          el("button", {
            type: "button",
            className: "btn btn-primary btn-sm",
            text: "Unduh QRIS (PNG)",
            onClick: () => {
              const ok = downloadQrPng(qrisPayload, `qris-${ticket.ticket_number || "geges"}.png`);
              if (ok) {
                setNotice(feedbackEl, "File QRIS tersimpan. Buka aplikasi bank/e-wallet lalu scan dari galeri.", "success");
              }
            },
          }),
        ]),
      );
    } else if (payMethod === "qris") {
      payPanel.appendChild(
        el("div", {
          className: "notice notice-warn",
          text: "QRIS dinamis toko ini belum diatur pemilik di SmartBarber Partner. Tunjukkan nomor tiket dan nominal di atas ke kasir, atau unggah bukti bayar di bawah.",
        }),
      );
      if (bankText) {
        payPanel.appendChild(
          el("div", { className: "notice" }, [
            el("strong", { text: "Rekening tujuan: " }),
            document.createTextNode(bankText),
          ]),
        );
      }
    } else {
      payPanel.appendChild(
        el("div", { className: "notice" }, [
          el("strong", { text: "Rekening tujuan: " }),
          document.createTextNode(bankText || "Konfirmasi nomor rekening langsung ke kasir barbershop."),
        ]),
      );
    }

    if (isRejected && payment?.rejection_reason) {
      payPanel.appendChild(
        el("div", { className: "notice notice-danger", text: `Alasan penolakan: ${payment.rejection_reason}` }),
      );
    }

    const session = getSession();
    const canUploadProof = Boolean(session?.accessToken && session.user?.id && payment?.id && payment?.proof_locked !== true);
    if (canUploadProof) {
      const fileInput = el("input", {
        type: "file",
        id: "proof-file-input",
        accept: "image/jpeg,image/png,image/webp",
      });
      const uploadBtn = el("button", {
        type: "button",
        className: "btn btn-secondary btn-sm",
        text: "Unggah bukti transfer",
        onClick: async () => {
          const file = fileInput.files?.[0];
          uploadBtn.disabled = true;
          try {
            await uploadPaymentProof({
              tenantId: ticket.tenant_id,
              userId: session.user.id,
              paymentId: payment.id,
              file,
              token: session.accessToken,
            });
            setNotice(feedbackEl, "Bukti transfer terunggah. Menunggu verifikasi kasir.", "success");
            await refreshTicketStatus();
          } catch (err) {
            setNotice(feedbackEl, err.message || "Gagal mengunggah bukti.", "danger");
          } finally {
            uploadBtn.disabled = false;
          }
        },
      });
      payPanel.appendChild(
        el("div", { className: "section-block" }, [
          el("div", { className: "field" }, [
            el("label", { for: "proof-file-input", text: "Unggah bukti transfer (opsional untuk QRIS, wajib untuk transfer manual)" }),
            fileInput,
            el("span", { className: "field-hint", text: "Format JPG/PNG/WebP maksimal 1,8 MB. Dihapus berkala setelah 90 hari." }),
          ]),
          uploadBtn,
        ]),
      );
    }

    ticketSection.appendChild(payPanel);
  } else {
    ticketSection.appendChild(
      el("div", {
        className: "notice notice-danger",
        text: ticket.cancellation_reason
          ? `Tiket dibatalkan: ${ticket.cancellation_reason}`
          : "Batas waktu pembayaran 15 menit berakhir. Buat tiket baru jika ingin mengantre lagi.",
      }),
    );
  }

  ticketSection.appendChild(feedbackEl);

  const actions = el("div", { className: "action-row" }, [
    el("button", {
      type: "button",
      className: "btn btn-secondary",
      text: isPayAtShop ? "Segarkan status tiket" : "Cek status pembayaran",
      onClick: refreshTicketStatus,
    }),
    el("button", {
      type: "button",
      className: "btn btn-secondary",
      text: "Lihat Tiket Saya",
      onClick: renderMyTicketsView,
    }),
    el("button", {
      type: "button",
      className: "btn btn-ghost",
      text: "Buat booking baru",
      onClick: async () => {
        state.idempotencyKey = null;
        state.bookingFingerprint = "";
        await returnToWorkspace();
      },
    }),
  ]);
  ticketSection.appendChild(actions);

  const customerApkUrl = safeHttpsLink(getConfig().customerApkUrl);
  const apkBridge = el("div", { className: "apk-bridge-card" }, [
    el("h3", { text: "Mau diingatkan otomatis saat giliran hampir tiba?" }),
    el("p", {
      className: "muted",
      text: "Aplikasi Android Geges SmartBarber memberi pengingat sebelum giliranmu dan fitur ganti jadwal 1x gratis.",
    }),
    customerApkUrl
      ? el("div", { className: "action-row" }, [
          el("a", {
            className: "btn btn-primary btn-sm",
            href: customerApkUrl,
            target: "_blank",
            rel: "noopener noreferrer",
            text: "Unduh Aplikasi Android",
          }),
        ])
      : el("p", {
          className: "field-hint",
          text: "Tanyakan tautan APK resmi ke kasir atau pantau langsung di menu Tiket Saya ini.",
        }),
  ]);
  ticketSection.appendChild(apkBridge);
  activeTicketBanner?.classList.add("hidden");

  const expiresIso = payment?.expires_at || ticket.expires_at;
  if (!isVerified && !isExpired && !isPayAtShop && expiresIso) {
    const updateClock = () => {
      const remainMs = new Date(expiresIso).getTime() - Date.now();
      if (remainMs <= 0) {
        countdownEl.textContent = "00:00";
        clearInterval(state.countdownTimer);
        state.countdownTimer = null;
        return;
      }
      const totalSec = Math.floor(remainMs / 1000);
      const min = String(Math.floor(totalSec / 60)).padStart(2, "0");
      const sec = String(totalSec % 60).padStart(2, "0");
      countdownEl.textContent = `${min}:${sec}`;
    };
    updateClock();
    state.countdownTimer = setInterval(updateClock, 1000);
  }

  if (!isVerified && !isExpired) {
    state.pollTimer = setInterval(() => {
      if (document.visibilityState === "visible") {
        refreshTicketStatus();
      }
    }, 8000);
  }
}

async function refreshTicketStatus() {
  const session = getSession();
  const reservationId = state.activeTicket?.reservation_id || state.activeTicket?.id;
  if (!session?.accessToken || !reservationId) return;
  try {
    const { reservation, payment } = await fetchPaymentAndReservation(reservationId, session.accessToken);
    if (reservation) {
      state.activeTicket = {
        ...state.activeTicket,
        ...reservation,
        reservation_id: reservation.id,
      };
    }
    if (payment) {
      state.activePayment = payment;
    }
    renderTicketView();
  } catch {
    // Keep last visible ticket state on transient drop.
  }
}

async function loadSnapshot(dateKey = state.selectedDate) {
  if (!slug) return;
  setNotice(pageNotice, "Memuat data barbershop...");
  try {
    const data = await fetchShopSnapshot(slug, dateKey);
    if (!data) {
      workspaceSection.classList.add("hidden");
      setNotice(pageNotice, "Barbershop tidak ditemukan atau tanggal berada di luar jangkauan 14 hari.", "warn");
      return;
    }
    state.snapshot = data;
    state.selectedDate = data.queue_date || dateKey;
    setNotice(pageNotice, "");
    workspaceSection.classList.remove("hidden");
    renderShopHeader();
    renderAllSelection();
  } catch (err) {
    setNotice(pageNotice, err.message || "Gagal memuat data antrean.", "danger");
  }
}

async function showShopPicker() {
  pickerSection.classList.remove("hidden");
  workspaceSection.classList.add("hidden");
  setNotice(pageNotice, "Memuat daftar barbershop...");
  try {
    const shops = await fetchDirectory();
    clear(pickerList);
    setNotice(pageNotice, "");
    if (shops.length === 0) {
      setNotice(pageNotice, "Belum ada barbershop mitra aktif.");
      return;
    }
    for (const shop of shops) {
      const open = shop.is_open === true;
      pickerList.appendChild(
        el("article", { className: "agenda-band" }, [
          el("div", { className: "agenda-hours tabular", text: formatHours(shop.open_time, shop.close_time) }),
          el("div", { className: "agenda-main" }, [
            el("h2", { className: "agenda-name" }, [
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
          ]),
        ]),
      );
    }
  } catch (err) {
    setNotice(pageNotice, err.message || "Gagal memuat daftar toko.", "danger");
  }
}

payQrisBtn?.addEventListener("change", () => {
  state.paymentMethodUserTouched = true;
  state.paymentMethod = "qris";
  syncPaymentMethodUi();
});
payManualBtn?.addEventListener("change", () => {
  state.paymentMethodUserTouched = true;
  state.paymentMethod = "transfer_manual";
  syncPaymentMethodUi();
});
payCashBtn?.addEventListener("change", () => {
  state.paymentMethodUserTouched = true;
  state.paymentMethod = "cash";
  syncPaymentMethodUi();
});

googleSigninBtn?.addEventListener("click", async () => {
  setNotice(authNotice, "");
  googleSigninBtn.disabled = true;
  try {
    const providers = await ensureAuthProvidersLoaded();
    if (!providers.google) {
      if (emailAuthDetails) emailAuthDetails.open = true;
      setNotice(
        authNotice,
        "Login Google belum diaktifkan di Supabase Auth. Aktivasi Client Secret di dashboard Supabase atau gunakan email di bawah.",
        "warn",
      );
      return;
    }
    const { verifier, challenge } = await createPkceChallenge();
    const redirectTo = `${window.location.origin}/antrean/${slug ? `?toko=${encodeURIComponent(slug)}` : ""}`;
    saveOAuthPkceState({
      verifier,
      pendingBooking: state.pendingBookingAfterAuth,
      draft: {
        selectedDate: state.selectedDate,
        selectedServiceIds: [...state.selectedServiceIds],
        isSmartDispatch: state.isSmartDispatch,
        selectedBarberId: state.selectedBarberId,
        selectedSlotLabel: state.selectedSlotLabel,
        paymentMethod: state.paymentMethod,
        paymentMethodUserTouched: state.paymentMethodUserTouched,
        phone: phoneInput?.value || "",
        notes: notesInput?.value || "",
      },
    });
    const authUrl = buildGoogleOAuthUrl({ redirectTo, codeChallenge: challenge });
    window.location.assign(authUrl);
  } catch (err) {
    setNotice(authNotice, err.message || "Gagal memulai login Google.", "danger");
  } finally {
    googleSigninBtn.disabled = false;
  }
});

tabLoginBtn?.addEventListener("click", () => setAuthMode("login"));
tabSignupBtn?.addEventListener("click", () => setAuthMode("signup"));
openAuthBtn?.addEventListener("click", () => openAuthModal({ forBooking: false }));
myTicketsBtn?.addEventListener("click", () => renderMyTicketsView());
openActiveTicketBtn?.addEventListener("click", () => {
  const active = state.myBookings.find((b) => ACTIVE_TICKET_STATUSES.has(b.status));
  if (active) openStoredTicket(active);
});
authDialogClose?.addEventListener("click", () => closeAuthModal());
authDialog?.addEventListener("cancel", () => {
  state.pendingBookingAfterAuth = false;
});
authTogglePwBtn?.addEventListener("click", () => {
  if (!authPasswordInput) return;
  const showing = authPasswordInput.type === "text";
  authPasswordInput.type = showing ? "password" : "text";
  authTogglePwBtn.textContent = showing ? "Tampilkan" : "Sembunyikan";
  authTogglePwBtn.setAttribute("aria-pressed", showing ? "false" : "true");
});
logoutBtn?.addEventListener("click", async () => {
  clearSession();
  state.myBookings = [];
  state.activeTicket = null;
  state.activePayment = null;
  renderAuthBox();
  if (!myTicketsSection.classList.contains("hidden") || !ticketSection.classList.contains("hidden")) {
    await returnToWorkspace();
  }
});

async function submitBooking() {
  const session = getSession();
  if (!session?.accessToken) {
    openAuthModal({ forBooking: true });
    return;
  }

  const selectedServices = getSelectedServices();
  if (selectedServices.length === 0) {
    setNotice(submitNotice, "Pilih minimal satu layanan.", "warn");
    return;
  }
  if (!state.isSmartDispatch && !state.selectedBarberId) {
    setNotice(submitNotice, "Pilih kapster favorit atau aktifkan Kapster Tercepat.", "warn");
    return;
  }

  const { primary, additional } = selectPrimaryAndAdditional(selectedServices);
  const noteParts = [];
  const rawNote = notesInput.value.trim();
  if (rawNote) noteParts.push(rawNote.slice(0, 400));
  if (state.selectedSlotLabel) noteParts.push(`Preferensi jam: ${state.selectedSlotLabel} WIB`);
  const combinedNotes = noteParts.length > 0 ? noteParts.join(" | ").slice(0, 500) : null;

  const payload = {
    tenant_id: state.snapshot.tenant.id,
    service_id: primary.id,
    additional_services: additional.map((s) => ({ service_id: s.id, name: s.name })),
    queue_date: state.selectedDate,
    customer_name: session.user?.user_metadata?.full_name || session.user?.email?.split("@")[0] || "Pelanggan",
    customer_phone: phoneInput.value.trim() || null,
    notes: combinedNotes,
    booking_type: "online",
    is_smart_dispatch: state.isSmartDispatch,
    preferred_barber_id: state.isSmartDispatch ? null : state.selectedBarberId,
    payment_method: state.paymentMethod,
  };

  const fingerprint = JSON.stringify(payload);
  if (!state.idempotencyKey || state.bookingFingerprint !== fingerprint) {
    state.idempotencyKey = makeIdempotencyKey();
    state.bookingFingerprint = fingerprint;
  }

  submitBtn.disabled = true;
  setNotice(submitNotice, "");
  try {
    const result = await createOnlineBooking(payload, state.idempotencyKey, session.accessToken);
    state.activeTicket = {
      ...result,
      tenant_name: state.snapshot?.tenant?.name,
      payment_method: state.paymentMethod,
      service_name: result.service_name || primary.name,
    };
    state.activePayment = {
      id: result.payment_id,
      status: result.payment_status || "pending",
      payment_method: state.paymentMethod,
      amount: result.expected_amount,
      unique_code: result.unique_code,
      qris_dynamic_payload: result.qris_dynamic_payload,
      expires_at: result.expires_at,
    };
    state.bankInfo = null;
    if (
      state.paymentMethod === "transfer_manual" ||
      (state.paymentMethod === "qris" && !result.qris_dynamic_payload)
    ) {
      state.bankInfo = await fetchTenantBankInfo(state.snapshot.tenant.id, session.accessToken);
    }
    await loadMyBookings();
    renderTicketView();
  } catch (err) {
    setNotice(submitNotice, err.message || "Gagal menerbitkan tiket.", "danger");
  } finally {
    submitBtn.disabled = false;
  }
}

authForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  setNotice(authNotice, "");
  authSubmitBtn.disabled = true;
  const shouldContinueBooking = state.pendingBookingAfterAuth;
  try {
    const email = authEmailInput.value.trim();
    const password = authPasswordInput.value;
    if (state.authMode === "login") {
      await signIn(email, password);
      closeAuthModal({ clearPending: false });
      state.pendingBookingAfterAuth = false;
      await loadMyBookings();
      setNotice(authNotice, "");
      if (shouldContinueBooking) {
        await submitBooking();
      }
    } else {
      const fullName = authNameInput.value.trim();
      const res = await signUp(fullName, email, password);
      if (res.needsEmailConfirmation) {
        setNotice(
          authNotice,
          "Akun berhasil dibuat. Buka kotak masuk emailmu untuk klik tautan konfirmasi, lalu kembali ke tab Masuk. Pilihan layananmu tetap tersimpan.",
          "success",
        );
        setAuthMode("login");
      } else {
        closeAuthModal({ clearPending: false });
        state.pendingBookingAfterAuth = false;
        await loadMyBookings();
        if (shouldContinueBooking) {
          await submitBooking();
        }
      }
    }
    authPasswordInput.value = "";
  } catch (err) {
    setNotice(authNotice, err.message || "Autentikasi gagal.", "danger");
  } finally {
    authSubmitBtn.disabled = false;
  }
});

submitBtn?.addEventListener("click", async () => {
  const selectedServices = getSelectedServices();
  if (selectedServices.length === 0) {
    setNotice(submitNotice, "Pilih minimal satu layanan dulu.", "warn");
    return;
  }
  if (!state.isSmartDispatch && !state.selectedBarberId) {
    setNotice(submitNotice, "Pilih kapster favorit atau aktifkan Kapster Tercepat.", "warn");
    return;
  }
  await submitBooking();
});

refreshQueueBtn?.addEventListener("click", () => loadSnapshot(state.selectedDate));

async function init() {
  if (!isConfigured()) {
    renderAuthBox();
    setNotice(
      pageNotice,
      "Portal belum terhubung ke server Supabase. Isi SUPABASE_URL dan SUPABASE_ANON_KEY pada environment build.",
      "warn",
    );
    return;
  }
  const providersPromise = ensureAuthProvidersLoaded();
  const oauthResult = await completeOAuthCallbackFromUrl();
  if (oauthResult.handled) {
    const draft = oauthResult.state?.draft;
    if (draft && typeof draft === "object") {
      if (draft.selectedDate) state.selectedDate = draft.selectedDate;
      if (Array.isArray(draft.selectedServiceIds)) {
        state.selectedServiceIds = new Set(draft.selectedServiceIds);
      }
      if (typeof draft.isSmartDispatch === "boolean") {
        state.isSmartDispatch = draft.isSmartDispatch;
      }
      if (draft.selectedBarberId) state.selectedBarberId = draft.selectedBarberId;
      if (typeof draft.selectedSlotLabel === "string") {
        state.selectedSlotLabel = draft.selectedSlotLabel;
      }
      if (typeof draft.paymentMethod === "string") {
        state.paymentMethod = draft.paymentMethod;
      }
      if (typeof draft.paymentMethodUserTouched === "boolean") {
        state.paymentMethodUserTouched = draft.paymentMethodUserTouched;
      }
      if (phoneInput && typeof draft.phone === "string") phoneInput.value = draft.phone;
      if (notesInput && typeof draft.notes === "string") notesInput.value = draft.notes;
    }
    if (!oauthResult.ok && oauthResult.error) {
      setNotice(pageNotice, oauthResult.error, "danger");
    }
  }
  if (getSession()?.accessToken) {
    await refreshAuthSession();
  }
  renderAuthBox();
  if (!slug) {
    await Promise.all([showShopPicker(), loadMyBookings(), providersPromise]);
    return;
  }
  await Promise.all([loadSnapshot(state.selectedDate), providersPromise]);
  await loadMyBookings();
  if (
    oauthResult.handled &&
    oauthResult.ok &&
    oauthResult.state?.pendingBooking &&
    getSelectedServices().length > 0
  ) {
    await submitBooking();
  }
  state.liveRefreshTimer = setInterval(() => {
    if (
      document.visibilityState === "visible" &&
      !state.activeTicket &&
      myTicketsSection.classList.contains("hidden")
    ) {
      loadSnapshot(state.selectedDate);
    }
  }, 30000);
}

init();
