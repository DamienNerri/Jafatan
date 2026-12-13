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
