import {
  buildGoogleOAuthUrl,
  clearSession,
  completeOAuthCallbackFromUrl,
  createPkceChallenge,
  deleteAccountPermanent,
  fetchAuthProviders,
  getSession,
  saveOAuthPkceState,
  signIn,
} from "./api.js";
import { buildWhatsAppUrl, isConfigured } from "./config.js";
import { setNotice } from "./dom.js";

const authStep = document.getElementById("delete-auth-step");
const confirmStep = document.getElementById("delete-confirm-step");
const doneStep = document.getElementById("delete-done-step");
const noticeEl = document.getElementById("delete-notice");

const googleBtn = document.getElementById("delete-google-btn");
const googleHint = document.getElementById("delete-google-hint");
const emailDetails = document.getElementById("delete-email-details");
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
  if (googleBtn) googleBtn.disabled = true;
  if (loginBtn) loginBtn.disabled = true;
  if (emailDetails) emailDetails.open = true;
}

let authProviders = { loaded: false, google: false };

async function ensureDeleteProvidersLoaded() {
  if (authProviders.loaded) return authProviders;
  if (!isConfigured()) {
    authProviders = { loaded: true, google: false };
    return authProviders;
  }
  try {
    const res = await fetchAuthProviders();
    authProviders = { loaded: true, google: Boolean(res.google) };
  } catch {
    authProviders = { loaded: true, google: false };
  }
  if (!authProviders.google) {
    if (emailDetails) emailDetails.open = true;
    if (googleHint) {
      googleHint.textContent =
        "Menunggu aktivasi Google OAuth di Supabase. Gunakan email di bawah sementara.";
    }
  }
  return authProviders;
}

googleBtn?.addEventListener("click", async () => {
  setNotice(noticeEl, "");
  googleBtn.disabled = true;
  try {
    const providers = await ensureDeleteProvidersLoaded();
    if (!providers.google) {
      if (emailDetails) emailDetails.open = true;
      setNotice(
        noticeEl,
        "Login Google belum diaktifkan di Supabase Auth. Aktivasi Client Secret di dashboard Supabase atau gunakan email di bawah.",
        "warn",
      );
      return;
    }
    const { verifier, challenge } = await createPkceChallenge();
    saveOAuthPkceState({ verifier, purpose: "delete-account" });
    window.location.assign(
      buildGoogleOAuthUrl({
        redirectTo: `${window.location.origin}/hapus-akun/`,
        codeChallenge: challenge,
      }),
    );
  } catch (err) {
    setNotice(noticeEl, err.message || "Gagal memulai verifikasi Google.", "danger");
  } finally {
    googleBtn.disabled = false;
  }
});

loginForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  setNotice(noticeEl, "");
  loginBtn.disabled = true;
  try {
    await signIn(emailInput.value.trim(), passwordInput.value);
    passwordInput.value = "";
    async function init() {
  if (isConfigured()) {
    const providersPromise = ensureDeleteProvidersLoaded();
    const oauthResult = await completeOAuthCallbackFromUrl();
    if (oauthResult.handled && !oauthResult.ok && oauthResult.error) {
      setNotice(noticeEl, oauthResult.error, "danger");
    }
    await providersPromise;
  }
  syncUI();
}

init();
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
  async function init() {
  if (isConfigured()) {
    const providersPromise = ensureDeleteProvidersLoaded();
    const oauthResult = await completeOAuthCallbackFromUrl();
    if (oauthResult.handled && !oauthResult.ok && oauthResult.error) {
      setNotice(noticeEl, oauthResult.error, "danger");
    }
    await providersPromise;
  }
  syncUI();
}

init();
});

confirmInput?.addEventListener("input", syncExecuteEnabled);
understandCheck?.addEventListener("change", syncExecuteEnabled);

confirmForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const session = getSession();
  if (!session?.accessToken) {
    async function init() {
  if (isConfigured()) {
    const providersPromise = ensureDeleteProvidersLoaded();
    const oauthResult = await completeOAuthCallbackFromUrl();
    if (oauthResult.handled && !oauthResult.ok && oauthResult.error) {
      setNotice(noticeEl, oauthResult.error, "danger");
    }
    await providersPromise;
  }
  syncUI();
}

init();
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

async function init() {
  if (isConfigured()) {
    const providersPromise = ensureDeleteProvidersLoaded();
    const oauthResult = await completeOAuthCallbackFromUrl();
    if (oauthResult.handled && !oauthResult.ok && oauthResult.error) {
      setNotice(noticeEl, oauthResult.error, "danger");
    }
    await providersPromise;
  }
  syncUI();
}

init();
