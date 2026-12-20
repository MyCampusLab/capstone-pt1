import http from "k6/http";
import { check } from "k6";
import { Counter, Rate, Trend } from "k6/metrics";

const steadyServerLatencyMs = new Trend("steady_server_latency_ms");
const steadyDbLatencyMs = new Trend("steady_db_latency_ms");
const burstServerLatencyMs = new Trend("burst_server_latency_ms");
const burstDbLatencyMs = new Trend("burst_db_latency_ms");
const bookingSuccessRate = new Rate("booking_success_rate");
const idempotentReplayOk = new Rate("idempotent_replay_ok");
const idempotentCreatedCount = new Counter("idempotent_created_count");
const idempotentReplayedCount = new Counter("idempotent_replayed_count");

const SUPABASE_URL = __ENV.SUPABASE_URL || "http://127.0.0.1:54321";
const SUPABASE_ANON_KEY = __ENV.SUPABASE_ANON_KEY || "";
const TEST_USER_JWT = __ENV.TEST_USER_JWT || "";
const TENANT_ID = __ENV.TENANT_ID || "11111111-1111-4111-8111-111111111101";
const SERVICE_ID = __ENV.SERVICE_ID || "33333333-3333-4333-8333-333333330103";

export const options = {
  scenarios: {
    steady_state_latency: {
      executor: "per-vu-iterations",
      vus: 1,
      iterations: 10,
      maxDuration: "30s",
      exec: "runSteadyState",
    },
    concurrent_burst: {
      executor: "per-vu-iterations",
      vus: 12,
      iterations: 1,
      startTime: "8s",
      maxDuration: "30s",
      exec: "runBurst",
    },
    idempotent_replay_burst: {
      executor: "per-vu-iterations",
      vus: 5,
      iterations: 1,
      startTime: "14s",
      maxDuration: "30s",
      exec: "runIdempotentBurst",
    },
  },
  thresholds: {
    checks: ["rate==1.0"],
    booking_success_rate: ["rate==1.0"],
    idempotent_replay_ok: ["rate==1.0"],
    idempotent_created_count: ["count==1"],
    idempotent_replayed_count: ["count==4"],
    http_req_failed: ["rate==0"],
    steady_server_latency_ms: ["p(95)<50"],
    steady_db_latency_ms: ["p(95)<50"],
    burst_server_latency_ms: ["p(95)<750"],
    burst_db_latency_ms: ["p(95)<500"],
  },
};

export function setup() {
  if (!SUPABASE_ANON_KEY) {
    throw new Error("Missing SUPABASE_ANON_KEY env var");
  }
  if (!TEST_USER_JWT) {
    throw new Error("Missing TEST_USER_JWT env var");
  }
  // Standard CORS preflight warmup so cold Edge Function worker boot does not skew steady p95.
  http.options(`${SUPABASE_URL}/functions/v1/book-queue`);
  const runId = Date.now();
  return {
    runId,
    idempotencyKey: `k6-idem-${runId}`,
  };
}

function submitBooking(label, serverTrend, dbTrend, idempotencyKey) {
  const url = `${SUPABASE_URL}/functions/v1/book-queue`;
  const payload = JSON.stringify({
    tenant_id: TENANT_ID,
    service_id: SERVICE_ID,
    booking_type: "online",
    payment_method: "qris",
    is_smart_dispatch: true,
    customer_name: label,
  });

  const headers = {
    "Content-Type": "application/json",
    apikey: SUPABASE_ANON_KEY,
    Authorization: `Bearer ${TEST_USER_JWT}`,
  };
  if (idempotencyKey) {
    headers["Idempotency-Key"] = idempotencyKey;
  }

  const res = http.post(url, payload, { headers });

  const headerVal = res.headers["X-Booking-Latency-Ms"] || res.headers["x-booking-latency-ms"];
  if (typeof headerVal === "string" && headerVal.trim() !== "") {
    const ms = Number(headerVal);
    if (Number.isFinite(ms)) {
      serverTrend.add(ms);
    }
  }

  let parsed = null;
  try {
    parsed = res.json();
  } catch {
    parsed = null;
  }

  if (parsed && typeof parsed.db_latency_ms === "number" && Number.isFinite(parsed.db_latency_ms)) {
    dbTrend.add(parsed.db_latency_ms);
  }

  const ok = check(res, {
    "status is 201": (r) => r.status === 201,
    "returns valid ticket_number": () =>
      Boolean(parsed && typeof parsed.ticket_number === "string" && /^S-\d{2,}$/.test(parsed.ticket_number)),
    "returns assigned barber_id": () =>
      Boolean(parsed && typeof parsed.barber_id === "string" && parsed.barber_id.length > 0),
    "returns expected_amount > 0": () =>
      Boolean(parsed && Number(parsed.expected_amount) > 0),
    "returns dynamic QRIS payload": () =>
      Boolean(parsed && typeof parsed.qris_dynamic_payload === "string" && parsed.qris_dynamic_payload.includes("010212")),
  });

  bookingSuccessRate.add(ok);
}

export function runSteadyState(data) {
  submitBooking(
    `K6 Steady ${__ITER + 1}`,
    steadyServerLatencyMs,
    steadyDbLatencyMs,
    `k6-steady-${data.runId}-${__ITER + 1}`,
  );
}

export function runBurst(data) {
  submitBooking(
    `K6 Burst VU-${__VU}`,
    burstServerLatencyMs,
    burstDbLatencyMs,
    `k6-burst-${data.runId}-${__VU}`,
  );
}

export function runIdempotentBurst(data) {
  const url = `${SUPABASE_URL}/functions/v1/book-queue`;
  const payload = JSON.stringify({
    tenant_id: TENANT_ID,
    service_id: SERVICE_ID,
    booking_type: "online",
    payment_method: "qris",
    is_smart_dispatch: true,
    customer_name: "K6 Idempotent Guest",
  });

  const res = http.post(url, payload, {
    headers: {
      "Content-Type": "application/json",
      apikey: SUPABASE_ANON_KEY,
      Authorization: `Bearer ${TEST_USER_JWT}`,
      "Idempotency-Key": data.idempotencyKey,
    },
  });

  let parsed = null;
  try {
    parsed = res.json();
  } catch {
    parsed = null;
  }

  const replayHeader = res.headers["X-Idempotent-Replay"] || res.headers["x-idempotent-replay"] || "";

  const ok = check(res, {
    "idempotent status is 200 or 201": (r) => r.status === 200 || r.status === 201,
    "idempotent returns reservation_id": () =>
      Boolean(parsed && typeof parsed.reservation_id === "string" && parsed.reservation_id.length > 0),
    "idempotent flag matches status": (r) =>
      Boolean(parsed && parsed.idempotent_replay === (r.status === 200)),
    "idempotent replay header matches 200": (r) =>
      r.status !== 200 || replayHeader === "true",
    "idempotent returns valid ticket_number": () =>
      Boolean(parsed && typeof parsed.ticket_number === "string" && /^S-\d{2,}$/.test(parsed.ticket_number)),
    "idempotent returns expected_amount > 0": () =>
      Boolean(parsed && Number(parsed.expected_amount) > 0),
  });
  idempotentReplayOk.add(ok);

  if (res.status === 201) {
    idempotentCreatedCount.add(1);
  } else if (res.status === 200) {
    idempotentReplayedCount.add(1);
  }
}

export function teardown(data) {
  const headers = {
    apikey: SUPABASE_ANON_KEY,
    Authorization: `Bearer ${TEST_USER_JWT}`,
  };

  const idemRes = http.get(
    `${SUPABASE_URL}/rest/v1/queue_reservations?select=id&idempotency_key=eq.${encodeURIComponent(data.idempotencyKey)}`,
    { headers },
  );
  const idemRows = idemRes.status === 200 ? idemRes.json() : [];

  const burstRes = http.get(
    `${SUPABASE_URL}/rest/v1/queue_reservations?select=id,ticket_number&idempotency_key=like.${encodeURIComponent(`k6-burst-${data.runId}-*`)}`,
    { headers },
  );
  const burstRows = burstRes.status === 200 ? burstRes.json() : [];
  const distinctTickets = new Set(burstRows.map((row) => row.ticket_number)).size;

  check(idemRes, {
    "teardown idempotent burst stored exactly 1 row": () =>
      idemRes.status === 200 && Array.isArray(idemRows) && idemRows.length === 1,
    "teardown concurrent burst stored 12 distinct tickets": () =>
      burstRes.status === 200 && Array.isArray(burstRows) && burstRows.length === 12 && distinctTickets === 12,
  });
}
