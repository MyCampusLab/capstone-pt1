import { calculateFuzzyDuration } from "./fuzzySugeno.ts";
import { assert, assertAlmostEquals, assertEquals, assertThrows } from "./testUtils.ts";

Deno.test("Fuzzy Sugeno matches Golden Test Vector (6.5, 32.0 -> 46.67 -> 47 min)", () => {
  const res = calculateFuzzyDuration(6.5, 32.0);
  assertAlmostEquals(res.memberships.complexity.ringan, 0, 1e-9, "mu_ringan");
  assertAlmostEquals(res.memberships.complexity.sedang, 0.4, 1e-9, "mu_sedang");
  assertAlmostEquals(res.memberships.complexity.rumit, 0.4, 1e-9, "mu_rumit");
  assertAlmostEquals(res.memberships.speed.cepat, 0, 1e-9, "mu_cepat");
  assertAlmostEquals(res.memberships.speed.standar, 0.4, 1e-9, "mu_standar");
  assertAlmostEquals(res.memberships.speed.teliti, 0.2, 1e-9, "mu_teliti");

  assertAlmostEquals(res.firingStrengths[4], 0.4, 1e-9, "R5 Sedang & Standar");
  assertAlmostEquals(res.firingStrengths[5], 0.2, 1e-9, "R6 Sedang & Teliti");
  assertAlmostEquals(res.firingStrengths[7], 0.4, 1e-9, "R8 Rumit & Standar");
  assertAlmostEquals(res.firingStrengths[8], 0.2, 1e-9, "R9 Rumit & Teliti");
  assertEquals(res.crispDuration, 46.67, "crispDuration");
  assertEquals(res.roundedDuration, 47, "roundedDuration");
});

Deno.test("Fuzzy Sugeno evaluates all 9 pure rule corners accurately", () => {
  const corners: Array<[number, number, number]> = [
    [1.0, 15.0, 15], // R1 Ringan & Cepat
    [1.0, 27.5, 20], // R2 Ringan & Standar
    [1.0, 42.0, 25], // R3 Ringan & Teliti
    [5.0, 15.0, 25], // R4 Sedang & Cepat
    [5.0, 27.5, 35], // R5 Sedang & Standar
    [5.0, 42.0, 45], // R6 Sedang & Teliti
    [9.5, 15.0, 40], // R7 Rumit & Cepat
    [9.5, 27.5, 50], // R8 Rumit & Standar
    [9.5, 42.0, 65], // R9 Rumit & Teliti
  ];

  for (const [x, y, expected] of corners) {
    const res = calculateFuzzyDuration(x, y);
    assertEquals(res.crispDuration, expected, `corner (${x}, ${y})`);
    assertEquals(res.roundedDuration, expected, `rounded corner (${x}, ${y})`);
  }
});

Deno.test("Fuzzy Sugeno clamps out-of-range finite inputs", () => {
  const low = calculateFuzzyDuration(-5, 0);
  assertEquals(low.inputComplexity, 1.0);
  assertEquals(low.inputBarberSpeed, 15.0);
  assertEquals(low.crispDuration, 15);

  const high = calculateFuzzyDuration(99, 120);
  assertEquals(high.inputComplexity, 10.0);
  assertEquals(high.inputBarberSpeed, 45.0);
  assertEquals(high.crispDuration, 65);
});

Deno.test("Fuzzy Sugeno rejects NaN and Infinity with RangeError", () => {
  assertThrows(() => calculateFuzzyDuration(Number.NaN, 27.5), "Invalid complexityScore");
  assertThrows(() => calculateFuzzyDuration(5.0, Number.NaN), "Invalid barberSpeed");
  assertThrows(() => calculateFuzzyDuration(Number.POSITIVE_INFINITY, 27.5), "Invalid complexityScore");
  assertThrows(() => calculateFuzzyDuration(5.0, Number.NEGATIVE_INFINITY), "Invalid barberSpeed");
});

Deno.test("Fuzzy Sugeno dense grid sweep has zero NaN, bounded [15,65], monotonic in x, bounded min-T-norm ripple in y", () => {
  const xs: number[] = [];
  for (let x = 1.0; x <= 10.001; x += 0.25) xs.push(Number(x.toFixed(2)));
  const ys: number[] = [];
  for (let y = 15.0; y <= 45.001; y += 1.0) ys.push(y);

  for (const x of xs) {
    let prevY = -Infinity;
    for (const y of ys) {
      const res = calculateFuzzyDuration(x, y);
      assert(Number.isFinite(res.crispDuration), `non-finite at (${x}, ${y})`);
      assert(
        res.crispDuration >= 15 && res.crispDuration <= 65,
        `out of bounds ${res.crispDuration} at (${x}, ${y})`,
      );
      // Thesis Eq. 2.1 uses min T-norm, which can create <= 1.52 min local dip on rule shoulder overlap
      // (fine-grid worst peak-to-valley at x=2.95: y=35.0 -> 30.2941 to y=37.8 -> 28.7696, dip = 1.52 min).
      assert(
        res.crispDuration + 1.6 >= prevY,
        `excessive non-monotonic dip in y at (${x}, ${y}): ${res.crispDuration} < ${prevY}`,
      );
      prevY = res.crispDuration;
    }
  }

  for (const y of ys) {
    let prevX = -Infinity;
    for (const x of xs) {
      const res = calculateFuzzyDuration(x, y);
      assert(
        res.crispDuration + 0.01 >= prevX,
        `non-monotonic in x at (${x}, ${y}): ${res.crispDuration} < ${prevX}`,
      );
      prevX = res.crispDuration;
    }
  }
});
