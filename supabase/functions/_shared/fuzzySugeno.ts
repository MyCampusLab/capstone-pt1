export interface ComplexityMemberships {
  ringan: number;
  sedang: number;
  rumit: number;
}

export interface SpeedMemberships {
  cepat: number;
  standar: number;
  teliti: number;
}

export interface FuzzyCalculationResult {
  crispDuration: number;
  roundedDuration: number;
  firingStrengths: number[];
  memberships: {
    complexity: ComplexityMemberships;
    speed: SpeedMemberships;
  };
  inputComplexity: number;
  inputBarberSpeed: number;
}

// Zero-Order Sugeno rule consequents (minutes):
// [Ringan&Cepat, Ringan&Standar, Ringan&Teliti,
//  Sedang&Cepat, Sedang&Standar, Sedang&Teliti,
//  Rumit&Cepat,  Rumit&Standar,  Rumit&Teliti]
export const SUGENO_RULE_CONSEQUENTS: readonly number[] = [
  15,
  20,
  25,
  25,
  35,
  45,
  40,
  50,
  65,
];

function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

export function getComplexityMemberships(x: number): ComplexityMemberships {
  // Ringan [1.0, 2.5, 4.5]
  let ringan = 0;
  if (x <= 2.5) {
    ringan = 1;
  } else if (x < 4.5) {
    ringan = (4.5 - x) / 2.0;
  }

  // Sedang [2.5, 5.0, 7.5]
  let sedang = 0;
  if (x > 2.5 && x <= 5.0) {
    sedang = (x - 2.5) / 2.5;
  } else if (x > 5.0 && x < 7.5) {
    sedang = (7.5 - x) / 2.5;
  }

  // Rumit [5.5, 8.0, 10.0]
  let rumit = 0;
  if (x > 5.5 && x < 8.0) {
    rumit = (x - 5.5) / 2.5;
  } else if (x >= 8.0) {
    rumit = 1;
  }

  return { ringan, sedang, rumit };
}

export function getSpeedMemberships(y: number): SpeedMemberships {
  // Cepat [15, 18, 25]
  let cepat = 0;
  if (y <= 18) {
    cepat = 1;
  } else if (y < 25) {
    cepat = (25 - y) / 7.0;
  }

  // Standar [20, 27.5, 35]
  let standar = 0;
  if (y > 20 && y <= 27.5) {
    standar = (y - 20) / 7.5;
  } else if (y > 27.5 && y < 35) {
    standar = (35 - y) / 7.5;
  }

  // Teliti [30, 40, 45]
  let teliti = 0;
  if (y > 30 && y < 40) {
    teliti = (y - 30) / 10.0;
  } else if (y >= 40) {
    teliti = 1;
  }

  return { cepat, standar, teliti };
}

export function calculateFuzzyDuration(
  complexityScore: number,
  barberSpeed: number,
): FuzzyCalculationResult {
  if (!Number.isFinite(complexityScore)) {
    throw new RangeError(
      `Invalid complexityScore: expected finite number, got ${complexityScore}`,
    );
  }
  if (!Number.isFinite(barberSpeed)) {
    throw new RangeError(
      `Invalid barberSpeed: expected finite number, got ${barberSpeed}`,
    );
  }

  const inputComplexity = clamp(complexityScore, 1.0, 10.0);
  const inputBarberSpeed = clamp(barberSpeed, 15.0, 45.0);

  const complexity = getComplexityMemberships(inputComplexity);
  const speed = getSpeedMemberships(inputBarberSpeed);

  const firingStrengths = [
    Math.min(complexity.ringan, speed.cepat),
    Math.min(complexity.ringan, speed.standar),
    Math.min(complexity.ringan, speed.teliti),
    Math.min(complexity.sedang, speed.cepat),
    Math.min(complexity.sedang, speed.standar),
    Math.min(complexity.sedang, speed.teliti),
    Math.min(complexity.rumit, speed.cepat),
    Math.min(complexity.rumit, speed.standar),
    Math.min(complexity.rumit, speed.teliti),
  ];

  let sumAlpha = 0;
  let weightedSum = 0;
  for (let i = 0; i < 9; i++) {
    sumAlpha += firingStrengths[i];
    weightedSum += firingStrengths[i] * SUGENO_RULE_CONSEQUENTS[i];
  }

  const crisp = sumAlpha === 0 ? 30 : weightedSum / sumAlpha;

  return {
    crispDuration: Number(crisp.toFixed(2)),
    roundedDuration: Math.round(crisp),
    firingStrengths,
    memberships: {
      complexity,
      speed,
    },
    inputComplexity,
    inputBarberSpeed,
  };
}
