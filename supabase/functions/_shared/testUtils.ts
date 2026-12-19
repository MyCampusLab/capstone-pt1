export function assert(condition: unknown, message = "Assertion failed"): asserts condition {
  if (!condition) {
    throw new Error(message);
  }
}

export function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actualJson !== expectedJson) {
    throw new Error(
      `${message ? `${message}: ` : ""}expected ${expectedJson}, got ${actualJson}`,
    );
  }
}

export function assertAlmostEquals(
  actual: number,
  expected: number,
  tolerance = 1e-6,
  message?: string,
): void {
  if (!Number.isFinite(actual) || Math.abs(actual - expected) > tolerance) {
    throw new Error(
      `${message ? `${message}: ` : ""}expected ${expected} (±${tolerance}), got ${actual}`,
    );
  }
}

export function assertThrows(fn: () => unknown, messageIncludes?: string): void {
  let threw = false;
  let errMsg = "";
  try {
    fn();
  } catch (err) {
    threw = true;
    errMsg = err instanceof Error ? err.message : String(err);
  }
  if (!threw) {
    throw new Error(
      `Expected function to throw${messageIncludes ? ` containing "${messageIncludes}"` : ""}`,
    );
  }
  if (messageIncludes && !errMsg.includes(messageIncludes)) {
    throw new Error(
      `Expected thrown error "${errMsg}" to include "${messageIncludes}"`,
    );
  }
}
