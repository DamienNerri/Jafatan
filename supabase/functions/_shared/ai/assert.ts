// Assertions minimales pour les tests Deno, sans dépendance réseau (ni jsr, ni npm).

export class AssertionError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AssertionError";
  }
}

export function assertEquals(actual: unknown, expected: unknown, msg?: string): void {
  if (!deepEqual(actual, expected)) {
    throw new AssertionError(
      msg ?? `Valeurs différentes.\n  reçu :    ${show(actual)}\n  attendu : ${show(expected)}`,
    );
  }
}

export function assertStringIncludes(actual: string, expected: string): void {
  if (!actual.includes(expected)) {
    throw new AssertionError(`« ${actual} » ne contient pas « ${expected} »`);
  }
}

// deno-lint-ignore no-explicit-any
type ErrorClass<E extends Error> = new (...args: any[]) => E;

export function assertInstanceOf<E extends Error>(value: unknown, cls: ErrorClass<E>): void {
  if (!(value instanceof cls)) {
    throw new AssertionError(`Instance de ${cls.name} attendue, reçu ${show(value)}`);
  }
}

export async function assertRejects<E extends Error>(
  fn: () => Promise<unknown>,
  cls: ErrorClass<E>,
): Promise<E> {
  try {
    await fn();
  } catch (error) {
    if (error instanceof cls) return error;
    throw new AssertionError(`Erreur ${cls.name} attendue, reçu ${String(error)}`);
  }
  throw new AssertionError(`La promesse devait être rejetée avec ${cls.name}`);
}

export function assertThrows<E extends Error>(fn: () => unknown, cls: ErrorClass<E>): E {
  try {
    fn();
  } catch (error) {
    if (error instanceof cls) return error;
    throw new AssertionError(`Erreur ${cls.name} attendue, reçu ${String(error)}`);
  }
  throw new AssertionError(`Une erreur ${cls.name} était attendue`);
}

function deepEqual(a: unknown, b: unknown): boolean {
  if (Object.is(a, b)) return true;
  if (typeof a !== "object" || typeof b !== "object" || a === null || b === null) return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a);
  const kb = Object.keys(b);
  if (ka.length !== kb.length) return false;
  return ka.every((k) =>
    Object.hasOwn(b, k) &&
    deepEqual((a as Record<string, unknown>)[k], (b as Record<string, unknown>)[k])
  );
}

function show(value: unknown): string {
  try {
    return JSON.stringify(value);
  } catch {
    return String(value);
  }
}
