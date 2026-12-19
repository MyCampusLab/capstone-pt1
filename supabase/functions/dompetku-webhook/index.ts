import { jsonResponse } from "../_shared/cors.ts";
import { createAdminClient } from "../_shared/supabaseClient.ts";
import { createDompetkuWebhookHandler, type VerifyDompetkuResult } from "./handler.ts";

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    const admin = createAdminClient();
    const handler = createDompetkuWebhookHandler({
      async fetchTenantSecretBySlug(slug) {
        const { data: tenant, error: tenantErr } = await admin
          .from("tenants")
          .select("id")
          .eq("slug", slug)
          .eq("is_active", true)
          .maybeSingle();
        if (tenantErr) throw tenantErr;
        if (!tenant?.id) return null;

        const { data: secretRow, error: secretErr } = await admin
          .from("tenant_payment_secrets")
          .select("webhook_secret, allowed_app_sources")
          .eq("tenant_id", tenant.id)
          .maybeSingle();
        if (secretErr) throw secretErr;
        if (!secretRow?.webhook_secret) return null;

        return {
          tenantId: String(tenant.id),
          webhookSecret: String(secretRow.webhook_secret),
          allowedAppSources: Array.isArray(secretRow.allowed_app_sources)
            ? secretRow.allowed_app_sources.map(String)
            : [],
        };
      },
      async verifyDompetkuPaymentAtomic(input) {
        const { data, error } = await admin.rpc("verify_dompetku_payment_atomic", {
          p_tenant_id: input.tenantId,
          p_dompetku_tx_id: input.dompetkuTxId,
          p_amount: input.amount,
          p_app_source: input.appSource,
          p_payer_name: input.payerName,
          p_raw_message: input.rawMessage,
        });
        if (error) throw error;
        return data as VerifyDompetkuResult;
      },
    });
    return await handler(req);
  } catch (err) {
    const detail = err instanceof Error ? err.message : "internal_error";
    return jsonResponse({ error: "internal_server_error", detail }, 500);
  }
});
