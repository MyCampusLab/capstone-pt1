import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Zero-Order Fuzzy Sugeno consequents (Eq. 2.1, minutes):
/// [Ringan&Cepat, Ringan&Standar, Ringan&Teliti,
///  Sedang&Cepat, Sedang&Standar, Sedang&Teliti,
///  Rumit&Cepat,  Rumit&Standar,  Rumit&Teliti]
const List<double> kSugenoRuleConsequents = [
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

@immutable
class FuzzySugenoEstimate {
  const FuzzySugenoEstimate({
    required this.crispDuration,
    required this.roundedDuration,
  });

  final double crispDuration;
  final int roundedDuration;
}

double _clamp(double value, double min, double max) =>
    math.max(min, math.min(max, value));

/// Computes exact Zero-Order Fuzzy Sugeno duration estimate matching
/// `supabase/functions/_shared/fuzzySugeno.ts` and Postgres `private.calculate_fuzzy_sugeno`.
FuzzySugenoEstimate calculateFuzzySugeno(
  double complexityScore,
  double barberSpeed,
) {
  if (!complexityScore.isFinite) {
    throw ArgumentError.value(complexityScore, 'complexityScore', 'Must be finite');
  }
  if (!barberSpeed.isFinite) {
    throw ArgumentError.value(barberSpeed, 'barberSpeed', 'Must be finite');
  }

  final x = _clamp(complexityScore, 1, 10);
  final y = _clamp(barberSpeed, 15, 45);

  // Complexity X1 memberships
  var ringan = 0.0;
  if (x <= 2.5) {
    ringan = 1;
  } else if (x < 4.5) {
    ringan = (4.5 - x) / 2.0;
  }

  var sedang = 0.0;
  if (x > 2.5 && x <= 5.0) {
    sedang = (x - 2.5) / 2.5;
  } else if (x > 5.0 && x < 7.5) {
    sedang = (7.5 - x) / 2.5;
  }

  var rumit = 0.0;
  if (x > 5.5 && x < 8.0) {
    rumit = (x - 5.5) / 2.5;
  } else if (x >= 8.0) {
    rumit = 1;
  }

  // Barber speed X2 memberships
  var cepat = 0.0;
  if (y <= 18) {
    cepat = 1;
  } else if (y < 25) {
    cepat = (25 - y) / 7.0;
  }

  var standar = 0.0;
  if (y > 20 && y <= 27.5) {
    standar = (y - 20) / 7.5;
  } else if (y > 27.5 && y < 35) {
    standar = (35 - y) / 7.5;
  }

  var teliti = 0.0;
  if (y > 30 && y < 40) {
    teliti = (y - 30) / 10.0;
  } else if (y >= 40) {
    teliti = 1;
  }

  final alphas = [
    math.min(ringan, cepat),
    math.min(ringan, standar),
    math.min(ringan, teliti),
    math.min(sedang, cepat),
    math.min(sedang, standar),
    math.min(sedang, teliti),
    math.min(rumit, cepat),
    math.min(rumit, standar),
    math.min(rumit, teliti),
  ];

  var sumAlpha = 0.0;
  var weightedSum = 0.0;
  for (var i = 0; i < 9; i++) {
    sumAlpha += alphas[i];
    weightedSum += alphas[i] * kSugenoRuleConsequents[i];
  }

  final crisp = sumAlpha == 0 ? 30.0 : weightedSum / sumAlpha;
  return FuzzySugenoEstimate(
    crispDuration: double.parse(crisp.toStringAsFixed(2)),
    roundedDuration: crisp.round(),
  );
}
