import { calculateFuzzyDuration, type FuzzyCalculationResult } from "./fuzzySugeno.ts";

export interface BarberCandidate {
  id: string;
  name: string;
  chairNumber: number;
  speedVal: number;
  isActive: boolean;
  isOnDuty: boolean;
  isReserveChair: boolean;
  weeklyOffDays: string[];
}

export interface ActiveQueueItem {
  id: string;
  barberId: string;
  status: string;
  estimatedDuration: number;
  estimatedStartTime: string | Date;
  actualStartTime?: string | Date | null;
}

export interface BarberBacklogSnapshot {
  barberId: string;
  barberName: string;
  chairNumber: number;
  speedVal: number;
  activeQueueCount: number;
  remainingMinutesSum: number;
  bufferMinutesTotal: number;
  backlogMinutes: number;
  maxExistingEndMs: number;
  fuzzy: FuzzyCalculationResult;
  projectedFinishMinutes: number;
}

export interface DispatchRequest {
  barbers: BarberCandidate[];
  activeQueues: ActiveQueueItem[];
  serviceComplexityScore: number;
  queueDate: string; // YYYY-MM-DD (Asia/Jakarta)
  offBarberIds?: Set<string>;
  tenantDefaultOffDay?: string | null;
  ignoreTenantDefaultOffDay?: boolean;
  preferredBarberId?: string | null;
  bufferMinutes?: number;
  referenceTime?: Date;
  totalDayBookingsCount?: number;
}

export interface DispatchBacklogSnapshotJson {
  algorithm: "smart_dispatch" | "manual_selection";
  reference_time: string;
  queue_date: string;
  buffer_minutes: number;
  selected_barber_id: string;
  selected_backlog_minutes: number;
  fcfs_headcount_barber_id: string | null;
  fcfs_round_robin_barber_id: string | null;
  barber_workloads: Array<{
    barber_id: string;
    barber_name: string;
    chair_number: number;
    speed_val: number;
    active_queues: number;
    backlog_minutes: number;
    fuzzy_crisp_duration: number;
    fuzzy_rounded_duration: number;
    projected_finish_minutes: number;
  }>;
}

export interface DispatchAllocationResult {
  assignedBarber: BarberCandidate;
  fuzzy: FuzzyCalculationResult;
  backlogMinutes: number;
  estimatedStartTime: string;
  estimatedEndTime: string;
  queueStartWaitMinutes: number;
  projectedFinishMinutes: number;
  allBarberWorkloads: BarberBacklogSnapshot[];
  dispatchBacklogSnapshot: DispatchBacklogSnapshotJson;
}

const ACTIVE_QUEUE_STATUSES = new Set([
  "waiting",
  "checked_in",
  "in_service",
  "cancellation_requested",
]);

const WEEKDAYS_EN = [
  "sunday",
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
] as const;

export const OVERDUE_IN_SERVICE_FLOOR_MINUTES = 5;
export const DEFAULT_BUFFER_MINUTES = 5;

export function getJakartaDateString(date: Date = new Date()): string {
  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Jakarta",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  return formatter.format(date);
}

export function getJakartaWeekday(queueDate: string): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(queueDate);
  if (!match) {
    throw new RangeError(`Invalid queueDate format: expected YYYY-MM-DD, got ${queueDate}`);
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  // Noon UTC avoids any midnight DST/timezone boundary shifts; Jakarta is UTC+7 so noon UTC is 19:00 WIB same date.
  const utcDate = new Date(Date.UTC(year, month - 1, day, 12, 0, 0));
  if (
    utcDate.getUTCFullYear() !== year ||
    utcDate.getUTCMonth() !== month - 1 ||
    utcDate.getUTCDate() !== day
  ) {
    throw new RangeError(`Invalid calendar date: ${queueDate}`);
  }
  return WEEKDAYS_EN[utcDate.getUTCDay()];
}

export function isBarberEligible(
  barber: BarberCandidate,
  options: {
    queueDate: string;
    offBarberIds?: Set<string>;
    tenantDefaultOffDay?: string | null;
    ignoreTenantDefaultOffDay?: boolean;
    allowReserveChair?: boolean;
  },
): boolean {
  if (!barber.isActive || !barber.isOnDuty) {
    return false;
  }
  if (!options.allowReserveChair && barber.isReserveChair) {
    return false;
  }
  if (options.offBarberIds?.has(barber.id)) {
    return false;
  }

  const weekday = getJakartaWeekday(options.queueDate);
  const normalizedOffDays = barber.weeklyOffDays.map((d) => d.trim().toLowerCase());
  if (normalizedOffDays.includes(weekday)) {
    return false;
  }

  if (
    !options.ignoreTenantDefaultOffDay &&
    options.tenantDefaultOffDay &&
    options.tenantDefaultOffDay.trim().toLowerCase() === weekday
  ) {
    return false;
  }

  return true;
}

export function computeBarberBacklog(
  barber: BarberCandidate,
  activeQueues: ActiveQueueItem[],
  serviceComplexityScore: number,
  referenceTime: Date,
  bufferMinutes: number = DEFAULT_BUFFER_MINUTES,
): BarberBacklogSnapshot {
  const refMs = referenceTime.getTime();
  const barberQueues = activeQueues.filter(
    (q) => q.barberId === barber.id && ACTIVE_QUEUE_STATUSES.has(q.status),
  );

  let remainingMinutesSum = 0;
  let maxExistingEndMs = refMs;
  for (const q of barberQueues) {
    const duration = Number.isFinite(q.estimatedDuration) ? q.estimatedDuration : 0;
    const estStartMs = q.estimatedStartTime instanceof Date
      ? q.estimatedStartTime.getTime()
      : new Date(q.estimatedStartTime).getTime();
    if (Number.isFinite(estStartMs)) {
      const endWithBufferMs = estStartMs + Math.max(0, duration + bufferMinutes) * 60_000;
      if (endWithBufferMs > maxExistingEndMs) {
        maxExistingEndMs = endWithBufferMs;
      }
    }

    if (q.status === "in_service") {
      const startedSource = q.actualStartTime ?? q.estimatedStartTime;
      const startMs = startedSource instanceof Date
        ? startedSource.getTime()
        : new Date(startedSource).getTime();
      const elapsedMin = Number.isFinite(startMs)
        ? Math.max(0, (refMs - startMs) / 60_000)
        : 0;
      const remaining = Math.max(
        OVERDUE_IN_SERVICE_FLOOR_MINUTES,
        Math.ceil(duration - elapsedMin),
      );
      remainingMinutesSum += remaining;
    } else {
      remainingMinutesSum += Math.max(1, Math.ceil(duration));
    }
  }

  const activeQueueCount = barberQueues.length;
  const bufferMinutesTotal = activeQueueCount * bufferMinutes;
  const backlogMinutes = remainingMinutesSum + bufferMinutesTotal;
  const fuzzy = calculateFuzzyDuration(serviceComplexityScore, barber.speedVal);

  return {
    barberId: barber.id,
    barberName: barber.name,
    chairNumber: barber.chairNumber,
    speedVal: barber.speedVal,
    activeQueueCount,
    remainingMinutesSum,
    bufferMinutesTotal,
    backlogMinutes,
    maxExistingEndMs,
    fuzzy,
    projectedFinishMinutes: backlogMinutes + fuzzy.roundedDuration,
  };
}

export function allocateSmartDispatch(request: DispatchRequest): DispatchAllocationResult {
  const referenceTime = request.referenceTime ?? new Date();
  const bufferMinutes = request.bufferMinutes ?? DEFAULT_BUFFER_MINUTES;
  const offBarberIds = request.offBarberIds ?? new Set<string>();
  const totalDayBookingsCount = request.totalDayBookingsCount ?? 0;

  const isManual = Boolean(request.preferredBarberId);

  const smartEligible = request.barbers.filter((b) =>
    isBarberEligible(b, {
      queueDate: request.queueDate,
      offBarberIds,
      tenantDefaultOffDay: request.tenantDefaultOffDay,
      ignoreTenantDefaultOffDay: request.ignoreTenantDefaultOffDay,
      allowReserveChair: false,
    })
  );

  let selectedBarber: BarberCandidate | undefined;
  let evaluatedBarbers: BarberCandidate[] = smartEligible;

  if (isManual) {
    const manualEligible = request.barbers.filter((b) =>
      isBarberEligible(b, {
        queueDate: request.queueDate,
        offBarberIds,
        tenantDefaultOffDay: request.tenantDefaultOffDay,
        ignoreTenantDefaultOffDay: request.ignoreTenantDefaultOffDay,
        allowReserveChair: true,
      })
    );
    selectedBarber = manualEligible.find((b) => b.id === request.preferredBarberId);
    if (!selectedBarber) {
      throw new Error("no_available_barber: preferred barber is inactive, off-duty, or on leave");
    }
    if (!evaluatedBarbers.some((b) => b.id === selectedBarber!.id)) {
      evaluatedBarbers = [...evaluatedBarbers, selectedBarber];
    }
  } else if (smartEligible.length === 0) {
    throw new Error("no_available_barber: no eligible active barbers on duty for this date");
  }

  const workloads = evaluatedBarbers.map((barber) =>
    computeBarberBacklog(
      barber,
      request.activeQueues,
      request.serviceComplexityScore,
      referenceTime,
      bufferMinutes,
    )
  );

  // 3-level deterministic tie-breaker: backlogMinutes -> activeQueueCount -> chairNumber
  const sortedBySmartDispatch = [...workloads].sort((a, b) => {
    if (a.backlogMinutes !== b.backlogMinutes) {
      return a.backlogMinutes - b.backlogMinutes;
    }
    if (a.activeQueueCount !== b.activeQueueCount) {
      return a.activeQueueCount - b.activeQueueCount;
    }
    return a.chairNumber - b.chairNumber;
  });

  const selectedWorkload = isManual
    ? workloads.find((w) => w.barberId === selectedBarber!.id)!
    : sortedBySmartDispatch[0];

  if (!selectedBarber) {
    selectedBarber = evaluatedBarbers.find((b) => b.id === selectedWorkload.barberId)!;
  }

  // Counterfactual baselines for Bab 4 empirical comparison (smart-eligible barbers only)
  const smartWorkloadsOnly = smartEligible.length > 0
    ? workloads.filter((w) => smartEligible.some((b) => b.id === w.barberId))
    : workloads;

  const fcfsHeadcountWinner = [...smartWorkloadsOnly].sort((a, b) => {
    if (a.activeQueueCount !== b.activeQueueCount) {
      return a.activeQueueCount - b.activeQueueCount;
    }
    return a.chairNumber - b.chairNumber;
  })[0] ?? null;

  const sortedByChair = [...smartWorkloadsOnly].sort((a, b) => a.chairNumber - b.chairNumber);
  const rrIndex = sortedByChair.length > 0
    ? Math.abs(Math.floor(totalDayBookingsCount)) % sortedByChair.length
    : 0;
  const fcfsRoundRobinWinner = sortedByChair[rrIndex] ?? null;

  const estimatedStartMs = Math.max(
    referenceTime.getTime() + selectedWorkload.backlogMinutes * 60_000,
    selectedWorkload.maxExistingEndMs,
  );
  const estimatedStartTime = new Date(estimatedStartMs);
  const estimatedEndTime = new Date(
    estimatedStartTime.getTime() + selectedWorkload.fuzzy.roundedDuration * 60_000,
  );

  const dispatchBacklogSnapshot: DispatchBacklogSnapshotJson = {
    algorithm: isManual ? "manual_selection" : "smart_dispatch",
    reference_time: referenceTime.toISOString(),
    queue_date: request.queueDate,
    buffer_minutes: bufferMinutes,
    selected_barber_id: selectedWorkload.barberId,
    selected_backlog_minutes: selectedWorkload.backlogMinutes,
    fcfs_headcount_barber_id: fcfsHeadcountWinner?.barberId ?? null,
    fcfs_round_robin_barber_id: fcfsRoundRobinWinner?.barberId ?? null,
    barber_workloads: sortedBySmartDispatch.map((w) => ({
      barber_id: w.barberId,
      barber_name: w.barberName,
      chair_number: w.chairNumber,
      speed_val: w.speedVal,
      active_queues: w.activeQueueCount,
      backlog_minutes: w.backlogMinutes,
      fuzzy_crisp_duration: w.fuzzy.crispDuration,
      fuzzy_rounded_duration: w.fuzzy.roundedDuration,
      projected_finish_minutes: w.projectedFinishMinutes,
    })),
  };

  return {
    assignedBarber: selectedBarber,
    fuzzy: selectedWorkload.fuzzy,
    backlogMinutes: selectedWorkload.backlogMinutes,
    estimatedStartTime: estimatedStartTime.toISOString(),
    estimatedEndTime: estimatedEndTime.toISOString(),
    queueStartWaitMinutes: selectedWorkload.backlogMinutes,
    projectedFinishMinutes: selectedWorkload.projectedFinishMinutes,
    allBarberWorkloads: sortedBySmartDispatch,
    dispatchBacklogSnapshot,
  };
}
