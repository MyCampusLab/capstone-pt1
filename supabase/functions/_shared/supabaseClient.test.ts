import { assertEquals } from "./testUtils.ts";
import { authenticateBearerUser } from "./supabaseClient.ts";
import type { SupabaseClient } from "@supabase/supabase-js";

function makeFakeClient(options: {
  authUser?: Record<string, unknown> | null;
  authError?: { message: string } | null;
  profile?: Record<string, unknown> | null;
  profileError?: { message: string } | null;
}): SupabaseClient {
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: { user: options.authUser ?? null },
          error: options.authError ?? null,
        }),
    },
    from: (_table: string) => ({
      select: (_cols: string) => ({
        eq: (_col: string, _val: string) => ({
          maybeSingle: () =>
            Promise.resolve({
              data: options.profile ?? null,
              error: options.profileError ?? null,
            }),
        }),
      }),
    }),
  } as unknown as SupabaseClient;
}

const baseReq = new Request("https://example.test/book-queue", {
  headers: { Authorization: "Bearer valid-token" },
});

Deno.test("authenticateBearerUser returns 503 on transient profile lookup error", async () => {
  const client = makeFakeClient({
    authUser: { id: "u1", email: "a@b.test", app_metadata: { role: "cashier" } },
    profileError: { message: "connection reset" },
  });
  const result = await authenticateBearerUser(baseReq, client);
  assertEquals(result, { ok: false, status: 503, error: "auth_profile_lookup_failed" });
});

Deno.test("authenticateBearerUser returns 401 when profile row is missing", async () => {
  const client = makeFakeClient({
    authUser: { id: "u1", email: "a@b.test", app_metadata: { role: "admin_owner" } },
    profile: null,
  });
  const result = await authenticateBearerUser(baseReq, client);
  assertEquals(result, { ok: false, status: 401, error: "profile_not_found" });
});

Deno.test("authenticateBearerUser uses live profile role/tenant over stale JWT app_metadata", async () => {
  const client = makeFakeClient({
    authUser: {
      id: "u1",
      email: "staff@test.local",
      app_metadata: { role: "admin_owner", tenant_id: "old-tenant", is_suspended: false },
      user_metadata: { full_name: "JWT Name" },
    },
    profile: {
      role: "customer",
      tenant_id: null,
      is_suspended: false,
      full_name: "Live Name",
    },
  });
  const result = await authenticateBearerUser(baseReq, client);
  assertEquals(result.ok, true);
  if (result.ok) {
    assertEquals(result.user.role, "customer");
    assertEquals(result.user.tenantId, null);
    assertEquals(result.user.fullName, "Live Name");
  }
});

Deno.test("authenticateBearerUser blocks suspended user from live profile", async () => {
  const client = makeFakeClient({
    authUser: {
      id: "u1",
      email: "staff@test.local",
      app_metadata: { role: "cashier", tenant_id: "t1", is_suspended: false },
    },
    profile: {
      role: "cashier",
      tenant_id: "t1",
      is_suspended: true,
      full_name: "Suspended",
    },
  });
  const result = await authenticateBearerUser(baseReq, client);
  assertEquals(result, { ok: false, status: 403, error: "account_suspended" });
});
