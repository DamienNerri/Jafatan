# Supabase (backend Jafatan)

- `config.jsonc` : configuration de la stack locale (générée par `supabase init`, CLI 3.6.0). Aucun secret : les valeurs sensibles passent par `env(...)`.
- `migrations/` : schéma SQL versionné. Première migration : tables `profiles` et `weigh_ins`, RLS activée (chacun ne voit que ses lignes, `anon` n'a aucun accès).
- `tests/database/` : tests pgTAP, lancés par `supabase test db`.

## En local (Docker requis)

```sh
supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,supavisor,realtime,postgres-meta,mailpit
supabase test db
supabase stop --no-backup
```

La CI (job `supabase`) fait exactement la même chose. Aucun déploiement automatique pour l'instant.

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
