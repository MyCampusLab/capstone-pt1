import { buildWhatsAppUrl } from "./config.js";

const waBtn = document.getElementById("support-wa-link");
if (waBtn) {
  const href = buildWhatsAppUrl(
    waBtn.dataset.message || "Halo dukungan Geges SmartBarber, saya butuh bantuan terkait privasi atau akun.",
  );
  if (href) {
    waBtn.setAttribute("href", href);
    waBtn.classList.remove("hidden");
  }
}
