import { corsPreflightResponse, jsonResponse } from "../_shared/cors.ts";
import type { AuthResult } from "../_shared/supabaseClient.ts";

export interface DeleteAccountDeps {
  authenticate(req: Request): Promise<AuthResult>;
  isTenantActive(tenantId: string): Promise<boolean>;
  countActiveOwnersForTenant(tenantId: string): Promise<number>;
  countActiveCustomerBookings(userId: string): Promise<number>;
  removeStoragePrefix(bucket: "public-media" | "kyc-documents", prefix: string): Promise<void>;
  anonymizeCustomerReservations(userId: string): Promise<void>;
  deleteAuthUser(userId: string): Promise<{ error: { message: string } | null }>;
}

export function createDeleteAccountHandler(deps: DeleteAccountDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return corsPreflightResponse();
    if (req.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    const auth = await deps.authenticate(req);
    if (!auth.ok) {
      return jsonResponse({ error: auth.error }, auth.status);
    }
    const { user } = auth;

    let body: Record<string, unknown> = {};
    try {
      const parsed = await req.json();
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        body = parsed as Record<string, unknown>;
      }
    } catch {
      return jsonResponse({ error: "invalid_confirmation" }, 400);
    }

    const confirmation = typeof body.confirmation === "string"
      ? body.confirmation.trim().toUpperCase()
      : "";
    if (confirmation !== "HAPUS") {
      return jsonResponse({ error: "invalid_confirmation" }, 400);
    }

    if (user.role === "super_admin") {
      return jsonResponse({ error: "super_admin_cannot_self_delete" }, 409);
    }

    if (user.role === "admin_owner" && user.tenantId) {
      const activeTenant = await deps.isTenantActive(user.tenantId);
      if (activeTenant) {
        const ownerCount = await deps.countActiveOwnersForTenant(user.tenantId);
        if (ownerCount <= 1) {
          return jsonResponse({ error: "sole_owner_cannot_delete" }, 409);
        }
      }
    }

    if (user.role === "customer") {
      const activeBookings = await deps.countActiveCustomerBookings(user.id);
      if (activeBookings > 0) {
        return jsonResponse({ error: "active_booking_blocks_delete" }, 409);
      }
    }

    // Best-effort storage cleanup via Storage API (never raw SQL delete on storage.objects).
    await deps.removeStoragePrefix("public-media", `avatars/${user.id}`);
    await deps.removeStoragePrefix("kyc-documents", user.id);

    // Anonymize historical queue PII so store cash/thesis ledgers stay intact.
    await deps.anonymizeCustomerReservations(user.id);

    const { error } = await deps.deleteAuthUser(user.id);
    if (error) {
      return jsonResponse({ error: "delete_account_failed" }, 500);
    }

    return jsonResponse({ deleted: true }, 200);
  };
}
