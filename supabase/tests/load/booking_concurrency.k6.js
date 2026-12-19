import http from "k6/http";
import { check } from "k6";
import { Rate, Trend } from "k6/metrics";

const steadyServerLatencyMs = new Trend("steady_server_latency_ms");
const steadyDbLatencyMs = new Trend("steady_db_latency_ms");
const burstServerLatencyMs = new Trend("burst_server_latency_ms");
const burstDbLatencyMs = new Trend("burst_db_latency_ms");
const bookingSuccessRate = new Rate("booking_success_rate");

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
      startTime: "3s",
      maxDuration: "30s",
      exec: "runBurst",
    },
  },
  thresholds: {
    booking_success_rate: ["rate==1.0"],
    http_req_failed: ["rate==0"],
    steady_server_latency_ms: ["p(95)<50"],
    steady_db_latency_ms: ["p(95)<50"],
  },
};

export function setup() {
  if (!SUPABASE_ANON_KEY) {
    throw new Error("Missing SUPABASE_ANON_KEY env var");
  }
  if (!TEST_USER_JWT) {
    throw new Error("Missing TEST_USER_JWT env var");
  }
}

function submitBooking(label, serverTrend, dbTrend) {
  const url = `${SUPABASE_URL}/functions/v1/book-queue`;
  const payload = JSON.stringify({
    tenant_id: TENANT_ID,
    service_id: SERVICE_ID,
    booking_type: "online",
    payment_method: "qris",
    is_smart_dispatch: true,
    customer_name: label,
  });

  const res = http.post(url, payload, {
    headers: {
      "Content-Type": "application/json",
      apikey: SUPABASE_ANON_KEY,
      Authorization: `Bearer ${TEST_USER_JWT}`,
    },
  });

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

export function runSteadyState() {
  submitBooking(`K6 Steady ${__ITER + 1}`, steadyServerLatencyMs, steadyDbLatencyMs);
}

export function runBurst() {
  submitBooking(`K6 Burst VU-${__VU}`, burstServerLatencyMs, burstDbLatencyMs);
}
