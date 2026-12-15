import { assertThrows } from "./assert.ts";
import { assertNoPersonalData } from "./sanitize.ts";
import { AIPersonalDataError } from "./types.ts";

Deno.test("sanitize : e-mails détectés", () => {
  for (
    const prompt of [
      "contact : a.b+c@exemple.fr",
      "MAIL Jean.Dupont@Gmail.COM fin",
      "x@sous.domaine.co.uk",
    ]
  ) {
    assertThrows(() => assertNoPersonalData(prompt), AIPersonalDataError);
  }
});

Deno.test("sanitize : prompt neutre accepté", () => {
  assertNoPersonalData("Homme, 40 ans, 92 kg, 1 m 80, objectif -0,5 kg/semaine @ midi", [
    "Damien",
  ]);
});

Deno.test("sanitize : noms interdits, casse et accents ignorés", () => {
  assertThrows(
    () => assertNoPersonalData("Menu pour DAMIEN", ["Damien"]),
    AIPersonalDataError,
  );
  assertThrows(
    () => assertNoPersonalData("Menu pour Héloïse", ["heloise"]),
    AIPersonalDataError,
  );
});

Deno.test("sanitize : entrées vides ou d'une lettre ignorées", () => {
  assertNoPersonalData("Menu de la semaine", ["", " ", "a"]);
});
