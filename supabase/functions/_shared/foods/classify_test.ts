// Classification des aliments : allergènes (sécurité santé, règle absolue) et régimes.
// Les noms viennent de la table Ciqual 2020 importée dans `foods` (sauf mention contraire).
import { assertEquals } from "../ai/assert.ts";
import { Allergen, ALLERGENS } from "../nutrition/food-preferences.ts";
import {
  classifyFood,
  detectAllergens,
  dietAllows,
  exclusionReasons,
  ExclusionRules,
  freeTextFoodWords,
  matchesRefused,
} from "./classify.ts";

type Case = [name: string, aisle: string];

/** Au moins un nom Ciqual réel (ou usuel) par allergène. */
const POSITIVES: Record<Allergen, Case[]> = {
  gluten: [
    ["Pain, baguette, courante", "bakery"],
    ["Farine de blé tendre ou froment T65", "grocery"],
    ["Pâtes sèches standard, crues", "grocery"],
    ["Semoule de blé dur, crue", "grocery"],
    ["Graine de couscous (semoule de blé dur précuite), crue", "grocery"],
    ["Boulgour de blé, cru", "grocery"],
    ["Avoine, crue", "grocery"],
    ["Pain de seigle, et froment", "bakery"],
    ["Biscotte classique", "grocery"],
    ["Bagel", "bakery"],
    ["Tortilla souple (à garnir), à base de blé", "bakery"],
    ["Pâte brisée, crue", "grocery"],
    ["Muesli floconneux ou de type traditionnel", "grocery"],
    ["Boisson à base d'avoine, nature, préemballée", "drinks"],
    ["Sauce soja, préemballée", "condiments"],
    ["Poisson pané, surgelé, cru", "frozen"],
  ],
  crustaceans: [
    ["Crevette, cuite", "meatFish"],
    ["Crevette, crue", "meatFish"],
    ["Crabe, appertisé, égoutté", "grocery"],
    ["Langoustine, crue", "meatFish"],
  ],
  eggs: [
    ["Oeuf, cru", "dairyEggs"],
    ["Œuf, dur", "dairyEggs"],
    ["Oeuf, blanc (blanc d'oeuf), cru", "dairyEggs"],
    ["Pâtes fraîches, aux oeufs, crues", "grocery"],
    ["Mayonnaise, préemballée", "condiments"],
  ],
  fish: [
    ["Saumon, cru, élevage", "meatFish"],
    ["Thon, au naturel, appertisé, égoutté", "grocery"],
    ["Cabillaud, cru", "meatFish"],
    ["Lieu ou colin d'Alaska, cru", "meatFish"],
    ["Lieu noir, cru", "meatFish"],
    ["Sardine, à l'huile, appertisée, égouttée", "grocery"],
    ["Maquereau, cru", "meatFish"],
    ["Sole, crue", "meatFish"],
    ["Dorade royale ou daurade ou vraie daurade, crue, élevage", "meatFish"],
    ["Truite d'élevage, crue", "meatFish"],
    ["Merlu, cru", "meatFish"],
    ["Poisson pané, surgelé, cru", "frozen"],
    ["Anchois, à l'huile", "grocery"],
  ],
  peanuts: [
    ["Cacahuète ou arachide, grillée, salée", "grocery"],
    ["Beurre de cacahuète", "grocery"],
    ["Huile d'arachide", "grocery"],
  ],
  soy: [
    ["Tofu nature, préemballé", "grocery"],
    ["Tofu soyeux, préemballé", "grocery"],
    ["Boisson au soja, nature, non enrichie, préemballée", "drinks"],
    ["Sauce soja, préemballée", "condiments"],
  ],
  milk: [
    ["Lait demi-écrémé, UHT", "dairyEggs"],
    ["Beurre à 82% MG, doux", "dairyEggs"],
    ["Crème de lait, 30% MG, épaisse, rayon frais", "dairyEggs"],
    ["Yaourt, lait fermenté ou spécialité laitière, nature", "dairyEggs"],
    ["Fromage blanc nature, 0% MG", "dairyEggs"],
    ["Comté", "dairyEggs"],
    ["Emmental ou emmenthal râpé", "dairyEggs"],
    ["Parmesan", "dairyEggs"],
    ["Camembert, sans précision", "dairyEggs"],
    ["Brie, sans précision", "dairyEggs"],
    ["Reblochon", "dairyEggs"],
    ["Feta AOP", "dairyEggs"],
    ["Roquefort", "dairyEggs"],
    ["Cheddar", "dairyEggs"],
    ["Gouda", "dairyEggs"],
    ["Tomme ou tome de vache", "dairyEggs"],
    ["Fromage de chèvre bûche", "dairyEggs"],
    ["Crottin de chèvre, sans précision", "dairyEggs"],
    ["Mozzarella au lait de vache", "dairyEggs"],
    ["Gruyère", "dairyEggs"],
    ["Chocolat au lait, tablette", "grocery"],
  ],
  nuts: [
    ["Noix de cajou, grillée, non salée", "grocery"],
    ["Boisson à l'amande, nature, non sucrée, non enrichie, préemballée", "drinks"],
    ["Noisette", "grocery"],
    ["Noix, cerneaux", "grocery"],
    ["Pistache, grillée, salée", "grocery"],
  ],
  celery: [
    ["Céleri branche, cru", "fruitsVegetables"],
    ["Céleri-rave, cru", "fruitsVegetables"],
  ],
  mustard: [
    ["Moutarde", "condiments"],
    ["Moutarde à l'ancienne", "condiments"],
  ],
  sesame: [
    ["Graine de sésame", "grocery"],
    ["Tahin ou purée de sésame", "grocery"],
    ["Houmous", "grocery"],
  ],
  sulphites: [
    ["Vinaigre", "condiments"],
    ["Abricot, dénoyauté, sec", "grocery"],
    ["Raisin, sec", "grocery"],
    ["Pruneau, sec", "grocery"],
    ["Cornichon, au vinaigre", "condiments"],
    ["Vin rouge", "drinks"],
  ],
  lupin: [["Farine de lupin", "grocery"]],
  molluscs: [
    ["Calmar ou calamar ou encornet, cru", "meatFish"],
    ["Moule, bouillie/cuite à l'eau", "meatFish"],
    ["Coquille Saint-Jacques, noix, crue", "meatFish"],
    ["Huître creuse, crue", "meatFish"],
    ["Seiche, crue", "meatFish"],
  ],
};

for (const allergen of ALLERGENS) {
  Deno.test(`allergène ${allergen} : chaque aliment concerné est reconnu`, () => {
    const cases = POSITIVES[allergen];
    assertEquals(cases.length > 0, true);
    for (const [name, aisle] of cases) {
      const c = classifyFood({ name, aisle });
      assertEquals(c.allergens.has(allergen), true, `« ${name} » devrait contenir ${allergen}`);
    }
  });

  Deno.test(`allergène ${allergen} coché : chaque aliment concerné est exclu`, () => {
    const rules: ExclusionRules = { diet: "omnivore", allergens: new Set([allergen]), refused: [] };
    for (const [name, aisle] of POSITIVES[allergen]) {
      assertEquals(exclusionReasons({ name, aisle }, rules).length > 0, true, name);
    }
  });
}

/** Aliments simples, sans aucun des 14 allergènes : jamais marqués (pas d'exclusion abusive). */
const SAFE: Case[] = [
  ["Tomate, crue", "fruitsVegetables"],
  ["Tomate cerise, crue", "fruitsVegetables"],
  ["Laitue, crue", "fruitsVegetables"],
  ["Riz blanc, cru", "grocery"],
  ["Riz basmati, cuit, non salé", "grocery"],
  ["Quinoa, cru", "grocery"],
  ["Pomme de terre, bouillie/cuite à l'eau", "fruitsVegetables"],
  ["Patate douce, cuite", "fruitsVegetables"],
  ["Banane, pulpe, crue", "fruitsVegetables"],
  ["Pomme Golden, pulpe, crue", "fruitsVegetables"],
  ["Abricot, dénoyauté, cru", "fruitsVegetables"],
  ["Melon cantaloup (par ex.: Charentais, de Cavaillon) pulpe, cru", "fruitsVegetables"],
  ["Bette ou blette, crue", "fruitsVegetables"],
  ["Carotte, crue", "fruitsVegetables"],
  ["Courgette, pulpe et peau, crue", "fruitsVegetables"],
  ["Brocoli, bouilli/cuit à l'eau, croquant", "fruitsVegetables"],
  ["Lentille verte, bouillie/cuite à l'eau", "grocery"],
  ["Pois chiche, bouilli/cuit à l'eau", "grocery"],
  ["Huile d'olive vierge extra", "grocery"],
  ["Huile de colza", "grocery"],
  ["Poulet, filet, sans peau, cru", "meatFish"],
  ["Boeuf, steak haché 5% MG, cru", "meatFish"],
  ["Dinde, escalope, crue", "meatFish"],
  ["Sel blanc alimentaire, iodé, non fluoré (marin, ignigène ou gemme)", "condiments"],
  ["Poivre noir, poudre", "condiments"],
  ["Eau du robinet", "drinks"],
  ["Jus d'orange, pur jus", "drinks"],
];

Deno.test("aliments simples sans allergène : ni allergène, ni composition inconnue", () => {
  for (const [name, aisle] of SAFE) {
    const c = classifyFood({ name, aisle });
    assertEquals([...c.allergens], [], `« ${name} » : ${[...c.allergens]}`);
    assertEquals(c.allergensUnknown, false, `« ${name} » ne devrait pas être inconnu`);
  }
});

/** Aliments composés ou transformés : composition inconnue → exclus dès qu'un allergène est coché. */
const COMPOSITE: Case[] = [
  ["Pain, baguette, courante", "bakery"],
  ["Pain de mie, courant", "bakery"],
  ["Biscotte classique", "grocery"],
  ["Biscuit sec, petit beurre", "grocery"],
  ["Gâteau au chocolat", "grocery"],
  ["Sauce tomate, préemballée", "condiments"],
  ["Plat préparé, hachis parmentier", "grocery"],
  ["Pizza au fromage, surgelée", "frozen"],
  ["Croissant, viennoiserie", "bakery"],
  ["Chocolat noir à 70% cacao minimum, extra, dégustation, tablette", "grocery"],
  ["Pâte à pizza fine, crue", "grocery"],
  ["Pâte feuilletée, surgelée, crue", "grocery"],
  ["Muesli (aliment moyen)", "grocery"],
  ["Huile végétale (aliment moyen)", "grocery"],
  ["Bouillon de boeuf, déshydraté", "condiments"],
  ["Ketchup, préemballé", "condiments"],
  ["Curry, poudre", "condiments"],
  ["Levure alimentaire", "condiments"],
  ["Cornichon, au vinaigre", "condiments"],
  ["Frites de pommes de terre, surgelées, rôties/cuites au four", "frozen"],
  ["Légumes, mélange surgelé, crus", "frozen"],
  ["Jambon cuit, supérieur", "meatFish"],
  ["Saucisse de Toulouse, crue", "meatFish"],
  ["Merguez, crue", "meatFish"],
  ["Fromage fondu en portions ou en cubes environ 20% MG", "dairyEggs"],
];

Deno.test("aliments composés : composition inconnue", () => {
  for (const [name, aisle] of COMPOSITE) {
    assertEquals(classifyFood({ name, aisle }).allergensUnknown, true, `« ${name} »`);
  }
});

Deno.test("aliment composé exclu dès qu'un allergène quelconque est coché, même sans rapport", () => {
  const rules: ExclusionRules = { diet: "omnivore", allergens: new Set(["lupin"]), refused: [] };
  for (const [name, aisle] of COMPOSITE) {
    assertEquals(exclusionReasons({ name, aisle }, rules).length > 0, true, name);
  }
});

Deno.test("aliment composé autorisé sans allergène coché (omnivore)", () => {
  const rules: ExclusionRules = { diet: "omnivore", allergens: new Set(), refused: [] };
  assertEquals(exclusionReasons({ name: "Pain, baguette, courante", aisle: "bakery" }, rules), []);
});

Deno.test("rayon viandes et poissons sans espèce reconnue → inconnu et exclu des régimes", () => {
  const c = classifyFood({ name: "Escolier noir, cru", aisle: "meatFish" });
  assertEquals(c.allergensUnknown, true);
  assertEquals(dietAllows("vegetarian", c), false);
  assertEquals(dietAllows("pescatarian", c), false);
});

Deno.test("rayon produits laitiers sans lait ni œuf reconnu → inconnu", () => {
  assertEquals(classifyFood({ name: "Spécialité X", aisle: "dairyEggs" }).allergensUnknown, true);
});

Deno.test("rayon inconnu → inconnu et exclu des régimes", () => {
  const c = classifyFood({ name: "Riz blanc, cru", aisle: "rayonMystere" });
  assertEquals(c.allergensUnknown, true);
  assertEquals(dietAllows("vegan", c), false);
});

Deno.test("casse, accents et ligatures ignorés", () => {
  assertEquals(detectAllergens("ŒUF BROUILLÉ").has("eggs"), true);
  assertEquals(detectAllergens("CÉLERI").has("celery"), true);
  assertEquals(detectAllergens("sésame").has("sesame"), true);
  assertEquals(detectAllergens("CACAHUÈTES").has("peanuts"), true);
});

Deno.test("mots exacts : « laitue » n'est pas du lait, « blette » n'est pas du blé", () => {
  assertEquals(detectAllergens("Laitue").has("milk"), false);
  assertEquals(detectAllergens("Bette ou blette").has("gluten"), false);
  assertEquals(detectAllergens("Lait").has("milk"), true);
  assertEquals(detectAllergens("Farine de blé").has("gluten"), true);
});

// --- Régimes -------------------------------------------------------------------------------

function allows(diet: "vegetarian" | "vegan" | "pescatarian" | "omnivore", c: Case) {
  return dietAllows(diet, classifyFood({ name: c[0], aisle: c[1] }));
}

Deno.test("végétarien : ni viande, ni poisson, ni fruits de mer ; œufs et laitages autorisés", () => {
  assertEquals(allows("vegetarian", ["Poulet, filet, sans peau, cru", "meatFish"]), false);
  assertEquals(allows("vegetarian", ["Lardon fumé, cru", "meatFish"]), false);
  assertEquals(allows("vegetarian", ["Saumon, cru, élevage", "meatFish"]), false);
  assertEquals(allows("vegetarian", ["Crevette, cuite", "meatFish"]), false);
  assertEquals(allows("vegetarian", ["Moule, bouillie/cuite à l'eau", "meatFish"]), false);
  assertEquals(allows("vegetarian", ["Bouillon de boeuf, déshydraté", "condiments"]), false);
  assertEquals(allows("vegetarian", ["Pâte brisée, crue", "grocery"]), false);
  assertEquals(allows("vegetarian", ["Oeuf, dur", "dairyEggs"]), true);
  assertEquals(allows("vegetarian", ["Comté", "dairyEggs"]), true);
  assertEquals(allows("vegetarian", ["Lentille verte, bouillie/cuite à l'eau", "grocery"]), true);
});

Deno.test("végan : ni produit animal, ni miel, ni composition inconnue", () => {
  assertEquals(allows("vegan", ["Oeuf, dur", "dairyEggs"]), false);
  assertEquals(allows("vegan", ["Lait demi-écrémé, UHT", "dairyEggs"]), false);
  assertEquals(allows("vegan", ["Beurre à 82% MG, doux", "dairyEggs"]), false);
  assertEquals(allows("vegan", ["Miel", "grocery"]), false);
  assertEquals(allows("vegan", ["Thon, cru", "meatFish"]), false);
  assertEquals(allows("vegan", ["Pain de mie, courant", "bakery"]), false);
  assertEquals(allows("vegan", ["Chocolat noir à 70% cacao minimum", "grocery"]), false);
  assertEquals(allows("vegan", ["Tofu nature, préemballé", "grocery"]), true);
  assertEquals(allows("vegan", ["Lait de coco ou Crème de coco", "grocery"]), true);
  assertEquals(allows("vegan", ["Pois chiche, bouilli/cuit à l'eau", "grocery"]), true);
});

Deno.test("pescétarien : poisson et fruits de mer autorisés, viande interdite", () => {
  assertEquals(allows("pescatarian", ["Saumon, cru, élevage", "meatFish"]), true);
  assertEquals(allows("pescatarian", ["Crevette, cuite", "meatFish"]), true);
  assertEquals(allows("pescatarian", ["Boeuf, filet, cru", "meatFish"]), false);
  assertEquals(
    allows("pescatarian", ["Jambon de dinde ou Blanc de dinde en tranche", "meatFish"]),
    false,
  );
  assertEquals(allows("pescatarian", ["Bouillon de boeuf, déshydraté", "condiments"]), false);
});

Deno.test("omnivore : tout est autorisé côté régime", () => {
  assertEquals(allows("omnivore", ["Boeuf, filet, cru", "meatFish"]), true);
});

// --- Aliments refusés et texte libre ------------------------------------------------------

Deno.test("aliment refusé : casse, accents et pluriel ignorés", () => {
  assertEquals(matchesRefused("Brocoli, bouilli/cuit à l'eau", "brocolis"), true);
  assertEquals(matchesRefused("Épinard, bouilli/cuit à l'eau", "EPINARDS"), true);
  assertEquals(matchesRefused("Champignon de Paris", "champignon de paris"), true);
  assertEquals(matchesRefused("Tomate, crue", "brocoli"), false);
  assertEquals(matchesRefused("Tomate, crue", "   "), false);
});

Deno.test("texte libre : mots d'aliments retenus, mots vides ignorés", () => {
  assertEquals(freeTextFoodWords("Allergie aux kiwis et aux fraises"), ["kiwi", "fraise"]);
  assertEquals(freeTextFoodWords(""), []);
});

Deno.test("texte libre : les allergènes nommés sont reconnus", () => {
  assertEquals([...detectAllergens("intolérance au lactose")], ["milk"]);
  assertEquals(detectAllergens("allergie aux fruits à coque").has("nuts"), true);
  assertEquals([...detectAllergens("maladie coeliaque")], ["gluten"]);
  assertEquals([...detectAllergens("pas de gluten")], ["gluten"]);
});

Deno.test("motifs d'exclusion : aucun texte saisi n'est recopié", () => {
  const rules: ExclusionRules = {
    diet: "omnivore",
    allergens: new Set(),
    refused: ["mon-secret-tomate"],
  };
  const reasons = exclusionReasons({ name: "mon-secret-tomate", aisle: "fruitsVegetables" }, rules);
  assertEquals(reasons, ["aliment refusé"]);
});

// Relecture JAF-19 : faux négatif sur le catalogue réel (Ciqual 22502).
Deno.test("« Oeuf, brouillé, avec matière grasse » : composition inconnue, exclu si lait coché", () => {
  const food = { name: "Oeuf, brouillé, avec matière grasse", aisle: "dairyEggs" };
  const c = classifyFood(food);
  assertEquals(c.allergens.has("eggs"), true);
  assertEquals(c.allergensUnknown, true);
  const rules: ExclusionRules = { diet: "omnivore", allergens: new Set(["milk"]), refused: [] };
  assertEquals(exclusionReasons(food, rules).length > 0, true);
  assertEquals(dietAllows("vegan", c), false);
});

Deno.test("matière grasse non précisée : composition inconnue (y compris au pluriel)", () => {
  for (
    const name of [
      "Légumes cuisinés avec matière grasse",
      "Riz cuit, avec matières grasses",
    ]
  ) {
    assertEquals(classifyFood({ name, aisle: "grocery" }).allergensUnknown, true, name);
  }
});

Deno.test("mots-clés ajoutés : omelette, pralin, pétoncle, seiches, pâtisserie", () => {
  const cases: [string, string, Allergen][] = [
    ["Omelette nature", "dairyEggs", "eggs"],
    ["Pralin", "grocery", "nuts"],
    ["Pétoncle, noix, crue", "meatFish", "molluscs"],
    ["Seiches, crues", "meatFish", "molluscs"],
    ["Pâtisserie orientale", "grocery", "gluten"],
  ];
  for (const [name, aisle, allergen] of cases) {
    assertEquals(classifyFood({ name, aisle }).allergens.has(allergen), true, name);
  }
  const c = classifyFood({ name: "Pâtisserie orientale", aisle: "grocery" });
  assertEquals(c.allergensUnknown, true);
  assertEquals(c.mayContainAnimal, true);
});

Deno.test("poisson non listé hors rayon viandes/poissons : jamais jugé sans allergène ni végétarien", () => {
  const cases: Case[] = [
    ["Filet, pané, surgelé", "frozen"],
    ["Darne, surgelée, crue", "frozen"],
    ["Terrine de la mer", "grocery"],
    ["Pavé, fumé", "grocery"],
  ];
  for (const [name, aisle] of cases) {
    const c = classifyFood({ name, aisle });
    assertEquals(c.allergensUnknown, true, name);
    assertEquals(dietAllows("vegetarian", c), false, name);
    assertEquals(dietAllows("pescatarian", c), false, name);
  }
  for (const name of ["Anguille, fumée", "Hoki, filet, surgelé", "Julienne, en conserve"]) {
    const c = classifyFood({ name, aisle: "grocery" });
    assertEquals(c.allergens.has("fish"), true, name);
    assertEquals(dietAllows("vegetarian", c), false, name);
  }
});
