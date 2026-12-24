import { buildValidStaticQris, validateStaticQris } from "./_shared/emvcoQris.ts";
import type { AuthResult } from "./_shared/supabaseClient.ts";
import { computeDompetkuSignature } from "./_shared/webhookSecurity.ts";
import { assert, assertEquals } from "./_shared/testUtils.ts";
import { createBookQueueHandler, type BookQueueAtomicParams } from "./book-queue/handler.ts";
import { createDeleteAccountHandler, type DeleteAccountDeps } from "./delete-account/handler.ts";
import { createDompetkuWebhookHandler } from "./dompetku-webhook/handler.ts";
import { createExpireUnpaidHandler } from "./expire-unpaid/handler.ts";
import { createSendPushHandler } from "./send-push/handler.ts";

const TENANT_ID = "11111111-1111-4111-8111-111111111101";
const OTHER_TENANT_ID = "11111111-1111-4111-8111-111111111102";
const SERVICE_ID = "33333333-3333-4333-8333-333333330103";
const CUSTOMER_ID = "44444444-4444-4444-8444-444444444401";
const STATIC_QRIS = buildValidStaticQris("FEBRIAN BARBERSHOP", "TEGAL");
const WEBHOOK_SECRET = "webhook-secret-handler-test-012345";

function makeAuth(
  role: "customer" | "cashier" | "admin_owner" | "super_admin",
  tenantId: string | null = null,
): AuthResult {
  return {
    ok: true,
    user: {
      id: CUSTOMER_ID,
      email: "user@example.test",
      role,
      tenantId,
      isSuspended: false,
      fullName: "Budi",
    },
  };
}

function makeBookQueueDeps(authResult: AuthResult, overrides: Record<string, unknown> = {}) {
  let capturedParams: BookQueueAtomicParams | null = null;
  const deps = {
    authenticate: () => Promise.resolve(authResult),
    bookQueueAtomic: (params: BookQueueAtomicParams) => {
      capturedParams = params;
      return Promise.resolve({
        data: {
          reservation_id: "res-1",
          payment_id: "pay-1",
          ticket_number: "S-01",
          expected_amount: 45001,
          qris_dynamic_payload: STATIC_QRIS.replace("010211", "010212").replace("5802ID", "5405450015802ID"),
          db_latency_ms: 3.1,
        },
        error: null,
      });
    },
    now: () => new Date("2026-12-20T03:00:00.000Z"),
    ...overrides,
  };
  return {
    deps,
    getCapturedParams: () => capturedParams,
  };
}

Deno.test("book-queue enforces auth, RBAC, date/add-on validation, QRIS error mapping, and single atomic RPC", async () => {
  // 401 unauthenticated
  const unauthHandler = createBookQueueHandler(
    makeBookQueueDeps({ ok: false, status: 401, error: "missing_bearer_token" }).deps,
  );
  assertEquals((await unauthHandler(new Request("http://local/book-queue", { method: "POST" }))).status, 401);

  // 403 customer cannot create walk_in
  const custHandler = createBookQueueHandler(makeBookQueueDeps(makeAuth("customer")).deps);
  assertEquals(
    (await custHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "walk_in",
          payment_method: "cash",
          is_smart_dispatch: true,
        }),
      }),
    )).status,
    403,
  );

  // 403 cross-tenant cashier cannot create walk_in
  const crossStaffHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("cashier", OTHER_TENANT_ID)).deps,
  );
  assertEquals(
    (await crossStaffHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "walk_in",
          payment_method: "cash",
          is_smart_dispatch: true,
        }),
      }),
    )).status,
    403,
  );

  // 400 online + cash rejected by atomic RPC when tenant disables solo pay-at-shop mode
  const cashBlockedHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("cashier", TENANT_ID), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "22023", message: "cash_not_allowed_for_online_booking" },
        }),
    }).deps,
  );
  const cashBlockedRes = await cashBlockedHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        tenant_id: TENANT_ID,
        service_id: SERVICE_ID,
        booking_type: "online",
        payment_method: "cash",
        is_smart_dispatch: true,
      }),
    }),
  );
  assertEquals(cashBlockedRes.status, 400);
  assertEquals((await cashBlockedRes.json()).error, "cash_not_allowed_for_online_booking");

  // 201 online + cash allowed when solo-barber tenant enables allow_pay_at_shop in atomic RPC
  const soloCashHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer")).deps,
  );
  const soloCashRes = await soloCashHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        tenant_id: TENANT_ID,
        service_id: SERVICE_ID,
        booking_type: "online",
        payment_method: "cash",
        is_smart_dispatch: true,
      }),
    }),
  );
  assertEquals(soloCashRes.status, 201);

  // 400 past queue_date rejected
  assertEquals(
    (await custHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "online",
          payment_method: "qris",
          is_smart_dispatch: true,
          queue_date: "2020-01-01",
        }),
      }),
    )).status,
    400,
  );

  // 400 malformed additional_services rejected
  assertEquals(
    (await custHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "online",
          payment_method: "qris",
          is_smart_dispatch: true,
          additional_services: [12345],
        }),
      }),
    )).status,
    400,
  );

  // 400 unpriced add-on without service_id or non-string service_id rejected
  for (const badAddOns of [[{ name: "Free Bleaching" }], [{ service_id: 123, name: "Bad" }]]) {
    assertEquals(
      (await custHandler(
        new Request("http://local/book-queue", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            tenant_id: TENANT_ID,
            service_id: SERVICE_ID,
            booking_type: "online",
            payment_method: "qris",
            is_smart_dispatch: true,
            additional_services: badAddOns,
          }),
        }),
      )).status,
      400,
    );
  }

  // 400 invalid_additional_service mapped directly from atomic RPC
  const badAddOnRpcHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "22023", message: "invalid_additional_service: not found for tenant" },
        }),
    }).deps,
  );
  const badAddOnRes = await badAddOnRpcHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        tenant_id: TENANT_ID,
        service_id: SERVICE_ID,
        booking_type: "online",
        payment_method: "qris",
        is_smart_dispatch: true,
        additional_services: [{ service_id: SERVICE_ID, name: "Cut Only" }],
      }),
    }),
  );
  assertEquals(badAddOnRes.status, 400);
  assertEquals((await badAddOnRes.json()).error, "invalid_additional_service");

  // 422 invalid_tenant_qris mapped cleanly from atomic RPC
  const badQrisHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "22023", message: "invalid_tenant_qris: CRC mismatch" },
        }),
    }).deps,
  );
  assertEquals(
    (await badQrisHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "online",
          payment_method: "qris",
          is_smart_dispatch: true,
        }),
      }),
    )).status,
    422,
  );

  // 201 online booking happy path + dynamic QRIS + p_allow_reserve_chair=false for customer
  const happy = makeBookQueueDeps(makeAuth("customer"));
  const happyHandler = createBookQueueHandler(happy.deps);
  const res201 = await happyHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        tenant_id: TENANT_ID,
        service_id: SERVICE_ID,
        booking_type: "online",
        payment_method: "qris",
        is_smart_dispatch: true,
        additional_services: [{ service_id: SERVICE_ID, name: "Hair Tonic" }],
      }),
    }),
  );
  assertEquals(res201.status, 201);
  assert(res201.headers.get("X-Booking-Latency-Ms") !== null);
  assertEquals(happy.getCapturedParams()?.p_allow_reserve_chair, false);
  const payload = await res201.json() as { qris_dynamic_payload: string };
  assert(payload.qris_dynamic_payload.includes("540545001"));
  assertEquals(validateStaticQris(payload.qris_dynamic_payload).valid, false);

  // 409 unique_code_exhausted
  const exhaustedHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "P0001", message: "unique_code_exhausted: all 999 slots occupied" },
        }),
    }).deps,
  );
  assertEquals(
    (await exhaustedHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          tenant_id: TENANT_ID,
          service_id: SERVICE_ID,
          booking_type: "online",
          payment_method: "qris",
          is_smart_dispatch: true,
        }),
      }),
    )).status,
    409,
  );
});

Deno.test("dompetku-webhook rejects ?SECRET=, verifies HMAC, and delegates to atomic RPC", async () => {
  const nowMs = 1_766_200_000_000;
  const ts = String(Math.floor(nowMs / 1000));
  const seenTx = new Set<string>();

  const handler = createDompetkuWebhookHandler({
    fetchTenantSecretBySlug: (slug) =>
      Promise.resolve(
        slug === "febrian-barbershop"
          ? { tenantId: TENANT_ID, webhookSecret: WEBHOOK_SECRET, allowedAppSources: ["QRIS", "DANA"] }
          : null,
      ),
    verifyDompetkuPaymentAtomic: (input) => {
      if (seenTx.has(input.dompetkuTxId)) {
        return Promise.resolve({ status: "duplicate_ignored", payment_id: "pay-1" });
      }
      if (input.amount === 40001) {
        seenTx.add(input.dompetkuTxId);
        return Promise.resolve({
          status: "matched",
          payment_id: "pay-1",
          reservation_id: "res-1",
          ticket_number: "S-01",
        });
      }
      return Promise.resolve({ status: "recorded_unmatched", dompetku_tx_id: input.dompetkuTxId });
    },
    nowMs: () => nowMs,
  });

  // Case-insensitive ?SECRET= blocked
  assertEquals(
    (await handler(new Request("http://local/dompetku-webhook/febrian-barbershop?SECRET=abc", { method: "POST" }))).status,
    400,
  );

  // 401 bad signature
  const bodyMatched = JSON.stringify({
    dompetku_tx_id: "TX-MATCH-1",
    tx_type: "qris_in",
    amount: 40001,
    app_source: "QRIS",
  });
  assertEquals(
    (await handler(
      new Request("http://local/dompetku-webhook/febrian-barbershop", {
        method: "POST",
        headers: {
          "X-Dompetku-Timestamp": ts,
          "X-Dompetku-Signature": "deadbeef",
          "Content-Type": "application/json",
        },
        body: bodyMatched,
      }),
    )).status,
    401,
  );

  // 200 matched + 200 duplicate_ignored
  const sigMatched = await computeDompetkuSignature(WEBHOOK_SECRET, ts, bodyMatched);
  const resMatch = await handler(
    new Request("http://local/dompetku-webhook/febrian-barbershop", {
      method: "POST",
      headers: {
        "X-Dompetku-Timestamp": ts,
        "X-Dompetku-Signature": sigMatched,
        "Content-Type": "application/json",
      },
      body: bodyMatched,
    }),
  );
  assertEquals(resMatch.status, 200);
  assertEquals((await resMatch.json()).status, "matched");

  const resDup = await handler(
    new Request("http://local/dompetku-webhook/febrian-barbershop", {
      method: "POST",
      headers: {
        "X-Dompetku-Timestamp": ts,
        "X-Dompetku-Signature": sigMatched,
        "Content-Type": "application/json",
      },
      body: bodyMatched,
    }),
  );
  assertEquals(resDup.status, 200);
  assertEquals((await resDup.json()).status, "duplicate_ignored");

  // 200 recorded_unmatched
  const bodyUnmatched = JSON.stringify({
    dompetku_tx_id: "TX-UNMATCHED-1",
    tx_type: "credit",
    amount: 99999,
    app_source: "DANA",
  });
  const sigUnmatched = await computeDompetkuSignature(WEBHOOK_SECRET, ts, bodyUnmatched);
  const resUnmatched = await handler(
    new Request("http://local/dompetku-webhook/febrian-barbershop", {
      method: "POST",
      headers: {
        "X-Dompetku-Timestamp": ts,
        "X-Dompetku-Signature": sigUnmatched,
        "Content-Type": "application/json",
      },
      body: bodyUnmatched,
    }),
  );
  assertEquals(resUnmatched.status, 200);
  assertEquals((await resUnmatched.json()).status, "recorded_unmatched");
});

Deno.test("expire-unpaid enforces >=16-char CRON_SECRET timing-safely", async () => {
  const shortCfg = createExpireUnpaidHandler({
    getCronSecret: () => "too-short",
    expireStaleReservations: () => Promise.resolve(0),
  });
  assertEquals((await shortCfg(new Request("http://local/expire-unpaid", { method: "POST" }))).status, 500);

  const handler = createExpireUnpaidHandler({
    getCronSecret: () => "cron-secret-test-999999",
    expireStaleReservations: () => Promise.resolve(3),
    now: () => new Date("2026-12-20T04:00:00.000Z"),
  });
  assertEquals(
    (await handler(new Request("http://local/expire-unpaid", { method: "POST", headers: { "X-Cron-Secret": "wrong" } }))).status,
    401,
  );
  const okRes = await handler(
    new Request("http://local/expire-unpaid", { method: "POST", headers: { "X-Cron-Secret": "cron-secret-test-999999" } }),
  );
  assertEquals(okRes.status, 200);
  assertEquals(await okRes.json(), { expired_count: 3, checked_at: "2026-12-20T04:00:00.000Z" });
});

Deno.test("send-push enforces auth, target cap, FCM failure handling, and graceful skip", async () => {
  const fakeSa = JSON.stringify({
    project_id: "proj",
    client_email: "svc@proj.iam.gserviceaccount.com",
    private_key: "-----BEGIN PRIVATE KEY-----\\nABC\\n-----END PRIVATE KEY-----",
  });

  const handler = createSendPushHandler({
    getInternalSecret: () => "internal-secret-test-8888",
    getFcmServiceAccountJson: () => undefined,
    authenticate: () => Promise.resolve(makeAuth("customer")),
    fetchTokensForUsers: () => Promise.resolve(["tok-1"]),
    sendFcmBatch: () => Promise.resolve({ sent: 1, failed: 0 }),
  });

  // Customer JWT forbidden
  assertEquals(
    (await handler(
      new Request("http://local/send-push", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ user_ids: [CUSTOMER_ID], title: "Halo", body: "Tes" }),
      }),
    )).status,
    403,
  );

  // > 500 targets rejected
  const tooManyTokens = Array.from({ length: 501 }, (_, i) => `tok-${i}`);
  assertEquals(
    (await handler(
      new Request("http://local/send-push", {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-Internal-Secret": "internal-secret-test-8888" },
        body: JSON.stringify({ fcm_tokens: tooManyTokens, title: "Halo", body: "Tes" }),
      }),
    )).status,
    400,
  );

  // Tenant cashier blocked from raw tokens
  const staffHandler = createSendPushHandler({
    getInternalSecret: () => "internal-secret-test-8888",
    getFcmServiceAccountJson: () => undefined,
    authenticate: () => Promise.resolve(makeAuth("cashier", TENANT_ID)),
    fetchTokensForUsers: () => Promise.resolve(["tok-1"]),
    sendFcmBatch: () => Promise.resolve({ sent: 1, failed: 0 }),
  });
  assertEquals(
    (await staffHandler(
      new Request("http://local/send-push", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ fcm_tokens: ["arbitrary-token"], title: "Halo", body: "Tes" }),
      }),
    )).status,
    403,
  );

  // Graceful 202 when FCM unconfigured
  const resSkip = await handler(
    new Request("http://local/send-push", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Internal-Secret": "internal-secret-test-8888" },
      body: JSON.stringify({ user_ids: [CUSTOMER_ID], title: "Giliran Anda", body: "Masuk kursi #1" }),
    }),
  );
  assertEquals(resSkip.status, 202);
  assertEquals((await resSkip.json()).skipped, true);

  // 502 with CORS headers when sendFcmBatch throws
  const failingHandler = createSendPushHandler({
    getInternalSecret: () => "internal-secret-test-8888",
    getFcmServiceAccountJson: () => fakeSa,
    authenticate: () => Promise.resolve(makeAuth("super_admin")),
    fetchTokensForUsers: () => Promise.resolve(["tok-1"]),
    sendFcmBatch: () => Promise.reject(new Error("network_down")),
  });
  const resFail = await failingHandler(
    new Request("http://local/send-push", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Internal-Secret": "internal-secret-test-8888" },
      body: JSON.stringify({ user_ids: [CUSTOMER_ID], title: "Halo", body: "Tes" }),
    }),
  );
  assertEquals(resFail.status, 502);
  assertEquals(resFail.headers.get("Access-Control-Allow-Origin"), "*");
  assertEquals((await resFail.json()).delivered, false);

  // 502 when sent === 0 && failed > 0
  const allFailHandler = createSendPushHandler({
    getInternalSecret: () => "internal-secret-test-8888",
    getFcmServiceAccountJson: () => fakeSa,
    authenticate: () => Promise.resolve(makeAuth("super_admin")),
    fetchTokensForUsers: () => Promise.resolve(["tok-1"]),
    sendFcmBatch: () => Promise.resolve({ sent: 0, failed: 1 }),
  });
  const resAllFail = await allFailHandler(
    new Request("http://local/send-push", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Internal-Secret": "internal-secret-test-8888" },
      body: JSON.stringify({ user_ids: [CUSTOMER_ID], title: "Halo", body: "Tes" }),
    }),
  );
  assertEquals(resAllFail.status, 502);
  assertEquals((await resAllFail.json()).delivered, false);
});

Deno.test("book-queue handles Idempotency-Key validation, pass-through, replay 200, conflict 409, and CORS", async () => {
  // CORS preflight exposes idempotency-key
  const corsHandler = createBookQueueHandler(makeBookQueueDeps(makeAuth("customer")).deps);
  const preflight = await corsHandler(
    new Request("http://local/book-queue", { method: "OPTIONS" }),
  );
  assertEquals(preflight.status, 204);
  const allowHeaders = preflight.headers.get("Access-Control-Allow-Headers") ?? "";
  assert(allowHeaders.includes("idempotency-key"));
  const exposeHeaders = preflight.headers.get("Access-Control-Expose-Headers") ?? "";
  assert(exposeHeaders.includes("X-Idempotent-Replay"));
  assert(exposeHeaders.includes("X-Booking-Latency-Ms"));

  const validBody = JSON.stringify({
    tenant_id: TENANT_ID,
    service_id: SERVICE_ID,
    booking_type: "online",
    payment_method: "qris",
    is_smart_dispatch: true,
  });

  // Malformed key (<8 chars, whitespace-only, or invalid chars) rejected with 400
  for (const badKey of ["   ", "short", "bad key with spaces", "bad$key!1234"]) {
    const res = await corsHandler(
      new Request("http://local/book-queue", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": badKey,
        },
        body: validBody,
      }),
    );
    assertEquals(res.status, 400);
    assertEquals((await res.json()).error, "invalid_idempotency_key");
  }

  // Valid key passed through as p_idempotency_key
  const fresh = makeBookQueueDeps(makeAuth("customer"));
  const freshRes = await createBookQueueHandler(fresh.deps)(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": "bk-test-key-0001",
      },
      body: validBody,
    }),
  );
  assertEquals(freshRes.status, 201);
  assertEquals(fresh.getCapturedParams()?.p_idempotency_key, "bk-test-key-0001");
  assertEquals(freshRes.headers.get("X-Idempotent-Replay"), null);

  // Replay returns 200 with X-Idempotent-Replay: true
  const replayHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: {
            reservation_id: "res-1",
            payment_id: "pay-1",
            ticket_number: "S-01",
            expected_amount: 45001,
            db_latency_ms: 1.2,
            idempotent_replay: true,
          },
          error: null,
        }),
    }).deps,
  );
  const replayRes = await replayHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": "bk-test-key-0001",
      },
      body: validBody,
    }),
  );
  assertEquals(replayRes.status, 200);
  assertEquals(replayRes.headers.get("X-Idempotent-Replay"), "true");
  assertEquals((await replayRes.json()).idempotent_replay, true);

  // Key conflict returns 409
  const conflictHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "23505", message: "idempotency_key_conflict" },
        }),
    }).deps,
  );
  const conflictRes = await conflictHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": "bk-test-key-0001",
      },
      body: validBody,
    }),
  );
  assertEquals(conflictRes.status, 409);
  assertEquals((await conflictRes.json()).error, "idempotency_key_conflict");

  // RPC-level invalid_idempotency_key maps to 400
  const invalidRpcHandler = createBookQueueHandler(
    makeBookQueueDeps(makeAuth("customer"), {
      bookQueueAtomic: () =>
        Promise.resolve({
          data: null,
          error: { code: "22023", message: "invalid_idempotency_key" },
        }),
    }).deps,
  );
  const invalidRpcRes = await invalidRpcHandler(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: validBody,
    }),
  );
  assertEquals(invalidRpcRes.status, 400);
  assertEquals((await invalidRpcRes.json()).error, "invalid_idempotency_key");

  // Midnight-rollover retry: past queue_date WITH valid Idempotency-Key reaches RPC for replay.
  let rolloverDate: string | null = null;
  const rollover = makeBookQueueDeps(makeAuth("customer"), {
    bookQueueAtomic: (params: BookQueueAtomicParams) => {
      rolloverDate = params.p_queue_date;
      return Promise.resolve({
        data: {
          reservation_id: "res-midnight",
          payment_id: "pay-midnight",
          ticket_number: "S-99",
          expected_amount: 45001,
          queue_date: params.p_queue_date,
          db_latency_ms: 1.0,
          idempotent_replay: true,
        },
        error: null,
      });
    },
  });
  const rolloverRes = await createBookQueueHandler(rollover.deps)(
    new Request("http://local/book-queue", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Idempotency-Key": "bk-test-midnight",
      },
      body: JSON.stringify({
        tenant_id: TENANT_ID,
        service_id: SERVICE_ID,
        booking_type: "online",
        payment_method: "qris",
        is_smart_dispatch: true,
        queue_date: "2026-12-19",
      }),
    }),
  );
  assertEquals(rolloverRes.status, 200);
  assertEquals(rolloverRes.headers.get("X-Idempotent-Replay"), "true");
  assertEquals(rolloverDate, "2026-12-19");
});

function makeDeleteAccountDeps(
  authResult: AuthResult,
  overrides: Partial<DeleteAccountDeps> = {},
) {
  const calls = {
    removedPrefixes: [] as string[],
    anonymized: [] as string[],
    deleted: [] as string[],
  };
  const deps: DeleteAccountDeps = {
    authenticate: () => Promise.resolve(authResult),
    isTenantActive: () => Promise.resolve(true),
    countActiveOwnersForTenant: () => Promise.resolve(1),
    countActiveCustomerBookings: () => Promise.resolve(0),
    removeStoragePrefix: (bucket, prefix) => {
      calls.removedPrefixes.push(`${bucket}:${prefix}`);
      return Promise.resolve();
    },
    anonymizeCustomerReservations: (userId) => {
      calls.anonymized.push(userId);
      return Promise.resolve();
    },
    deleteAuthUser: (userId) => {
      calls.deleted.push(userId);
      return Promise.resolve({ error: null });
    },
    ...overrides,
  };
  return { deps, calls };
}

Deno.test("delete-account rejects missing or wrong confirmation", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("customer"));
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "BATAL" }),
    }),
  );
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_confirmation");
  assertEquals(calls.deleted.length, 0);
});

Deno.test("delete-account blocks super_admin self-deletion", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("super_admin"));
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "HAPUS" }),
    }),
  );
  assertEquals(res.status, 409);
  assertEquals((await res.json()).error, "super_admin_cannot_self_delete");
  assertEquals(calls.deleted.length, 0);
});

Deno.test("delete-account blocks sole active admin_owner", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("admin_owner", TENANT_ID), {
    isTenantActive: () => Promise.resolve(true),
    countActiveOwnersForTenant: () => Promise.resolve(1),
  });
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "hapus" }),
    }),
  );
  assertEquals(res.status, 409);
  assertEquals((await res.json()).error, "sole_owner_cannot_delete");
  assertEquals(calls.deleted.length, 0);
});

Deno.test("delete-account blocks customer with active bookings", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("customer"), {
    countActiveCustomerBookings: () => Promise.resolve(1),
  });
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "HAPUS" }),
    }),
  );
  assertEquals(res.status, 409);
  assertEquals((await res.json()).error, "active_booking_blocks_delete");
  assertEquals(calls.deleted.length, 0);
});

Deno.test("delete-account cleans storage, anonymizes PII, and deletes customer", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("customer"));
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "HAPUS" }),
    }),
  );
  assertEquals(res.status, 200);
  assertEquals((await res.json()).deleted, true);
  assertEquals(calls.removedPrefixes, [
    `public-media:avatars/${CUSTOMER_ID}`,
    `kyc-documents:${CUSTOMER_ID}`,
  ]);
  assertEquals(calls.anonymized, [CUSTOMER_ID]);
  assertEquals(calls.deleted, [CUSTOMER_ID]);
});

Deno.test("delete-account allows cashier deletion", async () => {
  const { deps, calls } = makeDeleteAccountDeps(makeAuth("cashier", TENANT_ID));
  const res = await createDeleteAccountHandler(deps)(
    new Request("http://local/delete-account", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ confirmation: "HAPUS" }),
    }),
  );
  assertEquals(res.status, 200);
  assertEquals(calls.deleted, [CUSTOMER_ID]);
});
