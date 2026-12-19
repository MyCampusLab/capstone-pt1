import { corsPreflightResponse, jsonResponse } from "../_shared/cors.ts";
import type { AuthResult } from "../_shared/supabaseClient.ts";
import { timingSafeEqualString } from "../_shared/webhookSecurity.ts";

export interface FcmServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri?: string;
}

export interface SendPushDeps {
  getInternalSecret(): string | undefined;
  getFcmServiceAccountJson(): string | undefined;
  authenticate(req: Request): Promise<AuthResult>;
  fetchTokensForUsers(userIds: string[], tenantScope: string | null): Promise<string[]>;
  sendFcmBatch(
    serviceAccount: FcmServiceAccount,
    tokens: string[],
    notification: { title: string; body: string; data?: Record<string, string> },
  ): Promise<{ sent: number; failed: number }>;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_TARGETS = 500;
const FCM_CONCURRENCY = 10;

let cachedAccessToken: { token: string; clientEmail: string; expiresAtMs: number } | null = null;

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function pemToDerBytes(pem: string): ArrayBuffer {
  const cleaned = pem
    .replace(/\\n/g, "")
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

async function fetchGoogleAccessToken(account: FcmServiceAccount): Promise<string> {
  const nowMs = Date.now();
  if (
    cachedAccessToken &&
    cachedAccessToken.clientEmail === account.client_email &&
    cachedAccessToken.expiresAtMs > nowMs
  ) {
    return cachedAccessToken.token;
  }

  const tokenUri = account.token_uri || "https://oauth2.googleapis.com/token";
  const nowSec = Math.floor(nowMs / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: tokenUri,
      iat: nowSec,
      exp: nowSec + 3600,
    }),
  );
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDerBytes(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(signingInput),
  );
  const assertion = `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;

  const tokenRes = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!tokenRes.ok) {
    await tokenRes.body?.cancel();
    throw new Error(`Google OAuth2 token exchange failed with status ${tokenRes.status}`);
  }
  const tokenJson = await tokenRes.json() as { access_token?: string; expires_in?: number };
  if (!tokenJson.access_token) {
    throw new Error("Google OAuth2 response missing access_token");
  }
  const ttlMs = Math.max(60, (tokenJson.expires_in ?? 3600) - 300) * 1000;
  cachedAccessToken = {
    token: tokenJson.access_token,
    clientEmail: account.client_email,
    expiresAtMs: nowMs + ttlMs,
  };
  return tokenJson.access_token;
}

export async function defaultSendFcmBatch(
  serviceAccount: FcmServiceAccount,
  tokens: string[],
  notification: { title: string; body: string; data?: Record<string, string> },
): Promise<{ sent: number; failed: number }> {
  if (tokens.length === 0) return { sent: 0, failed: 0 };
  const accessToken = await fetchGoogleAccessToken(serviceAccount);
  const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(serviceAccount.project_id)}/messages:send`;

  let sent = 0;
  let failed = 0;
  for (let i = 0; i < tokens.length; i += FCM_CONCURRENCY) {
    const chunk = tokens.slice(i, i + FCM_CONCURRENCY);
    const results = await Promise.all(
      chunk.map(async (token) => {
        const res = await fetch(endpoint, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token,
              notification: {
                title: notification.title,
                body: notification.body,
              },
              data: notification.data,
            },
          }),
        });
        await res.body?.cancel();
        return res.ok;
      }),
    );
    for (const ok of results) {
      if (ok) sent++;
      else failed++;
    }
  }
  return { sent, failed };
}

export function createSendPushHandler(deps: SendPushDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") {
      return corsPreflightResponse();
    }
    if (req.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    const internalSecret = deps.getInternalSecret();
    const providedInternal = req.headers.get("X-Internal-Secret") ?? req.headers.get("x-internal-secret") ?? "";
    const isInternalAuthorized = Boolean(
      internalSecret &&
        internalSecret.length >= 16 &&
        providedInternal &&
        timingSafeEqualString(providedInternal, internalSecret),
    );

    let tenantScope: string | null = null;
    let allowRawTokens = isInternalAuthorized;

    if (!isInternalAuthorized) {
      const auth = await deps.authenticate(req);
      if (!auth.ok) {
        return jsonResponse({ error: auth.error }, auth.status);
      }
      if (auth.user.role === "super_admin") {
        allowRawTokens = true;
      } else if (
        (auth.user.role === "admin_owner" || auth.user.role === "cashier") &&
        auth.user.tenantId
      ) {
        tenantScope = auth.user.tenantId;
      } else {
        return jsonResponse({ error: "forbidden" }, 403);
      }
    }

    let body: Record<string, unknown>;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return jsonResponse({ error: "invalid_json_body" }, 400);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return jsonResponse({ error: "invalid_json_body" }, 400);
    }

    const title = typeof body.title === "string" ? body.title.trim() : "";
    const msgBody = typeof body.body === "string" ? body.body.trim() : "";
    if (!title || !msgBody) {
      return jsonResponse({ error: "title_and_body_required" }, 400);
    }

    const rawUserIds = Array.isArray(body.user_ids)
      ? body.user_ids.filter((id): id is string => typeof id === "string" && UUID_RE.test(id.trim())).map((id) => id.trim())
      : [];
    const rawTokens = Array.isArray(body.fcm_tokens)
      ? body.fcm_tokens.filter((t): t is string => typeof t === "string" && t.trim().length > 0).map((t) => t.trim())
      : [];

    if (rawUserIds.length > MAX_TARGETS || rawTokens.length > MAX_TARGETS) {
      return jsonResponse({ error: "too_many_targets", max: MAX_TARGETS }, 400);
    }
    if (rawTokens.length > 0 && !allowRawTokens) {
      return jsonResponse({ error: "raw_fcm_tokens_forbidden_for_tenant_role" }, 403);
    }
    if (rawUserIds.length === 0 && rawTokens.length === 0) {
      return jsonResponse({ error: "targets_required" }, 400);
    }

    const dataMap: Record<string, string> | undefined = body.data && typeof body.data === "object" && !Array.isArray(body.data)
      ? Object.fromEntries(
        Object.entries(body.data as Record<string, unknown>).map(([k, v]) => [k, String(v)]),
      )
      : undefined;

    const resolvedUserTokens = rawUserIds.length > 0
      ? await deps.fetchTokensForUsers(rawUserIds, tenantScope)
      : [];
    const uniqueTokens = Array.from(new Set([...resolvedUserTokens, ...rawTokens]));

    const fcmJson = deps.getFcmServiceAccountJson();
    if (!fcmJson) {
      return jsonResponse(
        {
          delivered: false,
          skipped: true,
          reason: "fcm_not_configured",
          target_count: uniqueTokens.length,
        },
        202,
      );
    }

    let serviceAccount: FcmServiceAccount;
    try {
      serviceAccount = JSON.parse(fcmJson) as FcmServiceAccount;
      if (!serviceAccount.project_id || !serviceAccount.client_email || !serviceAccount.private_key) {
        return jsonResponse({ error: "invalid_fcm_service_account" }, 500);
      }
    } catch {
      return jsonResponse({ error: "invalid_fcm_service_account" }, 500);
    }

    try {
      const result = await deps.sendFcmBatch(serviceAccount, uniqueTokens, {
        title: title.slice(0, 120),
        body: msgBody.slice(0, 500),
        data: dataMap,
      });
      const status = uniqueTokens.length > 0 && result.sent === 0 && result.failed > 0 ? 502 : 200;
      return jsonResponse(
        { delivered: result.sent > 0, ...result, target_count: uniqueTokens.length },
        status,
      );
    } catch (err) {
      const detail = err instanceof Error ? err.message : "fcm_delivery_failed";
      return jsonResponse({ delivered: false, error: "fcm_delivery_failed", detail }, 502);
    }
  };
}
