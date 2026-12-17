// Classification des aliments de la table `foods` (Ciqual) : allergènes et catégories de régime,
// calculés EN CODE à partir du nom normalisé (casse, accents, ligatures) et du rayon.
//
// Sécurité santé : allergies = règle absolue. Principe : en cas de doute, l'aliment est exclu.
// - Un mot-clé d'allergène trouvé → allergène présent (les faux positifs sont acceptés : mieux
//   vaut écarter une tomate que laisser passer un fromage).
// - Aliment composé ou transformé (biscuit, sauce, plat préparé, pâte à tarte, charcuterie,
//   chocolat, pain, mélange d'épices…) ou rayon sans mot-clé reconnu → « allergènes inconnus » :
//   exclu dès qu'au moins un allergène est coché.
// - Aliment susceptible de contenir de la viande ou du poisson sans que le nom le dise → exclu
//   des régimes végétarien, végan et pescétarien.
// Les mêmes fonctions servent à filtrer le catalogue envoyé à l'IA ET à revérifier chaque
// ingrédient de sa réponse (double barrière).

import { Allergen, ALLERGENS, Diet, foldText } from "../nutrition/food-preferences.ts";

export const AISLES = [
  "fruitsVegetables",
  "meatFish",
  "dairyEggs",
  "bakery",
  "grocery",
  "frozen",
  "drinks",
  "condiments",
] as const;
export type Aisle = typeof AISLES[number];

/**
 * Mot-clé : un ou plusieurs mots. Chaque mot correspond au DÉBUT d'un mot du nom (« oeuf » trouve
 * « oeufs »), sauf s'il commence par « = » : mot exact (« =lait » ne trouve pas « laitue »).
 */
type Keyword = string;

/** Mots-clés par allergène (règlement UE n° 1169/2011, annexe II). */
export const ALLERGEN_KEYWORDS: Readonly<Record<Allergen, readonly Keyword[]>> = {
  gluten: [
    "=ble",
    "=bles",
    "froment",
    "farine",
    "semoule",
    "couscous",
    "boulgour",
    "bulgur",
    "pain",
    "=pate",
    "=pates",
    "seigle",
    "orge",
    "epeautre",
    "kamut",
    "avoine",
    "triticale",
    "seitan",
    "gluten",
    "coeliaque",
    "biscotte",
    "biscuit",
    "chapelure",
    "panure",
    "pane",
    "bagel",
    "brioche",
    "croissant",
    "viennoiserie",
    "tortilla",
    "wrap",
    "cracker",
    "gateau",
    "patisserie",
    "crepe",
    "gaufre",
    "pizza",
    "muesli",
    "granola",
    "cereale",
    "nouille",
    "vermicelle",
    "lasagne",
    "ravioli",
    "gnocchi",
    "spaghetti",
    "tagliatelle",
    "macaroni",
    "quiche",
    "tarte",
    "tourte",
    "pita",
    "naan",
    "chapati",
    "blinis",
    "malt",
    "biere",
    "sauce soja",
    "tamari",
  ],
  crustaceans: [
    "crevette",
    "gambas",
    "crabe",
    "homard",
    "langoust",
    "ecrevisse",
    "tourteau",
    "surimi",
    "krill",
    "scampi",
    "fruits de mer",
    "fruit de mer",
  ],
  eggs: [
    "oeuf",
    "omelette",
    "mayonnaise",
    "meringue",
    "brioche",
    "crepe",
    "gaufre",
    "quiche",
    "flan",
    "nouille",
    "pates fraiches",
    "tagliatelle",
    "lasagne",
    "ovo",
  ],
  fish: [
    "poisson",
    "saumon",
    "thon",
    "cabillaud",
    "morue",
    "=lieu",
    "colin",
    "merlu",
    "sardine",
    "maquereau",
    "=sole",
    "=soles",
    "dorade",
    "daurade",
    "truite",
    "=bar",
    "loup",
    "hareng",
    "anchois",
    "eglefin",
    "haddock",
    "fletan",
    "=raie",
    "rouget",
    "merlan",
    "limande",
    "tilapia",
    "panga",
    "perche",
    "brochet",
    "carpe",
    "espadon",
    "=lotte",
    "turbot",
    "sprat",
    "anguille",
    "hoki",
    "julienne",
    "lingue",
    "grenadier",
    "sebaste",
    "saint pierre",
    "st pierre",
    "mulet",
    "congre",
    "roussette",
    "requin",
    "esturgeon",
    "caviar",
    "bonite",
    "alose",
    "sandre",
    "silure",
    "poutassou",
    "surimi",
    "nuoc",
    "worcestershire",
    "tarama",
    "oeufs de lump",
  ],
  peanuts: ["arachide", "cacahuete", "cacahouete", "peanut"],
  soy: ["soja", "soya", "tofu", "tempeh", "miso", "edamame", "tamari", "lecithine"],
  milk: [
    "=lait",
    "=laits",
    "laitier",
    "laitiere",
    "lactose",
    "lactique",
    "lactoserum",
    "caseine",
    "fromage",
    "beurre",
    "creme",
    "yaourt",
    "yogourt",
    "yoghourt",
    "yogurt",
    "mozzarella",
    "camembert",
    "=brie",
    "reblochon",
    "feta",
    "comte",
    "emmental",
    "emmenthal",
    "parmesan",
    "roquefort",
    "cheddar",
    "gouda",
    "=tomme",
    "=tome",
    "chevre",
    "brebis",
    "bufflonne",
    "crottin",
    "ricotta",
    "mascarpone",
    "skyr",
    "kefir",
    "petit suisse",
    "babeurre",
    "mimolette",
    "raclette",
    "gruyere",
    "beaufort",
    "=cantal",
    "munster",
    "maroilles",
    "coulommiers",
    "burrata",
    "halloumi",
    "chantilly",
    "bechamel",
    "ghee",
    "faisselle",
    "cottage",
    "glace",
    "lacte",
  ],
  nuts: [
    "amande",
    "noisette",
    "=noix",
    "cajou",
    "pecan",
    "pistache",
    "macadamia",
    "pralin",
    "nougat",
    "frangipane",
    "massepain",
    "gianduja",
    "fruits a coque",
    "fruit a coque",
  ],
  celery: ["celeri"],
  mustard: ["moutarde"],
  sesame: ["sesame", "tahin", "halva", "gomasio", "houmous", "hummus"],
  sulphites: [
    "sulfite",
    "sulphite",
    "=vin",
    "=vins",
    "vinaigre",
    "vinaigrette",
    "=sec",
    "=secs",
    "=seche",
    "=seches",
    "pruneau",
    "cornichon",
    "moutarde",
    "crevette",
    "biere",
    "cidre",
    "confit",
  ],
  lupin: ["lupin"],
  molluscs: [
    "calmar",
    "calamar",
    "encornet",
    "seiche",
    "petoncle",
    "poulpe",
    "pieuvre",
    "moule",
    "huitre",
    "coquille",
    "saint jacques",
    "st jacques",
    "escargot",
    "palourde",
    "=coque",
    "=coques",
    "bulot",
    "bigorneau",
    "praire",
    "couteau",
    "ormeau",
    "clam",
    "fruits de mer",
    "fruit de mer",
  ],
};

/** Aliments composés ou transformés : composition (donc allergènes) inconnue. */
export const UNCERTAIN_KEYWORDS: readonly Keyword[] = [
  "biscuit",
  "biscotte",
  "gateau",
  "patisserie",
  "sauce",
  "plat cuisine",
  "plat prepare",
  "plats cuisines",
  "plats prepares",
  "cuisine",
  "pizza",
  "viennoiserie",
  "brioche",
  "croissant",
  "chocolat",
  "cacao",
  "confiserie",
  "bonbon",
  "nougat",
  "=pate",
  "muesli",
  "granola",
  "cereale",
  "bouillon",
  "=fond",
  "soupe",
  "potage",
  "veloute",
  "ketchup",
  "mayonnaise",
  "vinaigrette",
  "pesto",
  "tapenade",
  "houmous",
  "hummus",
  "quiche",
  "tarte",
  "tourte",
  "croque",
  "sandwich",
  "burger",
  "nugget",
  "pane",
  "panure",
  "chapelure",
  "aliment moyen",
  "melange",
  "pain",
  "tortilla",
  "bagel",
  "frite",
  "curry",
  "huile vegetale",
  // Matière grasse non précisée : souvent du beurre (lait), parfois une huile quelconque.
  "matiere grasse",
  "jambon",
  "saucisse",
  "saucisson",
  "chipolata",
  "merguez",
  "chorizo",
  "rillette",
  "knack",
  "salami",
  "lardon",
  "cornichon",
  "fromage fondu",
  "preparation",
  "assaisonne",
  "garni",
  "farci",
  "aromatise",
  "levure",
  "spread",
  "tartiner",
];

/** Peut contenir de la viande ou du poisson sans que le nom le dise : exclu hors régime omnivore. */
export const MAY_CONTAIN_ANIMAL_KEYWORDS: readonly Keyword[] = [
  "bouillon",
  "=fond",
  "sauce",
  "plat cuisine",
  "plat prepare",
  "plats cuisines",
  "plats prepares",
  "cuisine",
  "pizza",
  "=pate",
  "biscuit",
  "gateau",
  "patisserie",
  "viennoiserie",
  "brioche",
  "croissant",
  "quiche",
  "tarte",
  "tourte",
  "soupe",
  "potage",
  "veloute",
  "bonbon",
  "confiserie",
  "gelatine",
  "guimauve",
  "nugget",
  "burger",
  "sandwich",
  "croque",
  "lasagne",
  "ravioli",
  "worcestershire",
  "nuoc",
  "cesar",
  "aliment moyen",
  "preparation",
  "farci",
  "garni",
];

export const MEAT_KEYWORDS: readonly Keyword[] = [
  "boeuf",
  "=veau",
  "porc",
  "jambon",
  "lard",
  "bacon",
  "saucisse",
  "saucisson",
  "chipolata",
  "merguez",
  "chorizo",
  "agneau",
  "mouton",
  "lapin",
  "poulet",
  "dinde",
  "canard",
  "=oie",
  "pintade",
  "caille",
  "cheval",
  "=foie",
  "steak",
  "viande",
  "gelatine",
  "magret",
  "escalope",
  "rillette",
  "andouille",
  "boudin",
  "cerf",
  "sanglier",
  "chevreuil",
  "gibier",
  "poularde",
  "chapon",
  "coquelet",
  "rognon",
  "abats",
  "tripe",
  "salami",
  "coppa",
  "pancetta",
  "bresaola",
  "cordon bleu",
  "knack",
  "francfort",
  "kebab",
  "volaille",
];

/**
 * Indices d'un produit de la mer (préparation ou découpe) quel que soit le rayon : sans espèce de
 * viande ou de poisson reconnue, l'aliment peut être un poisson non listé (« Filet, pané,
 * surgelé ») → allergènes inconnus et exclu hors régime omnivore.
 */
export const SEAFOOD_HINT_KEYWORDS: readonly Keyword[] = [
  "filet",
  "darne",
  "=pave",
  "=paves",
  "fume",
  "pane",
  "terrine",
  "brandade",
  "beignet",
  "croquette",
  "rillette",
  "oeufs de",
  "=chair",
  "conserve",
];

/** Rayons dont TOUT aliment est considéré comme de composition inconnue. */
const UNCERTAIN_AISLES: ReadonlySet<Aisle> = new Set(["bakery"]);

/** Condiments à un seul ingrédient ; tout autre condiment est de composition inconnue. */
const SIMPLE_CONDIMENTS: readonly Keyword[] = [
  "sel",
  "poivre",
  "cannelle",
  "cumin",
  "paprika",
  "thym",
  "laurier",
  "romarin",
  "origan",
  "basilic",
  "persil",
  "ciboule",
  "ciboulette",
  "menthe",
  "coriandre",
  "curcuma",
  "gingembre",
  "muscade",
  "herbes de provence",
  "vinaigre",
  "=ail",
  "echalote",
];

export interface FoodClassification {
  /** Allergènes reconnus par mot-clé. */
  readonly allergens: ReadonlySet<Allergen>;
  /** Composition inconnue : peut contenir n'importe quel allergène. */
  readonly allergensUnknown: boolean;
  readonly meat: boolean;
  /** Poisson, crustacé ou mollusque. */
  readonly seafood: boolean;
  readonly eggs: boolean;
  readonly dairy: boolean;
  readonly honey: boolean;
  /** Peut contenir de la viande ou du poisson sans que le nom le dise. */
  readonly mayContainAnimal: boolean;
}

export interface ClassifiableFood {
  readonly name: string;
  readonly aisle: string;
}

/** Mots du texte normalisé (lettres et chiffres). */
export function tokenize(text: string): string[] {
  return foldText(text).split(/[^a-z0-9]+/).filter((t) => t.length > 0);
}

function keywordTokens(keyword: Keyword): { word: string; exact: boolean }[] {
  return keyword.split(" ").filter((w) => w.length > 0).map((w) =>
    w.startsWith("=") ? { word: w.slice(1), exact: true } : { word: w, exact: false }
  );
}

/** Vrai si l'un des mots-clés apparaît dans la suite de mots. */
export function matchesAny(tokens: readonly string[], keywords: readonly Keyword[]): boolean {
  return keywords.some((k) => matchesKeyword(tokens, k));
}

function matchesKeyword(tokens: readonly string[], keyword: Keyword): boolean {
  const parts = keywordTokens(keyword);
  if (parts.length === 0) return false;
  for (let i = 0; i + parts.length <= tokens.length; i++) {
    const ok = parts.every(({ word, exact }, j) =>
      exact ? tokens[i + j] === word : tokens[i + j].startsWith(word)
    );
    if (ok) return true;
  }
  return false;
}

/** Allergènes reconnus dans un texte (nom d'aliment, ou texte libre d'intolérances). */
export function detectAllergens(text: string): Set<Allergen> {
  const tokens = tokenize(text);
  return new Set(ALLERGENS.filter((a) => matchesAny(tokens, ALLERGEN_KEYWORDS[a])));
}

export function classifyFood(food: ClassifiableFood): FoodClassification {
  const tokens = tokenize(food.name);
  const allergens = detectAllergens(food.name);
  const aisle = food.aisle as Aisle;
  const known = (AISLES as readonly string[]).includes(aisle);

  const meat = matchesAny(tokens, MEAT_KEYWORDS);
  const seafood = allergens.has("fish") || allergens.has("crustaceans") ||
    allergens.has("molluscs");
  const eggs = allergens.has("eggs");
  // Lait ou crème de coco : pas un produit laitier pour le régime végan (l'allergène « lait »
  // reste marqué par prudence).
  const dairy = allergens.has("milk") &&
    detectAllergens(foldText(food.name).replace(/\b(lait|creme) de coco\b/g, " ")).has("milk");
  const honey = matchesAny(tokens, ["miel"]);

  let allergensUnknown = !known || UNCERTAIN_AISLES.has(aisle) ||
    matchesAny(tokens, UNCERTAIN_KEYWORDS);
  let mayContainAnimal = !known || matchesAny(tokens, MAY_CONTAIN_ANIMAL_KEYWORDS);

  // Rayon viandes et poissons sans espèce reconnue : peut être un poisson ou un crustacé non
  // listé → allergènes inconnus, et considéré comme de la viande pour les régimes.
  if (aisle === "meatFish" && !meat && !seafood) {
    allergensUnknown = true;
    mayContainAnimal = true;
  }
  // Ailleurs (épicerie, surgelés…) : un indice de produit de la mer sans espèce reconnue suffit.
  if (!meat && !seafood && matchesAny(tokens, SEAFOOD_HINT_KEYWORDS)) {
    allergensUnknown = true;
    mayContainAnimal = true;
  }
  // Rayon produits laitiers et œufs sans lait ni œuf reconnu : composition inconnue.
  if (aisle === "dairyEggs" && !dairy && !eggs) {
    allergensUnknown = true;
    mayContainAnimal = true;
  }
  // Condiments : seuls les condiments à un seul ingrédient sont « connus ».
  if (aisle === "condiments" && !matchesAny(tokens, SIMPLE_CONDIMENTS)) {
    allergensUnknown = true;
  }
  if (aisle === "condiments" && matchesAny(tokens, ["bouillon", "sauce"])) {
    mayContainAnimal = true;
  }

  return { allergens, allergensUnknown, meat, seafood, eggs, dairy, honey, mayContainAnimal };
}

/** Le régime autorise-t-il cet aliment ? En cas de doute, non (sauf omnivore). */
export function dietAllows(diet: Diet, c: FoodClassification): boolean {
  switch (diet) {
    case "omnivore":
      return true;
    case "pescatarian":
      return !c.meat && !c.mayContainAnimal;
    case "vegetarian":
      return !c.meat && !c.seafood && !c.mayContainAnimal;
    case "vegan":
      return !c.meat && !c.seafood && !c.mayContainAnimal && !c.eggs && !c.dairy && !c.honey &&
        !c.allergensUnknown;
  }
}

/** Mots vides ignorés quand un texte libre d'intolérances est lu comme une liste d'aliments. */
const FREE_TEXT_STOPWORDS = new Set([
  "allergie",
  "allergies",
  "allergique",
  "allergiques",
  "intolerance",
  "intolerances",
  "intolerant",
  "intolerante",
  "sensible",
  "sensibilite",
  "aussi",
  "avec",
  "sans",
  "pour",
  "dans",
  "plus",
  "moins",
  "tres",
  "peu",
  "bien",
  "mais",
  "donc",
  "comme",
  "tout",
  "tous",
  "toute",
  "toutes",
  "leger",
  "legere",
  "grave",
  "severe",
  "forte",
  "fort",
  "jamais",
  "aucun",
  "aucune",
  "cela",
  "cette",
  "ceux",
  "elles",
  "leur",
  "leurs",
  "nous",
  "vous",
  "suis",
  "etre",
  "avoir",
  "supporte",
  "supporter",
  "digere",
  "digerer",
  "evite",
  "eviter",
  "mange",
  "manger",
  "merci",
  "produit",
  "produits",
  "aliment",
  "aliments",
  "frais",
  "fraiche",
  "fraiches",
  "cuit",
  "cuite",
  "cuits",
  "cuites",
  "crue",
  "crus",
  "crues",
  "nature",
  "entier",
  "entiere",
]);

/**
 * Mots d'un texte libre d'intolérances (« kiwi, fraises ») lus comme des aliments à écarter.
 * Le texte reste une DONNÉE : il ne peut qu'ajouter des exclusions, jamais en retirer.
 */
export function freeTextFoodWords(text: string): string[] {
  const words = tokenize(text).filter((t) =>
    t.length >= 4 && !/^[0-9]+$/.test(t) && !FREE_TEXT_STOPWORDS.has(t)
  );
  return [...new Set(words.map(singular))];
}

/** Forme simple au singulier (« fraises » → « fraise », « choux » → « chou »). */
function singular(word: string): string {
  if (word.length > 4 && (word.endsWith("s") || word.endsWith("x"))) return word.slice(0, -1);
  return word;
}

/** Vrai si le nom de l'aliment contient l'aliment refusé (casse, accents, pluriel ignorés). */
export function matchesRefused(foodName: string, refused: string): boolean {
  const name = foldText(foodName);
  const r = foldText(refused);
  if (r.length === 0) return false;
  if (name.includes(r)) return true;
  const rTokens = tokenize(refused).map(singular);
  if (rTokens.length === 0) return false;
  return matchesKeyword(tokenize(foodName), rTokens.join(" "));
}

export interface ExclusionRules {
  readonly diet: Diet;
  /** Allergènes cochés + allergènes reconnus dans le texte libre. */
  readonly allergens: ReadonlySet<Allergen>;
  /** Aliments refusés + mots du texte libre d'intolérances. */
  readonly refused: readonly string[];
}

/** Motifs d'exclusion d'un aliment (liste vide = autorisé). Aucun texte saisi n'est recopié. */
export function exclusionReasons(food: ClassifiableFood, rules: ExclusionRules): string[] {
  const c = classifyFood(food);
  const reasons: string[] = [];
  const hits = [...rules.allergens].filter((a) => c.allergens.has(a));
  if (hits.length > 0) reasons.push(`allergène exclu (${hits.join(", ")})`);
  if (rules.allergens.size > 0 && c.allergensUnknown) {
    reasons.push("composition inconnue alors qu'un allergène est exclu");
  }
  if (!dietAllows(rules.diet, c)) reasons.push(`incompatible avec le régime ${rules.diet}`);
  if (rules.refused.some((r) => matchesRefused(food.name, r))) reasons.push("aliment refusé");
  return reasons;
}
