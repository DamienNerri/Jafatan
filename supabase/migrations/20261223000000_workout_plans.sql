-- JAF-11 : programmes sportifs de la semaine, séances, exercices, séries réalisées et ressentis.
--
-- Règles :
--   * Aucun nom ni e-mail : l'identité reste dans auth.users. Seul `workout_plans` porte user_id ;
--     les tables filles remontent au plan (même forme que meals / recipe_ingredients).
--   * `workout_feedback.comment` est un texte libre de l'utilisateur (donnée personnelle) :
--     il n'est lu par aucune IA dans ce ticket.
--   * Bornes cohérentes avec JafatanCore : durée 5 à 600 min (FixedActivity.minutesRange),
--     nom d'activité fixe 50 caractères au plus (FixedActivity.maxNameLength).
--   * Ressentis (difficulté, fatigue, plaisir) sur une échelle de 1 à 5.
--   * RLS : chacun ne lit et n'écrit que ses lignes ; anon n'a aucun accès ;
--     la suppression du compte efface tout en cascade.
--   * Migration non destructive : création de tables seulement.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.workout_plans (
  id          bigint      generated always as identity primary key,
  user_id     uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  -- Lundi de la semaine couverte.
  week_start  date        not null check (extract(isodow from week_start) = 1),
  created_at  timestamptz not null default now(),
  unique (user_id, week_start)
);

comment on table public.workout_plans is 'Programme sportif d''une semaine (sans nom ni e-mail).';

create index workout_plans_user_week_idx on public.workout_plans (user_id, week_start desc);

create table public.workouts (
  id                  bigint      generated always as identity primary key,
  plan_id             bigint      not null references public.workout_plans (id) on delete cascade,
  scheduled_on        date        not null,
  kind                text        not null check (kind in ('strength', 'cardio', 'mobility', 'fixed_activity')),
  -- Activité fixe (club, cours…) saisie par l'utilisateur : nom obligatoire, sinon aucun nom.
  is_fixed_activity   boolean     not null default false,
  fixed_activity_name text        check (fixed_activity_name is null
                                         or char_length(btrim(fixed_activity_name)) between 1 and 50),
  duration_minutes    smallint    not null check (duration_minutes between 5 and 600),
  status              text        not null default 'planned' check (status in ('planned', 'done', 'skipped')),
  created_at          timestamptz not null default now(),
  constraint workouts_fixed_activity_coherent
    check (is_fixed_activity = (fixed_activity_name is not null)),
  -- Le type « fixed_activity » et le drapeau is_fixed_activity disent toujours la même chose.
  constraint workouts_kind_fixed_activity_coherent
    check ((kind = 'fixed_activity') = is_fixed_activity)
);

comment on table public.workouts is 'Séances d''un programme sportif.';

create index workouts_plan_idx on public.workouts (plan_id, scheduled_on);

create table public.workout_exercises (
  id              bigint       generated always as identity primary key,
  workout_id      bigint       not null references public.workouts (id) on delete cascade,
  position        smallint     not null check (position >= 1),
  exercise_name   text         not null check (char_length(btrim(exercise_name)) between 1 and 80),
  sets            smallint     not null check (sets between 1 and 20),
  reps            smallint     not null check (reps between 1 and 100),
  planned_load_kg numeric(5,1) check (planned_load_kg is null or planned_load_kg between 0 and 500),
  rest_seconds    smallint     not null default 60 check (rest_seconds between 0 and 600),
  unique (workout_id, position)
);

comment on table public.workout_exercises is 'Exercices prévus dans une séance.';

create table public.workout_sets_done (
  id                  bigint       generated always as identity primary key,
  workout_exercise_id bigint       not null references public.workout_exercises (id) on delete cascade,
  set_number          smallint     not null check (set_number >= 1),
  reps_done           smallint     not null check (reps_done between 0 and 100),
  load_kg             numeric(5,1) check (load_kg is null or load_kg between 0 and 500),
  done_at             timestamptz  not null default now(),
  unique (workout_exercise_id, set_number)
);

comment on table public.workout_sets_done is 'Séries réalisées (charge et répétitions), pour le suivi des performances.';

create table public.workout_feedback (
  -- Un seul ressenti par séance.
  workout_id  bigint      primary key references public.workouts (id) on delete cascade,
  difficulty  smallint    not null check (difficulty between 1 and 5),
  fatigue     smallint    not null check (fatigue between 1 and 5),
  enjoyment   smallint    not null check (enjoyment between 1 and 5),
  pain        boolean     not null default false,
  comment     text        check (comment is null or char_length(comment) <= 500),
  created_at  timestamptz not null default now()
);

comment on table public.workout_feedback is 'Ressenti après une séance (échelles de 1 à 5, douleur oui/non).';

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------
alter table public.workout_plans     enable row level security;
alter table public.workouts          enable row level security;
alter table public.workout_exercises enable row level security;
alter table public.workout_sets_done enable row level security;
alter table public.workout_feedback  enable row level security;

-- workout_plans : le propriétaire seulement
create policy "workout_plans_select_own" on public.workout_plans
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "workout_plans_insert_own" on public.workout_plans
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "workout_plans_update_own" on public.workout_plans
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "workout_plans_delete_own" on public.workout_plans
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- workouts : via le plan
create policy "workouts_select_own" on public.workouts
  for select to authenticated
  using (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

create policy "workouts_insert_own" on public.workouts
  for insert to authenticated
  with check (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

create policy "workouts_update_own" on public.workouts
  for update to authenticated
  using (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

create policy "workouts_delete_own" on public.workouts
  for delete to authenticated
  using (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

-- workout_exercises : via la séance puis le plan
create policy "workout_exercises_select_own" on public.workout_exercises
  for select to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_exercises_insert_own" on public.workout_exercises
  for insert to authenticated
  with check (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_exercises_update_own" on public.workout_exercises
  for update to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_exercises_delete_own" on public.workout_exercises
  for delete to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

-- workout_sets_done : via l'exercice, la séance puis le plan
create policy "workout_sets_done_select_own" on public.workout_sets_done
  for select to authenticated
  using (exists (
    select 1 from public.workout_exercises e
    join public.workouts w on w.id = e.workout_id
    join public.workout_plans p on p.id = w.plan_id
    where e.id = workout_exercise_id and p.user_id = (select auth.uid())));

create policy "workout_sets_done_insert_own" on public.workout_sets_done
  for insert to authenticated
  with check (exists (
    select 1 from public.workout_exercises e
    join public.workouts w on w.id = e.workout_id
    join public.workout_plans p on p.id = w.plan_id
    where e.id = workout_exercise_id and p.user_id = (select auth.uid())));

create policy "workout_sets_done_update_own" on public.workout_sets_done
  for update to authenticated
  using (exists (
    select 1 from public.workout_exercises e
    join public.workouts w on w.id = e.workout_id
    join public.workout_plans p on p.id = w.plan_id
    where e.id = workout_exercise_id and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.workout_exercises e
    join public.workouts w on w.id = e.workout_id
    join public.workout_plans p on p.id = w.plan_id
    where e.id = workout_exercise_id and p.user_id = (select auth.uid())));

create policy "workout_sets_done_delete_own" on public.workout_sets_done
  for delete to authenticated
  using (exists (
    select 1 from public.workout_exercises e
    join public.workouts w on w.id = e.workout_id
    join public.workout_plans p on p.id = w.plan_id
    where e.id = workout_exercise_id and p.user_id = (select auth.uid())));

-- workout_feedback : via la séance puis le plan
create policy "workout_feedback_select_own" on public.workout_feedback
  for select to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_feedback_insert_own" on public.workout_feedback
  for insert to authenticated
  with check (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_feedback_update_own" on public.workout_feedback
  for update to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

create policy "workout_feedback_delete_own" on public.workout_feedback
  for delete to authenticated
  using (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = workout_id and p.user_id = (select auth.uid())));

-- ---------------------------------------------------------------------------
-- Droits : rien pour anon, CRUD pour authenticated (filtré par la RLS).
-- Mise à jour limitée aux colonnes métier : impossible de changer d'identifiant,
-- de propriétaire ou de rattachement (plan, séance, exercice).
-- ---------------------------------------------------------------------------
revoke all on table public.workout_plans, public.workouts, public.workout_exercises,
                    public.workout_sets_done, public.workout_feedback
  from anon, authenticated;

grant select, insert, delete on table public.workout_plans, public.workouts, public.workout_exercises,
                                      public.workout_sets_done, public.workout_feedback
  to authenticated;

grant update (week_start) on table public.workout_plans to authenticated;
grant update (scheduled_on, kind, is_fixed_activity, fixed_activity_name, duration_minutes, status)
  on table public.workouts to authenticated;
grant update (position, exercise_name, sets, reps, planned_load_kg, rest_seconds)
  on table public.workout_exercises to authenticated;
grant update (set_number, reps_done, load_kg, done_at) on table public.workout_sets_done to authenticated;
grant update (difficulty, fatigue, enjoyment, pain, comment) on table public.workout_feedback to authenticated;
