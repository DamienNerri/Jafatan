-- JAF-4 : profils et pesées, protégés par RLS.
--
-- Règles :
--   * Aucun nom ni e-mail ici : l'identité reste dans auth.users (géré par Supabase Auth).
--   * Les bornes reprennent celles de JafatanCore (BodyProfile) : poids 30–300 kg,
--     taille 120–230 cm, âge 18–100 ans. Les calculs nutritionnels restent dans JafatanCore.
--   * Les valeurs des énumérations reprennent les rawValue Swift (Sex, ActivityLevel, Goal, Pace).
--   * RLS : chaque utilisateur connecté ne lit et n'écrit que ses propres lignes ; anon n'a aucun accès.

-- ---------------------------------------------------------------------------
-- Mise à jour automatique de updated_at
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- profiles : un profil par utilisateur
-- ---------------------------------------------------------------------------
create table public.profiles (
  id                uuid primary key references auth.users (id) on delete cascade,
  weight_kg         numeric(5, 2) not null check (weight_kg between 30 and 300),
  height_cm         numeric(5, 1) not null check (height_cm between 120 and 230),
  age_years         smallint      not null check (age_years between 18 and 100),
  sex               text          not null check (sex in ('male', 'female')),
  activity          text          not null check (activity in ('sedentary', 'light', 'moderate', 'active', 'veryActive')),
  goal              text          not null check (goal in ('loseWeight', 'gainMass')),
  pace              text          not null check (pace in ('slow', 'moderate', 'fast')),
  food_preferences  jsonb         not null default '{}'::jsonb check (jsonb_typeof(food_preferences) = 'object'),
  sport_preferences jsonb         not null default '{}'::jsonb check (jsonb_typeof(sport_preferences) = 'object'),
  created_at        timestamptz   not null default now(),
  updated_at        timestamptz   not null default now()
);

comment on table public.profiles is 'Profil physique et préférences d''un utilisateur Jafatan (sans nom ni e-mail).';

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

alter table public.profiles enable row level security;

create policy "profiles_select_own" on public.profiles
  for select to authenticated
  using ((select auth.uid()) = id);

create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check ((select auth.uid()) = id);

create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

create policy "profiles_delete_own" on public.profiles
  for delete to authenticated
  using ((select auth.uid()) = id);

-- ---------------------------------------------------------------------------
-- weigh_ins : historique des pesées
-- ---------------------------------------------------------------------------
create table public.weigh_ins (
  id          bigint generated always as identity primary key,
  user_id     uuid          not null default auth.uid() references auth.users (id) on delete cascade,
  weight_kg   numeric(5, 2) not null check (weight_kg between 30 and 300),
  measured_at timestamptz   not null default now(),
  created_at  timestamptz   not null default now()
);

comment on table public.weigh_ins is 'Pesées d''un utilisateur Jafatan.';

create index weigh_ins_user_measured_at_idx on public.weigh_ins (user_id, measured_at desc);

alter table public.weigh_ins enable row level security;

create policy "weigh_ins_select_own" on public.weigh_ins
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "weigh_ins_insert_own" on public.weigh_ins
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "weigh_ins_update_own" on public.weigh_ins
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "weigh_ins_delete_own" on public.weigh_ins
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- Droits : rien pour anon, CRUD pour authenticated (filtré par la RLS)
-- ---------------------------------------------------------------------------
revoke all on table public.profiles  from anon, authenticated;
revoke all on table public.weigh_ins from anon, authenticated;

grant select, insert, delete on table public.profiles  to authenticated;
grant select, insert, delete on table public.weigh_ins to authenticated;
-- Mise à jour limitée aux colonnes métier : impossible de changer d'identifiant,
-- de propriétaire ou les horodatages techniques.
grant update (weight_kg, height_cm, age_years, sex, activity, goal, pace, food_preferences, sport_preferences)
  on table public.profiles to authenticated;
grant update (weight_kg, measured_at) on table public.weigh_ins to authenticated;

revoke execute on function public.set_updated_at() from public, anon, authenticated;
