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
  | { ok: false; status: 401 | 403 | 503; error: string };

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

  // Strictly read authoritative authorization state from live public.profiles
  // (closing JWT app_metadata staleness on demotion, tenant reassignment, or suspension).
  const appMeta = (data.user.app_metadata ?? {}) as Record<string, unknown>;
  const { data: profile, error: profileError } = await adminClient
    .from("profiles")
    .select("role, tenant_id, is_suspended, full_name")
    .eq("id", data.user.id)
    .maybeSingle();

  if (profileError) {
    return { ok: false, status: 503, error: "auth_profile_lookup_failed" };
  }
  if (!profile) {
    return { ok: false, status: 401, error: "profile_not_found" };
  }

  const rawRole = typeof profile.role === "string" ? profile.role : "customer";
  const role: AppRole = VALID_ROLES.has(rawRole as AppRole) ? (rawRole as AppRole) : "customer";
  const tenantId = typeof profile.tenant_id === "string" && profile.tenant_id.trim()
    ? profile.tenant_id.trim()
    : null;
  const isSuspended = appMeta.is_suspended === true || profile.is_suspended === true;

  if (isSuspended) {
    return { ok: false, status: 403, error: "account_suspended" };
  }

  const userMeta = (data.user.user_metadata ?? {}) as Record<string, unknown>;
  const profileFullName = typeof profile.full_name === "string" && profile.full_name.trim()
    ? profile.full_name.trim()
    : null;
  const metaFullName = typeof userMeta.full_name === "string" && userMeta.full_name.trim()
    ? userMeta.full_name.trim()
    : null;
  const fullName = profileFullName ?? metaFullName;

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
