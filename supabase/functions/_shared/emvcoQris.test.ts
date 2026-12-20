import {
  buildValidStaticQris,
  computeCrc16Ccitt,
  generateDynamicQris,
  parseTlv,
  serializeTlv,
  validateStaticQris,
} from "./emvcoQris.ts";
import { assert, assertEquals, assertThrows } from "./testUtils.ts";

Deno.test("EMVCo CRC-16/CCITT-FALSE matches standard vector 123456789 -> 29B1", () => {
  assertEquals(computeCrc16Ccitt("123456789"), "29B1");
});

Deno.test("EMVCo TLV handles UTF-8 multi-byte merchant names accurately", () => {
  const staticPayload = buildValidStaticQris("Café Barber ★", "TEGAL");
  const validation = validateStaticQris(staticPayload);
  assert(validation.valid, validation.reason);

  const tag59 = parseTlv(staticPayload).find((n) => n.tag === "59");
  assertEquals(tag59?.value, "Café Barber ★");
  // "Café Barber ★" is 13 UTF-16 code units but 16 UTF-8 bytes
  assert(new TextEncoder().encode("Café Barber ★").length === 16);

  const dynamicPayload = generateDynamicQris(staticPayload, 45021);
  const parsedDynamic = parseTlv(dynamicPayload);
  assertEquals(parsedDynamic.find((n) => n.tag === "01")?.value, "12");
  assertEquals(parsedDynamic.find((n) => n.tag === "54")?.value, "45021");

  const prefix = dynamicPayload.slice(0, -4);
  assertEquals(dynamicPayload.slice(-4), computeCrc16Ccitt(prefix));
});

Deno.test("validateStaticQris rejects dynamic 01=12, existing Tag 54, bad CRC, non-IDR, non-ID", () => {
  const validStatic = buildValidStaticQris("FEBRIAN BARBERSHOP", "TEGAL");
  assert(validateStaticQris(validStatic).valid);

  const dynamicPayload = generateDynamicQris(validStatic, 40001);
  assertEquals(validateStaticQris(dynamicPayload).valid, false);

  const badCrc = validStatic.slice(0, -4) + "0000";
  assertEquals(validateStaticQris(badCrc).valid, false);

  const bodyUsd = [
    serializeTlv("00", "01"),
    serializeTlv("01", "11"),
    serializeTlv("26", serializeTlv("00", "ID.CO.QRIS.WWW") + serializeTlv("01", "ID123")),
    serializeTlv("52", "7230"),
    serializeTlv("53", "840"),
    serializeTlv("58", "ID"),
    serializeTlv("59", "SHOP"),
    serializeTlv("60", "TEGAL"),
  ].join("") + "6304";
  assertEquals(validateStaticQris(bodyUsd + computeCrc16Ccitt(bodyUsd)).valid, false);

  const bodyUs = [
    serializeTlv("00", "01"),
    serializeTlv("01", "11"),
    serializeTlv("26", serializeTlv("00", "ID.CO.QRIS.WWW") + serializeTlv("01", "ID123")),
    serializeTlv("52", "7230"),
    serializeTlv("53", "360"),
    serializeTlv("58", "US"),
    serializeTlv("59", "SHOP"),
    serializeTlv("60", "TEGAL"),
  ].join("") + "6304";
  assertEquals(validateStaticQris(bodyUs + computeCrc16Ccitt(bodyUs)).valid, false);
});

Deno.test("generateDynamicQris enforces integer Rupiah bounds and TLV <= 99 bytes", () => {
  const validStatic = buildValidStaticQris("RR BARBER STUDIO", "TEGAL");
  assertThrows(() => generateDynamicQris(validStatic, 0), "Invalid QRIS amount");
  assertThrows(() => generateDynamicQris(validStatic, -500), "Invalid QRIS amount");
  assertThrows(() => generateDynamicQris(validStatic, 40000.5), "Invalid QRIS amount");
  assertThrows(() => generateDynamicQris(validStatic, 10_000_001), "Invalid QRIS amount");
  assertThrows(() => serializeTlv("59", "A".repeat(100)), "exceeds 99 UTF-8 bytes");
});

Deno.test("validateStaticQris rejects duplicate singleton TLV tags", () => {
  const dupBody = [
    serializeTlv("00", "01"),
    serializeTlv("01", "11"),
    serializeTlv("26", serializeTlv("00", "ID.CO.QRIS.WWW") + serializeTlv("01", "ID123")),
    serializeTlv("52", "7230"),
    serializeTlv("53", "360"),
    serializeTlv("53", "360"),
    serializeTlv("58", "ID"),
    serializeTlv("59", "SHOP"),
    serializeTlv("60", "TEGAL"),
  ].join("") + "6304";
  const dupRes = validateStaticQris(dupBody + computeCrc16Ccitt(dupBody));
  assertEquals(dupRes.valid, false);
  assert(dupRes.reason?.includes("Duplicate singleton tag 53"));
});

Deno.test("validateStaticQris enforces Tag 00 first and <= 1024 UTF-8 bytes", () => {
  const reorderedBody = [
    serializeTlv("01", "11"),
    serializeTlv("00", "01"),
    serializeTlv("26", serializeTlv("00", "ID.CO.QRIS.WWW") + serializeTlv("01", "ID123")),
    serializeTlv("52", "7230"),
    serializeTlv("53", "360"),
    serializeTlv("58", "ID"),
    serializeTlv("59", "SHOP"),
    serializeTlv("60", "TEGAL"),
  ].join("") + "6304";
  const reorderedRes = validateStaticQris(reorderedBody + computeCrc16Ccitt(reorderedBody));
  assertEquals(reorderedRes.valid, false);
  assert(reorderedRes.reason?.includes("Tag 00"));

  // Build valid-TLV payload exceeding 1024 UTF-8 bytes via multiple tag-62 / merchant sub-entries
  const fillerTags = Array.from({ length: 12 }, (_, idx) =>
    serializeTlv(String(30 + idx), "X".repeat(90)),
  ).join("");
  const oversizedBody = [
    serializeTlv("00", "01"),
    serializeTlv("01", "11"),
    serializeTlv("26", serializeTlv("00", "ID.CO.QRIS.WWW") + serializeTlv("01", "ID123")),
    fillerTags,
    serializeTlv("52", "7230"),
    serializeTlv("53", "360"),
    serializeTlv("58", "ID"),
    serializeTlv("59", "SHOP"),
    serializeTlv("60", "TEGAL"),
  ].join("") + "6304";
  const oversizedPayload = oversizedBody + computeCrc16Ccitt(oversizedBody);
  assert(new TextEncoder().encode(oversizedPayload).length > 1024);
  const oversizedRes = validateStaticQris(oversizedPayload);
  assertEquals(oversizedRes.valid, false);
  assert(oversizedRes.reason?.includes("1024 UTF-8 bytes"));
});
