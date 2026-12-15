#!/usr/bin/env bash
# Garde anti-migrations destructrices (utilisée par deploy-supabase.yml).
#
# Usage : check-destructive-migrations.sh [dossier]   (défaut : supabase/migrations)
# Sortie : 0 si aucune migration destructive, 1 sinon (une ligne ::error par
# instruction refusée), 2 si le dossier n'existe pas.
#
# Chaque fichier .sql est normalisé (commentaires -- et /* */ retirés,
# minuscules, sur une seule ligne) puis découpé en instructions sur « ; » :
# les règles portent sur une instruction entière, même écrite sur plusieurs lignes.
#
# Refusé :
#   - DROP TABLE / SCHEMA / DATABASE / VIEW / MATERIALIZED VIEW / FUNCTION ;
#   - TRUNCATE ;
#   - ALTER TABLE … DROP … (colonne, avec ou sans le mot COLUMN), sauf
#     DROP CONSTRAINT, DROP DEFAULT et DROP NOT NULL ;
#   - DELETE FROM … sans WHERE ;
#   - DROP POLICY "p" sans CREATE POLICY "p" dans le même fichier.
# Ce script ne lit aucun secret.
set -euo pipefail

dir="${1:-supabase/migrations}"
if [ ! -d "$dir" ]; then
  echo "::error::Dossier de migrations introuvable : $dir"
  exit 2
fi

w='(^|[^a-z0-9_])'   # début de mot
e='([^a-z0-9_]|$)'   # fin de mot

normalize() {
  sed 's/--.*$//' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | tr '\n\t\r' '   ' \
    | sed -E 's#/\*([^*]|\*+[^*/])*\*+/# #g' \
    | tr -s ' '
}

found=0
shopt -s nullglob
for f in "$dir"/*.sql; do
  content="$(normalize "$f")"
  while IFS= read -r stmt; do
    stmt="$(printf '%s' "$stmt" | sed -E 's/^ +//; s/ +$//')"
    [ -z "$stmt" ] && continue
    rule=""
    if printf '%s' "$stmt" | grep -qE "${w}drop (table|schema|database|view|materialized view|function)${e}"; then
      rule="DROP TABLE/SCHEMA/DATABASE/VIEW/FUNCTION"
    elif printf '%s' "$stmt" | grep -qE "${w}truncate${e}"; then
      rule="TRUNCATE"
    elif printf '%s' "$stmt" | grep -qE "^alter table${e}"; then
      rest="$(printf '%s' "$stmt" | sed -E 's/(^|[^a-z0-9_])drop (constraint|default|not null)([^a-z0-9_]|$)/\1\3/g')"
      if printf '%s' "$rest" | grep -qE "${w}drop${e}"; then
        rule="ALTER TABLE … DROP (colonne)"
      fi
    elif printf '%s' "$stmt" | grep -qE "${w}delete from${e}"; then
      if ! printf '%s' "$stmt" | grep -qE "${w}where${e}"; then
        rule="DELETE FROM sans WHERE"
      fi
    elif printf '%s' "$stmt" | grep -qE "^drop policy${e}"; then
      name="$(printf '%s' "$stmt" | sed -E 's/^drop policy (if exists )?("[^"]*"|[a-z0-9_]+).*$/\2/')"
      if ! printf '%s' "$content" | grep -qF "create policy $name "; then
        rule="DROP POLICY $name sans CREATE POLICY $name dans le même fichier"
      fi
    fi
    if [ -n "$rule" ]; then
      echo "::error file=$f::Migration destructive ($rule) : déploiement refusé. Instruction : ${stmt:0:120}"
      found=1
    fi
  done < <(printf '%s\n' "$content" | tr ';' '\n')
done

if [ "$found" -ne 0 ]; then
  exit 1
fi
echo "Aucune migration destructive."
