import { getConfig, isConfigured } from "./config.js";

const SESSION_STORAGE_KEY = "geges_web_session_v1";
const OAUTH_PKCE_STORAGE_KEY = "geges_oauth_pkce_v1";

// Keep auth tokens strictly in module memory + tab-scoped sessionStorage (never localStorage).
let memorySession = null;

function persistSession(session) {
  memorySession = session;
  try {
    if (typeof globalThis.sessionStorage === "undefined") return;
    if (session) {
      globalThis.sessionStorage.setItem(SESSION_STORAGE_KEY, JSON.stringify(session));
    } else {
      globalThis.sessionStorage.removeItem(SESSION_STORAGE_KEY);
    }
  } catch {
    // Ignore storage failures in restricted browsing modes.
  }
}

function hydrateSession() {
  try {
    if (typeof globalThis.sessionStorage === "undefined") return null;
    const raw = globalThis.sessionStorage.getItem(SESSION_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed === "object" && typeof parsed.accessToken === "string" && parsed.accessToken) {
      return parsed;
    }
  } catch {
    // Corrupt session entry is ignored safely.
  }
  return null;
}

function buildSession(data) {
  const expiresIn = Number(data?.expires_in || 3600);
  const expiresAt = Number.isFinite(Number(data?.expires_at))
    ? Number(data.expires_at)
    : Math.floor(Date.now() / 1000) + Math.max(60, expiresIn);
  return {
    accessToken: data.access_token,
    refreshToken: typeof data.refresh_token === "string" ? data.refresh_token : null,
    expiresAt,
    user: data.user || null,
  };
}

export function getSession() {
  if (!memorySession) {
    memorySession = hydrateSession();
  }
  return memorySession;
}

export function clearSession() {
  persistSession(null);
}

function requireConfig(cfgOverride) {
  const cfg = cfgOverride || getConfig();
  if (!isConfigured(cfg)) {
    const err = new Error("Koneksi Supabase belum dikonfigurasi pada deployment ini.");
    err.code = "unconfigured";
    throw err;
  }
  return cfg;
}

function jsonHeaders(cfg, accessToken = "", extra = {}) {
  return {
    apikey: cfg.supabaseAnonKey,
    Authorization: `Bearer ${accessToken || cfg.supabaseAnonKey}`,
    "Content-Type": "application/json",
    ...extra,
  };
}

async function parseJsonSafe(response) {
  const text = await response.text();
  if (!text) return null;
  try {
    return JSON.parse(text);
  } catch {
    return { raw: text };
  }
}

export function mapAuthError(rawCode) {
  const code = String(rawCode || "").toLowerCase();
  if (code.includes("unsupported provider") || code.includes("provider is not enabled")) {
    return "Login Google belum diaktifkan di server Supabase. Gunakan masuk lewat email di bawah.";
  }
  if (code.includes("access_denied") || code.includes("cancelled")) {
    return "Masuk dengan Google dibatalkan.";
  }
  if (code.includes("invalid_grant") || code.includes("pkce") || code.includes("code verifier")) {
    return "Sesi tautan Google kedaluwarsa. Klik Lanjutkan dengan Google sekali lagi.";
  }
  if (code.includes("invalid login credentials") || code.includes("invalid_credentials")) {
    return "Email atau kata sandi tidak cocok.";
  }
  if (code.includes("email not confirmed")) {
    return "Email belum dikonfirmasi. Buka tautan konfirmasi di kotak masuk email kamu.";
  }
  if (code.includes("user already registered") || code.includes("already exists")) {
    return "Email ini sudah terdaftar. Gunakan tab Masuk.";
  }
  if (code.includes("password")) {
    return "Kata sandi minimal 8 karakter.";
  }
  if (code.includes("rate limit") || code.includes("too many")) {
    return "Terlalu banyak percobaan. Tunggu beberapa saat lalu coba lagi.";
  }
  return "Autentikasi gagal. Periksa koneksi dan coba kembali.";
}

export function mapBookingError(rawCode) {
  const code = String(rawCode || "").trim().toLowerCase();
  switch (code) {
    case "tenant_closed":
      return "Barbershop sedang tutup dan belum menerima pesanan online.";
    case "no_available_barber":
      return "Tidak ada kapster aktif pada tanggal ini. Pilih hari atau kapster lain.";
    case "unique_code_exhausted":
      return "Slot nominal unik sedang penuh. Coba beberapa menit lagi.";
    case "invalid_tenant_qris":
      return "QRIS toko belum dikonfigurasi. Gunakan metode Transfer Manual.";
    case "past_queue_date_not_allowed":
      return "Tanggal booking tidak boleh di masa lalu.";
    case "invalid_additional_service":
      return "Salah satu layanan tambahan tidak tersedia. Muat ulang halaman.";
    case "too_many_additional_services":
      return "Maksimal 10 layanan tambahan dalam satu transaksi.";
    case "additional_services_too_large":
      return "Data layanan tambahan terlalu besar.";
    case "invalid_qris_amount":
      return "Nominal QRIS tidak valid. Pilih Transfer Manual.";
    case "resource_not_found":
      return "Barbershop atau layanan sudah tidak aktif. Muat ulang halaman.";
    case "cash_not_allowed_for_online_booking":
      return "Barbershop ini belum mengaktifkan Mode Solo (Bayar di Toko). Pilih QRIS atau Transfer Manual.";
    case "subscription_readonly":
      return "Barbershop sedang dalam mode baca-saja sementara dan belum menerima booking baru.";
    case "preferred_barber_id_required":
      return "Pilih kapster favorit terlebih dahulu.";
    case "idempotency_key_conflict":
      return "Permintaan booking bentrok dengan detail sebelumnya. Ulangi booking.";
    case "invalid_idempotency_key":
      return "Kode idempotensi tidak valid. Muat ulang halaman.";
    case "forbidden_walk_in":
      return "Akses walk-in hanya untuk staf toko.";
    case "unauthorized":
    case "missing_token":
    case "invalid_token":
      return "Sesi login berakhir. Masuk kembali untuk melanjutkan.";
    default:
      return "Booking gagal diproses. Coba kembali beberapa saat lagi.";
  }
}

export function mapDeleteError(rawCode) {
  const code = String(rawCode || "").trim().toLowerCase();
  switch (code) {
    case "invalid_confirmation":
      return "Ketik HAPUS dengan benar untuk mengonfirmasi penghapusan.";
    case "super_admin_cannot_self_delete":
      return "Akun Super Admin tidak dapat dihapus mandiri demi keamanan sistem.";
    case "sole_owner_cannot_delete":
      return "Kamu satu-satunya pemilik aktif barbershop ini. Tambahkan pemilik lain atau nonaktifkan toko terlebih dahulu.";
    case "active_booking_blocks_delete":
      return "Selesaikan atau batalkan antrean aktif kamu sebelum menghapus akun.";
    case "unauthorized":
    case "missing_token":
    case "invalid_token":
      return "Sesi login tidak valid atau sudah berakhir. Masuk kembali.";
    case "delete_account_failed":
      return "Penghapusan akun gagal di server. Coba lagi atau hubungi dukungan WhatsApp.";
    default:
      return "Permintaan hapus akun gagal diproses. Periksa koneksi lalu coba lagi.";
  }
}

export async function fetchDirectory({ fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/rest/v1/rpc/get_public_barbershops_directory`, {
    method: "POST",
    headers: jsonHeaders(cfg),
    body: JSON.stringify({}),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    throw new Error("Gagal memuat daftar barbershop aktif.");
  }
  return Array.isArray(data) ? data : [];
}

export async function fetchShopSnapshot(slug, queueDate = null, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/rest/v1/rpc/get_public_tenant_queue_snapshot`, {
    method: "POST",
    headers: jsonHeaders(cfg),
    body: JSON.stringify({
      p_tenant_slug: String(slug || "").trim().toLowerCase(),
      p_queue_date: queueDate || null,
    }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    throw new Error("Gagal memuat antrean barbershop.");
  }
  return data;
}

function toBase64Url(bytes) {
  let bin = "";
  for (let i = 0; i < bytes.length; i += 1) {
    bin += String.fromCharCode(bytes[i]);
  }
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export async function fetchAuthProviders({ fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/settings`, {
    method: "GET",
    headers: { apikey: cfg.supabaseAnonKey },
  });
  const data = await parseJsonSafe(res);
  if (!res.ok || !data || typeof data !== "object") {
    throw new Error("Gagal memeriksa metode login server.");
  }
  return {
    google: Boolean(data?.external?.google),
    email: data?.external?.email !== false,
  };
}

export async function createPkceChallenge() {
  const bytes = new Uint8Array(48);
  globalThis.crypto.getRandomValues(bytes);
  const verifier = toBase64Url(bytes);
  const digest = await globalThis.crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(verifier),
  );
  const challenge = toBase64Url(new Uint8Array(digest));
  return { verifier, challenge };
}

export function buildGoogleOAuthUrl({ redirectTo, codeChallenge, config } = {}) {
  const cfg = requireConfig(config);
  const url = new URL(`${cfg.supabaseUrl}/auth/v1/authorize`);
  url.searchParams.set("provider", "google");
  url.searchParams.set("redirect_to", redirectTo);
  url.searchParams.set("code_challenge", codeChallenge);
  url.searchParams.set("code_challenge_method", "s256");
  url.searchParams.set("prompt", "select_account");
  return url.toString();
}

export function saveOAuthPkceState(payload) {
  try {
    if (typeof globalThis.sessionStorage === "undefined") return;
    globalThis.sessionStorage.setItem(
      OAUTH_PKCE_STORAGE_KEY,
      JSON.stringify({ ...payload, createdAt: Date.now() }),
    );
  } catch {
    // Ignore storage failures in restricted browsing modes.
  }
}

export function consumeOAuthPkceState() {
  try {
    if (typeof globalThis.sessionStorage === "undefined") return null;
    const raw = globalThis.sessionStorage.getItem(OAUTH_PKCE_STORAGE_KEY);
    globalThis.sessionStorage.removeItem(OAUTH_PKCE_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object") return null;
    if (!parsed.createdAt || Date.now() - Number(parsed.createdAt) > 15 * 60 * 1000) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export async function exchangeOAuthPkceCode(
  authCode,
  codeVerifier,
  { fetchImpl = fetch, config } = {},
) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/token?grant_type=pkce`, {
    method: "POST",
    headers: {
      apikey: cfg.supabaseAnonKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      auth_code: String(authCode || "").trim(),
      code_verifier: String(codeVerifier || "").trim(),
    }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok || !data?.access_token) {
    const msg = data?.error_description || data?.msg || data?.error || "pkce_exchange_failed";
    const err = new Error(mapAuthError(msg));
    err.code = data?.error_code || data?.error || "pkce_exchange_failed";
    throw err;
  }
  const session = buildSession(data);
  persistSession(session);
  return session;
}

function cleanOAuthParamsFromUrl() {
  if (typeof window === "undefined" || !window.history?.replaceState) return;
  const cleanUrl = new URL(window.location.href);
  cleanUrl.searchParams.delete("code");
  cleanUrl.searchParams.delete("state");
  cleanUrl.searchParams.delete("error");
  cleanUrl.searchParams.delete("error_code");
  cleanUrl.searchParams.delete("error_description");
  cleanUrl.hash = "";
  window.history.replaceState({}, document.title, cleanUrl.pathname + cleanUrl.search);
}

export async function completeOAuthCallbackFromUrl({ fetchImpl = fetch, config } = {}) {
  if (typeof window === "undefined") {
    return { handled: false, ok: false, state: null };
  }
  const searchParams = new URLSearchParams(window.location.search);
  const hashRaw = window.location.hash.startsWith("#")
    ? window.location.hash.slice(1)
    : window.location.hash;
  const hashParams = new URLSearchParams(hashRaw);

  const errCode = searchParams.get("error") || hashParams.get("error") || "";
  const errDesc =
    searchParams.get("error_description") || hashParams.get("error_description") || "";
  if (errCode || errDesc) {
    const saved = consumeOAuthPkceState();
    cleanOAuthParamsFromUrl();
    return { handled: true, ok: false, error: mapAuthError(errDesc || errCode), state: saved };
  }

  const code = searchParams.get("code");
  if (code) {
    const saved = consumeOAuthPkceState();
    cleanOAuthParamsFromUrl();
    if (!saved?.verifier) {
      return {
        handled: true,
        ok: false,
        error: mapAuthError("code verifier missing"),
        state: saved,
      };
    }
    try {
      const session = await exchangeOAuthPkceCode(code, saved.verifier, { fetchImpl, config });
      return { handled: true, ok: true, session, state: saved };
    } catch (err) {
      return {
        handled: true,
        ok: false,
        error: err.message || mapAuthError("invalid_grant"),
        state: saved,
      };
    }
  }

  const hashAccessToken = hashParams.get("access_token");
  if (hashAccessToken) {
    const saved = consumeOAuthPkceState();
    const refreshToken = hashParams.get("refresh_token") || null;
    const expiresIn = Number(hashParams.get("expires_in") || 3600);
    cleanOAuthParamsFromUrl();
    try {
      const cfg = requireConfig(config);
      const userRes = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/user`, {
        method: "GET",
        headers: {
          apikey: cfg.supabaseAnonKey,
          Authorization: `Bearer ${hashAccessToken}`,
        },
      });
      const user = userRes.ok ? await parseJsonSafe(userRes) : null;
      const session = buildSession({
        access_token: hashAccessToken,
        refresh_token: refreshToken,
        expires_in: expiresIn,
        user,
      });
      persistSession(session);
      return { handled: true, ok: true, session, state: saved };
    } catch (err) {
      return {
        handled: true,
        ok: false,
        error: err.message || "Gagal menyelesaikan sesi login Google.",
        state: saved,
      };
    }
  }

  return { handled: false, ok: false, state: null };
}

export async function signIn(email, password, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: {
      apikey: cfg.supabaseAnonKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ email: String(email || "").trim(), password }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok || !data?.access_token) {
    const msg = data?.error_description || data?.msg || data?.error || "";
    const err = new Error(mapAuthError(msg));
    err.code = data?.error_code || data?.error || "auth_failed";
    throw err;
  }
  const session = buildSession(data);
  persistSession(session);
  return session;
}

export async function signUp(fullName, email, password, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/signup`, {
    method: "POST",
    headers: {
      apikey: cfg.supabaseAnonKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      email: String(email || "").trim(),
      password,
      data: { full_name: String(fullName || "").trim() },
    }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    const msg = data?.error_description || data?.msg || data?.error || "";
    const err = new Error(mapAuthError(msg));
    err.code = data?.error_code || data?.error || "signup_failed";
    throw err;
  }
  if (data?.access_token) {
    const session = buildSession(data);
    persistSession(session);
    return { needsEmailConfirmation: false, session };
  }
  return { needsEmailConfirmation: true, session: null };
}

export async function refreshAuthSession({ fetchImpl = fetch, config } = {}) {
  const current = getSession();
  if (!current?.accessToken) return null;
  const nowSec = Math.floor(Date.now() / 1000);
  const needsRefresh = !current.expiresAt || current.expiresAt - nowSec <= 60;
  if (!needsRefresh) return current;
  if (!current.refreshToken) {
    clearSession();
    return null;
  }
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/auth/v1/token?grant_type=refresh_token`, {
    method: "POST",
    headers: {
      apikey: cfg.supabaseAnonKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ refresh_token: current.refreshToken }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok || !data?.access_token) {
    if (res.status === 400 || res.status === 401) {
      clearSession();
      return null;
    }
    return current;
  }
  const next = buildSession(data);
  persistSession(next);
  return next;
}

export async function fetchMyBookings(userId, token, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const select = [
    "id",
    "tenant_id",
    "tenant_name",
    "barber_name",
    "chair_number",
    "service_name",
    "queue_date",
    "ticket_number",
    "status",
    "charged_price",
    "estimated_duration",
    "estimated_start_time",
    "checkin_qr_token",
    "expires_at",
    "payment_id",
    "payment_method",
    "unique_code",
    "payment_amount",
    "payment_status",
    "proof_locked",
    "payment_rejection_reason",
    "payment_expires_at",
    "created_at",
  ].join(",");
  const url = `${cfg.supabaseUrl}/rest/v1/v_customer_bookings?customer_id=eq.${encodeURIComponent(userId)}&select=${select}&order=created_at.desc&limit=20`;
  const res = await fetchImpl(url, {
    method: "GET",
    headers: jsonHeaders(cfg, token),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    const err = new Error("Gagal memuat daftar tiket kamu.");
    err.status = res.status;
    throw err;
  }
  return Array.isArray(data) ? data : [];
}

export async function fetchTenantBankInfo(tenantId, token, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const url = `${cfg.supabaseUrl}/rest/v1/tenants?id=eq.${encodeURIComponent(tenantId)}&select=id,name,phone,bank_account_info`;
  const res = await fetchImpl(url, {
    method: "GET",
    headers: jsonHeaders(cfg, token),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok || !Array.isArray(data) || data.length === 0) return null;
  return data[0];
}

export async function createOnlineBooking(payload, idempotencyKey, token, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const extra = idempotencyKey ? { "Idempotency-Key": idempotencyKey } : {};
  const res = await fetchImpl(`${cfg.supabaseUrl}/functions/v1/book-queue`, {
    method: "POST",
    headers: jsonHeaders(cfg, token, extra),
    body: JSON.stringify(payload),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    const err = new Error(mapBookingError(data?.error));
    err.code = data?.error || "booking_failed";
    err.status = res.status;
    throw err;
  }
  return data;
}

export async function fetchPaymentAndReservation(reservationId, token, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const headers = jsonHeaders(cfg, token);
  const [resRes, payRes] = await Promise.all([
    fetchImpl(
      `${cfg.supabaseUrl}/rest/v1/queue_reservations?id=eq.${encodeURIComponent(reservationId)}&select=id,tenant_id,barber_id,service_id,queue_date,ticket_number,status,estimated_duration,estimated_start_time,checkin_qr_token,expires_at,cancellation_reason`,
      { method: "GET", headers },
    ),
    fetchImpl(
      `${cfg.supabaseUrl}/rest/v1/payments?reservation_id=eq.${encodeURIComponent(reservationId)}&select=id,tenant_id,reservation_id,payment_method,base_amount,unique_code,amount,qris_dynamic_payload,status,proof_storage_path,proof_locked,rejection_reason,expires_at&order=created_at.desc&limit=1`,
      { method: "GET", headers },
    ),
  ]);
  const reservations = await parseJsonSafe(resRes);
  const payments = await parseJsonSafe(payRes);
  if (!resRes.ok || !payRes.ok) {
    throw new Error("Gagal memeriksa status pembayaran.");
  }
  return {
    reservation: Array.isArray(reservations) && reservations[0] ? reservations[0] : null,
    payment: Array.isArray(payments) && payments[0] ? payments[0] : null,
  };
}

export async function uploadPaymentProof(
  { tenantId, userId, paymentId, file, token },
  { fetchImpl = fetch, config } = {},
) {
  const cfg = requireConfig(config);
  const MAX_BYTES = 1800 * 1024;
  if (!file || !file.size) {
    throw new Error("Pilih foto bukti transfer terlebih dahulu.");
  }
  if (file.size > MAX_BYTES) {
    throw new Error("Ukuran foto melebihi batas 1,8 MB. Kompres atau pilih foto lebih kecil.");
  }
  const mime = String(file.type || "image/jpeg").toLowerCase();
  const allowed = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };
  const ext = allowed[mime];
  if (!ext) {
    throw new Error("Format bukti harus JPG, PNG, atau WebP.");
  }

  const storagePath = `${tenantId}/${userId}/${paymentId}_${Date.now()}.${ext}`;
  const uploadRes = await fetchImpl(
    `${cfg.supabaseUrl}/storage/v1/object/payment-proofs/${storagePath}`,
    {
      method: "POST",
      headers: {
        apikey: cfg.supabaseAnonKey,
        Authorization: `Bearer ${token}`,
        "Content-Type": mime,
      },
      body: file,
    },
  );
  if (!uploadRes.ok) {
    throw new Error("Unggah bukti pembayaran gagal. Periksa ukuran foto dan koneksi.");
  }

  const rpcRes = await fetchImpl(`${cfg.supabaseUrl}/rest/v1/rpc/submit_payment_proof`, {
    method: "POST",
    headers: jsonHeaders(cfg, token),
    body: JSON.stringify({
      p_payment_id: paymentId,
      p_proof_storage_path: storagePath,
    }),
  });
  if (!rpcRes.ok) {
    throw new Error("Bukti terunggah, namun pencatatan ke server gagal. Hubungi kasir toko.");
  }
  return { storagePath };
}

export async function deleteAccountPermanent(confirmation, token, { fetchImpl = fetch, config } = {}) {
  const cfg = requireConfig(config);
  const res = await fetchImpl(`${cfg.supabaseUrl}/functions/v1/delete-account`, {
    method: "POST",
    headers: jsonHeaders(cfg, token),
    body: JSON.stringify({ confirmation }),
  });
  const data = await parseJsonSafe(res);
  if (!res.ok) {
    const err = new Error(mapDeleteError(data?.error));
    err.code = data?.error || "delete_account_failed";
    err.status = res.status;
    throw err;
  }
  clearSession();
  return data;
}
