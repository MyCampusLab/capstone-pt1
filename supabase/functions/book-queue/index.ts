import { jsonResponse } from "../_shared/cors.ts";
import { authenticateBearerUser, createAdminClient } from "../_shared/supabaseClient.ts";
import { createBookQueueHandler } from "./handler.ts";

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    const admin = createAdminClient();
    const handler = createBookQueueHandler({
      authenticate: (r) => authenticateBearerUser(r, admin),
      async bookQueueAtomic(params) {
        const { data, error } = await admin.rpc("book_queue_atomic", params);
        return {
          data: (data as Record<string, unknown> | null) ?? null,
          error: error ? { code: error.code, message: error.message } : null,
        };
      },
    });
    return await handler(req);
  } catch (err) {
    const detail = err instanceof Error ? err.message : "internal_error";
    return jsonResponse({ error: "internal_server_error", detail }, 500);
  }
});
