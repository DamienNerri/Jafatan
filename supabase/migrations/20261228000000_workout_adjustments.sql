-- JAF-32 : ressentis après séance (zone et exercices douloureux) et ajustement des séances
-- restantes de la semaine.
--
-- Règles :
--   * Migration non destructive : ajout de colonnes, d'une contrainte, d'une table et d'une fonction.
--   * `workout_feedback.pain_area` : zone de douleur saisie par l'utilisateur (80 caractères au
--     plus), nulle sans douleur. `pain_exercise_ids` : exercices de la séance signalés douloureux.
--     Douleur = zone ou au moins un exercice ; pas de douleur = ni zone ni exercice. La contrainte
--     est NOT VALID : les ressentis déjà enregistrés ne sont pas revérifiés, les nouveaux le sont.
--   * `workout_feedback.comment` n'est toujours lu par aucune IA.
--   * `workout_adjustments` : journal des ajustements, UN au plus par séance source (unique).
--     La direction (`up`, `down`, `pain`, `none`) est décidée en code par la fonction serveur
--     adjust-workouts ; une seule hausse par programme (donc +10 % au plus par semaine).
--   * RLS : chacun ne lit et n'écrit que ses lignes (via le plan) ; anon n'a aucun accès ;
--     la suppression du compte efface tout en cascade.

-- ---------------------------------------------------------------------------
-- Ressentis : zone et exercices douloureux
-- ---------------------------------------------------------------------------
alter table public.workout_feedback
  add column pain_area text
    check (pain_area is null or char_length(btrim(pain_area)) between 1 and 80),
  add column pain_exercise_ids bigint[] not null default '{}'
    check (cardinality(pain_exercise_ids) <= 20);

alter table public.workout_feedback
  add constraint workout_feedback_pain_coherent check (
    (pain = false and pain_area is null and cardinality(pain_exercise_ids) = 0)
    or (pain = true and (pain_area is not null or cardinality(pain_exercise_ids) > 0))
  ) not valid;

grant update (pain_area, pain_exercise_ids) on table public.workout_feedback to authenticated;

-- ---------------------------------------------------------------------------
-- Journal des ajustements
-- ---------------------------------------------------------------------------
create table public.workout_adjustments (
  id                bigint      generated always as identity primary key,
  plan_id           bigint      not null references public.workout_plans (id) on delete cascade,
  -- Séance terminée dont le ressenti a déclenché l'ajustement : un seul ajustement par séance.
  source_workout_id bigint      not null unique references public.workouts (id) on delete cascade,
  direction         text        not null check (direction in ('up', 'down', 'pain', 'none')),
  -- Version du prompt de la proposition retenue ; nulle si le code a ajusté seul (repli).
  prompt_version    text        check (prompt_version is null or char_length(prompt_version) between 1 and 40),
  created_at        timestamptz not null default now()
);

comment on table public.workout_adjustments is
  'Ajustements des séances restantes d''une semaine après un ressenti (direction décidée en code).';

create index workout_adjustments_plan_idx on public.workout_adjustments (plan_id);

alter table public.workout_adjustments enable row level security;

create policy "workout_adjustments_select_own" on public.workout_adjustments
  for select to authenticated
  using (exists (
    select 1 from public.workout_plans p
    where p.id = plan_id and p.user_id = (select auth.uid())));

-- La séance source doit appartenir au même plan (et donc à l'appelant).
create policy "workout_adjustments_insert_own" on public.workout_adjustments
  for insert to authenticated
  with check (exists (
    select 1 from public.workouts w
    join public.workout_plans p on p.id = w.plan_id
    where w.id = source_workout_id and w.plan_id = plan_id and p.user_id = (select auth.uid())));

-- Journal en ajout seul : ni modification ni suppression (sauf cascade du compte).
revoke all on table public.workout_adjustments from anon, authenticated;
grant select, insert on table public.workout_adjustments to authenticated;

-- ---------------------------------------------------------------------------
-- Application d'un ajustement, en UNE transaction
-- ---------------------------------------------------------------------------
-- Appelée par la fonction serveur adjust-workouts avec le jeton de l'utilisateur (jamais avec la
-- clé service role) : SECURITY INVOKER, la RLS de l'appelant s'applique partout.
--
-- Paramètres :
--   p_source_workout_id : séance terminée (`done`) dont le ressenti déclenche l'ajustement.
--   p_direction         : up | down | pain | none (décidée en code).
--   p_prompt_version    : version du prompt retenu, ou null (repli en code).
--   p_workouts          : [{ "workout_id", "exercises": [{ "name", "sets", "reps",
--                            "rest_seconds", "load_kg"? }] }] ; peut être vide (`none`).
-- Chaque séance visée doit être du même plan, prévue (`planned`), ni activité fixe, sans série
-- faite, et datée après la séance source. Ses exercices sont remplacés ; une séance vidée passe
-- à `skipped`. Les bornes (progression, baisse, exercices douloureux…) sont contrôlées en code
-- AVANT l'appel ; les contraintes des tables restent la dernière barrière.
create function public.apply_workout_adjustment(
  p_source_workout_id bigint,
  p_direction         text,
  p_prompt_version    text,
  p_workouts          jsonb
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_plan_id       bigint;
  v_source_date   date;
  v_source_status text;
  v_adjustment_id bigint;
  v_item          jsonb;
  v_exercise      jsonb;
  v_target_id     bigint;
  v_target        record;
  v_position      smallint;
  v_count         int;
begin
  if auth.uid() is null then
    raise exception 'apply_workout_adjustment : utilisateur non authentifié' using errcode = '42501';
  end if;
  if jsonb_typeof(p_workouts) is distinct from 'array' then
    raise exception 'apply_workout_adjustment : p_workouts doit être un tableau' using errcode = '22023';
  end if;

  -- RLS : une séance d'un autre utilisateur est invisible, donc introuvable.
  select w.plan_id, w.scheduled_on, w.status
    into v_plan_id, v_source_date, v_source_status
    from public.workouts w
   where w.id = p_source_workout_id;
  if v_plan_id is null then
    raise exception 'apply_workout_adjustment : séance introuvable' using errcode = 'P0002';
  end if;
  if v_source_status <> 'done' then
    raise exception 'apply_workout_adjustment : la séance source n''est pas terminée' using errcode = '22023';
  end if;

  -- Contrainte unique : un second ajustement pour la même séance échoue (23505).
  insert into public.workout_adjustments (plan_id, source_workout_id, direction, prompt_version)
  values (v_plan_id, p_source_workout_id, p_direction, p_prompt_version)
  returning id into v_adjustment_id;

  select count(*) - count(distinct (value ->> 'workout_id'))
    into v_count
    from jsonb_array_elements(p_workouts);
  if v_count > 0 then
    raise exception 'apply_workout_adjustment : séance visée en double' using errcode = '22023';
  end if;

  for v_item in select value from jsonb_array_elements(p_workouts) loop
    v_target_id := (v_item ->> 'workout_id')::bigint;
    select w.id, w.plan_id, w.scheduled_on, w.status, w.is_fixed_activity
      into v_target
      from public.workouts w
     where w.id = v_target_id
       for update;
    if not found then
      raise exception 'apply_workout_adjustment : séance % introuvable', v_target_id using errcode = '22023';
    end if;
    if v_target.plan_id <> v_plan_id
       or v_target.status <> 'planned'
       or v_target.is_fixed_activity
       or v_target.scheduled_on <= v_source_date then
      raise exception 'apply_workout_adjustment : séance % non modifiable', v_target_id using errcode = '22023';
    end if;
    if exists (
      select 1 from public.workout_sets_done s
      join public.workout_exercises e on e.id = s.workout_exercise_id
      where e.workout_id = v_target_id
    ) then
      raise exception 'apply_workout_adjustment : séance % déjà commencée', v_target_id using errcode = '22023';
    end if;
    if jsonb_typeof(coalesce(v_item -> 'exercises', '[]'::jsonb)) is distinct from 'array' then
      raise exception 'apply_workout_adjustment : exercises doit être un tableau' using errcode = '22023';
    end if;

    delete from public.workout_exercises where workout_id = v_target_id;

    v_position := 0;
    for v_exercise in select value from jsonb_array_elements(coalesce(v_item -> 'exercises', '[]'::jsonb)) loop
      v_position := v_position + 1;
      insert into public.workout_exercises
        (workout_id, position, exercise_name, sets, reps, planned_load_kg, rest_seconds)
      values (
        v_target_id,
        v_position,
        btrim(v_exercise ->> 'name'),
        (v_exercise ->> 'sets')::smallint,
        (v_exercise ->> 'reps')::smallint,
        (v_exercise ->> 'load_kg')::numeric,
        (v_exercise ->> 'rest_seconds')::smallint
      );
    end loop;

    if v_position = 0 then
      update public.workouts set status = 'skipped' where id = v_target_id;
    end if;
  end loop;

  return v_adjustment_id;
end;
$$;

comment on function public.apply_workout_adjustment(bigint, text, text, jsonb) is
  'Journalise un ajustement et remplace les exercices des séances restantes, en une transaction, avec la RLS de l''appelant.';

revoke all on function public.apply_workout_adjustment(bigint, text, text, jsonb) from public, anon;
grant execute on function public.apply_workout_adjustment(bigint, text, text, jsonb) to authenticated;
