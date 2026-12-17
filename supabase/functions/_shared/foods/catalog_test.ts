// Classement du catalogue RÉEL : chaque aliment inséré dans `foods` par les migrations est
// comparé à son classement attendu (`catalog_expected.ts`). C'est le garde-fou de la double
// barrière : un faux négatif d'allergène sur un vrai aliment ne peut plus passer inaperçu.
// Lecture seule du dossier des migrations : `deno test --allow-read=../migrations`.
import { assertEquals } from "../ai/assert.ts";
import { classifyFood } from "./classify.ts";
import { EXPECTED_CATALOG } from "./catalog_expected.ts";

const MIGRATIONS = new URL("../../../migrations/", import.meta.url);

interface MigrationFood {
  id: number;
  name: string;
  aisle: string;
}

/** Aliments des instructions `insert into public.foods … values (id, 'nom', 'rayon', …)`. */
function migrationFoods(): MigrationFood[] {
  const foods: MigrationFood[] = [];
  const files = [...Deno.readDirSync(MIGRATIONS)]
    .filter((e) => e.isFile && e.name.endsWith(".sql"))
    .map((e) => e.name)
    .sort();
  for (const file of files) {
    const sql = Deno.readTextFileSync(new URL(file, MIGRATIONS));
    const blocks = sql.split(/insert\s+into\s+public\.foods\b/i).slice(1);
    for (const block of blocks) {
      const values = block.split(/;\s*$/m)[0];
      for (const m of values.matchAll(/\(\s*(\d+)\s*,\s*'((?:[^']|'')*)'\s*,\s*'(\w+)'/g)) {
        foods.push({ id: Number(m[1]), name: m[2].replaceAll("''", "'"), aisle: m[3] });
      }
    }
  }
  return foods;
}

function flagsOf(food: MigrationFood): string[] {
  const c = classifyFood(food);
  const flags: string[] = [];
  if (c.meat) flags.push("viande");
  if (c.seafood) flags.push("mer");
  if (c.eggs) flags.push("oeuf");
  if (c.dairy) flags.push("laitier");
  if (c.honey) flags.push("miel");
  if (c.mayContainAnimal) flags.push("animal?");
  if (c.allergensUnknown) flags.push("inconnu");
  return flags;
}

Deno.test("catalogue réel : les migrations insèrent au moins les 290 aliments Ciqual", () => {
  const foods = migrationFoods();
  assertEquals(foods.length >= 290, true, `${foods.length} aliments lus`);
  assertEquals(new Set(foods.map((f) => f.id)).size, foods.length, "identifiants en double");
});

Deno.test("catalogue réel : chaque aliment a un classement attendu vérifié (et inversement)", () => {
  const expected = new Map(EXPECTED_CATALOG.map((e) => [e[0], e]));
  const foods = migrationFoods();
  for (const f of foods) {
    const e = expected.get(f.id);
    assertEquals(e !== undefined, true, `${f.id} « ${f.name} » : classement attendu à vérifier`);
    assertEquals([e![1], e![2]], [f.name, f.aisle], `${f.id} : nom ou rayon changé`);
  }
  const ids = new Set(foods.map((f) => f.id));
  const extra = EXPECTED_CATALOG.filter((e) => !ids.has(e[0])).map((e) => e[0]);
  assertEquals(extra, [], "aliments attendus absents des migrations");
});

Deno.test("catalogue réel : classement de chaque aliment identique au classement attendu", () => {
  const expected = new Map(EXPECTED_CATALOG.map((e) => [e[0], e]));
  for (const f of migrationFoods()) {
    const e = expected.get(f.id);
    if (!e) continue; // signalé par le test précédent
    const c = classifyFood(f);
    assertEquals(
      { allergens: [...c.allergens].sort(), flags: flagsOf(f) },
      { allergens: [...e[3]].sort(), flags: e[4] },
      `${f.id} « ${f.name} » (${f.aisle})`,
    );
  }
});

Deno.test("catalogue réel : 22502 « Oeuf, brouillé, avec matière grasse » est de composition inconnue", () => {
  const f = migrationFoods().find((x) => x.id === 22502);
  assertEquals(f?.name, "Oeuf, brouillé, avec matière grasse");
  const c = classifyFood(f!);
  assertEquals(c.allergens.has("eggs"), true);
  assertEquals(c.allergensUnknown, true);
});
