import { clearSession, deleteAccountPermanent, getSession, signIn } from "./api.js";
import { buildWhatsAppUrl, isConfigured } from "./config.js";
import { setNotice } from "./dom.js";

const authStep = document.getElementById("delete-auth-step");
const confirmStep = document.getElementById("delete-confirm-step");
const doneStep = document.getElementById("delete-done-step");
const noticeEl = document.getElementById("delete-notice");

const loginForm = document.getElementById("delete-login-form");
const emailInput = document.getElementById("delete-email");
const passwordInput = document.getElementById("delete-password");
const loginBtn = document.getElementById("delete-login-btn");

const activeEmailEl = document.getElementById("delete-active-email");
const logoutBtn = document.getElementById("delete-logout-btn");
const confirmForm = document.getElementById("delete-confirm-form");
const confirmInput = document.getElementById("delete-confirm-input");
const understandCheck = document.getElementById("delete-understand-check");
const executeBtn = document.getElementById("delete-execute-btn");
const waFallback = document.getElementById("delete-wa-link");

if (waFallback) {
  const href = buildWhatsAppUrl("Halo dukungan Geges SmartBarber, saya ingin meminta bantuan penghapusan akun.");
  if (href) {
    waFallback.setAttribute("href", href);
    waFallback.classList.remove("hidden");
  }
}

function syncUI() {
  const session = getSession();
  if (session?.accessToken) {
    authStep.classList.add("hidden");
    confirmStep.classList.remove("hidden");
    activeEmailEl.textContent = session.user?.email || "Akun terverifikasi";
  } else {
    authStep.classList.remove("hidden");
    confirmStep.classList.add("hidden");
  }
  syncExecuteEnabled();
}

function syncExecuteEnabled() {
  const matches = confirmInput.value.trim().toUpperCase() === "HAPUS";
  executeBtn.disabled = !(matches && understandCheck.checked);
}

if (!isConfigured()) {
  setNotice(
    noticeEl,
    "Formulir hapus akun web belum terhubung ke server Supabase pada build ini. Gunakan menu Hapus Akun di dalam aplikasi atau hubungi dukungan resmi.",
    "warn",
  );
  loginBtn.disabled = true;
}

loginForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  setNotice(noticeEl, "");
  loginBtn.disabled = true;
  try {
    await signIn(emailInput.value.trim(), passwordInput.value);
    passwordInput.value = "";
    syncUI();
  } catch (err) {
    setNotice(noticeEl, err.message || "Gagal masuk.", "danger");
  } finally {
    loginBtn.disabled = false;
  }
});

logoutBtn?.addEventListener("click", () => {
  clearSession();
  confirmInput.value = "";
  understandCheck.checked = false;
  setNotice(noticeEl, "");
  syncUI();
});

confirmInput?.addEventListener("input", syncExecuteEnabled);
understandCheck?.addEventListener("change", syncExecuteEnabled);

confirmForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const session = getSession();
  if (!session?.accessToken) {
    syncUI();
    return;
  }
  const confirmation = confirmInput.value.trim().toUpperCase();
  if (confirmation !== "HAPUS" || !understandCheck.checked) {
    setNotice(noticeEl, "Centang pernyataan dan ketik HAPUS untuk melanjutkan.", "warn");
    return;
  }

  executeBtn.disabled = true;
  setNotice(noticeEl, "");
  try {
    await deleteAccountPermanent(confirmation, session.accessToken);
    confirmStep.classList.add("hidden");
    authStep.classList.add("hidden");
    doneStep.classList.remove("hidden");
  } catch (err) {
    setNotice(noticeEl, err.message || "Penghapusan akun gagal.", "danger");
    syncExecuteEnabled();
  }
});

syncUI();
