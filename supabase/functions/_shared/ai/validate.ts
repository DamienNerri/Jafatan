import type { JSONSchema } from "./types.ts";

/**
 * Valide `value` contre un sous-ensemble de JSON Schema
 * (type, properties, required, items, enum).
 * Renvoie la liste des problèmes (vide si conforme).
 */
export function validate(
  value: unknown,
  schema: JSONSchema,
  path = "$",
): string[] {
  const problems: string[] = [];

  if (schema.type !== undefined && !hasType(value, schema.type)) {
    problems.push(`${path} : type attendu ${schema.type}, reçu ${describe(value)}`);
    return problems;
  }

  if (schema.enum !== undefined && !schema.enum.some((v) => v === value)) {
    problems.push(
      `${path} : valeur ${JSON.stringify(value)} hors de la liste ${JSON.stringify(schema.enum)}`,
    );
  }

  if (isPlainObject(value)) {
    for (const key of schema.required ?? []) {
      if (!Object.hasOwn(value, key)) {
        problems.push(`${path}.${key} : champ requis manquant`);
      }
    }
    for (const [key, sub] of Object.entries(schema.properties ?? {})) {
      if (Object.hasOwn(value, key)) {
        problems.push(...validate(value[key], sub, `${path}.${key}`));
      }
    }
  }

  if (Array.isArray(value) && schema.items !== undefined) {
    value.forEach((item, i) => {
      problems.push(...validate(item, schema.items!, `${path}[${i}]`));
    });
  }

  return problems;
}

function hasType(value: unknown, type: NonNullable<JSONSchema["type"]>): boolean {
  switch (type) {
    case "object":
      return isPlainObject(value);
    case "array":
      return Array.isArray(value);
    case "string":
      return typeof value === "string";
    case "number":
      return typeof value === "number" && Number.isFinite(value);
    case "integer":
      return typeof value === "number" && Number.isInteger(value);
    case "boolean":
      return typeof value === "boolean";
    case "null":
      return value === null;
  }
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function describe(value: unknown): string {
  if (value === null) return "null";
  if (Array.isArray(value)) return "array";
  return typeof value;
}
