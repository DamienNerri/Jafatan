-- JAF-9 : base nutritionnelle des aliments (table foods), en lecture seule.
--
-- Source des données : table de composition nutritionnelle Ciqual (ANSES),
-- https://ciqual.anses.fr — licence ouverte Etalab 2.0, redistribution autorisée avec mention de la source.
-- Les valeurs sont recopiées du fichier officiel, jamais estimées ni générées par une IA.
-- Une valeur Ciqual « traces » ou « < x » est enregistrée à 0 ; un aliment sans valeur est écarté.
-- Poids unitaires et densités sont des valeurs usuelles (non Ciqual), documentées dans supabase/README.md.
--
-- Règles :
--   * id = alim_code Ciqual.
--   * aisle reprend les rawValue Swift de StoreAisle (JafatanCore).
--   * Les calculs (conversion d'unités, valeurs d'une recette) sont faits dans JafatanCore, pas en SQL ni par l'IA.
--   * RLS : lecture seule pour authenticated ; anon n'a aucun accès ; personne n'écrit via l'API.

create table public.foods (
  id                 integer primary key check (id > 0),
  name               text    not null check (length(btrim(name)) > 0),
  aisle              text    not null check (aisle in (
                       'fruitsVegetables', 'meatFish', 'dairyEggs', 'bakery',
                       'grocery', 'frozen', 'drinks', 'condiments')),
  kcal_per_100g      numeric(6, 1) not null check (kcal_per_100g between 0 and 900),
  protein_g_per_100g numeric(5, 2) not null check (protein_g_per_100g between 0 and 100),
  carbs_g_per_100g   numeric(5, 2) not null check (carbs_g_per_100g between 0 and 100),
  fat_g_per_100g     numeric(5, 2) not null check (fat_g_per_100g between 0 and 100),
  unit_weight_g      numeric(7, 2) check (unit_weight_g > 0),
  density_g_per_ml   numeric(5, 3) check (density_g_per_ml > 0),
  source             text    not null default 'Ciqual (ANSES)'
);

comment on table public.foods is
  'Aliments et valeurs nutritionnelles pour 100 g. Source : table Ciqual (ANSES, https://ciqual.anses.fr), '
  'licence ouverte Etalab 2.0. Poids unitaires et densités : valeurs usuelles documentées dans supabase/README.md.';

create index foods_aisle_idx on public.foods (aisle);

alter table public.foods enable row level security;

create policy "foods_select_all" on public.foods
  for select to authenticated
  using (true);

revoke all on table public.foods from anon, authenticated;
grant select on table public.foods to authenticated;
