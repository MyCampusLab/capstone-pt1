const STORAGE_KEY = "geges_text_scale";

function readPreference() {
  try {
    return globalThis.localStorage?.getItem(STORAGE_KEY) === "large";
  } catch {
    return false;
  }
}

function savePreference(isLarge) {
  try {
    globalThis.localStorage?.setItem(STORAGE_KEY, isLarge ? "large" : "normal");
  } catch {
    // Ignore storage failures in restricted browsing modes.
  }
}

export function initTextScaleToggle(buttonId = "text-size-toggle") {
  const root = globalThis.document?.documentElement;
  if (!root) return;
  const apply = (isLarge) => {
    root.classList.toggle("text-large", isLarge);
    const btn = globalThis.document.getElementById(buttonId);
    if (btn) {
      btn.setAttribute("aria-pressed", isLarge ? "true" : "false");
      btn.textContent = isLarge ? "A Teks Normal" : "A+ Teks Besar";
      btn.title = isLarge ? "Kembali ke ukuran teks normal" : "Perbesar ukuran teks agar lebih mudah dibaca";
    }
  };
  apply(readPreference());
  const btn = globalThis.document.getElementById(buttonId);
  btn?.addEventListener("click", () => {
    const next = !root.classList.contains("text-large");
    savePreference(next);
    apply(next);
  });
}
