export interface TlvNode {
  tag: string;
  value: string;
}

export interface StaticQrisValidationResult {
  valid: boolean;
  reason?: string;
  nodes?: TlvNode[];
}

export const BI_QRIS_MAX_AMOUNT_RUPIAH = 10_000_000;
export const MAX_STATIC_QRIS_UTF8_BYTES = 1024;

const utf8Encoder = new TextEncoder();
const utf8Decoder = new TextDecoder("utf-8", { fatal: true });
const TAG_RE = /^\d{2}$/;
const LENGTH_RE = /^\d{2}$/;
const HEX4_RE = /^[0-9A-Fa-f]{4}$/;

/**
 * CRC-16/CCITT-FALSE (polynomial 0x1021, initial value 0xFFFF) over UTF-8 bytes.
 */
export function computeCrc16Ccitt(input: string): string {
  const bytes = utf8Encoder.encode(input);
  let crc = 0xffff;

  for (let i = 0; i < bytes.length; i++) {
    crc ^= bytes[i] << 8;
    for (let bit = 0; bit < 8; bit++) {
      if ((crc & 0x8000) !== 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xffff;
      } else {
        crc = (crc << 1) & 0xffff;
      }
    }
  }

  return crc.toString(16).toUpperCase().padStart(4, "0");
}

export function serializeTlv(tag: string, value: string): string {
  if (!TAG_RE.test(tag)) {
    throw new RangeError(`Invalid EMVCo TLV tag "${tag}": must be 2 digits`);
  }
  const valueByteLength = utf8Encoder.encode(value).length;
  if (valueByteLength > 99) {
    throw new RangeError(
      `EMVCo TLV tag "${tag}" value exceeds 99 UTF-8 bytes (${valueByteLength})`,
    );
  }
  return `${tag}${String(valueByteLength).padStart(2, "0")}${value}`;
}

export function parseTlv(payload: string): TlvNode[] {
  const bytes = utf8Encoder.encode(payload);
  const nodes: TlvNode[] = [];
  let offset = 0;

  while (offset < bytes.length) {
    if (offset + 4 > bytes.length) {
      throw new Error(`Truncated TLV header at byte offset ${offset}`);
    }
    const tag = utf8Decoder.decode(bytes.subarray(offset, offset + 2));
    const lenStr = utf8Decoder.decode(bytes.subarray(offset + 2, offset + 4));

    if (!TAG_RE.test(tag)) {
      throw new Error(`Invalid TLV tag "${tag}" at byte offset ${offset}`);
    }
    if (!LENGTH_RE.test(lenStr)) {
      throw new Error(`Invalid TLV length "${lenStr}" for tag "${tag}" at byte offset ${offset}`);
    }

    const byteLen = Number(lenStr);
    const valueStart = offset + 4;
    const valueEnd = valueStart + byteLen;
    if (valueEnd > bytes.length) {
      throw new Error(
        `Truncated TLV value for tag "${tag}": expected ${byteLen} bytes at offset ${valueStart}`,
      );
    }

    const value = utf8Decoder.decode(bytes.subarray(valueStart, valueEnd));
    nodes.push({ tag, value });
    offset = valueEnd;
  }

  return nodes;
}

export function validateStaticQris(rawPayload: string): StaticQrisValidationResult {
  const payload = rawPayload.trim();
  if (!payload) {
    return { valid: false, reason: "QRIS payload is empty" };
  }
  const payloadBytes = utf8Encoder.encode(payload);
  if (payloadBytes.length > MAX_STATIC_QRIS_UTF8_BYTES) {
    return {
      valid: false,
      reason: `QRIS payload exceeds ${MAX_STATIC_QRIS_UTF8_BYTES} UTF-8 bytes`,
    };
  }

  let nodes: TlvNode[];
  try {
    nodes = parseTlv(payload);
  } catch (err) {
    return { valid: false, reason: err instanceof Error ? err.message : "Invalid TLV structure" };
  }

  if (nodes.length === 0) {
    return { valid: false, reason: "QRIS payload contains no TLV nodes" };
  }

  if (nodes[0].tag !== "00" || nodes[0].value !== "01") {
    return { valid: false, reason: "Tag 00 ('01') must be the first TLV node" };
  }

  const seenSingletons = new Set<string>();
  const singletonTags = new Set(["00", "01", "52", "53", "54", "58", "59", "60", "63"]);
  for (const node of nodes) {
    if (singletonTags.has(node.tag)) {
      if (seenSingletons.has(node.tag)) {
        return { valid: false, reason: `Duplicate singleton tag ${node.tag}` };
      }
      seenSingletons.add(node.tag);
    }
  }

  const lastNode = nodes[nodes.length - 1];
  if (lastNode.tag !== "63" || !HEX4_RE.test(lastNode.value)) {
    return { valid: false, reason: "Missing or malformed trailing CRC tag 63" };
  }

  // Recompute CRC over UTF-8 prefix ending with "6304"
  const bytes = utf8Encoder.encode(payload);
  const prefix = utf8Decoder.decode(bytes.subarray(0, bytes.length - 4));
  const expectedCrc = computeCrc16Ccitt(prefix);
  if (lastNode.value.toUpperCase() !== expectedCrc) {
    return {
      valid: false,
      reason: `CRC mismatch: got ${lastNode.value.toUpperCase()}, expected ${expectedCrc}`,
    };
  }

  const findTag = (tag: string): TlvNode | undefined => nodes.find((n) => n.tag === tag);

  if (findTag("00")?.value !== "01") {
    return { valid: false, reason: "Tag 00 must equal '01'" };
  }

  const poiNode = findTag("01");
  if (poiNode && poiNode.value !== "11") {
    return {
      valid: false,
      reason: `Static QRIS Tag 01 must be '11' (or omitted), got '${poiNode.value}'`,
    };
  }

  if (findTag("54")) {
    return { valid: false, reason: "Static QRIS must not already contain Tag 54 (amount)" };
  }

  const hasMerchantAccount = nodes.some((n) => {
    const num = Number(n.tag);
    return num >= 26 && num <= 51 && n.value.length > 0;
  });
  if (!hasMerchantAccount) {
    return { valid: false, reason: "Missing Merchant Account Information (Tag 26-51)" };
  }

  const mcc = findTag("52")?.value ?? "";
  if (!/^\d{4}$/.test(mcc)) {
    return { valid: false, reason: "Missing or invalid Tag 52 (4-digit MCC)" };
  }

  if (findTag("53")?.value !== "360") {
    return { valid: false, reason: "Tag 53 (currency) must equal '360' (IDR)" };
  }

  if (findTag("58")?.value !== "ID") {
    return { valid: false, reason: "Tag 58 (country code) must equal 'ID'" };
  }

  if (!findTag("59")?.value.trim()) {
    return { valid: false, reason: "Missing Tag 59 (merchant name)" };
  }

  if (!findTag("60")?.value.trim()) {
    return { valid: false, reason: "Missing Tag 60 (merchant city)" };
  }

  return { valid: true, nodes };
}

export function generateDynamicQris(staticPayload: string, amountRupiah: number): string {
  const validation = validateStaticQris(staticPayload);
  if (!validation.valid || !validation.nodes) {
    throw new Error(`Invalid static QRIS: ${validation.reason}`);
  }

  if (
    !Number.isFinite(amountRupiah) ||
    !Number.isInteger(amountRupiah) ||
    amountRupiah < 1 ||
    amountRupiah > BI_QRIS_MAX_AMOUNT_RUPIAH
  ) {
    throw new RangeError(
      `Invalid QRIS amount: expected integer 1..${BI_QRIS_MAX_AMOUNT_RUPIAH}, got ${amountRupiah}`,
    );
  }

  const amountStr = String(amountRupiah);
  const outNodes: TlvNode[] = [];
  let wrotePoi = false;
  let wroteAmount = false;

  for (const node of validation.nodes) {
    if (node.tag === "63") {
      continue;
    }

    if (node.tag === "01") {
      outNodes.push({ tag: "01", value: "12" });
      wrotePoi = true;
      continue;
    }

    if (node.tag === "58" && !wroteAmount) {
      outNodes.push({ tag: "54", value: amountStr });
      wroteAmount = true;
    }

    outNodes.push(node);

    if (node.tag === "00" && !validation.nodes.some((n) => n.tag === "01")) {
      outNodes.push({ tag: "01", value: "12" });
      wrotePoi = true;
    }

    if (node.tag === "53" && !wroteAmount) {
      outNodes.push({ tag: "54", value: amountStr });
      wroteAmount = true;
    }
  }

  if (!wrotePoi) {
    outNodes.splice(1, 0, { tag: "01", value: "12" });
  }
  if (!wroteAmount) {
    outNodes.push({ tag: "54", value: amountStr });
  }

  const bodyWithoutCrc = outNodes.map((n) => serializeTlv(n.tag, n.value)).join("") + "6304";
  const crc = computeCrc16Ccitt(bodyWithoutCrc);
  return `${bodyWithoutCrc}${crc}`;
}

export function buildValidStaticQris(
  merchantName: string,
  merchantCity: string,
  nmid: string = "ID1020304050607",
): string {
  const merchantAccountValue = serializeTlv("00", "ID.CO.QRIS.WWW") +
    serializeTlv("01", nmid) +
    serializeTlv("02", "UMI");

  const body = [
    serializeTlv("00", "01"),
    serializeTlv("01", "11"),
    serializeTlv("26", merchantAccountValue),
    serializeTlv("52", "7230"), // Barber and Beauty Shops MCC
    serializeTlv("53", "360"),
    serializeTlv("58", "ID"),
    serializeTlv("59", merchantName),
    serializeTlv("60", merchantCity),
  ].join("") + "6304";

  return `${body}${computeCrc16Ccitt(body)}`;
}
