import { corsPreflightResponse, jsonResponse } from "../_shared/cors.ts";
import { timingSafeEqualString } from "../_shared/webhookSecurity.ts";

export interface ExpireUnpaidDeps {
  getCronSecret(): string | undefined;
  expireStaleReservations(): Promise<number>;
  now?: () => Date;
}

export function createExpireUnpaidHandler(deps: ExpireUnpaidDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") {
      return corsPreflightResponse();
    }
    if (req.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    const expectedSecret = deps.getCronSecret();
    if (!expectedSecret || expectedSecret.length < 16) {
      return jsonResponse({ error: "cron_secret_not_configured" }, 500);
    }

    const providedSecret = req.headers.get("X-Cron-Secret") ?? req.headers.get("x-cron-secret") ?? "";
    if (!providedSecret || !timingSafeEqualString(providedSecret, expectedSecret)) {
      return jsonResponse({ error: "unauthorized" }, 401);
    }

    const expiredCount = await deps.expireStaleReservations();
    const checkedAt = (deps.now ? deps.now() : new Date()).toISOString();

    return jsonResponse({ expired_count: expiredCount, checked_at: checkedAt }, 200);
  };
}
