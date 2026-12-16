# Supabase (backend Jafatan)

- `config.jsonc` : configuration de la stack locale (générée par `supabase init`, CLI 3.6.0). Aucun secret : les valeurs sensibles passent par `env(...)`.
- `migrations/` : schéma SQL versionné. Première migration : tables `profiles` et `weigh_ins`, RLS activée (chacun ne voit que ses lignes, `anon` n'a aucun accès). Puis table `foods` (voir « Données Ciqual »), puis recettes et plans de repas (voir ci-dessous).
- `tests/database/` : tests pgTAP, lancés par `supabase test db`.

## Données Ciqual (table `foods`, JAF-9)

- Table `foods` : un aliment par ligne (`id` = `alim_code` Ciqual), rayon de magasin (`aisle`, rawValue de `StoreAisle`), kcal, protéines, glucides et lipides pour 100 g, poids d'une pièce (`unit_weight_g`) et densité (`density_g_per_ml`) facultatifs.
- Accès : lecture seule pour les utilisateurs connectés (RLS), aucun accès pour `anon`, aucune écriture via l'API.
- Source : table de composition nutritionnelle **Ciqual** de l'ANSES (https://ciqual.anses.fr), **licence ouverte Etalab 2.0** : redistribution autorisée avec mention de la source. La version et la date du fichier utilisé seront indiquées ici avec la migration de données.
- Règles d'import : valeurs **recopiées du fichier officiel**, jamais estimées ni générées par une IA ; « traces » ou « < x » → 0 ; valeur absente → aliment écarté.
- Poids unitaires et densités ne sont pas des données Ciqual : chaque valeur ajoutée doit être listée ici avec sa source.
- Les calculs (conversion d'unités, valeurs d'une recette et d'une portion) sont faits dans `JafatanCore` (`RecipeNutritionCalculator`), jamais par l'IA.
- **État** : la structure et la RLS sont en place ; les lignes Ciqual ne sont pas encore importées (fichier officiel inaccessible depuis l'environnement des agents).

## Recettes, plans de repas et favoris (JAF-10)

- `recipes` (auteur, titre, portions, durée, `steps` = tableau JSON `{ "text", "timer_seconds" facultatif }`) et `recipe_ingredients` (aliment de `foods`, quantité, unité = rawValue de `IngredientUnit`).
- `meal_plans` (1 à 14 jours) et `meals` (date, type `breakfast`/`lunch`/`dinner`/`snack`, recette, portions, statut `planned`/`eaten`/`replaced`).
- `meal_logs` : ce qui a vraiment été mangé (recette ou aliment), avec kcal et macros **calculées par JafatanCore**, jamais en SQL ni par l'IA.
- `favorite_recipes` : recettes favorites.
- RLS : chacun ne voit et ne modifie que ses recettes, plans, repas, journal et favoris ; une recette n'est visible que par son auteur (partage prévu à l'étape 7) ; impossible de rattacher un repas, un ingrédient, une entrée du journal ou un favori aux données d'un autre ; `anon` n'a aucun accès.
- Une recette utilisée par un repas ou par le journal ne peut pas être supprimée (clé étrangère contrôlée en fin de transaction, pour que la suppression du compte passe en cascade).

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
deno fmt --check && deno lint && deno test --no-prompt
```

La CI (job `deno`) fait exactement la même chose.

## Suppression du compte (`functions/delete-account/`)

Appelée par l'écran Réglages de l'app (`POST`, jeton de session dans `Authorization: Bearer …`).

- Supprime **uniquement** l'utilisateur du jeton (`auth.admin.deleteUser`) ; le corps de la requête n'est jamais lu. La cascade `on delete cascade` efface ses lignes (`profiles`, `weigh_ins`, recettes, plans, repas, journal, favoris).
- Sans jeton ou jeton invalide : 401. Autre méthode que POST : 405. Échec de suppression : 500 avec un message générique.
- `SUPABASE_URL` et `SUPABASE_SERVICE_ROLE_KEY` sont fournies d'office par Supabase aux fonctions : aucun secret à créer, la clé service role ne quitte jamais le serveur.
- Logique pure dans `handler.ts` (testée par `handler_test.ts`, sans réseau) ; `index.ts` branche le vrai client Supabase.
