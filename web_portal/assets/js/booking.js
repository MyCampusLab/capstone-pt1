import {
  clearSession,
  createOnlineBooking,
  fetchDirectory,
  fetchPaymentAndReservation,
  fetchShopSnapshot,
  fetchTenantBankInfo,
  getSession,
  signIn,
  signUp,
  uploadPaymentProof,
} from "./api.js";
import { isConfigured } from "./config.js";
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
  authMode: "login",
  idempotencyKey: null,
  bookingFingerprint: "",
  activeTicket: null,
  activePayment: null,
  bankInfo: null,
  countdownTimer: null,
  pollTimer: null,
  liveRefreshTimer: null,
};

const pickerSection = document.getElementById("shop-picker-section");
const pickerList = document.getElementById("shop-picker-list");
const workspaceSection = document.getElementById("booking-workspace");
const ticketSection = document.getElementById("ticket-section");
const pageNotice = document.getElementById("booking-notice");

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

const authLoggedOut = document.getElementById("auth-logged-out");
const authLoggedIn = document.getElementById("auth-logged-in");
const authEmailLabel = document.getElementById("auth-email-label");
const logoutBtn = document.getElementById("auth-logout-btn");
const tabLoginBtn = document.getElementById("tab-login-btn");
const tabSignupBtn = document.getElementById("tab-signup-btn");
const signupNameWrap = document.getElementById("signup-name-wrap");
const authForm = document.getElementById("inline-auth-form");
const authNameInput = document.getElementById("auth-name");
const authEmailInput = document.getElementById("auth-email");
const authPasswordInput = document.getElementById("auth-password");
const authSubmitBtn = document.getElementById("auth-submit-btn");
const authNotice = document.getElementById("auth-notice");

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

function renderAuthBox() {
  const session = getSession();
  if (session?.accessToken) {
    authLoggedOut.classList.add("hidden");
    authLoggedIn.classList.remove("hidden");
    const email = session.user?.email || "Pelanggan masuk";
    authEmailLabel.textContent = email;
  } else {
    authLoggedOut.classList.remove("hidden");
    authLoggedIn.classList.add("hidden");
  }
}

function setAuthMode(mode) {
  state.authMode = mode;
  tabLoginBtn.setAttribute("aria-selected", mode === "login" ? "true" : "false");
  tabSignupBtn.setAttribute("aria-selected", mode === "signup" ? "true" : "false");
  signupNameWrap.classList.toggle("hidden", mode !== "signup");
  authSubmitBtn.textContent = mode === "login" ? "Masuk" : "Daftar & lanjutkan";
  setNotice(authNotice, "");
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

  for (const svc of services) {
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
              ? `${svc.description} (${svc.base_duration_min} mnt dasar)`
              : `${svc.service_group || "Layanan"} · ${svc.base_duration_min} mnt dasar`,
          }),
        ]),
      ]),
      el("span", { className: "option-price", text: priceLabel }),
    ]);
    serviceListEl.appendChild(row);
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
          el("span", { className: "option-title", text: "Antrean Tercepat (Smart Dispatch)" }),
          el("span", {
            className: "option-desc",
            text: "Sistem memilih kapster yang selesai paling cepat tanpa biaya pilih kapster.",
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
        ? `Sedang jeda (${breakLabel}) — kembali sebentar lagi`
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
  if (!allowPayAtShop && state.paymentMethod === "cash") {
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
  document.title = `${tenant.name} — Antrean & Booking | Geges SmartBarber`;
  shopMetaEl.textContent = `${tenant.address || "Tegal"} | Buka ${tenant.open_time}–${tenant.close_time} WIB`;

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

  const countdownEl = el("span", { className: "mono", text: "--:--" });
  const feedbackEl = el("div", { className: "notice hidden", role: "status", "aria-live": "polite" });

  const headerPanel = el("div", { className: "panel panel-accent" }, [
    el("div", { className: "shop-title-row" }, [
      el("h2", { text: `Tiket ${ticket.ticket_number || "-"}` }),
      el("span", { className: `badge ${statusMeta.cls}`, text: statusMeta.label }),
    ]),
    el("p", {
      className: "muted",
      text: `${state.snapshot?.tenant?.name || "Barbershop"} | ${ticket.barber_name || "Kapster"} (Kursi ${ticket.chair_number || 1})`,
    }),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Layanan utama" }),
      el("strong", { text: ticket.service_name || "Layanan" }),
    ]),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Perkiraan mulai" }),
      el("span", { className: "mono", text: formatWibTime(ticket.estimated_start_time) }),
    ]),
    el("div", { className: "summary-line" }, [
      el("span", { text: "Durasi Fuzzy Sugeno" }),
      el("span", { className: "mono", text: `~${ticket.estimated_duration || 30} mnt` }),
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
    } else if (state.bankInfo?.bank_account_info) {
      const b = state.bankInfo.bank_account_info;
      const bankText = [
        b.bank_name || b.bank || "",
        b.account_number || b.number || "",
        b.account_holder || b.holder_name || b.name || "",
      ]
        .filter(Boolean)
        .join(" | ");
      payPanel.appendChild(
        el("div", { className: "notice" }, [
          el("strong", { text: "Rekening tujuan: " }),
          document.createTextNode(bankText || "Hubungi kasir toko untuk detail rekening."),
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
      className: "btn btn-ghost",
      text: "Buat booking baru",
      onClick: async () => {
        stopTicketTimers();
        state.activeTicket = null;
        state.activePayment = null;
        state.idempotencyKey = null;
        state.bookingFingerprint = "";
        ticketSection.classList.add("hidden");
        workspaceSection.classList.remove("hidden");
        await loadSnapshot(state.selectedDate);
      },
    }),
  ]);
  ticketSection.appendChild(actions);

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
  try {
    const shops = await fetchDirectory();
    clear(pickerList);
    if (shops.length === 0) {
      setNotice(pageNotice, "Belum ada barbershop mitra aktif.");
      return;
    }
    for (const shop of shops) {
      pickerList.appendChild(
        el("article", { className: "ledger-row" }, [
          el("div", { className: "ledger-row-main" }, [
            el("h2", { className: "shop-name", text: shop.name }),
            el("p", { className: "shop-address", text: shop.address || "Tegal" }),
          ]),
          el("div", { className: "ledger-row-actions" }, [
            el("a", {
              className: "btn btn-primary",
              href: `/antrean/?toko=${encodeURIComponent(shop.slug)}`,
              text: "Buka antrean",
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
  state.paymentMethod = "qris";
  syncPaymentMethodUi();
});
payManualBtn?.addEventListener("change", () => {
  state.paymentMethod = "transfer_manual";
  syncPaymentMethodUi();
});
payCashBtn?.addEventListener("change", () => {
  state.paymentMethod = "cash";
  syncPaymentMethodUi();
});

tabLoginBtn?.addEventListener("click", () => setAuthMode("login"));
tabSignupBtn?.addEventListener("click", () => setAuthMode("signup"));
logoutBtn?.addEventListener("click", () => {
  clearSession();
  renderAuthBox();
});

authForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  setNotice(authNotice, "");
  authSubmitBtn.disabled = true;
  try {
    const email = authEmailInput.value.trim();
    const password = authPasswordInput.value;
    if (state.authMode === "login") {
      await signIn(email, password);
      renderAuthBox();
      setNotice(authNotice, "");
    } else {
      const fullName = authNameInput.value.trim();
      const res = await signUp(fullName, email, password);
      if (res.needsEmailConfirmation) {
        setNotice(
          authNotice,
          "Akun dibuat. Buka email konfirmasi lalu klik tab Masuk untuk menyelesaikan booking.",
          "success",
        );
        setAuthMode("login");
      } else {
        renderAuthBox();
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
  const session = getSession();
  if (!session?.accessToken) {
    setNotice(submitNotice, "Masuk atau daftar akun dulu pada bagian Akun Pemesan di atas.", "warn");
    authEmailInput.focus();
    return;
  }

  const selectedServices = getSelectedServices();
  if (selectedServices.length === 0) {
    setNotice(submitNotice, "Pilih minimal satu layanan.", "warn");
    return;
  }
  if (!state.isSmartDispatch && !state.selectedBarberId) {
    setNotice(submitNotice, "Pilih kapster favorit atau aktifkan Antrean Tercepat.", "warn");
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
    if (state.paymentMethod === "transfer_manual") {
      state.bankInfo = await fetchTenantBankInfo(state.snapshot.tenant.id, session.accessToken);
    }
    renderTicketView();
  } catch (err) {
    setNotice(submitNotice, err.message || "Gagal menerbitkan tiket.", "danger");
  } finally {
    submitBtn.disabled = false;
  }
});

refreshQueueBtn?.addEventListener("click", () => loadSnapshot(state.selectedDate));

async function init() {
  renderAuthBox();
  if (!isConfigured()) {
    setNotice(
      pageNotice,
      "Portal belum terhubung ke server Supabase. Isi SUPABASE_URL dan SUPABASE_ANON_KEY pada environment build.",
      "warn",
    );
    return;
  }
  if (!slug) {
    await showShopPicker();
    return;
  }
  await loadSnapshot(state.selectedDate);
  state.liveRefreshTimer = setInterval(() => {
    if (document.visibilityState === "visible" && !state.activeTicket) {
      loadSnapshot(state.selectedDate);
    }
  }, 30000);
}

init();
