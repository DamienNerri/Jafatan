-- JAF-28 : enregistrement d'un programme sportif généré, en UNE transaction.
--
-- Appelée par la fonction serveur generate-workout-plan avec le jeton de l'utilisateur (jamais
-- avec la clé service role) : la fonction est SECURITY INVOKER, donc la RLS des tables
-- workout_plans, workouts et workout_exercises s'applique comme pour un insert direct.
-- Une erreur sur n'importe quelle ligne annule tout (aucun programme à moitié enregistré).
--
-- Paramètres :
--   p_week_start : lundi de la semaine (contrainte de workout_plans).
--   p_workouts   : [{ "date", "kind", "duration_minutes", "fixed_activity_name"?,
--                     "exercises": [{ "name", "sets", "reps", "rest_seconds", "load_kg"? }] }]
-- Une activité fixe (kind = fixed_activity) a un nom et peut n'avoir aucun exercice ; une séance
-- générée a au moins un exercice et aucun nom d'activité. Les garde-fous (volume, repos, exercices
-- détestés…) sont contrôlés en code AVANT l'appel ; les contraintes des tables restent la
-- dernière barrière. Migration non destructive : création d'une fonction seulement.

create function public.create_workout_plan(
  p_week_start date,
  p_workouts   jsonb
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_plan_id    bigint;
  v_workout_id bigint;
  v_workout    jsonb;
  v_exercise   jsonb;
  v_position   smallint;
  v_is_fixed   boolean;
begin
  if auth.uid() is null then
    raise exception 'create_workout_plan : utilisateur non authentifié' using errcode = '42501';
  end if;
  if jsonb_typeof(p_workouts) is distinct from 'array' or jsonb_array_length(p_workouts) = 0 then
    raise exception 'create_workout_plan : p_workouts doit être un tableau non vide' using errcode = '22023';
  end if;

  insert into public.workout_plans (week_start)
  values (p_week_start)
  returning id into v_plan_id;

  for v_workout in select value from jsonb_array_elements(p_workouts) loop
    if (v_workout ->> 'date')::date not between p_week_start and p_week_start + 6 then
      raise exception 'create_workout_plan : séance hors de la semaine' using errcode = '22023';
    end if;
    v_is_fixed := (v_workout ->> 'kind') = 'fixed_activity';
    if jsonb_typeof(coalesce(v_workout -> 'exercises', '[]'::jsonb)) is distinct from 'array' then
      raise exception 'create_workout_plan : exercises doit être un tableau' using errcode = '22023';
    end if;
    if not v_is_fixed and jsonb_array_length(coalesce(v_workout -> 'exercises', '[]'::jsonb)) = 0 then
      raise exception 'create_workout_plan : séance sans exercice' using errcode = '22023';
    end if;

    insert into public.workouts
      (plan_id, scheduled_on, kind, is_fixed_activity, fixed_activity_name, duration_minutes)
    values (
      v_plan_id,
      (v_workout ->> 'date')::date,
      v_workout ->> 'kind',
      v_is_fixed,
      case when v_is_fixed then btrim(v_workout ->> 'fixed_activity_name') end,
      (v_workout ->> 'duration_minutes')::smallint
    )
    returning id into v_workout_id;

    v_position := 0;
    for v_exercise in select value from jsonb_array_elements(coalesce(v_workout -> 'exercises', '[]'::jsonb)) loop
      v_position := v_position + 1;
      insert into public.workout_exercises
        (workout_id, position, exercise_name, sets, reps, planned_load_kg, rest_seconds)
      values (
        v_workout_id,
        v_position,
        btrim(v_exercise ->> 'name'),
        (v_exercise ->> 'sets')::smallint,
        (v_exercise ->> 'reps')::smallint,
        (v_exercise ->> 'load_kg')::numeric,
        (v_exercise ->> 'rest_seconds')::smallint
      );
    end loop;
  end loop;

  return v_plan_id;
end;
$$;

comment on function public.create_workout_plan(date, jsonb) is
  'Enregistre un programme sportif (plan, séances, exercices) en une transaction, avec la RLS de l''appelant.';

revoke all on function public.create_workout_plan(date, jsonb) from public, anon;
grant execute on function public.create_workout_plan(date, jsonb) to authenticated;
