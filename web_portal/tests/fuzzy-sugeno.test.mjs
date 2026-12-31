import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  buildNext14JakartaDates,
  calculateFuzzySugeno,
  computeSelectionSummary,
  formatRupiah,
  generateBookingTimeSlots,
  groupServicesPrioritizingHaircut,
  selectPrimaryAndAdditional,
} from "../assets/js/fuzzy-sugeno.js";

describe("calculateFuzzySugeno parity with Dart", () => {
  it("matches exact rule-center and corner outputs", () => {
    assert.deepEqual(calculateFuzzySugeno(1, 15), { crispDuration: 15, roundedDuration: 15 });
    assert.deepEqual(calculateFuzzySugeno(2.5, 18), { crispDuration: 15, roundedDuration: 15 });
    assert.deepEqual(calculateFuzzySugeno(5, 27.5), { crispDuration: 35, roundedDuration: 35 });
    assert.deepEqual(calculateFuzzySugeno(8, 40), { crispDuration: 65, roundedDuration: 65 });
    assert.deepEqual(calculateFuzzySugeno(10, 45), { crispDuration: 65, roundedDuration: 65 });
  });

  it("clamps out-of-range inputs and computes blended memberships", () => {
    assert.deepEqual(calculateFuzzySugeno(0, 10), { crispDuration: 15, roundedDuration: 15 });
    assert.deepEqual(calculateFuzzySugeno(99, 99), { crispDuration: 65, roundedDuration: 65 });
    assert.deepEqual(calculateFuzzySugeno(3.5, 22), { crispDuration: 22.83, roundedDuration: 23 });
  });

  it("throws RangeError on non-finite values", () => {
    assert.throws(() => calculateFuzzySugeno(Number.NaN, 25), RangeError);
    assert.throws(() => calculateFuzzySugeno(5, Number.POSITIVE_INFINITY), RangeError);
  });
});

describe("selectPrimaryAndAdditional", () => {
  it("picks highest complexity, then price, then sort_order", () => {
    const services = [
      { id: "s1", name: "Wash", complexity_score: 2, price: 20000, sort_order: 1 },
      { id: "s2", name: "Cut A", complexity_score: 5, price: 40000, sort_order: 2 },
      { id: "s3", name: "Cut B", complexity_score: 5, price: 45000, sort_order: 3 },
    ];
    const result = selectPrimaryAndAdditional(services);
    assert.equal(result.primary.id, "s3");
    assert.deepEqual(
      result.additional.map((s) => s.id),
      ["s2", "s1"],
    );
  });

  it("throws when empty", () => {
    assert.throws(() => selectPrimaryAndAdditional([]));
  });
});

describe("computeSelectionSummary", () => {
  const tenant = { default_off_day: "monday", barber_selection_fee: 5000 };
  const barbers = [
    { id: "b1", name: "Febrian", chair_number: 1, speed_val: 25, is_on_duty: true, weekly_off_days: [], off_dates: [] },
    { id: "b2", name: "Ferdi", chair_number: 2, speed_val: 35, is_on_duty: true, weekly_off_days: [], off_dates: ["2026-12-26"] },
  ];
  const services = [
    {
      id: "svc1",
      name: "Cut Only",
      price: 40000,
      complexity_score: 5,
      base_duration_min: 35,
      sort_order: 1,
      barber_overrides: [{ barber_id: "b1", price: 50000 }],
    },
  ];

  it("returns price and Fuzzy duration ranges in Smart Dispatch mode", () => {
    // 2026-12-25 is Friday (both eligible)
    const summary = computeSelectionSummary({
      tenant,
      barbers,
      selectedServices: services,
      dateKey: "2026-12-25",
      isSmartDispatch: true,
      selectedBarberId: null,
    });
    assert.equal(summary.minPrice, 40000);
    assert.equal(summary.maxPrice, 50000);
    assert.equal(summary.isDateOff, false);
    assert.equal(summary.eligibleBarbers.length, 2);
    assert.ok(summary.fuzzyMaxMinutes >= summary.fuzzyMinMinutes);
  });

  it("adds barber_selection_fee and uses override when selecting a specific barber", () => {
    const summary = computeSelectionSummary({
      tenant,
      barbers,
      selectedServices: services,
      dateKey: "2026-12-25",
      isSmartDispatch: false,
      selectedBarberId: "b1",
    });
    assert.equal(summary.minPrice, 55000);
    assert.equal(summary.maxPrice, 55000);
    assert.equal(summary.isDateOff, false);
  });

  it("marks date off for tenant default_off_day and individual off_dates", () => {
    // 2026-12-28 is Monday
    const monday = computeSelectionSummary({
      tenant,
      barbers,
      selectedServices: services,
      dateKey: "2026-12-28",
      isSmartDispatch: true,
      selectedBarberId: null,
    });
    assert.equal(monday.isDateOff, true);
    assert.equal(monday.eligibleBarbers.length, 0);

    // 2026-12-26 is Saturday, b2 has off_date
    const satFerdi = computeSelectionSummary({
      tenant,
      barbers,
      selectedServices: services,
      dateKey: "2026-12-26",
      isSmartDispatch: false,
      selectedBarberId: "b2",
    });
    assert.equal(satFerdi.isDateOff, true);
  });
});

describe("generateBookingTimeSlots and formatting", () => {
  it("marks past slots, busy overlap with buffer, and Smart Dispatch availability", () => {
    // 2026-12-25 10:15 WIB == 2026-12-25T03:15:00Z
    const nowUtc = new Date("2026-12-25T03:15:00Z");
    const b1BusyStart = "2026-12-25T04:00:00Z"; // 11:00 WIB
    const b1BusyEnd = "2026-12-25T04:40:00Z"; // 11:40 WIB (includes buffer)
    const eligibleBarbers = [
      { id: "b1", busy_slots: [{ start: b1BusyStart, end: b1BusyEnd }] },
      { id: "b2", busy_slots: [] },
    ];

    const smartSlots = generateBookingTimeSlots({
      dateKey: "2026-12-25",
      openTime: "09:00",
      closeTime: "13:00",
      estimatedDurationMinutes: 30,
      nowInput: nowUtc,
      eligibleBarbers,
      preferredBarberId: null,
    });
    const slot1000 = smartSlots.find((s) => s.label === "10.00");
    const slot1100 = smartSlots.find((s) => s.label === "11.00");
    assert.equal(slot1000.isPast, true);
    assert.equal(slot1000.isAvailable, false);
    assert.equal(slot1100.isBusy, false); // b2 is free
    assert.equal(slot1100.isAvailable, true);

    const b1Slots = generateBookingTimeSlots({
      dateKey: "2026-12-25",
      openTime: "09:00",
      closeTime: "13:00",
      estimatedDurationMinutes: 30,
      nowInput: nowUtc,
      eligibleBarbers,
      preferredBarberId: "b1",
    });
    assert.equal(b1Slots.find((s) => s.label === "11.00").isBusy, true);
    assert.equal(b1Slots.find((s) => s.label === "10.30").isBusy, true); // 10:30+30+5=11:05 overlaps 11:00
    assert.equal(b1Slots.find((s) => s.label === "12.00").isBusy, false);
  });

  it("builds 14 consecutive Jakarta dates and formats rupiah", () => {
    const dates = buildNext14JakartaDates(new Date("2026-12-24T17:30:00Z")); // 2026-12-25 00:30 WIB
    assert.equal(dates.length, 14);
    assert.equal(dates[0], "2026-12-25");
    assert.equal(dates[13], "2027-01-07");
    assert.equal(formatRupiah(45000), "Rp45.000");
    assert.equal(formatRupiah(0), "Rp0");
  });

  it("groups services prioritizing Haircut and Cukur above Treatment and Coloring", () => {
    const grouped = groupServicesPrioritizingHaircut([
      { id: "t1", service_group: "Treatment", name: "Hair Mask", sort_order: 1 },
      { id: "c1", service_group: "Coloring", name: "Highlight", sort_order: 1 },
      { id: "h2", service_group: "Haircut", name: "Full Service", sort_order: 2 },
      { id: "h1", service_group: "Haircut", name: "Cut Only", sort_order: 1 },
    ]);
    assert.deepEqual(
      grouped.map((g) => g.group),
      ["Haircut", "Treatment", "Coloring"],
    );
    assert.deepEqual(
      grouped[0].items.map((s) => s.name),
      ["Cut Only", "Full Service"],
    );
  });

  it("places primary haircut items ahead of quick add-ons and recognizes Pangkas groups", () => {
    const febrian = groupServicesPrioritizingHaircut([
      { id: "f1", service_group: "Haircut", name: "Trim & Shav", sort_order: 1 },
      { id: "f2", service_group: "Haircut", name: "Wash & Styling", sort_order: 2 },
      { id: "f3", service_group: "Haircut", name: "Cut Only", sort_order: 3 },
      { id: "f4", service_group: "Haircut", name: "Full Service", sort_order: 4 },
    ]);
    assert.deepEqual(
      febrian[0].items.map((s) => s.name),
      ["Cut Only", "Full Service", "Trim & Shav", "Wash & Styling"],
    );

    const stupidCulture = groupServicesPrioritizingHaircut([
      { id: "s0", service_group: "Perawatan & Semir", name: "Perawatan Rambut Kusut", sort_order: 6 },
      { id: "s3", service_group: "Anak & Pangkas", name: "Hanya Keramas", sort_order: 3 },
      { id: "s4", service_group: "Anak & Pangkas", name: "Trim Kumis/Jenggot", sort_order: 4 },
      { id: "s1", service_group: "Anak & Pangkas", name: "Hanya Cukur Anak", sort_order: 1 },
      { id: "s2", service_group: "Anak & Pangkas", name: "Hanya Cukur Dewasa", sort_order: 2 },
      { id: "s5", service_group: "Anak & Pangkas", name: "Cukur + Keramas", sort_order: 5 },
    ]);
    assert.deepEqual(
      stupidCulture.map((g) => g.group),
      ["Anak & Pangkas", "Perawatan & Semir"],
    );
    assert.deepEqual(
      stupidCulture[0].items.map((s) => s.name),
      [
        "Hanya Cukur Anak",
        "Hanya Cukur Dewasa",
        "Cukur + Keramas",
        "Hanya Keramas",
        "Trim Kumis/Jenggot",
      ],
    );
  });
});
