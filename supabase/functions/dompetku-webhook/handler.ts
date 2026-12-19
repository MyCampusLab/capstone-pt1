import { corsPreflightResponse, jsonResponse } from "../_shared/cors.ts";
import { parseDompetkuPayload, verifyDompetkuSignature } from "../_shared/webhookSecurity.ts";

export interface TenantSecretRecord {
  tenantId: string;
  webhookSecret: string;
  allowedAppSources: string[];
}

export interface VerifyDompetkuResult {
  status: "matched" | "duplicate_ignored" | "recorded_unmatched";
  payment_id?: string;
  reservation_id?: string;
  ticket_number?: string;
  dompetku_tx_id?: string;
}

export interface DompetkuWebhookDeps {
  fetchTenantSecretBySlug(slug: string): Promise<TenantSecretRecord | null>;
  verifyDompetkuPaymentAtomic(input: {
    tenantId: string;
    dompetkuTxId: string;
    amount: number;
    appSource: string;
    payerName: string | null;
    rawMessage: string | null;
  }): Promise<VerifyDompetkuResult>;
  nowMs?: () => number;
}

const SLUG_RE = /^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$/;

function extractTenantSlug(req: Request, url: URL): string | null {
  const headerSlug = req.headers.get("X-Tenant-Slug") ?? req.headers.get("x-tenant-slug");
  if (headerSlug && headerSlug.trim()) {
    return headerSlug.trim().toLowerCase();
  }
  const parts = url.pathname.split("/").filter(Boolean);
  const idx = parts.lastIndexOf("dompetku-webhook");
  if (idx >= 0 && parts.length > idx + 1) {
    return decodeURIComponent(parts[idx + 1]).trim().toLowerCase();
  }
  return null;
}

function hasSecretQueryParam(url: URL): boolean {
  for (const key of url.searchParams.keys()) {
    if (key.toLowerCase() === "secret") return true;
  }
  return false;
}

export function createDompetkuWebhookHandler(deps: DompetkuWebhookDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") {
      return corsPreflightResponse();
    }
    if (req.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    const url = new URL(req.url);
    if (hasSecretQueryParam(url)) {
      return jsonResponse({ error: "secret_query_param_forbidden" }, 400);
    }

    const slug = extractTenantSlug(req, url);
    if (!slug || !SLUG_RE.test(slug)) {
      return jsonResponse({ error: "invalid_or_missing_tenant_slug" }, 400);
    }

    const rawBody = await req.text();

    const secretRecord = await deps.fetchTenantSecretBySlug(slug);
    if (!secretRecord) {
      return jsonResponse({ error: "tenant_not_found" }, 404);
    }

    const sigCheck = await verifyDompetkuSignature({
      secret: secretRecord.webhookSecret,
      timestampHeader: req.headers.get("X-Dompetku-Timestamp") ?? req.headers.get("x-dompetku-timestamp"),
      signatureHeader: req.headers.get("X-Dompetku-Signature") ?? req.headers.get("x-dompetku-signature"),
      rawBody,
      nowMs: deps.nowMs ? deps.nowMs() : Date.now(),
    });
    if (!sigCheck.ok) {
      return jsonResponse({ error: "invalid_signature", detail: sigCheck.reason }, 401);
    }

    let rawJson: unknown;
    try {
      rawJson = JSON.parse(rawBody);
    } catch {
      return jsonResponse({ error: "invalid_json_body" }, 400);
    }

    const parsed = parseDompetkuPayload(rawJson, secretRecord.allowedAppSources);
    if (parsed.kind === "invalid") {
      return jsonResponse({ error: "invalid_payload", detail: parsed.reason }, parsed.status);
    }
    if (parsed.kind === "ignored_non_credit") {
      return jsonResponse({ status: "ignored_non_credit", tx_type: parsed.txType }, 200);
    }

    const result = await deps.verifyDompetkuPaymentAtomic({
      tenantId: secretRecord.tenantId,
      dompetkuTxId: parsed.dompetkuTxId,
      amount: parsed.amount,
      appSource: parsed.appSource,
      payerName: parsed.payerName,
      rawMessage: parsed.rawMessage,
    });

    return jsonResponse(result, 200);
  };
}
