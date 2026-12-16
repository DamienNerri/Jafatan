-- JAF-10 : recettes, plans de repas, repas, journal alimentaire et favoris, protégés par RLS.
--
-- Règles :
--   * Aucun nom ni e-mail ici : l'identité reste dans auth.users (géré par Supabase Auth).
--   * Les valeurs des énumérations reprennent les rawValue Swift :
--       unit      → IngredientUnit (JafatanCore) : g, kg, ml, cl, l, tablespoon, teaspoon, piece ;
--       meal_type → futur MealType : breakfast, lunch, dinner, snack ;
--       status    → futur MealStatus : planned, eaten, replaced.
--   * Les valeurs nutritionnelles de meal_logs sont calculées par l'app (JafatanCore,
--     RecipeNutritionCalculator), jamais en SQL ni par l'IA.
--   * RLS : chacun ne lit et n'écrit que ses recettes, plans, repas, journaux et favoris ;
--     une recette n'est visible que par son auteur (le partage avec le groupe viendra à l'étape 7) ;
--     anon n'a aucun accès.
--   * Une recette utilisée par un repas ou une entrée du journal ne peut pas être supprimée
--     (clé étrangère contrôlée en fin de transaction) ; la suppression du compte efface tout en cascade.

-- ---------------------------------------------------------------------------
-- recipes : recettes, rattachées à leur auteur
-- ---------------------------------------------------------------------------
create table public.recipes (
  id               bigint generated always as identity primary key,
  author_id        uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  title            text        not null check (length(btrim(title)) > 0),
  servings         smallint    not null check (servings > 0),
  duration_minutes smallint    not null check (duration_minutes > 0),
  -- Étapes : tableau d'objets { "text": "…", "timer_seconds": 300 } (minuteur facultatif).
  -- La validation fine de chaque étape est faite dans JafatanCore.
  steps            jsonb       not null default '[]'::jsonb check (jsonb_typeof(steps) = 'array'),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

comment on table public.recipes is 'Recettes Jafatan, visibles par leur auteur uniquement (sans nom ni e-mail).';

create index recipes_author_idx on public.recipes (author_id);

create trigger recipes_set_updated_at
  before update on public.recipes
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- recipe_ingredients : ingrédients d'une recette (aliments de la table foods)
-- ---------------------------------------------------------------------------
create table public.recipe_ingredients (
  id        bigint generated always as identity primary key,
  recipe_id bigint        not null references public.recipes (id) on delete cascade,
  food_id   integer       not null references public.foods (id),
  quantity  numeric(8, 2) not null check (quantity > 0),
  unit      text          not null check (unit in ('g', 'kg', 'ml', 'cl', 'l', 'tablespoon', 'teaspoon', 'piece'))
);

comment on table public.recipe_ingredients is 'Ingrédients d''une recette : aliment, quantité et unité (rawValue de IngredientUnit).';

create index recipe_ingredients_recipe_idx on public.recipe_ingredients (recipe_id);
create index recipe_ingredients_food_idx on public.recipe_ingredients (food_id);

-- ---------------------------------------------------------------------------
-- meal_plans : plans de repas sur 1 à 14 jours
-- ---------------------------------------------------------------------------
create table public.meal_plans (
  id         bigint generated always as identity primary key,
  user_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  start_date date        not null,
  days       smallint    not null check (days between 1 and 14),
  created_at timestamptz not null default now()
);

comment on table public.meal_plans is 'Plans de repas d''un utilisateur Jafatan.';

create index meal_plans_user_start_idx on public.meal_plans (user_id, start_date desc);

-- ---------------------------------------------------------------------------
-- meals : repas prévus dans un plan (propriétaire = propriétaire du plan)
-- ---------------------------------------------------------------------------
create table public.meals (
  id        bigint generated always as identity primary key,
  plan_id   bigint        not null references public.meal_plans (id) on delete cascade,
  date      date          not null,
  meal_type text          not null check (meal_type in ('breakfast', 'lunch', 'dinner', 'snack')),
  -- Contrôle différé à la fin de la transaction : une recette planifiée ne peut pas être
  -- supprimée, mais la suppression du compte (cascade sur recettes et plans) passe.
  recipe_id bigint        not null references public.recipes (id) deferrable initially deferred,
  servings  numeric(4, 2) not null check (servings > 0),
  status    text          not null default 'planned' check (status in ('planned', 'eaten', 'replaced'))
);

comment on table public.meals is 'Repas d''un plan : date, type, recette, portions et statut (prévu, mangé, remplacé).';

create index meals_plan_date_idx on public.meals (plan_id, date);
create index meals_recipe_idx on public.meals (recipe_id);

-- ---------------------------------------------------------------------------
-- meal_logs : ce qui a vraiment été mangé
-- ---------------------------------------------------------------------------
create table public.meal_logs (
  id        bigint generated always as identity primary key,
  user_id   uuid          not null default auth.uid() references auth.users (id) on delete cascade,
  meal_id   bigint        references public.meals (id) on delete set null,
  eaten_at  timestamptz   not null default now(),
  recipe_id bigint        references public.recipes (id) deferrable initially deferred,
  food_id   integer       references public.foods (id),
  servings  numeric(4, 2) check (servings > 0),
  quantity  numeric(8, 2) check (quantity > 0),
  unit      text          check (unit in ('g', 'kg', 'ml', 'cl', 'l', 'tablespoon', 'teaspoon', 'piece')),
  -- Valeurs calculées par l'app (JafatanCore), jamais en SQL ni par l'IA.
  kcal      numeric(7, 1) not null check (kcal >= 0),
  protein_g numeric(6, 2) not null check (protein_g >= 0),
  carbs_g   numeric(6, 2) not null check (carbs_g >= 0),
  fat_g     numeric(6, 2) not null check (fat_g >= 0),
  created_at timestamptz  not null default now(),
  constraint meal_logs_recipe_or_food check (recipe_id is not null or food_id is not null),
  constraint meal_logs_quantity_with_unit check ((quantity is null) = (unit is null))
);

comment on table public.meal_logs is 'Journal alimentaire : ce qui a vraiment été mangé, avec les valeurs calculées par JafatanCore.';

create index meal_logs_user_eaten_at_idx on public.meal_logs (user_id, eaten_at desc);
create index meal_logs_meal_idx on public.meal_logs (meal_id);
create index meal_logs_recipe_idx on public.meal_logs (recipe_id);
create index meal_logs_food_idx on public.meal_logs (food_id);

-- ---------------------------------------------------------------------------
-- favorite_recipes : recettes favorites
-- ---------------------------------------------------------------------------
create table public.favorite_recipes (
  user_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  recipe_id  bigint      not null references public.recipes (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, recipe_id)
);

comment on table public.favorite_recipes is 'Recettes favorites d''un utilisateur Jafatan.';

create index favorite_recipes_recipe_idx on public.favorite_recipes (recipe_id);

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------
alter table public.recipes            enable row level security;
alter table public.recipe_ingredients enable row level security;
alter table public.meal_plans         enable row level security;
alter table public.meals              enable row level security;
alter table public.meal_logs          enable row level security;
alter table public.favorite_recipes   enable row level security;

-- recipes : l'auteur seulement
create policy "recipes_select_own" on public.recipes
  for select to authenticated
  using ((select auth.uid()) = author_id);

create policy "recipes_insert_own" on public.recipes
  for insert to authenticated
  with check ((select auth.uid()) = author_id);

create policy "recipes_update_own" on public.recipes
  for update to authenticated
  using ((select auth.uid()) = author_id)
  with check ((select auth.uid()) = author_id);

create policy "recipes_delete_own" on public.recipes
  for delete to authenticated
  using ((select auth.uid()) = author_id);

-- recipe_ingredients : via la recette
create policy "recipe_ingredients_select_own" on public.recipe_ingredients
  for select to authenticated
  using (exists (
    select 1 from public.recipes r
    where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "recipe_ingredients_insert_own" on public.recipe_ingredients
  for insert to authenticated
  with check (exists (
    select 1 from public.recipes r
    where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "recipe_ingredients_update_own" on public.recipe_ingredients
  for update to authenticated
  using (exists (
    select 1 from public.recipes r
    where r.id = recipe_id and r.author_id = (select auth.uid())))
  with check (exists (
    select 1 from public.recipes r
    where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "recipe_ingredients_delete_own" on public.recipe_ingredients
  for delete to authenticated
  using (exists (
    select 1 from public.recipes r
    where r.id = recipe_id and r.author_id = (select auth.uid())));

-- meal_plans : le propriétaire seulement
create policy "meal_plans_select_own" on public.meal_plans
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "meal_plans_insert_own" on public.meal_plans
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "meal_plans_update_own" on public.meal_plans
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "meal_plans_delete_own" on public.meal_plans
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- meals : via le plan ; la recette doit être une recette de l'utilisateur
create policy "meals_select_own" on public.meals
  for select to authenticated
  using (exists (
    select 1 from public.meal_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

create policy "meals_insert_own" on public.meals
  for insert to authenticated
  with check (
    exists (
      select 1 from public.meal_plans p
      where p.id = plan_id and p.user_id = (select auth.uid()))
    and exists (
      select 1 from public.recipes r
      where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "meals_update_own" on public.meals
  for update to authenticated
  using (exists (
    select 1 from public.meal_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())))
  with check (
    exists (
      select 1 from public.meal_plans p
      where p.id = plan_id and p.user_id = (select auth.uid()))
    and exists (
      select 1 from public.recipes r
      where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "meals_delete_own" on public.meals
  for delete to authenticated
  using (exists (
    select 1 from public.meal_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

-- meal_logs : le propriétaire seulement ; repas et recette liés doivent lui appartenir
create policy "meal_logs_select_own" on public.meal_logs
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "meal_logs_insert_own" on public.meal_logs
  for insert to authenticated
  with check (
    (select auth.uid()) = user_id
    and (meal_id is null or exists (
      select 1 from public.meals m
      join public.meal_plans p on p.id = m.plan_id
      where m.id = meal_id and p.user_id = (select auth.uid())))
    and (recipe_id is null or exists (
      select 1 from public.recipes r
      where r.id = recipe_id and r.author_id = (select auth.uid()))));

create policy "meal_logs_update_own" on public.meal_logs
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and (meal_id is null or exists (
      select 1 from public.meals m
      join public.meal_plans p on p.id = m.plan_id
      where m.id = meal_id and p.user_id = (select auth.uid())))
    and (recipe_id is null or exists (
      select 1 from public.recipes r
      where r.id = recipe_id and r.author_id = (select auth.uid()))));

create policy "meal_logs_delete_own" on public.meal_logs
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- favorite_recipes : le propriétaire seulement, sur une recette qu'il peut voir
create policy "favorite_recipes_select_own" on public.favorite_recipes
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "favorite_recipes_insert_own" on public.favorite_recipes
  for insert to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.recipes r
      where r.id = recipe_id and r.author_id = (select auth.uid())));

create policy "favorite_recipes_delete_own" on public.favorite_recipes
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- Droits : rien pour anon, CRUD pour authenticated (filtré par la RLS)
-- ---------------------------------------------------------------------------
revoke all on table public.recipes            from anon, authenticated;
revoke all on table public.recipe_ingredients from anon, authenticated;
revoke all on table public.meal_plans         from anon, authenticated;
revoke all on table public.meals              from anon, authenticated;
revoke all on table public.meal_logs          from anon, authenticated;
revoke all on table public.favorite_recipes   from anon, authenticated;

grant select, insert, delete on table public.recipes            to authenticated;
grant select, insert, delete on table public.recipe_ingredients to authenticated;
grant select, insert, delete on table public.meal_plans         to authenticated;
grant select, insert, delete on table public.meals              to authenticated;
grant select, insert, delete on table public.meal_logs          to authenticated;
grant select, insert, delete on table public.favorite_recipes   to authenticated;

-- Mise à jour limitée aux colonnes métier : impossible de changer d'identifiant,
-- de propriétaire, de parent (recette, plan) ou les horodatages techniques.
grant update (title, servings, duration_minutes, steps) on table public.recipes to authenticated;
grant update (food_id, quantity, unit) on table public.recipe_ingredients to authenticated;
grant update (start_date, days) on table public.meal_plans to authenticated;
grant update (date, meal_type, recipe_id, servings, status) on table public.meals to authenticated;
grant update (meal_id, eaten_at, recipe_id, food_id, servings, quantity, unit, kcal, protein_g, carbs_g, fat_g)
  on table public.meal_logs to authenticated;
