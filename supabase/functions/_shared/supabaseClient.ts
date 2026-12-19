import { createClient, type SupabaseClient } from "@supabase/supabase-js";

export type AppRole =
  | "customer"
  | "barberman"
  | "cashier"
  | "admin_owner"
  | "super_admin";

export interface AuthenticatedUser {
  id: string;
  email: string | null;
  role: AppRole;
  tenantId: string | null;
  isSuspended: boolean;
  fullName: string | null;
}

export type AuthResult =
  | { ok: true; user: AuthenticatedUser }
  | { ok: false; status: 401 | 403; error: string };

const VALID_ROLES = new Set<AppRole>([
  "customer",
  "barberman",
  "cashier",
  "admin_owner",
  "super_admin",
]);

export function createAdminClient(): SupabaseClient {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    throw new Error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY environment variable");
  }
  return createClient(supabaseUrl, serviceRoleKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });
}

export async function authenticateBearerUser(
  req: Request,
  adminClient: SupabaseClient,
): Promise<AuthResult> {
  const authHeader = req.headers.get("Authorization") ?? req.headers.get("authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return { ok: false, status: 401, error: "missing_bearer_token" };
  }
  const token = authHeader.slice(7).trim();
  if (!token) {
    return { ok: false, status: 401, error: "empty_bearer_token" };
  }

  const { data, error } = await adminClient.auth.getUser(token);
  if (error || !data?.user) {
    return { ok: false, status: 401, error: "invalid_bearer_token" };
  }

  // Strictly read authoritative authorization claims from app_metadata (never user_metadata).
  const appMeta = (data.user.app_metadata ?? {}) as Record<string, unknown>;
  const rawRole = typeof appMeta.role === "string" ? appMeta.role : "customer";
  const role: AppRole = VALID_ROLES.has(rawRole as AppRole) ? (rawRole as AppRole) : "customer";
  const tenantId = typeof appMeta.tenant_id === "string" && appMeta.tenant_id.trim()
    ? appMeta.tenant_id.trim()
    : null;
  const isSuspended = appMeta.is_suspended === true;

  if (isSuspended) {
    return { ok: false, status: 403, error: "account_suspended" };
  }

  const userMeta = (data.user.user_metadata ?? {}) as Record<string, unknown>;
  const fullName = typeof userMeta.full_name === "string" && userMeta.full_name.trim()
    ? userMeta.full_name.trim()
    : null;

  return {
    ok: true,
    user: {
      id: data.user.id,
      email: data.user.email ?? null,
      role,
      tenantId,
      isSuspended,
      fullName,
    },
  };
}
