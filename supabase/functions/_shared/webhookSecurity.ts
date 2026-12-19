export const DEFAULT_MAX_TIMESTAMP_SKEW_SECONDS = 300;

export const ALLOWED_CREDIT_TX_TYPES = new Set([
  "credit",
  "incoming",
  "payment_in",
  "qris_in",
  "transfer_in",
  "deposit",
]);

const utf8Encoder = new TextEncoder();
const HEX_RE = /^[0-9a-fA-F]+$/;
const INT_STRING_RE = /^\d+$/;

function hexToBytes(hex: string): Uint8Array | null {
  if (hex.length === 0 || hex.length % 2 !== 0 || !HEX_RE.test(hex)) {
    return null;
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToHex(bytes: Uint8Array): string {
  let hex = "";
  for (let i = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, "0");
  }
  return hex;
}

export function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  const maxLen = Math.max(a.length, b.length);
  let diff = a.length ^ b.length;
  for (let i = 0; i < maxLen; i++) {
    const byteA = i < a.length ? a[i] : 0;
    const byteB = i < b.length ? b[i] : 0;
    diff |= byteA ^ byteB;
  }
  return diff === 0;
}

export function timingSafeEqualString(a: string, b: string): boolean {
  return timingSafeEqual(utf8Encoder.encode(a), utf8Encoder.encode(b));
}

export async function computeDompetkuSignature(
  secret: string,
  timestamp: string,
  rawBody: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    utf8Encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const message = utf8Encoder.encode(`${timestamp}.${rawBody}`);
  const signatureBuffer = await crypto.subtle.sign("HMAC", key, message);
  return bytesToHex(new Uint8Array(signatureBuffer));
}

export interface SignatureVerifyInput {
  secret: string;
  timestampHeader: string | null;
  signatureHeader: string | null;
  rawBody: string;
  nowMs?: number;
  maxSkewSeconds?: number;
}

export interface SignatureVerifyResult {
  ok: boolean;
  reason?: string;
}

export async function verifyDompetkuSignature(
  input: SignatureVerifyInput,
): Promise<SignatureVerifyResult> {
  const maxSkewSeconds = input.maxSkewSeconds ?? DEFAULT_MAX_TIMESTAMP_SKEW_SECONDS;
  const nowMs = input.nowMs ?? Date.now();

  if (!input.secret) {
    return { ok: false, reason: "Missing webhook secret configuration" };
  }

  const tsRaw = input.timestampHeader?.trim() ?? "";
  if (!tsRaw || !INT_STRING_RE.test(tsRaw)) {
    return { ok: false, reason: "Missing or non-numeric X-Dompetku-Timestamp header" };
  }

  const tsSeconds = Number(tsRaw);
  const nowSeconds = Math.floor(nowMs / 1000);
  if (!Number.isSafeInteger(tsSeconds) || Math.abs(nowSeconds - tsSeconds) > maxSkewSeconds) {
    return { ok: false, reason: "Webhook timestamp outside replay window" };
  }

  const sigRaw = input.signatureHeader?.trim() ?? "";
  if (!sigRaw) {
    return { ok: false, reason: "Missing X-Dompetku-Signature header" };
  }

  const normalizedSigHex = sigRaw.toLowerCase().startsWith("sha256=")
    ? sigRaw.slice(7).trim()
    : sigRaw;
  const providedBytes = hexToBytes(normalizedSigHex);
  if (!providedBytes) {
    return { ok: false, reason: "Malformed hex signature" };
  }

  const expectedHex = await computeDompetkuSignature(input.secret, tsRaw, input.rawBody);
  const expectedBytes = hexToBytes(expectedHex)!;

  if (!timingSafeEqual(providedBytes, expectedBytes)) {
    return { ok: false, reason: "Invalid webhook signature" };
  }

  return { ok: true };
}

export type ParsedDompetkuPayload =
  | {
    kind: "credit";
    dompetkuTxId: string;
    amount: number;
    appSource: string;
    payerName: string | null;
    rawMessage: string | null;
  }
  | {
    kind: "ignored_non_credit";
    txType: string;
  }
  | {
    kind: "invalid";
    status: 400 | 422;
    reason: string;
  };

export function parseDompetkuPayload(
  rawJson: unknown,
  allowedAppSources: string[],
): ParsedDompetkuPayload {
  if (!rawJson || typeof rawJson !== "object" || Array.isArray(rawJson)) {
    return { kind: "invalid", status: 400, reason: "Payload must be a JSON object" };
  }

  const obj = rawJson as Record<string, unknown>;

  const txTypeCandidate = obj.tx_type ?? obj.type ?? obj.transaction_type;
  const txType = typeof txTypeCandidate === "string"
    ? txTypeCandidate.trim().toLowerCase()
    : "";
  if (!txType) {
    return { kind: "invalid", status: 400, reason: "Missing tx_type" };
  }
  if (!ALLOWED_CREDIT_TX_TYPES.has(txType)) {
    return { kind: "ignored_non_credit", txType };
  }

  // Strictly require an explicit non-empty external ID (never synthesize Date.now()).
  const rawTxId = obj.dompetku_tx_id ?? obj.tx_id ?? obj.id;
  if (typeof rawTxId !== "string" || !rawTxId.trim()) {
    return { kind: "invalid", status: 400, reason: "Missing non-empty dompetku_tx_id" };
  }
  const dompetkuTxId = rawTxId.trim();

  // Strictly require exact positive integer Rupiah amount.
  const rawAmount = obj.amount;
  let amount: number;
  if (typeof rawAmount === "number") {
    if (!Number.isSafeInteger(rawAmount) || rawAmount <= 0) {
      return { kind: "invalid", status: 422, reason: "Amount must be a positive integer" };
    }
    amount = rawAmount;
  } else if (typeof rawAmount === "string") {
    const trimmed = rawAmount.trim();
    if (!INT_STRING_RE.test(trimmed)) {
      return { kind: "invalid", status: 422, reason: "Amount string must contain digits only" };
    }
    amount = Number(trimmed);
    if (!Number.isSafeInteger(amount) || amount <= 0) {
      return { kind: "invalid", status: 422, reason: "Amount must be a positive integer" };
    }
  } else {
    return { kind: "invalid", status: 422, reason: "Missing or invalid amount" };
  }

  const rawAppSource = obj.app_source ?? obj.source;
  if (typeof rawAppSource !== "string" || !rawAppSource.trim()) {
    return { kind: "invalid", status: 422, reason: "Missing app_source" };
  }
  const appSourceTrimmed = rawAppSource.trim();
  const allowedLower = new Set(allowedAppSources.map((s) => s.trim().toLowerCase()));
  if (!allowedLower.has(appSourceTrimmed.toLowerCase())) {
    return {
      kind: "invalid",
      status: 422,
      reason: `Disallowed app_source: ${appSourceTrimmed}`,
    };
  }

  const payerName = typeof obj.payer_name === "string" && obj.payer_name.trim()
    ? obj.payer_name.trim().slice(0, 120)
    : null;
  const rawMessage = typeof obj.raw_message === "string" && obj.raw_message.trim()
    ? obj.raw_message.trim().slice(0, 500)
    : typeof obj.message === "string" && obj.message.trim()
    ? obj.message.trim().slice(0, 500)
    : null;

  return {
    kind: "credit",
    dompetkuTxId,
    amount,
    appSource: appSourceTrimmed,
    payerName,
    rawMessage,
  };
}
