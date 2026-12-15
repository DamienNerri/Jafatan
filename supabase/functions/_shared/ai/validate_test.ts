import { assertEquals } from "./assert.ts";
import { validate } from "./validate.ts";
import { JSONSchema } from "./types.ts";

const schema: JSONSchema = {
  type: "object",
  required: ["nom", "portions", "ingredients"],
  properties: {
    nom: { type: "string" },
    portions: { type: "integer" },
    kcal: { type: "number" },
    vegetarien: { type: "boolean" },
    moment: { type: "string", enum: ["midi", "soir"] },
    ingredients: {
      type: "array",
      items: {
        type: "object",
        required: ["aliment"],
        properties: { aliment: { type: "string" }, grammes: { type: "number" } },
      },
    },
  },
};

const ok = {
  nom: "Salade",
  portions: 2,
  kcal: 420.5,
  vegetarien: true,
  moment: "midi",
  ingredients: [{ aliment: "tomate", grammes: 150 }],
};

Deno.test("validate : objet conforme → aucun problème", () => {
  assertEquals(validate(ok, schema), []);
});

Deno.test("validate : champs optionnels absents acceptés", () => {
  assertEquals(validate({ nom: "x", portions: 1, ingredients: [] }, schema), []);
});

Deno.test("validate : champ requis manquant", () => {
  const { portions: _, ...rest } = ok;
  assertEquals(validate(rest, schema), ["$.portions : champ requis manquant"]);
});

Deno.test("validate : mauvais types", () => {
  assertEquals(validate({ ...ok, portions: 1.5 }, schema).length, 1);
  assertEquals(validate({ ...ok, kcal: "420" }, schema).length, 1);
  assertEquals(validate({ ...ok, vegetarien: "oui" }, schema).length, 1);
  assertEquals(validate([], schema), ["$ : type attendu object, reçu array"]);
  assertEquals(validate(null, schema), ["$ : type attendu object, reçu null"]);
});

Deno.test("validate : enum hors liste", () => {
  assertEquals(validate({ ...ok, moment: "matin" }, schema).length, 1);
});

Deno.test("validate : éléments de tableau vérifiés avec leur chemin", () => {
  const problems = validate({ ...ok, ingredients: [{ aliment: "riz" }, { grammes: 10 }] }, schema);
  assertEquals(problems, ["$.ingredients[1].aliment : champ requis manquant"]);
});

Deno.test("validate : type null", () => {
  assertEquals(validate(null, { type: "null" }), []);
  assertEquals(validate(0, { type: "null" }).length, 1);
});
