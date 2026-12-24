import { jsonResponse } from "../_shared/cors.ts";
import { authenticateBearerUser, createAdminClient } from "../_shared/supabaseClient.ts";
import { createDeleteAccountHandler } from "./handler.ts";

const ACTIVE_BOOKING_STATUSES = [
  "waiting",
  "checked_in",
  "in_service",
  "on_hold",
  "cancellation_requested",
];

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    const admin = createAdminClient();
    const handler = createDeleteAccountHandler({
      authenticate: (r) => authenticateBearerUser(r, admin),
      async isTenantActive(tenantId) {
        const { data, error } = await admin
          .from("tenants")
          .select("is_active")
          .eq("id", tenantId)
          .maybeSingle();
        if (error) throw new Error("tenant_lookup_failed");
        return data?.is_active === true;
      },
      async countActiveOwnersForTenant(tenantId) {
        const { count, error } = await admin
          .from("profiles")
          .select("id", { count: "exact", head: true })
          .eq("tenant_id", tenantId)
          .eq("role", "admin_owner")
          .eq("is_suspended", false);
        if (error) throw new Error("owner_count_failed");
        return count ?? 0;
      },
      async countActiveCustomerBookings(userId) {
        const { count, error } = await admin
          .from("queue_reservations")
          .select("id", { count: "exact", head: true })
          .eq("customer_id", userId)
          .in("status", ACTIVE_BOOKING_STATUSES);
        if (error) throw new Error("active_booking_check_failed");
        return count ?? 0;
      },
      async removeStoragePrefix(bucket, prefix) {
        try {
          const { data: items, error } = await admin.storage
            .from(bucket)
            .list(prefix, { limit: 100 });
          if (error || !items || items.length === 0) return;
          const paths = items
            .filter((item) => Boolean(item.name))
            .map((item) => `${prefix}/${item.name}`);
          if (paths.length > 0) {
            await admin.storage.from(bucket).remove(paths);
          }
        } catch {
          // Best-effort cleanup; never block account erasure on orphaned media.
        }
      },
      async anonymizeCustomerReservations(userId) {
        const { error } = await admin
          .from("queue_reservations")
          .update({
            customer_name: "Pelanggan Dihapus",
            customer_phone: null,
          })
          .eq("customer_id", userId);
        if (error) throw new Error("anonymize_failed");
      },
      async deleteAuthUser(userId) {
        const { error } = await admin.auth.admin.deleteUser(userId);
        return { error: error ? { message: error.message } : null };
      },
    });
    return await handler(req);
  } catch {
    return jsonResponse({ error: "internal_server_error" }, 500);
  }
});
