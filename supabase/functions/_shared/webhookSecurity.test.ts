import {
  computeDompetkuSignature,
  parseDompetkuPayload,
  verifyDompetkuSignature,
} from "./webhookSecurity.ts";
import { assertEquals } from "./testUtils.ts";

const SECRET = "test-webhook-secret-value-at-least-24-bytes";
const NOW_MS = 1_766_200_000_000;
const NOW_SEC = String(Math.floor(NOW_MS / 1000));
const BODY = JSON.stringify({
  dompetku_tx_id: "DK-1001",
  tx_type: "qris_in",
  amount: 40001,
  app_source: "QRIS",
});

Deno.test("verifyDompetkuSignature accepts valid plain hex and sha256= prefixed HMAC", async () => {
  const sig = await computeDompetkuSignature(SECRET, NOW_SEC, BODY);
  const res1 = await verifyDompetkuSignature({
    secret: SECRET,
    timestampHeader: NOW_SEC,
    signatureHeader: sig,
    rawBody: BODY,
    nowMs: NOW_MS,
  });
  assertEquals(res1.ok, true);

  const res2 = await verifyDompetkuSignature({
    secret: SECRET,
    timestampHeader: NOW_SEC,
    signatureHeader: `sha256=${sig}`,
    rawBody: BODY,
    nowMs: NOW_MS,
  });
  assertEquals(res2.ok, true);
});

Deno.test("verifyDompetkuSignature rejects tampered body, wrong secret, missing header, replay, future skew", async () => {
  const sig = await computeDompetkuSignature(SECRET, NOW_SEC, BODY);

  assertEquals(
    (await verifyDompetkuSignature({
      secret: SECRET,
      timestampHeader: NOW_SEC,
      signatureHeader: sig,
      rawBody: BODY + " ",
      nowMs: NOW_MS,
    })).ok,
    false,
  );

  assertEquals(
    (await verifyDompetkuSignature({
      secret: "different-secret-value-1234567890",
      timestampHeader: NOW_SEC,
      signatureHeader: sig,
      rawBody: BODY,
      nowMs: NOW_MS,
    })).ok,
    false,
  );

  assertEquals(
    (await verifyDompetkuSignature({
      secret: SECRET,
      timestampHeader: NOW_SEC,
      signatureHeader: null,
      rawBody: BODY,
      nowMs: NOW_MS,
    })).ok,
    false,
  );

  const oldTs = String(Math.floor(NOW_MS / 1000) - 301);
  const oldSig = await computeDompetkuSignature(SECRET, oldTs, BODY);
  assertEquals(
    (await verifyDompetkuSignature({
      secret: SECRET,
      timestampHeader: oldTs,
      signatureHeader: oldSig,
      rawBody: BODY,
      nowMs: NOW_MS,
    })).ok,
    false,
  );

  const futureTs = String(Math.floor(NOW_MS / 1000) + 301);
  const futureSig = await computeDompetkuSignature(SECRET, futureTs, BODY);
  assertEquals(
    (await verifyDompetkuSignature({
      secret: SECRET,
      timestampHeader: futureTs,
      signatureHeader: futureSig,
      rawBody: BODY,
      nowMs: NOW_MS,
    })).ok,
    false,
  );
});

Deno.test("parseDompetkuPayload enforces strict id, integer amount, credit allowlist, and app_source", () => {
  const allowed = ["QRIS", "DANA", "GoPay"];

  const ok = parseDompetkuPayload(
    { dompetku_tx_id: "TX-1", tx_type: "qris_in", amount: 45002, app_source: "dana" },
    allowed,
  );
  assertEquals(ok.kind, "credit");

  const missingId = parseDompetkuPayload(
    { tx_type: "qris_in", amount: 45002, app_source: "QRIS" },
    allowed,
  );
  assertEquals(missingId.kind, "invalid");

  const floatAmt = parseDompetkuPayload(
    { dompetku_tx_id: "TX-2", tx_type: "credit", amount: 45002.5, app_source: "QRIS" },
    allowed,
  );
  assertEquals(floatAmt.kind, "invalid");

  const negAmt = parseDompetkuPayload(
    { dompetku_tx_id: "TX-3", tx_type: "credit", amount: -100, app_source: "QRIS" },
    allowed,
  );
  assertEquals(negAmt.kind, "invalid");

  const outgoing = parseDompetkuPayload(
    { dompetku_tx_id: "TX-4", tx_type: "transfer_out", amount: 45002, app_source: "QRIS" },
    allowed,
  );
  assertEquals(outgoing.kind, "ignored_non_credit");

  const refund = parseDompetkuPayload(
    { dompetku_tx_id: "TX-5", tx_type: "refund", amount: 45002, app_source: "QRIS" },
    allowed,
  );
  assertEquals(refund.kind, "ignored_non_credit");

  const badSource = parseDompetkuPayload(
    { dompetku_tx_id: "TX-6", tx_type: "credit", amount: 45002, app_source: "FAKE_APP" },
    allowed,
  );
  assertEquals(badSource.kind, "invalid");
});
