#!/usr/bin/env bash
# Tests de check-destructive-migrations.sh (lancés par le job Supabase de ci.yml).
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
check="$here/check-destructive-migrations.sh"
migrations="$here/../migrations"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

failures=0
n=0

# expect <code attendu> <nom> <contenu SQL>
expect() {
  local want="$1" name="$2" sql="$3"
  n=$((n + 1))
  local d="$tmp/case$n"
  mkdir -p "$d"
  printf '%s\n' "$sql" > "$d/0001_test.sql"
  bash "$check" "$d" > "$d/out" 2>&1
  local got=$?
  if [ "$got" -eq "$want" ]; then
    echo "ok   - $name"
  else
    echo "FAIL - $name (attendu $want, obtenu $got)"
    sed 's/^/       /' "$d/out"
    failures=$((failures + 1))
  fi
}

# Refusés
expect 1 "ALTER TABLE … DROP sans COLUMN" 'ALTER TABLE public.weigh_ins DROP poids_kg;'
expect 1 "alter table … drop column" 'alter table x drop column y;'
expect 1 "alter table if exists … drop column if exists" 'alter table if exists x drop column if exists y;'
expect 1 "DROP / TABLE sur deux lignes" $'DROP\nTABLE x;'
expect 1 "alter table / drop sur deux lignes" $'alter table x\n  drop y;'
expect 1 "drop constraint puis drop colonne" 'alter table x drop constraint c, drop y;'
expect 1 "truncate" 'truncate x;'
expect 1 "drop table if exists" 'drop table if exists x;'
expect 1 "drop schema" 'drop schema s cascade;'
expect 1 "drop view" 'drop view v;'
expect 1 "drop materialized view" 'drop materialized view v;'
expect 1 "drop function" 'drop function f();'
expect 1 "delete from sans where" 'delete from x;'
expect 1 "drop policy seul" 'drop policy "p" on x;'
expect 1 "drop policy recréée sous un autre nom" $'drop policy "p" on x;\ncreate policy "q" on x for select using (true);'
expect 1 "drop après commentaire de bloc" '/* nettoyage */ drop table x;'

# Acceptés
expect 0 "alter table … drop constraint" 'alter table x drop constraint c;'
expect 0 "alter table … alter column … drop default" 'alter table x alter column y drop default;'
expect 0 "alter table … alter column … drop not null" 'alter table x alter column y drop not null;'
expect 0 "commentaire -- drop table" '-- ne pas faire drop table x'
expect 0 "commentaire /* */ sur plusieurs lignes" $'/* exemple :\n drop table x;\n truncate y; */\nselect 1;'
expect 0 "delete from avec where" 'delete from x where id = 1;'
expect 0 "on delete cascade et for delete" $'create table t (id uuid references auth.users (id) on delete cascade);\ncreate policy "d" on t for delete to authenticated using (true);'
expect 0 "drop policy puis create policy du même nom" $'drop policy "p" on x;\ncreate policy "p" on x for select using (true);'
expect 0 "drop policy if exists puis create policy" $'drop policy if exists p on x;\ncreate policy p on x for select using (true);'
expect 0 "drop index et drop trigger" $'drop index if exists i;\ndrop trigger t on x;'

# Dossier vide
n=$((n + 1))
mkdir -p "$tmp/vide"
if bash "$check" "$tmp/vide" > /dev/null 2>&1; then
  echo "ok   - dossier vide"
else
  echo "FAIL - dossier vide"; failures=$((failures + 1))
fi

# Dossier introuvable
n=$((n + 1))
bash "$check" "$tmp/absent" > /dev/null 2>&1
if [ $? -eq 2 ]; then
  echo "ok   - dossier introuvable"
else
  echo "FAIL - dossier introuvable"; failures=$((failures + 1))
fi

# Migrations réelles du dépôt
n=$((n + 1))
if bash "$check" "$migrations"; then
  echo "ok   - migrations du dépôt"
else
  echo "FAIL - migrations du dépôt"; failures=$((failures + 1))
fi

echo "$((n - failures))/$n tests OK"
[ "$failures" -eq 0 ]
