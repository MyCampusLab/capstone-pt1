// Exact port of lib/features/booking/domain/fuzzy_sugeno.dart
// Keep rule consequents and membership boundaries aligned with Postgres & Deno _shared.
export const SUGENO_RULE_CONSEQUENTS = [15, 20, 25, 25, 35, 45, 40, 50, 65];

const SHORT_MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "Mei",
  "Jun",
  "Jul",
  "Agu",
  "Sep",
  "Okt",
  "Nov",
  "Des",
];

const WEEKDAY_KEYS = [
  "sunday",
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
];

const SHORT_WEEKDAYS = {
  monday: "Sen",
  tuesday: "Sel",
  wednesday: "Rab",
  thursday: "Kam",
  friday: "Jum",
  saturday: "Sab",
  sunday: "Min",
};

const LONG_WEEKDAYS = {
  monday: "Senin",
  tuesday: "Selasa",
  wednesday: "Rabu",
  thursday: "Kamis",
  friday: "Jumat",
  saturday: "Sabtu",
  sunday: "Minggu",
};

function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value));
}

export function calculateFuzzySugeno(complexityScore, barberSpeed) {
  const xRaw = Number(complexityScore);
  const yRaw = Number(barberSpeed);
  if (!Number.isFinite(xRaw)) {
    throw new RangeError("complexityScore must be finite");
  }
  if (!Number.isFinite(yRaw)) {
    throw new RangeError("barberSpeed must be finite");
  }

  const x = clamp(xRaw, 1, 10);
  const y = clamp(yRaw, 15, 45);

  let ringan = 0;
  if (x <= 2.5) {
    ringan = 1;
  } else if (x < 4.5) {
    ringan = (4.5 - x) / 2.0;
  }

  let sedang = 0;
  if (x > 2.5 && x <= 5.0) {
    sedang = (x - 2.5) / 2.5;
  } else if (x > 5.0 && x < 7.5) {
    sedang = (7.5 - x) / 2.5;
  }

  let rumit = 0;
  if (x > 5.5 && x < 8.0) {
    rumit = (x - 5.5) / 2.5;
  } else if (x >= 8.0) {
    rumit = 1;
  }

  let cepat = 0;
  if (y <= 18) {
    cepat = 1;
  } else if (y < 25) {
    cepat = (25 - y) / 7.0;
  }

  let standar = 0;
  if (y > 20 && y <= 27.5) {
    standar = (y - 20) / 7.5;
  } else if (y > 27.5 && y < 35) {
    standar = (35 - y) / 7.5;
  }

  let teliti = 0;
  if (y > 30 && y < 40) {
    teliti = (y - 30) / 10.0;
  } else if (y >= 40) {
    teliti = 1;
  }

  const alphas = [
    Math.min(ringan, cepat),
    Math.min(ringan, standar),
    Math.min(ringan, teliti),
    Math.min(sedang, cepat),
    Math.min(sedang, standar),
    Math.min(sedang, teliti),
    Math.min(rumit, cepat),
    Math.min(rumit, standar),
    Math.min(rumit, teliti),
  ];

  let sumAlpha = 0;
  let weightedSum = 0;
  for (let i = 0; i < 9; i += 1) {
    sumAlpha += alphas[i];
    weightedSum += alphas[i] * SUGENO_RULE_CONSEQUENTS[i];
  }

  const crisp = sumAlpha === 0 ? 30.0 : weightedSum / sumAlpha;
  return {
    crispDuration: Number(crisp.toFixed(2)),
    roundedDuration: Math.round(crisp),
  };
}

export function formatRupiah(value) {
  const amount = Math.round(Number(value) || 0);
  const abs = Math.abs(amount);
  const formatted = abs.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  return amount < 0 ? `-Rp${formatted}` : `Rp${formatted}`;
}

export function formatJakartaDateKey(dateInput) {
  const date = dateInput instanceof Date ? dateInput : new Date(dateInput);
  const wib = new Date(date.getTime() + 7 * 60 * 60 * 1000);
  const y = String(wib.getUTCFullYear()).padStart(4, "0");
  const m = String(wib.getUTCMonth() + 1).padStart(2, "0");
  const d = String(wib.getUTCDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function parseJakartaDateNoonUtc(dateKey) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateKey || "").trim());
  if (!match) {
    throw new Error(`Invalid date key: ${dateKey}`);
  }
  return new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]), 12, 0, 0));
}

export function buildNext14JakartaDates(nowInput = new Date()) {
  const todayKey = formatJakartaDateKey(nowInput);
  const start = parseJakartaDateNoonUtc(todayKey);
  const dates = [];
  for (let i = 0; i < 14; i += 1) {
    const dt = new Date(start.getTime() + i * 24 * 60 * 60 * 1000);
    const y = String(dt.getUTCFullYear()).padStart(4, "0");
    const m = String(dt.getUTCMonth() + 1).padStart(2, "0");
    const d = String(dt.getUTCDate()).padStart(2, "0");
    dates.push(`${y}-${m}-${d}`);
  }
  return dates;
}

export function jakartaWeekdayKey(dateKey) {
  const noonUtc = parseJakartaDateNoonUtc(dateKey);
  return WEEKDAY_KEYS[noonUtc.getUTCDay()];
}

export function formatShortDateChip(dateKey) {
  const noonUtc = parseJakartaDateNoonUtc(dateKey);
  const wd = WEEKDAY_KEYS[noonUtc.getUTCDay()];
  return {
    weekday: SHORT_WEEKDAYS[wd] || "",
    day: String(noonUtc.getUTCDate()),
    month: SHORT_MONTHS[noonUtc.getUTCMonth()] || "",
  };
}

export function formatIndonesianDateLong(dateKey) {
  const noonUtc = parseJakartaDateNoonUtc(dateKey);
  const wd = WEEKDAY_KEYS[noonUtc.getUTCDay()];
  return `${LONG_WEEKDAYS[wd] || ""}, ${noonUtc.getUTCDate()} ${SHORT_MONTHS[noonUtc.getUTCMonth()] || ""} ${noonUtc.getUTCFullYear()}`;
}

export function formatWibTime(isoString) {
  const dt = new Date(isoString);
  if (Number.isNaN(dt.getTime())) return "-";
  const wib = new Date(dt.getTime() + 7 * 60 * 60 * 1000);
  const hh = String(wib.getUTCHours()).padStart(2, "0");
  const mm = String(wib.getUTCMinutes()).padStart(2, "0");
  return `${hh}.${mm} WIB`;
}

export function isBarberEligibleOnDate(barber, dateKey, tenantDefaultOffDay) {
  if (!barber || barber.is_on_duty !== true) return false;
  const offDates = Array.isArray(barber.off_dates) ? barber.off_dates : [];
  if (offDates.includes(dateKey)) return false;
  const weekday = jakartaWeekdayKey(dateKey);
  const weeklyOff = Array.isArray(barber.weekly_off_days)
    ? barber.weekly_off_days.map((d) => String(d).trim().toLowerCase())
    : [];
  if (weeklyOff.includes(weekday)) return false;
  const defaultOff = String(tenantDefaultOffDay || "").trim().toLowerCase();
  if (defaultOff && defaultOff === weekday) return false;
  return true;
}

export function selectPrimaryAndAdditional(selectedServices) {
  if (!Array.isArray(selectedServices) || selectedServices.length === 0) {
    throw new Error("Pilih minimal satu layanan.");
  }
  const sorted = [...selectedServices].sort((a, b) => {
    const compDiff = Number(b.complexity_score) - Number(a.complexity_score);
    if (compDiff !== 0) return compDiff;
    const priceDiff = Number(b.price) - Number(a.price);
    if (priceDiff !== 0) return priceDiff;
    return Number(a.sort_order || 0) - Number(b.sort_order || 0);
  });
  return {
    primary: sorted[0],
    additional: sorted.slice(1),
  };
}

export function servicePriceForBarber(service, barberId) {
  if (barberId && Array.isArray(service.barber_overrides)) {
    const match = service.barber_overrides.find((ov) => ov.barber_id === barberId);
    if (match && Number.isFinite(Number(match.price))) {
      return Number(match.price);
    }
  }
  return Number(service.price || 0);
}

export function computeSelectionSummary({
  tenant,
  barbers,
  selectedServices,
  dateKey,
  isSmartDispatch,
  selectedBarberId,
}) {
  const safeBarbers = Array.isArray(barbers) ? barbers : [];
  const eligibleBarbers = safeBarbers.filter((b) =>
    isBarberEligibleOnDate(b, dateKey, tenant?.default_off_day),
  );
  if (!Array.isArray(selectedServices) || selectedServices.length === 0) {
    return {
      minPrice: 0,
      maxPrice: 0,
      fuzzyMinMinutes: 0,
      fuzzyMaxMinutes: 0,
      previewDurationMinutes: 0,
      eligibleBarbers,
      isDateOff: eligibleBarbers.length === 0,
    };
  }

  const { primary } = selectPrimaryAndAdditional(selectedServices);
  const selectionFee = Number(tenant?.barber_selection_fee || 0);

  if (!isSmartDispatch && selectedBarberId) {
    const chosen = safeBarbers.find((b) => b.id === selectedBarberId);
    let total = selectionFee;
    for (const svc of selectedServices) {
      total += servicePriceForBarber(svc, selectedBarberId);
    }
    const fuzzy = chosen
      ? calculateFuzzySugeno(primary.complexity_score, chosen.speed_val).roundedDuration
      : Number(primary.base_duration_min || 30);
    const isChosenEligible = Boolean(chosen && eligibleBarbers.some((b) => b.id === chosen.id));
    return {
      minPrice: total,
      maxPrice: total,
      fuzzyMinMinutes: fuzzy,
      fuzzyMaxMinutes: fuzzy,
      previewDurationMinutes: fuzzy,
      eligibleBarbers,
      isDateOff: !isChosenEligible,
    };
  }

  const pool = eligibleBarbers.length > 0 ? eligibleBarbers : safeBarbers;
  if (pool.length === 0) {
    let base = 0;
    for (const svc of selectedServices) base += Number(svc.price || 0);
    const dur = Number(primary.base_duration_min || 30);
    return {
      minPrice: base,
      maxPrice: base,
      fuzzyMinMinutes: dur,
      fuzzyMaxMinutes: dur,
      previewDurationMinutes: dur,
      eligibleBarbers,
      isDateOff: true,
    };
  }

  let minPrice = Infinity;
  let maxPrice = 0;
  let minDur = Infinity;
  let maxDur = 0;

  for (const barber of pool) {
    let sum = 0;
    for (const svc of selectedServices) {
      sum += servicePriceForBarber(svc, barber.id);
    }
    minPrice = Math.min(minPrice, sum);
    maxPrice = Math.max(maxPrice, sum);
    const dur = calculateFuzzySugeno(primary.complexity_score, barber.speed_val).roundedDuration;
    minDur = Math.min(minDur, dur);
    maxDur = Math.max(maxDur, dur);
  }

  return {
    minPrice: Number.isFinite(minPrice) ? minPrice : 0,
    maxPrice,
    fuzzyMinMinutes: Number.isFinite(minDur) ? minDur : 30,
    fuzzyMaxMinutes: maxDur || 30,
    previewDurationMinutes: Math.round(((Number.isFinite(minDur) ? minDur : 30) + (maxDur || 30)) / 2),
    eligibleBarbers,
    isDateOff: eligibleBarbers.length === 0,
  };
}

function parseHourMinute(raw) {
  const parts = String(raw || "").trim().split(":");
  if (parts.length < 2) return null;
  const hh = Number(parts[0]);
  const mm = Number(parts[1]);
  if (!Number.isInteger(hh) || !Number.isInteger(mm) || hh < 0 || hh > 23 || mm < 0 || mm > 59) {
    return null;
  }
  return { hh, mm };
}

function barberIsBusy(barber, startMs, endWithBufferMs) {
  const slots = Array.isArray(barber?.busy_slots) ? barber.busy_slots : [];
  return slots.some((slot) => {
    const s = new Date(slot.start).getTime();
    const e = new Date(slot.end).getTime();
    if (Number.isNaN(s) || Number.isNaN(e)) return false;
    return startMs < e && endWithBufferMs > s;
  });
}

export function generateBookingTimeSlots({
  dateKey,
  openTime,
  closeTime,
  estimatedDurationMinutes,
  nowInput = new Date(),
  eligibleBarbers,
  preferredBarberId = null,
}) {
  const open = parseHourMinute(openTime);
  const close = parseHourMinute(closeTime);
  if (!open || !close) return [];

  const openTotalMin = open.hh * 60 + open.mm;
  const closeTotalMin = close.hh * 60 + close.mm;
  if (closeTotalMin <= openTotalMin) return [];

  const noonUtc = parseJakartaDateNoonUtc(dateKey);
  const nowDate = nowInput instanceof Date ? nowInput : new Date(nowInput);
  const todayKey = formatJakartaDateKey(nowDate);
  const isToday = dateKey === todayKey;
  const safeDuration = Math.max(15, Number(estimatedDurationMinutes || 30));
  const bufferMin = 5;
  const slots = [];

  for (let minOfDay = openTotalMin; minOfDay + safeDuration <= closeTotalMin; minOfDay += 30) {
    const hh = Math.floor(minOfDay / 60);
    const mm = minOfDay % 60;
    const slotStartMs =
      Date.UTC(noonUtc.getUTCFullYear(), noonUtc.getUTCMonth(), noonUtc.getUTCDate(), hh, mm) -
      7 * 60 * 60 * 1000;
    const slotEndMs = slotStartMs + safeDuration * 60 * 1000;
    const slotEndWithBufferMs = slotEndMs + bufferMin * 60 * 1000;
    const label = `${String(hh).padStart(2, "0")}.${String(mm).padStart(2, "0")}`;
    const isPast = isToday && slotStartMs <= nowDate.getTime();

    let isBusy = true;
    if (Array.isArray(eligibleBarbers) && eligibleBarbers.length > 0) {
      if (preferredBarberId) {
        const chosen = eligibleBarbers.find((b) => b.id === preferredBarberId);
        isBusy = chosen ? barberIsBusy(chosen, slotStartMs, slotEndWithBufferMs) : true;
      } else {
        isBusy = eligibleBarbers.every((barber) =>
          barberIsBusy(barber, slotStartMs, slotEndWithBufferMs),
        );
      }
    }

    slots.push({
      label,
      startIso: new Date(slotStartMs).toISOString(),
      endIso: new Date(slotEndMs).toISOString(),
      isPast,
      isBusy,
      isAvailable: !isPast && !isBusy,
    });
  }

  return slots;
}

export function groupServicesPrioritizingHaircut(services) {
  if (!Array.isArray(services) || services.length === 0) return [];
  const buckets = new Map();
  for (const svc of services) {
    const rawGroup = String(svc?.service_group || "").trim();
    const label = rawGroup || "Layanan";
    const key = label.toLowerCase();
    if (!buckets.has(key)) {
      buckets.set(key, { group: label, items: [] });
    }
    buckets.get(key).items.push(svc);
  }
  const isHaircut = (name) => /hair\s*cut|cukur|pangkas/i.test(String(name || ""));
  const isPrimaryHaircutItem = (name) => {
    const text = String(name || "").trim();
    if (/^(trim|wash|keramas|hanya\s+keramas|shav)/i.test(text)) return false;
    return /hair\s*cut|\bcut\b|cukur|pangkas|full\s*service|complete|ch\s*\+/i.test(text);
  };
  const ordered = [...buckets.values()];
  for (const bucket of ordered) {
    const prioritizePrimary = isHaircut(bucket.group);
    bucket.items.sort((a, b) => {
      if (prioritizePrimary) {
        const rankA = isPrimaryHaircutItem(a?.name) ? 0 : 1;
        const rankB = isPrimaryHaircutItem(b?.name) ? 0 : 1;
        if (rankA !== rankB) return rankA - rankB;
      }
      return (
        Number(a?.sort_order ?? 0) - Number(b?.sort_order ?? 0) ||
        String(a?.name || "").localeCompare(String(b?.name || ""), "id")
      );
    });
  }
  return [
    ...ordered.filter((b) => isHaircut(b.group)),
    ...ordered.filter((b) => !isHaircut(b.group)),
  ];
}
