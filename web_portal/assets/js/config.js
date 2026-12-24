export function getConfig() {
  const raw =
    typeof globalThis !== "undefined" &&
    globalThis.__GEGES_CONFIG__ &&
    typeof globalThis.__GEGES_CONFIG__ === "object"
      ? globalThis.__GEGES_CONFIG__
      : {};

  return {
    supabaseUrl: String(raw.SUPABASE_URL || "").trim().replace(/\/+$/, ""),
    supabaseAnonKey: String(raw.SUPABASE_ANON_KEY || "").trim(),
    supportWhatsapp: String(raw.SUPPORT_WHATSAPP || "").replace(/\D+/g, ""),
    customerApkUrl: sanitizeHttpsUrl(raw.CUSTOMER_APK_URL),
    partnerApkUrl: sanitizeHttpsUrl(raw.PARTNER_APK_URL),
  };
}

export function isConfigured(cfg = getConfig()) {
  return (
    /^https:\/\/[^/\s]+/i.test(cfg.supabaseUrl) &&
    cfg.supabaseAnonKey.length > 20
  );
}

export function sanitizeHttpsUrl(raw) {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (!trimmed) return "";
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== "https:") return "";
    return parsed.toString();
  } catch {
    return "";
  }
}

export function buildWhatsAppUrl(message = "", cfg = getConfig()) {
  const digits = String(cfg.supportWhatsapp || "").replace(/\D+/g, "");
  if (digits.length < 9 || digits.length > 15) return "";
  const normalized = digits.startsWith("0") ? `62${digits.slice(1)}` : digits;
  const query = message ? `?text=${encodeURIComponent(message)}` : "";
  return `https://wa.me/${normalized}${query}`;
}
