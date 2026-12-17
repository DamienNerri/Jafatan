-- JAF-27 : listes de courses enregistrées (consultables hors ligne sur l'iPhone, synchronisées ici).
--
-- Règles :
--   * Aucun nom ni e-mail : l'identité reste dans auth.users. `items` ne contient que les articles
--     (aliment, quantité calculée par JafatanCore, rayon, case cochée) et les articles ajoutés à la main.
--   * L'identifiant est créé sur l'iPhone (uuid) pour pouvoir enregistrer la liste hors ligne.
--   * `updated_at` est l'heure de la dernière modification sur l'iPhone : le dernier écrit gagne.
--   * RLS : chacun ne lit et n'écrit que ses listes ; anon n'a aucun accès ;
--     la suppression du compte efface ses listes en cascade.
--   * Migration non destructive : création d'une table seulement.

create table public.shopping_lists (
  id            uuid        primary key default gen_random_uuid(),
  user_id       uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  -- Date des courses : premier jour (inclus) de la période couverte.
  shopping_date date        not null,
  -- Nombre de jours de repas couverts (même borne que ShoppingPeriod.allowedDays).
  days          smallint    not null check (days between 1 and 14),
  -- Tableau d'articles { id, food_id, name, quantity, unit, aisle, checked, manual }
  -- (300 au plus, comme SavedShoppingList.maxLines). La validation fine est faite dans JafatanCore.
  items         jsonb       not null default '[]'::jsonb
                check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) <= 300),
  updated_at    timestamptz not null default now(),
  created_at    timestamptz not null default now()
);

comment on table public.shopping_lists is 'Listes de courses d''un utilisateur Jafatan (sans nom ni e-mail).';

create index shopping_lists_user_updated_idx on public.shopping_lists (user_id, updated_at desc);

-- ---------------------------------------------------------------------------
-- RLS : le propriétaire seulement
-- ---------------------------------------------------------------------------
alter table public.shopping_lists enable row level security;

create policy "shopping_lists_select_own" on public.shopping_lists
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "shopping_lists_insert_own" on public.shopping_lists
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "shopping_lists_update_own" on public.shopping_lists
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "shopping_lists_delete_own" on public.shopping_lists
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- Droits : rien pour anon, CRUD pour authenticated (filtré par la RLS).
-- Mise à jour limitée aux colonnes métier : impossible de changer d'identifiant ou de propriétaire.
-- ---------------------------------------------------------------------------
revoke all on table public.shopping_lists from anon, authenticated;
grant select, insert, delete on table public.shopping_lists to authenticated;
grant update (shopping_date, days, items, updated_at) on table public.shopping_lists to authenticated;
