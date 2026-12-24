import { corsPreflightResponse, jsonResponse } from "../_shared/cors.ts";
import { getJakartaDateString, getJakartaWeekday } from "../_shared/smartDispatch.ts";
import type { AuthenticatedUser, AuthResult } from "../_shared/supabaseClient.ts";

export interface BookQueueAtomicParams {
  p_tenant_id: string;
  p_customer_id: string | null;
  p_created_by_user_id: string;
  p_service_id: string;
  p_additional_services: unknown[];
  p_queue_date: string;
  p_customer_name: string;
  p_customer_phone: string | null;
  p_notes: string | null;
  p_booking_type: "online" | "walk_in";
  p_is_smart_dispatch: boolean;
  p_preferred_barber_id: string | null;
  p_allow_reserve_chair: boolean;
  p_payment_method: "qris" | "cash" | "transfer_manual";
  p_expires_minutes: number;
  p_buffer_minutes: number;
  p_idempotency_key: string | null;
}

export interface BookQueueDeps {
  authenticate(req: Request): Promise<AuthResult>;
  bookQueueAtomic(
    params: BookQueueAtomicParams,
  ): Promise<{ data: Record<string, unknown> | null; error: { code?: string; message: string } | null }>;
  now?: () => Date;
  perfNow?: () => number;
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const IDEMPOTENCY_KEY_RE = /^[A-Za-z0-9._:-]{8,128}$/;
const MAX_ADDITIONAL_SERVICES = 10;
const MAX_ADDITIONAL_SERVICES_BYTES = 4096;

function isStaffForTenant(user: AuthenticatedUser, tenantId: string): boolean {
  if (user.role === "super_admin") return true;
  return (user.role === "admin_owner" || user.role === "cashier") && user.tenantId === tenantId;
}

function validateAdditionalServices(raw: unknown): { ok: true; value: unknown[] } | { ok: false; error: string } {
  if (raw === undefined || raw === null) {
    return { ok: true, value: [] };
  }
  if (!Array.isArray(raw)) {
    return { ok: false, error: "invalid_additional_services" };
  }
  if (raw.length > MAX_ADDITIONAL_SERVICES) {
    return { ok: false, error: "too_many_additional_services" };
  }

  const sanitized: unknown[] = [];
  for (const item of raw) {
    if (typeof item === "string" && UUID_RE.test(item.trim())) {
      sanitized.push(item.trim());
    } else if (item && typeof item === "object" && !Array.isArray(item)) {
      const obj = item as Record<string, unknown>;
      const serviceId = typeof obj.service_id === "string" ? obj.service_id.trim() : "";
      if (!UUID_RE.test(serviceId)) {
        return { ok: false, error: "invalid_additional_services_item" };
      }
      const name = typeof obj.name === "string" ? obj.name.trim().slice(0, 120) : "";
      sanitized.push(name ? { service_id: serviceId, name } : { service_id: serviceId });
    } else {
      return { ok: false, error: "invalid_additional_services_item" };
    }
  }

  if (new TextEncoder().encode(JSON.stringify(sanitized)).length > MAX_ADDITIONAL_SERVICES_BYTES) {
    return { ok: false, error: "additional_services_too_large" };
  }
  return { ok: true, value: sanitized };
}

export function createBookQueueHandler(deps: BookQueueDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") {
      return corsPreflightResponse();
    }
    if (req.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }

    const auth = await deps.authenticate(req);
    if (!auth.ok) {
      return jsonResponse({ error: auth.error }, auth.status);
    }
    const user = auth.user;

    const rawIdempotencyKey = req.headers.get("Idempotency-Key");
    let idempotencyKey: string | null = null;
    if (rawIdempotencyKey !== null) {
      const trimmedKey = rawIdempotencyKey.trim();
      if (!IDEMPOTENCY_KEY_RE.test(trimmedKey)) {
        return jsonResponse({ error: "invalid_idempotency_key" }, 400);
      }
      idempotencyKey = trimmedKey;
    }

    let body: Record<string, unknown>;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return jsonResponse({ error: "invalid_json_body" }, 400);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return jsonResponse({ error: "invalid_json_body" }, 400);
    }

    const tenantId = typeof body.tenant_id === "string" ? body.tenant_id.trim() : "";
    const serviceId = typeof body.service_id === "string" ? body.service_id.trim() : "";
    const bookingType = body.booking_type;
    const paymentMethod = body.payment_method;
    const isSmartDispatch = body.is_smart_dispatch;
    const preferredBarberId = typeof body.preferred_barber_id === "string" && body.preferred_barber_id.trim()
      ? body.preferred_barber_id.trim()
      : null;

    if (!UUID_RE.test(tenantId)) {
      return jsonResponse({ error: "invalid_tenant_id" }, 400);
    }
    if (!UUID_RE.test(serviceId)) {
      return jsonResponse({ error: "invalid_service_id" }, 400);
    }
    if (bookingType !== "online" && bookingType !== "walk_in") {
      return jsonResponse({ error: "invalid_booking_type" }, 400);
    }
    if (
      paymentMethod !== "qris" &&
      paymentMethod !== "cash" &&
      paymentMethod !== "transfer_manual"
    ) {
      return jsonResponse({ error: "invalid_payment_method" }, 400);
    }
    if (typeof isSmartDispatch !== "boolean") {
      return jsonResponse({ error: "invalid_is_smart_dispatch" }, 400);
    }
    if (!isSmartDispatch && (!preferredBarberId || !UUID_RE.test(preferredBarberId))) {
      return jsonResponse({ error: "preferred_barber_id_required" }, 400);
    }

    const nowDate = deps.now ? deps.now() : new Date();
    const todayJakarta = getJakartaDateString(nowDate);
    const queueDateRaw = typeof body.queue_date === "string" && body.queue_date.trim()
      ? body.queue_date.trim()
      : todayJakarta;
    if (!DATE_RE.test(queueDateRaw)) {
      return jsonResponse({ error: "invalid_queue_date" }, 400);
    }
    try {
      getJakartaWeekday(queueDateRaw);
    } catch {
      return jsonResponse({ error: "invalid_queue_date" }, 400);
    }
    // Allow RPC replay check before past-date rejection when Idempotency-Key is supplied (midnight rollover).
    if (idempotencyKey === null && queueDateRaw < todayJakarta) {
      return jsonResponse({ error: "past_queue_date_not_allowed" }, 400);
    }

    const addServicesCheck = validateAdditionalServices(body.additional_services);
    if (!addServicesCheck.ok) {
      return jsonResponse({ error: addServicesCheck.error }, 400);
    }

    const callerIsTenantStaff = isStaffForTenant(user, tenantId);
    if (bookingType === "walk_in" && !callerIsTenantStaff) {
      return jsonResponse({ error: "forbidden_walk_in" }, 403);
    }

    const rawCustomerName = typeof body.customer_name === "string" ? body.customer_name.trim() : "";
    const emailLocal = user.email ? user.email.split("@")[0].trim() : "";
    const customerName = (rawCustomerName || user.fullName || emailLocal || "Pelanggan").slice(0, 120);
    const customerPhone = typeof body.customer_phone === "string" && body.customer_phone.trim()
      ? body.customer_phone.trim().slice(0, 32)
      : null;
    const notes = typeof body.notes === "string" && body.notes.trim()
      ? body.notes.trim().slice(0, 500)
      : null;

    const perfNow = deps.perfNow ?? (() => performance.now());
    const t0 = perfNow();

    // Single atomic PostgREST RPC: lock + Fuzzy Sugeno + Smart Dispatch + reservation + dynamic QRIS
    const customerId = bookingType === "online" ? user.id : null;
    const { data: rpcData, error: rpcError } = await deps.bookQueueAtomic({
      p_tenant_id: tenantId,
      p_customer_id: customerId,
      p_created_by_user_id: user.id,
      p_service_id: serviceId,
      p_additional_services: addServicesCheck.value,
      p_queue_date: queueDateRaw,
      p_customer_name: customerName,
      p_customer_phone: customerPhone,
      p_notes: notes,
      p_booking_type: bookingType,
      p_is_smart_dispatch: isSmartDispatch,
      p_preferred_barber_id: isSmartDispatch ? null : preferredBarberId,
      p_allow_reserve_chair: callerIsTenantStaff,
      p_payment_method: paymentMethod,
      p_expires_minutes: 15,
      p_buffer_minutes: 5,
      p_idempotency_key: idempotencyKey,
    });

    if (rpcError || !rpcData) {
      const errMsg = rpcError?.message ?? "reservation_failed";
      if (rpcError?.code === "P0001") {
        if (errMsg.includes("unique_code_exhausted")) {
          return jsonResponse({ error: "unique_code_exhausted" }, 409);
        }
        if (errMsg.includes("no_available_barber")) {
          return jsonResponse({ error: "no_available_barber", detail: errMsg }, 409);
        }
        if (errMsg.includes("tenant_closed")) {
          return jsonResponse({ error: "tenant_closed" }, 409);
        }
      }
      if (rpcError?.code === "23505" && errMsg.includes("idempotency_key_conflict")) {
        return jsonResponse({ error: "idempotency_key_conflict" }, 409);
      }
      if (rpcError?.code === "P0002") {
        return jsonResponse({ error: "resource_not_found", detail: errMsg }, 404);
      }
      if (rpcError?.code === "22023") {
        if (errMsg.includes("cash_not_allowed_for_online_booking")) {
          return jsonResponse({ error: "cash_not_allowed_for_online_booking" }, 400);
        }
        if (errMsg.includes("invalid_idempotency_key")) {
          return jsonResponse({ error: "invalid_idempotency_key" }, 400);
        }
        if (errMsg.startsWith("invalid_tenant_qris")) {
          return jsonResponse({ error: "invalid_tenant_qris", detail: errMsg }, 422);
        }
        if (errMsg.startsWith("invalid_additional_service")) {
          return jsonResponse({ error: "invalid_additional_service", detail: errMsg }, 400);
        }
        return jsonResponse({ error: "invalid_request", detail: errMsg }, 400);
      }
      return jsonResponse({ error: "booking_rpc_failed", detail: errMsg }, 500);
    }

    const serverLatencyMs = Number(Math.max(0, perfNow() - t0).toFixed(2));
    const isReplay = rpcData.idempotent_replay === true;
    const extraHeaders: Record<string, string> = {
      "X-Booking-Latency-Ms": String(serverLatencyMs),
    };
    if (isReplay) {
      extraHeaders["X-Idempotent-Replay"] = "true";
    }
    return jsonResponse(
      {
        ...rpcData,
        server_latency_ms: serverLatencyMs,
      },
      isReplay ? 200 : 201,
      extraHeaders,
    );
  };
}
