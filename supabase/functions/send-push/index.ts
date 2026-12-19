import { jsonResponse } from "../_shared/cors.ts";
import { authenticateBearerUser, createAdminClient } from "../_shared/supabaseClient.ts";
import { createSendPushHandler, defaultSendFcmBatch } from "./handler.ts";

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    const admin = createAdminClient();
    const handler = createSendPushHandler({
      getInternalSecret: () => Deno.env.get("INTERNAL_FUNCTION_SECRET"),
      getFcmServiceAccountJson: () => Deno.env.get("FCM_SERVICE_ACCOUNT_JSON"),
      authenticate: (r) => authenticateBearerUser(r, admin),
      async fetchTokensForUsers(userIds, tenantScope) {
        let allowedUserIds = userIds;

        if (tenantScope) {
          const [staffRes, customerRes] = await Promise.all([
            admin
              .from("profiles")
              .select("id")
              .eq("tenant_id", tenantScope)
              .in("id", userIds),
            admin
              .from("queue_reservations")
              .select("customer_id")
              .eq("tenant_id", tenantScope)
              .in("customer_id", userIds),
          ]);
          if (staffRes.error) throw staffRes.error;
          if (customerRes.error) throw customerRes.error;
          const allowedSet = new Set<string>([
            ...(staffRes.data ?? []).map((r) => String(r.id)),
            ...(customerRes.data ?? []).map((r) => String(r.customer_id)),
          ]);
          allowedUserIds = userIds.filter((id) => allowedSet.has(id));
          if (allowedUserIds.length === 0) return [];
        }

        const { data, error } = await admin
          .from("profiles")
          .select("fcm_token")
          .in("id", allowedUserIds)
          .not("fcm_token", "is", null);
        if (error) throw error;

        return (data ?? [])
          .map((row) => String(row.fcm_token ?? "").trim())
          .filter((token) => token.length > 0);
      },
      sendFcmBatch: defaultSendFcmBatch,
    });
    return await handler(req);
  } catch (err) {
    const detail = err instanceof Error ? err.message : "internal_error";
    return jsonResponse({ error: "internal_server_error", detail }, 500);
  }
});
