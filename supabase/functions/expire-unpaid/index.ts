import { createAdminClient } from "../_shared/supabaseClient.ts";
import { createExpireUnpaidHandler } from "./handler.ts";

const handler = createExpireUnpaidHandler({
  getCronSecret: () => Deno.env.get("CRON_SECRET"),
  async expireStaleReservations() {
    const admin = createAdminClient();
    const { data, error } = await admin.rpc("expire_stale_waiting_reservations");
    if (error) throw error;
    return Number(data ?? 0);
  },
});

Deno.serve(handler);
