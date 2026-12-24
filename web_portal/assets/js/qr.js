// Wrapper around vendored qrcode-generator (zero external CDN, zero inline styles).
const SVG_NS = "http://www.w3.org/2000/svg";

function makeMatrix(text, ecc = "M") {
  const factory = globalThis.qrcode;
  if (typeof factory !== "function") {
    throw new Error("Pustaka QR belum termuat.");
  }
  const qr = factory(0, ecc);
  qr.addData(String(text || ""), "Byte");
  qr.make();
  return qr;
}

export function createQrSvgElement(text, { margin = 4, label = "Kode QR" } = {}) {
  const qr = makeMatrix(text, "M");
  const count = qr.getModuleCount();
  const size = count + margin * 2;

  const svg = document.createElementNS(SVG_NS, "svg");
  svg.setAttribute("viewBox", `0 0 ${size} ${size}`);
  svg.setAttribute("width", "240");
  svg.setAttribute("height", "240");
  svg.setAttribute("role", "img");
  svg.setAttribute("aria-label", label);
  svg.setAttribute("shape-rendering", "crispEdges");

  const bg = document.createElementNS(SVG_NS, "rect");
  bg.setAttribute("x", "0");
  bg.setAttribute("y", "0");
  bg.setAttribute("width", String(size));
  bg.setAttribute("height", String(size));
  bg.setAttribute("fill", "#FFFFFF");
  svg.appendChild(bg);

  let d = "";
  for (let row = 0; row < count; row += 1) {
    for (let col = 0; col < count; col += 1) {
      if (qr.isDark(row, col)) {
        d += `M${col + margin},${row + margin}h1v1h-1z`;
      }
    }
  }
  const path = document.createElementNS(SVG_NS, "path");
  path.setAttribute("d", d);
  path.setAttribute("fill", "#0C0A09");
  svg.appendChild(path);

  return svg;
}

export function downloadQrPng(text, filename = "geges-qr.png", { pixelSize = 720, margin = 4 } = {}) {
  const qr = makeMatrix(text, "M");
  const count = qr.getModuleCount();
  const totalModules = count + margin * 2;
  const scale = Math.max(2, Math.floor(pixelSize / totalModules));
  const canvasSize = totalModules * scale;

  const canvas = document.createElement("canvas");
  canvas.width = canvasSize;
  canvas.height = canvasSize;
  const ctx = canvas.getContext("2d");
  if (!ctx) return false;

  ctx.fillStyle = "#FFFFFF";
  ctx.fillRect(0, 0, canvasSize, canvasSize);
  ctx.fillStyle = "#0C0A09";

  for (let row = 0; row < count; row += 1) {
    for (let col = 0; col < count; col += 1) {
      if (qr.isDark(row, col)) {
        ctx.fillRect((col + margin) * scale, (row + margin) * scale, scale, scale);
      }
    }
  }

  const dataUrl = canvas.toDataURL("image/png");
  const link = document.createElement("a");
  link.href = dataUrl;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  return true;
}
