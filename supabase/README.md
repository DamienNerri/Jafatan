# Supabase (backend Jafatan)

- `config.jsonc` : configuration de la stack locale (générée par `supabase init`, CLI 3.6.0). Aucun secret : les valeurs sensibles passent par `env(...)`.
- `migrations/` : schéma SQL versionné. Première migration : tables `profiles` et `weigh_ins`, RLS activée (chacun ne voit que ses lignes, `anon` n'a aucun accès). Puis table `foods` (voir « Données Ciqual »), puis recettes et plans de repas (voir ci-dessous).
- `tests/database/` : tests pgTAP, lancés par `supabase test db`.

## Données Ciqual (table `foods`, JAF-9)

- Table `foods` : un aliment par ligne (`id` = `alim_code` Ciqual), rayon de magasin (`aisle`, rawValue de `StoreAisle`), kcal, protéines, glucides et lipides pour 100 g, poids d'une pièce (`unit_weight_g`) et densité (`density_g_per_ml`) facultatifs.
- Accès : lecture seule pour les utilisateurs connectés (RLS), aucun accès pour `anon`, aucune écriture via l'API.
- Source : table de composition nutritionnelle **Ciqual 2020** de l'ANSES (version 2020, fichier XML du 2020-07-07), publiée sur data.gouv.fr (jeu « Table de composition nutritionnelle des aliments Ciqual 2020 »), **licence ouverte Etalab 2.0** : redistribution autorisée avec mention de la source (ANSES, table Ciqual).
- Règles d'import : valeurs **lues dans le fichier officiel**, jamais saisies à la main ni générées par une IA ; « traces » ou « < x » → 0 ; valeur absente ou « - », ou valeur hors des bornes des contraintes de la table (ex. une huile à plus de 900 kcal pour 100 g) → aliment écarté (listé en tête de la migration) ; constituants retenus : énergie en kcal (Règlement UE 1169/2011, code 328), protéines N × facteur de Jones (25000), glucides (31000), lipides (40000), chacun contrôlé par son code **et** son libellé.
- Poids unitaires et densités ne sont pas des données Ciqual : chaque valeur ajoutée doit être listée ici avec sa source. **Aucune n'est renseignée pour l'instant** (colonnes `unit_weight_g` et `density_g_per_ml` vides) : on en ajoutera seulement avec une source citée.
- Les calculs (conversion d'unités, valeurs d'une recette et d'une portion) sont faits dans `JafatanCore` (`RecipeNutritionCalculator`), jamais par l'IA.

### Import automatique (`scripts/ciqual/`, JAF-41)

L'environnement des agents n'a pas accès à data.gouv.fr ni à ciqual.anses.fr ; les runners GitHub Actions, si. Tout le téléchargement se fait donc dans la CI (`.github/workflows/ciqual-import.yml`), avec `scripts/ciqual/ciqual.py` (Python 3 standard, sans dépendance) :

| Fichier | Rôle |
| --- | --- |
| `ciqual.py` | `discover` : cherche le jeu Ciqual de l'ANSES via l'API data.gouv.fr, télécharge la ressource XML, écrit `source.json` et `catalog.tsv`. `generate` : télécharge, **vérifie le SHA-256**, extrait la sélection et écrit la migration. |
| `source.json` | Écrit par la CI : jeu de données, version, date, adresse officielle, adresse de téléchargement, SHA-256 et taille du fichier. |
| `catalog.tsv` | Écrit par la CI : tous les aliments du fichier (code, nom, groupe, valeurs complètes ou non), pour choisir sans deviner. |
| `selection.csv` | Écrit à la main : `alim_code,aisle,unit_weight_g,density_g_per_ml` (150 à 300 aliments courants, rayon = rawValue de `StoreAisle`). |
| `test_ciqual.py`, `fixtures/` | Tests hors ligne sur une petite fixture **fictive** (valeurs inventées, pas des données Ciqual). |
| `../migrations/20261217000000_foods_ciqual_data.sql` | **Généré, jamais édité à la main** : un `insert … on conflict (id) do nothing` (idempotent, non destructif). |

- **Adresse du fichier** : l'adresse officielle de la ressource (`ciqual.anses.fr/…/XML_2020_07_07.zip`) et le lien stable data.gouv.fr répondent 404 depuis la refonte du site Ciqual. Le script les essaie d'abord, puis se replie sur la **copie brute (`id_`) du même fichier officiel archivée par Internet Archive** (`web.archive.org/web/20200703id_/<adresse officielle>`). `source.json` indique l'adresse réellement utilisée (`url`, `via`) à côté de l'adresse officielle (`official_url`).
- **Empreinte** : confiance au premier téléchargement. Le SHA-256 calculé lors de la découverte est figé dans `source.json` puis vérifié à chaque génération : si le fichier change, l'import s'arrête.
- **Workflow** : un push sur une branche `jaf-*-ciqual*` qui touche `scripts/ciqual/` lance les tests, puis `discover` (si `source.json` est absent) ou `generate`, et committe les fichiers générés sur la branche avec `GITHUB_TOKEN` (`contents: write` sur ce seul job, jamais sur `main` ni sur une pull request). Sur une pull request, la CI régénère la migration et échoue si elle diffère de celle du dépôt.
- Changer la sélection : modifier `selection.csv` sur une branche `jaf-<n>-…ciqual…`, pousser, attendre le commit du bot, puis `git pull`.

Tests du script :

```sh
python3 -m unittest discover -s supabase/scripts/ciqual -p 'test_*.py'
```

## Recettes, plans de repas et favoris (JAF-10)

- `recipes` (auteur, titre, portions, durée, `steps` = tableau JSON `{ "text", "timer_seconds" facultatif }`) et `recipe_ingredients` (aliment de `foods`, quantité, unité = rawValue de `IngredientUnit`).
- `meal_plans` (1 à 14 jours) et `meals` (date, type `breakfast`/`lunch`/`dinner`/`snack`, recette, portions, statut `planned`/`eaten`/`replaced`).
- `meal_logs` : ce qui a vraiment été mangé (recette ou aliment), avec kcal et macros **calculées par JafatanCore**, jamais en SQL ni par l'IA.
- `favorite_recipes` : recettes favorites.
- RLS : chacun ne voit et ne modifie que ses recettes, plans, repas, journal et favoris ; une recette n'est visible que par son auteur (partage prévu à l'étape 7) ; impossible de rattacher un repas, un ingrédient, une entrée du journal ou un favori aux données d'un autre ; `anon` n'a aucun accès.
- Une recette utilisée par un repas ou par le journal ne peut pas être supprimée (clé étrangère contrôlée en fin de transaction, pour que la suppression du compte passe en cascade).

## Listes de courses (JAF-27)

- `shopping_lists` : date des courses, jours couverts (1 à 14), `items` = tableau JSON (300 au plus) `{ id, food_id, name, quantity, unit, aisle, checked, manual }`, `updated_at` (heure de la modification sur l'iPhone : le dernier écrit gagne).
- Quantités **calculées par JafatanCore** (`ShoppingListCalculator`), jamais en SQL ni par l'IA. L'identifiant (uuid) est créé sur l'iPhone pour enregistrer hors ligne.
- RLS : chacun ne voit et ne modifie que ses listes ; `id` et `user_id` non modifiables ; `anon` n'a aucun accès ; suppression du compte → cascade. Tests : `supabase/tests/database/rls_shopping_lists.test.sql`.

## Groupes d'amis et partage (JAF-29)

- Tables `groups`, `group_members` (pseudo choisi, 2 à 30 caractères, jamais un e-mail), `group_invites` (code de 8 caractères sans 0, O, 1 ni I, 5 usages, 7 jours) et `sharing_settings` (deux réglages, `false` par défaut : tendance du poids, nombre de séances de la semaine ; jamais le poids exact).
- Écritures **uniquement** par fonctions `SECURITY DEFINER` (`search_path` vide, tout filtré par `auth.uid()`) : `create_group`, `create_group_invite`, `join_group`, `leave_group`. Code inconnu, expiré ou épuisé : même erreur `22023` « Code invalide ou expiré ». Rejoindre deux fois ne consomme pas d'usage. Un groupe sans membre est supprimé.
- Lecture : la RLS ne montre que les groupes dont on est membre et ses propres lignes de membre ; la liste des membres passe par `group_members_of(id)` (identifiant, pseudo, réglages de partage ; aucune colonne de `auth.users`). Les pesées et séances restent privées (leur RLS ne change pas).
- `sharing_settings` : upsert de sa propre ligne sans `user_id` (`on_conflict=user_id`), mise à jour limitée aux deux réglages.

## En local (Docker requis)

```sh
supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,supavisor,realtime,postgres-meta,mailpit
supabase test db
supabase stop --no-backup
```

La CI (job `supabase`) fait exactement la même chose.

## Déploiement automatique (`.github/workflows/deploy-supabase.yml`)

- Déclenché à chaque push sur `main` qui touche `supabase/**` (ou le workflow lui-même), et à la demande via « Run workflow » (onglet Actions > Déploiement Supabase). **Jamais sur les pull requests.**
- Étapes : vérification des secrets, refus des migrations destructives, `supabase link`, `supabase db push --remote` (avec la CLI 3.x, sans `--remote` la commande vise la base locale), puis `supabase functions deploy --remote=<ref>` s'il existe au moins un dossier de fonction (les dossiers commençant par `_`, comme `_shared`, sont du code partagé et ne sont pas déployés).
- Garde anti-destructif (`scripts/check-destructive-migrations.sh`, testée à chaque PR par `scripts/test-check-destructive-migrations.sh` dans le job `supabase`) : le job échoue avant de toucher à la base si une instruction d'un fichier de `migrations/` est :
  - `DROP TABLE`, `DROP SCHEMA`, `DROP DATABASE`, `DROP VIEW`, `DROP MATERIALIZED VIEW`, `DROP FUNCTION` ou `TRUNCATE` ;
  - `ALTER TABLE … DROP …` (suppression de colonne, avec ou sans le mot `COLUMN`) ;
  - `DELETE FROM …` sans `WHERE` ;
  - `DROP POLICY "p"` sans `CREATE POLICY "p"` dans le même fichier (la RLS ne doit pas s'affaiblir en silence).

  Autorisé : `ALTER TABLE … DROP CONSTRAINT`, `… DROP DEFAULT`, `… DROP NOT NULL`, `DROP INDEX`, `DROP TRIGGER`, `DELETE FROM … WHERE …`, `on delete cascade`. Les commentaires (`--` et `/* */`) sont ignorés et une instruction peut tenir sur plusieurs lignes. Limite : le découpage se fait sur `;`, sans analyser les chaînes ni les corps de fonction `$$ … $$`.
- Un seul déploiement à la fois (les suivants attendent, aucun n'est annulé).

Secrets GitHub (Settings > Secrets and variables > Actions), **jamais dans le dépôt** :

| Secret | Rôle |
| --- | --- |
| `SUPABASE_ACCESS_TOKEN` | Jeton personnel Supabase, utilisé par la CLI (link, functions deploy) |
| `SUPABASE_PROJECT_REF` | Identifiant du projet Supabase cible |
| `SUPABASE_DB_PASSWORD` | Mot de passe de la base, utilisé par `db push` |

Si un secret manque, le job échoue avec un message qui donne son nom (jamais sa valeur). `MISTRAL_API_KEY` et `GEMINI_API_KEY` sont des secrets **Supabase** (pas GitHub) : ce workflow ne les crée ni ne les modifie.

## Fonctions IA (`functions/_shared/ai/`)

Interface unique côté serveur : `generateJSON(prompt, schema)` (fichier `index.ts`). Aucun autre code ne doit appeler un fournisseur d'IA directement.

- Fournisseur principal : **Mistral**. Secours **optionnel** : **Gemini**, activé seulement si sa clé est définie.
- Erreur réseau, 429 ou 5xx : une nouvelle tentative après 1 s, puis bascule vers Gemini s'il est configuré, sinon erreur claire (`AIUnavailableError`).
- Réponse validée contre le schéma JSON fourni ; si invalide, redemandée une fois, puis `AIInvalidJSONError`.
- Le prompt est refusé avant tout appel s'il contient une adresse e-mail ou un nom passé dans `forbidden` (`AIPersonalDataError`).
- Aucun calcul nutritionnel ici : l'IA propose, le code (JafatanCore) calcule.

Variables d'environnement (secrets Supabase, **jamais dans le dépôt**) :

| Variable | Obligatoire | Rôle |
| --- | --- | --- |
| `MISTRAL_API_KEY` | oui | Clé de l'API Mistral |
| `GEMINI_API_KEY` | non | Clé de l'API Gemini (secours) ; vide ou absente = pas de secours |

Tests (faux fournisseurs, aucun appel réseau, aucune clé nécessaire) :

```sh
cd supabase/functions
deno fmt --check && deno lint && deno test --no-prompt --allow-read=../migrations
```

La CI (job `deno`) fait exactement la même chose.

## Suppression du compte (`functions/delete-account/`)

Appelée par l'écran Réglages de l'app (`POST`, jeton de session dans `Authorization: Bearer …`).

- Supprime **uniquement** l'utilisateur du jeton (`auth.admin.deleteUser`) ; le corps de la requête n'est jamais lu. La cascade `on delete cascade` efface ses lignes (`profiles`, `weigh_ins`, recettes, plans, repas, journal, favoris).
- Sans jeton ou jeton invalide : 401. Autre méthode que POST : 405. Échec de suppression : 500 avec un message générique.
- `SUPABASE_URL` et `SUPABASE_SERVICE_ROLE_KEY` sont fournies d'office par Supabase aux fonctions : aucun secret à créer, la clé service role ne quitte jamais le serveur.
- Logique pure dans `handler.ts` (testée par `handler_test.ts`, sans réseau) ; `index.ts` branche le vrai client Supabase.

## Génération du plan de repas (`functions/generate-meal-plan/`, JAF-19)

Appelée par l'app (`POST`, jeton de session dans `Authorization: Bearer …`, corps `{ "start_date": "yyyy-MM-dd", "days": 7 }`, `days` de 1 à 14, 7 par défaut).

- **Aucune clé service role** : profil, aliments et enregistrement passent par le client Supabase créé avec le jeton de l'appelant (RLS). `SUPABASE_URL` et `SUPABASE_ANON_KEY` sont fournies d'office ; `MISTRAL_API_KEY` (et `GEMINI_API_KEY`) sont déjà des secrets Supabase.
- **Cibles calculées en code** (`_shared/nutrition/targets.ts`, portage exact de `NutritionCalculator` : mêmes planchers 1500/1200 kcal, mêmes vitesses, mêmes arrondis, mêmes tests), jamais reçues de l'app ni de l'IA.
- **Préférences revalidées** (`_shared/nutrition/food-preferences.ts`, mêmes clés et bornes que `FoodPreferences.swift`, tout ou rien) : absentes, `{}` ou illisibles → `422 food_preferences_missing`, **sans appel à l'IA**.
- **Catalogue filtré en code** (`_shared/foods/classify.ts`) : allergènes, régime et aliments refusés, calculés à partir du nom Ciqual normalisé et du rayon, par mots-clés. Prudence : un aliment composé ou transformé (pain, biscuit, sauce, pâte à tarte, charcuterie, chocolat, mélange d'épices…) ou un rayon sans espèce reconnue est de **composition inconnue** et exclu dès qu'un allergène est coché ; les faux positifs sont acceptés (ex. « pâtes sèches » marquées sulfites). Le texte libre « autres intolérances » ne peut qu'**ajouter** des exclusions (allergènes reconnus, aliments nommés). Une matière grasse non précisée (« avec matière grasse ») ou un indice de produit de la mer sans espèce reconnue (filet, pané, fumé…), quel que soit le rayon, rend aussi la composition inconnue. **Catalogue réel figé** : `catalog_test.ts` compare chaque aliment des migrations `insert into public.foods` à son classement vérifié dans `catalog_expected.ts` ; un aliment ajouté, renommé ou changé de rayon (par exemple après le workflow `ciqual-import`) fait échouer la CI tant que son classement n'a pas été vérifié puis recopié.
- **Prompt versionné** (`_shared/prompts/meal-plan.v1.ts`, `MEAL_PLAN_PROMPT_VERSION`) d'après la fiche « Agent Repas et recettes » : aucun nom, e-mail ni identifiant ; aliments refusés et autres intolérances dans un bloc délimité, encodé en JSON, annoncé comme des données et jamais comme des consignes. Toute modification du texte = nouvelle version.
- **Contrôle en code** (`_shared/meal-plan/check.ts`) : chaque `food_id` appartient au catalogue filtré, allergènes/régime/refus revérifiés sur chaque ingrédient, temps de cuisine, période, repas par jour (3 : petit-déjeuner, déjeuner, dîner ; 4-5 : + collations), totaux recalculés depuis `foods` (formule de `RecipeNutritionCalculator`), chaque jour à ± 10 % de la cible et jamais sous le plancher. Unité : grammes uniquement (pas encore de poids unitaires ni de densités).
- **En cas de refus** : une seule nouvelle demande listant les problèmes, puis ajustement des portions en code (`adjust.ts`, écart calorique uniquement, facteur borné à 0,75-1,25, portions au quart sans sortir de 0,75-1,25 × la portion d'origine), puis `422 plan_invalid`. Un allergène, un aliment inconnu ou refusé n'est jamais « ajusté ». IA indisponible : `503 ai_unavailable`.
- **Enregistrement** : `rpc("create_meal_plan")` (migration `20261218000000_create_meal_plan_fn.sql`), `SECURITY INVOKER`, une seule transaction (recettes, ingrédients, plan, repas), exécutable par `authenticated` uniquement. Réponse : `200 { "plan_id", "prompt_version" }`.
- Autres réponses : `401` (jeton absent ou invalide), `405`, `400` (corps invalide), `422 profile_missing` / `profile_invalid` / `catalog_too_small` / `personal_data` (e-mail saisi dans les préférences).

## Remplacement d'un repas (`functions/replace-meal/`, JAF-21)

Appelée par l'app quand l'utilisateur choisit « Propose-moi autre chose » sur un repas prévu (`POST`, jeton de session dans `Authorization: Bearer …`, corps `{ "meal_id": 123 }`).

- **Aucune clé service role** : repas, plan, profil, aliments et enregistrement passent par le client Supabase créé avec le jeton de l'appelant (RLS). Le repas d'un autre utilisateur est invisible : `404 meal_not_found`. Un repas déjà remplacé ou mangé : `409 meal_not_replaceable`.
- **Mêmes modules que generate-meal-plan** : `_shared/http.ts` (réponses, jeton), `_shared/meal-plan/context.ts` (profil, cibles et plancher calculés en code, préférences revalidées, catalogue filtré), `checkRecipe` de `_shared/meal-plan/check.ts`. Préférences absentes ou illisibles → `422 food_preferences_missing`, **sans appel à l'IA**.
- **Calories recalculées en code** depuis `foods` : repas remplacé et autres repas du jour (hors repas remplacés). Fenêtre du nouveau repas : **± 10 % du repas remplacé** et total du jour dans les bornes journalières (± 10 % de la cible, **jamais sous le plancher**) ; fenêtre vide → `422 replacement_invalid` sans appel à l'IA. Calcul impossible (unité autre que g, aliment manquant) → `422 meal_values_unknown`.
- **Prompt versionné** (`_shared/prompts/replace-meal.v1.ts`, `REPLACE_MEAL_PROMPT_VERSION`) : type de repas, fenêtre calorique, régime, allergènes, temps maximum, budget, catalogue filtré ; textes libres et titres des recettes déjà prévues dans le bloc de données délimité. Aucun nom, e-mail ni identifiant (ni de compte, ni de repas).
- **Contrôle en code** (`checkReplacement`) : allergènes, régime, aliments refusés, aliments du catalogue, durée, structure, portions mangées (0,25 à 4), calories, total du jour, titre différent de toutes les recettes du plan (casse, accents et espaces ignorés). Refus → une seule nouvelle demande listant les problèmes, puis `422 replacement_invalid`. IA indisponible : `503 ai_unavailable` ; e-mail saisi : `422 personal_data`.
- **Enregistrement** : `rpc("replace_meal")` (migration `20261219000000_replace_meal_fn.sql`), `SECURITY INVOKER`, une seule transaction : verrou sur le repas, nouvelle recette et ingrédients, ancien repas → `replaced`, nouveau repas `planned` (même plan, date et type). Exécutable par `authenticated` uniquement. Réponse : `200 { "meal_id", "prompt_version" }`.

## Recette favorite sur un repas (`functions/place-favorite/`, JAF-22)

Appelée par l'app quand l'utilisateur choisit « Mettre une recette favorite » sur un repas prévu (`POST`, jeton de session, corps `{ "meal_id": 123, "recipe_id": 456 }`). **Aucun appel à l'IA** : la recette existe déjà.

- **Aucune clé service role** : tout passe par le jeton de l'appelant (RLS). Repas invisible → `404 meal_not_found` ; repas pas prévu → `409 meal_not_replaceable` ; recette absente des `favorite_recipes` de l'appelant (ou d'un autre utilisateur) → `404 favorite_not_found`.
- **Préférences ACTUELLES revérifiées en code** (`checkRecipe`) : allergènes, régime, aliments refusés, temps de cuisine → `422 favorite_not_allowed`, rien d'enregistré.
- **Portions calculées en code** (`servingsForWindow` de `_shared/meal-plan/adjust.ts`, même règle que `FavoritePlacement` dans JafatanCore) : fenêtre `replacementWindow` (± 10 % du repas remplacé, total du jour dans les bornes journalières, **jamais sous le plancher**), milieu visé, arrondi au quart, bornes 0,25-4 portions arrondies vers l'intérieur de la fenêtre. Aucune portion possible → `422 favorite_does_not_fit`.
- **Enregistrement** : `rpc("place_favorite_meal")` (migration `20261220000000_place_favorite_fn.sql`), `SECURITY INVOKER`, une transaction : verrou sur le repas, recette favorite revérifiée, ancien repas → `replaced`, nouveau repas `planned` avec la recette **existante** (aucune copie). Réponse : `200 { "meal_id", "servings" }`.
- La liste des favoris, l'ajout et le retrait passent directement par la table `favorite_recipes` (RLS existante, aucune nouvelle table).

## Noter un repas et ajuster la journée (`rpc("log_meal")`, JAF-23)

Appelée directement par l'app (pas de fonction serveur, **aucun appel à l'IA**) quand l'utilisateur note un repas prévu : « Mangé comme prévu », « Autre chose » (aliment Ciqual + quantité, ou recette favorite + portions) ou « Sauté ».

- **Migration** `20261221000000_meal_logging.sql` : statut de repas `skipped` (repas sauté, compté zéro dans le jour, ignoré par `replace-meal` et `place-favorite` via `countsInDay` de `_shared/meal-plan/meals.ts`) ; colonne `meals.planned_servings` (portions d'origine d'un repas ajusté, base des ± 30 %).
- **Calculs en code** (JafatanCore) : valeurs de l'entrée (`MealLogEntry`) et nouvelles portions des repas **prévus du même jour** (`DayAdjustment` : facteur (cible − consommé) / kcal prévues, borné à ± 30 % des portions d'origine, relevé pour ne jamais passer sous le plancher, portions au quart dans 0,25-4). Jamais d'ajustement du lendemain.
- **`log_meal(p_meal_id, p_outcome, p_log, p_adjustments)`**, `SECURITY INVOKER`, une transaction : verrou sur le repas (RLS : `P0002` s'il est invisible, `55000` s'il n'est pas prévu), entrée `meal_logs` (sauf repas sauté), repas → `eaten` ou `skipped`, puis portions ajustées. Un ajustement d'un autre jour ou plan, ou hors de [0,25 ; 4] et de [70 % ; 130 %] des portions d'origine → `22023`, rien n'est enregistré. Exécutable par `authenticated` uniquement.
- **Recherche d'aliments** : lecture directe de `foods` (`name ilike`, 20 résultats), seul le texte cherché est envoyé.

## Génération du programme sportif (`functions/generate-workout-plan/`, JAF-28)

Appelée par l'app (`POST`, jeton de session dans `Authorization: Bearer …`, corps `{ "week_start": "yyyy-MM-dd" }`, un lundi).

- **Aucune clé service role** : profil (`goal`, `pace`, `sport_preferences` seulement), programmes existants et enregistrement passent par le client Supabase créé avec le jeton de l'appelant (RLS).
- **Préférences sport revalidées** (`_shared/sport/sport-preferences.ts`, mêmes clés et bornes que `SportPreferences.swift`, tout ou rien) : absentes, `{}` ou illisibles → `422 sport_preferences_missing`, **sans appel à l'IA**.
- **Semaine planifiée en code** (`_shared/workout-plan/check.ts`, `planWeek`) : les activités fixes sont placées à leur jour (`kind = fixed_activity`), **jamais demandées à l'IA** ; au moins un jour sans aucune séance. Séances générées = min(séances par semaine, jours libres − 1) ; si plafonné, `sessions_capped: true` (le repos prime). Activités fixes sur les 7 jours → `422 no_rest_day`. Programme déjà existant pour la semaine → `409 plan_exists` (avant l'IA, et à l'enregistrement via la contrainte unique).
- **Prompt versionné** (`_shared/prompts/workout-plan.v1.ts`, `WORKOUT_PLAN_PROMPT_VERSION`) d'après la fiche « Agent Programme sportif » : objectif, vitesse, niveau, matériel, nombre de séances, jours possibles, durée, plafonds de volume. Exercices détestés, douleurs et noms des activités fixes dans le bloc de données délimité ; les douleurs ne servent qu'à ménager des zones, jamais de conseil médical. Aucun nom, e-mail ni identifiant.
- **Contrôle en code** (`checkPlan`, constantes figées et testées dans `_shared/workout-plan/limits.ts`) : nombre exact de séances, une par jour, dates libres de la semaine, durée choisie ± 10 %, aucun exercice détesté (casse, accents ignorés ; un nom qui le contient est refusé), 1 à 8 exercices, 5 séries au plus par exercice, séries par séance ≤ 12 (débutant) / 18 (intermédiaire) / 24 (avancé), bornes des colonnes SQL, au moins un jour de repos. Garde-fou santé : ne jamais relever ces plafonds sans ticket validé par Damien.
- **En cas de refus** : une seule nouvelle demande listant les problèmes, puis `422 plan_invalid`. IA indisponible : `503 ai_unavailable` ; e-mail saisi : `422 personal_data`.
- **Enregistrement** : `rpc("create_workout_plan")` (migration `20261225000000_create_workout_plan_fn.sql`), `SECURITY INVOKER`, une seule transaction (programme, séances, exercices), exécutable par `authenticated` uniquement. Réponse : `200 { "plan_id", "prompt_version", "sessions_capped" }`.
- Hors périmètre : échauffement, retour au calme et phrase de motivation ne sont pas stockés (pas de colonne) ; ajustement selon les ressentis : JAF-32.

## Ajustement après un ressenti (`functions/adjust-workouts/`, JAF-32)

Appelée par l'app après l'enregistrement du ressenti d'une séance (`POST`, jeton de session, corps `{ "workout_id": <id> }` seul).

- **Aucune clé service role** : séance, séries, ressenti, séances du programme, journal et enregistrement passent par le jeton de l'appelant (RLS). Le **commentaire libre** du ressenti n'est jamais lu (colonne absente du select) ni envoyé à l'IA.
- **Refus avant l'IA** : séance introuvable → `404 workout_not_found` ; non terminée → `422 workout_not_done` ; ressenti absent → `422 feedback_missing` ; déjà ajustée → `409 adjustment_exists` (avant l'IA, et à l'enregistrement via la contrainte unique) ; préférences sport illisibles → `422 sport_preferences_missing`.
- **Direction décidée en code** (`_shared/workout-plan/adjust.ts`, `decideDirection`, seuils dans `limits.ts`, échelle 1–5) : douleur > séance dure (difficulté 5, fatigue ≥ 4 ou ≥ 20 % de répétitions ratées) → baisse > séance facile (difficulté ≤ 3 et toutes les répétitions faites) → hausse > rien. **Une seule hausse par programme** (+10 % au plus par semaine).
- **Séances ajustables** : du même programme, datées après la séance source, prévues, ni activité fixe ni commencées. Aucune → journal `none`, sans IA.
- **Prompt versionné** (`_shared/prompts/adjust-workouts.v1.ts`) : objectif, niveau, matériel, ressentis chiffrés, séries prévues et faites, séances restantes, exercices douloureux ; zone de douleur, exercices détestés et douleurs connues dans le bloc de données. Aucun diagnostic ni conseil médical.
- **Contrôle en code** (`checkAdjustment`) : mêmes séances ; hausse : mêmes exercices, charge et séries × répétitions ≤ +10 % ; baisse : aucune hausse, aucun nouvel exercice, volume de chaque séance ≤ 90 % ; douleur : exercices douloureux absents, au plus un remplacement par exercice retiré, aucune hausse ; jamais d'exercice détesté ; bornes de `checkPlan`. Refus → une nouvelle demande, puis **repli en code** (`fallbackAdjustment`) : douleur → exercices douloureux retirés et une série de moins ; baisse → une série de moins ; hausse → rien. IA indisponible → même repli.
- **Enregistrement** : `rpc("apply_workout_adjustment")` (migration `20261228000000_workout_adjustments.sql`), `SECURITY INVOKER`, une transaction : journal `workout_adjustments` (un par séance source) puis remplacement des exercices des séances visées ; séance vidée → `skipped`. Réponse : `200 { "direction", "adjusted_count", "health_message"? }` ; douleur → message de prudence fixé en code, fidèle à ce qui a été fait (exercices douloureux retirés, séances adaptées ou rien), conseillant toujours un professionnel de santé.
