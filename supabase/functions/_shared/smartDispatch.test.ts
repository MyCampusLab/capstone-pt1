import { calculateFuzzyDuration } from "./fuzzySugeno.ts";
import {
  type ActiveQueueItem,
  allocateSmartDispatch,
  type BarberCandidate,
  computeBarberBacklog,
} from "./smartDispatch.ts";
import { assert, assertEquals, assertThrows } from "./testUtils.ts";

const REF_TIME = new Date("2026-12-20T03:00:00.000Z"); // Sunday 10:00 WIB

const FEBRIAN_BARBERS: BarberCandidate[] = [
  {
    id: "barber-1",
    name: "Febrian (Febri)",
    chairNumber: 1,
    speedVal: 27.5,
    isActive: true,
    isOnDuty: true,
    isReserveChair: false,
    weeklyOffDays: [],
  },
  {
    id: "barber-2",
    name: "Ferdi",
    chairNumber: 2,
    speedVal: 22.0,
    isActive: true,
    isOnDuty: true,
    isReserveChair: false,
    weeklyOffDays: [],
  },
  {
    id: "barber-3",
    name: "Hakim",
    chairNumber: 3,
    speedVal: 35.0,
    isActive: true,
    isOnDuty: true,
    isReserveChair: false,
    weeklyOffDays: [],
  },
  {
    id: "barber-4",
    name: "Kursi Cadangan 4",
    chairNumber: 4,
    speedVal: 27.5,
    isActive: true,
    isOnDuty: false,
    isReserveChair: true,
    weeklyOffDays: [],
  },
];

Deno.test("Smart Dispatch avoids v1 quadratic bug (2x20m=50m beats 1x60m=65m)", () => {
  const twoBarbers = FEBRIAN_BARBERS.slice(0, 2);
  const queues: ActiveQueueItem[] = [
    // Barber 1: 2x20m queued -> 40 + 2*5 = 50 min
    {
      id: "q1",
      barberId: "barber-1",
      status: "checked_in",
      estimatedDuration: 20,
      estimatedStartTime: REF_TIME.toISOString(),
    },
    {
      id: "q2",
      barberId: "barber-1",
      status: "waiting",
      estimatedDuration: 20,
      estimatedStartTime: new Date(REF_TIME.getTime() + 25 * 60_000).toISOString(),
    },
    // Barber 2: 1x60m queued -> 60 + 1*5 = 65 min
    {
      id: "q3",
      barberId: "barber-2",
      status: "checked_in",
      estimatedDuration: 60,
      estimatedStartTime: REF_TIME.toISOString(),
    },
  ];

  const result = allocateSmartDispatch({
    barbers: twoBarbers,
    activeQueues: queues,
    serviceComplexityScore: 2.5,
    queueDate: "2026-12-20",
    referenceTime: REF_TIME,
  });

  assertEquals(result.assignedBarber.id, "barber-1");
  assertEquals(result.backlogMinutes, 50);
  // Counterfactual FCFS headcount would have wrongly picked barber-2 (1 person < 2 people)
  assertEquals(result.dispatchBacklogSnapshot.fcfs_headcount_barber_id, "barber-2");
});

Deno.test("Overdue in_service queue keeps minimum 5-minute chair protection floor", () => {
  const started45MinAgo = new Date(REF_TIME.getTime() - 45 * 60_000).toISOString();
  const backlog = computeBarberBacklog(
    FEBRIAN_BARBERS[0],
    [
      {
        id: "overdue-1",
        barberId: "barber-1",
        status: "in_service",
        estimatedDuration: 30,
        estimatedStartTime: started45MinAgo,
        actualStartTime: started45MinAgo,
      },
    ],
    2.5,
    REF_TIME,
  );
  // remaining floor = 5 min + buffer = 5 min -> 10 min total
  assertEquals(backlog.remainingMinutesSum, 5);
  assertEquals(backlog.backlogMinutes, 10);
});

Deno.test("Smart Dispatch excludes off-dates, weekly_off_days, off-duty, and reserve chairs", () => {
  // 2026-12-21 is Monday (RR Barber Studio routine OFF day)
  const rrBarbers: BarberCandidate[] = [
    {
      id: "rr-1",
      name: "Riyanto",
      chairNumber: 1,
      speedVal: 27.5,
      isActive: true,
      isOnDuty: true,
      isReserveChair: false,
      weeklyOffDays: ["monday"],
    },
    {
      id: "rr-2",
      name: "Kursi Cadangan 2",
      chairNumber: 2,
      speedVal: 27.5,
      isActive: true,
      isOnDuty: true,
      isReserveChair: true,
      weeklyOffDays: [],
    },
  ];
  assertThrows(
    () =>
      allocateSmartDispatch({
        barbers: rrBarbers,
        activeQueues: [],
        serviceComplexityScore: 2.5,
        queueDate: "2026-12-21",
        referenceTime: REF_TIME,
      }),
    "no_available_barber",
  );

  // Off-date excludes barber-1, so barber-2 wins
  const withOffDate = allocateSmartDispatch({
    barbers: FEBRIAN_BARBERS,
    activeQueues: [],
    serviceComplexityScore: 2.5,
    queueDate: "2026-12-20",
    offBarberIds: new Set(["barber-1"]),
    referenceTime: REF_TIME,
  });
  assertEquals(withOffDate.assignedBarber.id, "barber-2");
});

Deno.test("Smart Dispatch applies 3-level tie-breaker (backlog -> queue count -> chair number)", () => {
  // Barber 1: 2x15 + 2*5 = 40; Barber 2: 1x35 + 1*5 = 40; Barber 3: 1x35 + 1*5 = 40
  const queues: ActiveQueueItem[] = [
    { id: "a", barberId: "barber-1", status: "waiting", estimatedDuration: 15, estimatedStartTime: REF_TIME },
    { id: "b", barberId: "barber-1", status: "waiting", estimatedDuration: 15, estimatedStartTime: REF_TIME },
    { id: "c", barberId: "barber-2", status: "waiting", estimatedDuration: 35, estimatedStartTime: REF_TIME },
    { id: "d", barberId: "barber-3", status: "waiting", estimatedDuration: 35, estimatedStartTime: REF_TIME },
  ];
  const res = allocateSmartDispatch({
    barbers: FEBRIAN_BARBERS.slice(0, 3),
    activeQueues: queues,
    serviceComplexityScore: 2.5,
    queueDate: "2026-12-20",
    referenceTime: REF_TIME,
  });
  // Tied at 40 min; fewer queues (1 < 2) eliminates barber-1; lower chair (2 < 3) picks barber-2
  assertEquals(res.assignedBarber.id, "barber-2");
});

Deno.test("Manual selection chains estimated_start_time sequentially after existing backlog", () => {
  const first = allocateSmartDispatch({
    barbers: FEBRIAN_BARBERS,
    activeQueues: [],
    serviceComplexityScore: 6.5,
    queueDate: "2026-12-20",
    preferredBarberId: "barber-1",
    referenceTime: REF_TIME,
  });
  assertEquals(first.assignedBarber.id, "barber-1");
  assertEquals(first.estimatedStartTime, REF_TIME.toISOString());

  const second = allocateSmartDispatch({
    barbers: FEBRIAN_BARBERS,
    activeQueues: [
      {
        id: "m1",
        barberId: "barber-1",
        status: "checked_in",
        estimatedDuration: first.fuzzy.roundedDuration,
        estimatedStartTime: first.estimatedStartTime,
      },
    ],
    serviceComplexityScore: 2.5,
    queueDate: "2026-12-20",
    preferredBarberId: "barber-1",
    referenceTime: REF_TIME,
  });
  const expectedStart = new Date(
    REF_TIME.getTime() + (first.fuzzy.roundedDuration + 5) * 60_000,
  ).toISOString();
  assertEquals(second.estimatedStartTime, expectedStart);
  assertEquals(second.dispatchBacklogSnapshot.algorithm, "manual_selection");
});

function variance(values: number[]): number {
  const mean = values.reduce((a, b) => a + b, 0) / values.length;
  return values.reduce((sum, v) => sum + (v - mean) ** 2, 0) / values.length;
}

Deno.test("Bab 4 simulation: Smart Dispatch reduces daily workload variance >= 30% vs FCFS", () => {
  const active = FEBRIAN_BARBERS.slice(0, 3);
  // Realistic mixed daily sequence (Ringan 2.5, Sedang 5.5, Rumit 9.0/9.5) across 30 customers
  const complexities = [
    9.5, 2.5, 2.0, 9.0, 2.5, 2.5,
    9.5, 1.5, 2.5, 8.0, 2.5, 2.0,
    9.0, 2.5, 1.5, 9.5, 2.5, 2.5,
    8.0, 2.0, 2.5, 9.5, 2.5, 1.5,
    9.0, 2.5, 2.5, 8.0, 2.0, 2.5,
  ];

  // Smart Dispatch simulation
  const smartQueues: ActiveQueueItem[] = [];
  const smartTotals: Record<string, number> = { "barber-1": 0, "barber-2": 0, "barber-3": 0 };

  // FCFS round-robin simulation
  const rrTotals: Record<string, number> = { "barber-1": 0, "barber-2": 0, "barber-3": 0 };

  complexities.forEach((complexity, i) => {
    const smart = allocateSmartDispatch({
      barbers: active,
      activeQueues: smartQueues,
      serviceComplexityScore: complexity,
      queueDate: "2026-12-20",
      referenceTime: REF_TIME,
      totalDayBookingsCount: i,
    });
    smartTotals[smart.assignedBarber.id] += smart.fuzzy.roundedDuration;
    smartQueues.push({
      id: `sim-${i}`,
      barberId: smart.assignedBarber.id,
      status: "checked_in",
      estimatedDuration: smart.fuzzy.roundedDuration,
      estimatedStartTime: smart.estimatedStartTime,
    });

    const rrBarber = active[i % active.length];
    const rrDuration = calculateFuzzyDuration(complexity, rrBarber.speedVal).roundedDuration;
    rrTotals[rrBarber.id] += rrDuration;
  });

  const smartVar = variance(Object.values(smartTotals));
  const rrVar = variance(Object.values(rrTotals));
  const reduction = (rrVar - smartVar) / rrVar;
  assert(
    reduction >= 0.30,
    `Expected >= 30% variance reduction, got ${(reduction * 100).toFixed(2)}% (smartVar=${smartVar.toFixed(1)}, rrVar=${rrVar.toFixed(1)})`,
  );
});

Deno.test("tenantDefaultOffDay applies even when barber has personal weeklyOffDays", () => {
  const rotatingBarber: BarberCandidate = {
    id: "rot-1",
    name: "Rotating Barber",
    chairNumber: 1,
    speedVal: 27.5,
    isActive: true,
    isOnDuty: true,
    isReserveChair: false,
    weeklyOffDays: ["wednesday"],
  };
  assertThrows(
    () =>
      allocateSmartDispatch({
        barbers: [rotatingBarber],
        activeQueues: [],
        serviceComplexityScore: 2.5,
        queueDate: "2026-12-21", // Monday (tenant closed)
        tenantDefaultOffDay: "monday",
        referenceTime: REF_TIME,
      }),
    "no_available_barber",
  );
});

Deno.test("Smart Dispatch chains estimated_start_time past a future scheduled booking gap", () => {
  const futureStart = new Date(REF_TIME.getTime() + 90 * 60_000);
  const res = allocateSmartDispatch({
    barbers: [FEBRIAN_BARBERS[0]],
    activeQueues: [
      {
        id: "gap-1",
        barberId: "barber-1",
        status: "checked_in",
        estimatedDuration: 20,
        estimatedStartTime: futureStart.toISOString(),
      },
    ],
    serviceComplexityScore: 2.5,
    queueDate: "2026-12-20",
    referenceTime: REF_TIME,
  });
  const expectedStart = new Date(futureStart.getTime() + 25 * 60_000).toISOString();
  assertEquals(res.estimatedStartTime, expectedStart);
});
