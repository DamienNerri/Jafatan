#!/usr/bin/env python3
"""JAF-41 : import des données Ciqual (ANSES) dans la table foods.

Python 3 standard, sans dépendance. Lancé par le workflow .github/workflows/ciqual-import.yml
(les runners GitHub ont accès à Internet, pas l'environnement des agents).

Modes :
  discover  Cherche le jeu Ciqual sur l'API data.gouv.fr, retient la ressource XML la plus
            récente, la télécharge et écrit source.json (URL, version, date, SHA-256) et
            catalog.tsv (tous les aliments du fichier, pour choisir la sélection sans deviner).
  generate  Télécharge les fichiers de source.json, vérifie leur SHA-256, extrait les aliments
            de selection.csv et écrit la migration de données (insert idempotent, non destructif).

Règle n°3 de CLAUDE.md : aucune valeur nutritionnelle n'est saisie à la main ni produite par une
IA. Elles sont lues dans le fichier officiel. La migration générée ne s'édite jamais à la main.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import html
import io
import json
import re
import sys
import unicodedata
import urllib.parse
import urllib.request
import zipfile
from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SOURCE_JSON = HERE / "source.json"
CATALOG_TSV = HERE / "catalog.tsv"
SELECTION_CSV = HERE / "selection.csv"
MIGRATION = REPO / "supabase" / "migrations" / "20261217000000_foods_ciqual_data.sql"

API = "https://www.data.gouv.fr/api/1"
DATASET_SLUG = "table-de-composition-nutritionnelle-des-aliments-ciqual"
USER_AGENT = "jafatan-ciqual-import/1.0"

MIN_FOODS = 150
MAX_FOODS = 300

AISLES = (
    "fruitsVegetables", "meatFish", "dairyEggs", "bakery",
    "grocery", "frozen", "drinks", "condiments",
)

# Constituants retenus : const_code Ciqual et contrôle du libellé (normalisé : minuscules,
# sans accents, espaces réduits). Un libellé différent arrête l'import : mieux vaut échouer
# que lire la mauvaise colonne.
CONSTITUENTS = {
    "kcal": (328, ("energie", "1169/2011", "kcal/100 g")),
    "protein": (25000, ("proteines", "jones", "g/100 g")),
    "carbs": (31000, ("glucides", "g/100 g")),
    "fat": (40000, ("lipides", "g/100 g")),
}
CONSTITUENT_LABELS_FR = {"kcal": "énergie", "protein": "protéines", "carbs": "glucides", "fat": "lipides"}

# Échelles et bornes des colonnes de public.foods (migration 20261215000000_foods_ciqual.sql).
SCALES = {"kcal": Decimal("0.1"), "protein": Decimal("0.01"), "carbs": Decimal("0.01"), "fat": Decimal("0.01")}
BOUNDS = {"kcal": Decimal(900), "protein": Decimal(100), "carbs": Decimal(100), "fat": Decimal(100)}


class CiqualError(Exception):
    """Erreur d'import : le message est affiché tel quel et le script s'arrête (code 1)."""


# ---------------------------------------------------------------------------
# Lecture des fichiers XML Ciqual
# ---------------------------------------------------------------------------

def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def normalize_label(text: str) -> str:
    text = unicodedata.normalize("NFKD", text)
    text = "".join(c for c in text if not unicodedata.combining(c))
    return re.sub(r"\s+", " ", text).strip().lower()


def decode_xml(data: bytes) -> str:
    """Décode un fichier XML selon l'encodage déclaré dans son en-tête (UTF-8 par défaut)."""
    if data.startswith(b"\xef\xbb\xbf"):
        data = data[3:]
    match = re.match(rb'\s*<\?xml[^>]*encoding\s*=\s*["\']([A-Za-z0-9._-]+)["\']', data)
    encoding = match.group(1).decode("ascii") if match else "utf-8"
    try:
        return data.decode(encoding)
    except (LookupError, UnicodeDecodeError) as exc:
        raise CiqualError(f"Décodage impossible avec l'encodage déclaré « {encoding} » : {exc}") from exc


_FIELD = re.compile(r"<([A-Za-z_][\w.-]*)\s*>(.*?)</\1\s*>|<([A-Za-z_][\w.-]*)\s*/>", re.S)


def parse_records(text: str, tag: str) -> list[dict[str, str]]:
    """Lit les enregistrements plats <TAG><champ>valeur</champ>…</TAG> d'un fichier Ciqual.

    Lecture par expressions régulières plutôt que par un parseur XML strict : les fichiers
    Ciqual contiennent des teneurs comme « < 0,5 » qui ne sont pas toujours échappées.
    """
    records = []
    for body in re.findall(rf"<{tag}\s*>(.*?)</{tag}\s*>", text, re.S | re.I):
        record = {}
        for name, value, empty in _FIELD.findall(body):
            if empty:
                record[empty.lower()] = ""
            else:
                record[name.lower()] = re.sub(r"\s+", " ", html.unescape(value)).strip()
        records.append(record)
    return records


def expand_files(files: dict[str, bytes]) -> dict[str, bytes]:
    """Ouvre les archives zip (éventuellement imbriquées) et renvoie {nom de base: contenu}."""
    out: dict[str, bytes] = {}
    for name, data in files.items():
        if data[:4] == b"PK\x03\x04":
            with zipfile.ZipFile(io.BytesIO(data)) as archive:
                inner = {
                    info.filename: archive.read(info)
                    for info in archive.infolist()
                    if not info.is_dir() and not Path(info.filename).name.startswith(".")
                    and "__macosx" not in info.filename.lower()
                }
            out.update(expand_files(inner))
        else:
            out[Path(urllib.parse.unquote(name)).name] = data
    return out


def find_table(files: dict[str, bytes], prefix: str, exclude: tuple[str, ...] = ()) -> bytes | None:
    """Trouve le fichier XML dont le nom commence par prefix (ex. « compo_2020_07_07.xml »)."""
    candidates = sorted(
        name for name in files
        if name.lower().endswith(".xml")
        and name.lower().startswith(prefix)
        and not any(name.lower().startswith(e) for e in exclude)
    )
    if len(candidates) > 1:
        raise CiqualError(f"Plusieurs fichiers « {prefix}* » dans la source : {', '.join(candidates)}")
    return files[candidates[0]] if candidates else None


class Tables:
    """Les tables Ciqual utiles : aliments, groupes, constituants et teneurs."""

    def __init__(self, files: dict[str, bytes]):
        files = expand_files(files)
        alim = find_table(files, "alim_", exclude=("alim_grp",))
        compo = find_table(files, "compo_")
        const = find_table(files, "const_")
        grp = find_table(files, "alim_grp")
        missing = [n for n, d in (("alim_*.xml", alim), ("compo_*.xml", compo), ("const_*.xml", const)) if d is None]
        if missing:
            raise CiqualError(
                f"Fichiers XML Ciqual introuvables : {', '.join(missing)}. "
                f"Fichiers présents : {', '.join(sorted(files)) or 'aucun'}"
            )
        self.alims: dict[int, dict[str, str]] = {}
        for rec in parse_records(decode_xml(alim), "ALIM"):
            self.alims[int(rec["alim_code"])] = rec
        self.consts: dict[int, str] = {
            int(rec["const_code"]): rec.get("const_nom_fr", "")
            for rec in parse_records(decode_xml(const), "CONST")
        }
        self.groups: dict[tuple[str, str, str], str] = {}
        if grp is not None:
            for rec in parse_records(decode_xml(grp), "ALIM_GRP"):
                key = (rec.get("alim_grp_code", ""), rec.get("alim_ssgrp_code", ""), rec.get("alim_ssssgrp_code", ""))
                names = [rec.get(k, "") for k in ("alim_grp_nom_fr", "alim_ssgrp_nom_fr", "alim_ssssgrp_nom_fr")]
                self.groups[key] = " > ".join(n for n in names if n and n != "-")
        self.const_codes = self._check_constituents()
        wanted = {code: key for key, code in self.const_codes.items()}
        self.values: dict[int, dict[str, str]] = {}
        for rec in parse_records(decode_xml(compo), "COMPO"):
            key = wanted.get(int(rec["const_code"]))
            if key is not None:
                self.values.setdefault(int(rec["alim_code"]), {})[key] = rec.get("teneur", "")
        if not self.alims or not self.values:
            raise CiqualError("Fichier Ciqual vide ou illisible (aucun aliment ou aucune teneur lue).")

    def _check_constituents(self) -> dict[str, int]:
        codes = {}
        for key, (code, words) in CONSTITUENTS.items():
            label = self.consts.get(code)
            if label is None:
                raise CiqualError(f"Constituant {code} ({CONSTITUENT_LABELS_FR[key]}) absent de const_*.xml")
            normalized = normalize_label(label)
            if not all(w in normalized for w in words):
                raise CiqualError(
                    f"Libellé inattendu pour le constituant {code} ({CONSTITUENT_LABELS_FR[key]}) : « {label} »"
                )
            codes[key] = code
        return codes

    def group_name(self, rec: dict[str, str]) -> str:
        key = (rec.get("alim_grp_code", ""), rec.get("alim_ssgrp_code", ""), rec.get("alim_ssssgrp_code", ""))
        return self.groups.get(key, "")


def parse_value(raw: str | None) -> Decimal | None:
    """Teneur Ciqual → Decimal. « traces » et « < x » → 0 ; absente ou « - » → None."""
    if raw is None:
        return None
    text = raw.strip()
    if text in ("", "-"):
        return None
    if text.lower() == "traces":
        return Decimal(0)
    if text.startswith("<"):
        return Decimal(0)
    try:
        return Decimal(text.replace(",", ".").replace(" ", ""))
    except InvalidOperation as exc:
        raise CiqualError(f"Teneur illisible : « {raw} »") from exc


# ---------------------------------------------------------------------------
# Sélection et génération de la migration
# ---------------------------------------------------------------------------

def read_selection(text: str) -> list[dict[str, object]]:
    rows = []
    seen = set()
    reader = csv.DictReader(io.StringIO(text))
    expected = ["alim_code", "aisle", "unit_weight_g", "density_g_per_ml"]
    if reader.fieldnames != expected:
        raise CiqualError(f"En-tête de selection.csv attendu : {','.join(expected)}")
    for line, rec in enumerate(reader, start=2):
        try:
            code = int(rec["alim_code"])
        except (TypeError, ValueError) as exc:
            raise CiqualError(f"selection.csv ligne {line} : alim_code illisible") from exc
        if code in seen:
            raise CiqualError(f"selection.csv ligne {line} : alim_code {code} en double")
        seen.add(code)
        if rec["aisle"] not in AISLES:
            raise CiqualError(f"selection.csv ligne {line} : rayon inconnu « {rec['aisle']} »")
        rows.append({
            "alim_code": code,
            "aisle": rec["aisle"],
            "unit_weight_g": _optional_positive(rec["unit_weight_g"], Decimal("0.01"), line),
            "density_g_per_ml": _optional_positive(rec["density_g_per_ml"], Decimal("0.001"), line),
        })
    return rows


def _optional_positive(text: str | None, scale: Decimal, line: int) -> Decimal | None:
    if text is None or text.strip() == "":
        return None
    try:
        value = Decimal(text.strip())
    except InvalidOperation as exc:
        raise CiqualError(f"selection.csv ligne {line} : nombre illisible « {text} »") from exc
    if value <= 0:
        raise CiqualError(f"selection.csv ligne {line} : valeur non positive « {text} »")
    return value.quantize(scale, rounding=ROUND_HALF_UP)


def build_rows(tables: Tables, selection: list[dict[str, object]], min_foods: int = MIN_FOODS):
    """Renvoie (lignes retenues triées par alim_code, aliments écartés avec leurs raisons).

    Écarté : valeur absente, ou valeur hors des bornes des contraintes de public.foods
    (ex. une huile à 901 kcal pour 100 g alors que la colonne accepte 0 à 900)."""
    unknown = sorted(s["alim_code"] for s in selection if s["alim_code"] not in tables.alims)
    if unknown:
        raise CiqualError(f"alim_code absents du fichier Ciqual : {', '.join(map(str, unknown))}")
    rows, excluded = [], []
    for sel in sorted(selection, key=lambda s: s["alim_code"]):
        code = sel["alim_code"]
        name = tables.alims[code].get("alim_nom_fr", "")
        if not name:
            raise CiqualError(f"Aliment {code} sans nom dans le fichier Ciqual")
        raw = tables.values.get(code, {})
        values, reasons = {}, []
        for key in CONSTITUENTS:
            value = parse_value(raw.get(key))
            if value is None:
                reasons.append(f"{CONSTITUENT_LABELS_FR[key]} : valeur absente")
                continue
            value = value.quantize(SCALES[key], rounding=ROUND_HALF_UP)
            if not Decimal(0) <= value <= BOUNDS[key]:
                reasons.append(f"{CONSTITUENT_LABELS_FR[key]} : {value} hors des bornes de la table (0 à {BOUNDS[key]})")
                continue
            values[key] = value
        if reasons:
            excluded.append((code, name, reasons))
            continue
        rows.append({**sel, "name": name, **values})
    if len(rows) < min_foods:
        raise CiqualError(f"Seulement {len(rows)} aliments retenus (minimum {min_foods}).")
    if len(rows) > MAX_FOODS:
        raise CiqualError(f"{len(rows)} aliments retenus (maximum {MAX_FOODS}).")
    return rows, excluded


def sql_text(value: str) -> str:
    # Pas de « ; » dans les valeurs : la garde anti-migrations destructrices découpe sur « ; ».
    return "'" + value.replace(";", ",").replace("'", "''") + "'"


def sql_number(value: Decimal | None) -> str:
    return "null" if value is None else format(value, "f")


def render_migration(source: dict, rows: list[dict], excluded: list) -> str:
    label = f"Ciqual {source['version']} (ANSES)"
    lines = [
        "-- JAF-41 : données Ciqual de la table foods.",
        "--",
        "-- FICHIER GÉNÉRÉ par supabase/scripts/ciqual/ciqual.py (workflow ciqual-import) : ne pas éditer à la main.",
        "-- Source : table de composition nutritionnelle des aliments Ciqual, ANSES.",
        f"-- Version : {source['version']} ; date : {source['date']}.",
        f"-- Jeu de données : {source['dataset']['page']}",
    ]
    for f in source["files"]:
        lines.append(f"-- Fichier : {f['url']}")
        lines.append(f"--   SHA-256 : {f['sha256']}")
    lines += [
        "-- Licence ouverte Etalab 2.0 : redistribution autorisée avec mention de la source (ANSES, table Ciqual).",
        "-- Valeurs pour 100 g lues dans le fichier officiel, jamais saisies à la main ni générées par une IA.",
        "-- Règles : « traces » ou « < x » → 0 ; valeur absente ou hors des bornes de la table → aliment écarté.",
        "-- Rayon, poids unitaire et densité : hors Ciqual, voir supabase/README.md.",
        f"-- Aliments retenus : {len(rows)}.",
    ]
    if excluded:
        lines.append("-- Aliments de la sélection écartés :")
        for code, name, reasons in excluded:
            lines.append(f"--   {code} {name} ({' ; '.join(reasons)})")
    lines += [
        "-- Insertion idempotente et non destructive : un aliment déjà présent n'est pas modifié.",
        "",
        "insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g,",
        "                          fat_g_per_100g, unit_weight_g, density_g_per_ml, source)",
        "values",
    ]
    values = [
        "  ({id}, {name}, {aisle}, {kcal}, {protein}, {carbs}, {fat}, {unit}, {density}, {source})".format(
            id=r["alim_code"], name=sql_text(r["name"]), aisle=sql_text(r["aisle"]),
            kcal=sql_number(r["kcal"]), protein=sql_number(r["protein"]),
            carbs=sql_number(r["carbs"]), fat=sql_number(r["fat"]),
            unit=sql_number(r["unit_weight_g"]), density=sql_number(r["density_g_per_ml"]),
            source=sql_text(label),
        )
        for r in rows
    ]
    lines.append(",\n".join(values))
    lines.append("on conflict (id) do nothing;")
    return "\n".join(lines) + "\n"


def verify_files(source: dict, downloaded: dict[str, bytes]) -> None:
    for f in source["files"]:
        actual = sha256(downloaded[f["url"]])
        if actual != f["sha256"]:
            raise CiqualError(
                f"Empreinte SHA-256 différente pour {f['url']} : attendu {f['sha256']}, obtenu {actual}. "
                "Le fichier officiel a changé : import arrêté."
            )


def generate(source: dict, downloaded: dict[str, bytes], selection_text: str, min_foods: int = MIN_FOODS):
    verify_files(source, downloaded)
    tables = Tables({f["url"]: downloaded[f["url"]] for f in source["files"]})
    rows, excluded = build_rows(tables, read_selection(selection_text), min_foods)
    return render_migration(source, rows, excluded), rows, excluded


def render_catalog(tables: Tables) -> str:
    out = io.StringIO()
    writer = csv.writer(out, delimiter="\t", lineterminator="\n")
    writer.writerow(["alim_code", "alim_nom_fr", "alim_grp_code", "alim_ssgrp_code", "alim_ssssgrp_code",
                     "groupe", "valeurs_completes"])
    for code in sorted(tables.alims):
        rec = tables.alims[code]
        raw = tables.values.get(code, {})
        complete = all(parse_value(raw.get(k)) is not None for k in CONSTITUENTS)
        writer.writerow([code, rec.get("alim_nom_fr", ""), rec.get("alim_grp_code", ""),
                         rec.get("alim_ssgrp_code", ""), rec.get("alim_ssssgrp_code", ""),
                         tables.group_name(rec), "oui" if complete else "non"])
    return out.getvalue()


# ---------------------------------------------------------------------------
# Réseau (data.gouv.fr) : uniquement dans la CI
# ---------------------------------------------------------------------------

def http_get(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=300) as response:
        return response.read()


def find_datasets() -> list[dict]:
    """Jeux Ciqual publiés par l'ANSES sur data.gouv.fr (le jeu de référence d'abord)."""
    datasets: list[dict] = []
    try:
        datasets.append(json.loads(http_get(f"{API}/datasets/{DATASET_SLUG}/")))
    except Exception as exc:  # noqa: BLE001 - repli sur la recherche
        print(f"Jeu « {DATASET_SLUG} » non trouvé directement ({exc}).")
    try:
        found = json.loads(http_get(f"{API}/datasets/?q=ciqual&page_size=50"))
    except Exception as exc:  # noqa: BLE001
        print(f"Recherche « ciqual » impossible ({exc}).")
        found = {}
    for ds in found.get("data", []):
        org = normalize_label((ds.get("organization") or {}).get("name", ""))
        official = "anses" in org or "securite sanitaire" in org
        print(f"  jeu trouvé : {ds.get('title')} | {org or 'sans organisation'} | {ds.get('page')}")
        if official and "ciqual" in normalize_label(ds.get("title", "")):
            if all(d.get("id") != ds.get("id") for d in datasets):
                datasets.append(ds)
    if not datasets:
        raise CiqualError("Jeu de données Ciqual de l'ANSES introuvable sur data.gouv.fr.")
    return datasets


def _resource_date(r: dict) -> str:
    return (r.get("last_modified") or r.get("created_at") or "")[:10]


def _text(r: dict) -> str:
    return normalize_label(f"{r.get('title', '')} {r.get('format', '')} {urllib.parse.unquote(r.get('url', ''))}")


def _candidates(datasets: list[dict]) -> list[tuple[dict, list[dict]]]:
    """Sources possibles, de la plus probable à la moins probable : zip XML (le plus récent et en
    français d'abord), autre zip, puis jeu de fichiers XML séparés."""
    ordered: list[tuple[dict, list[dict]]] = []
    for ds in datasets:
        seen, resources = set(), []
        for r in sorted(ds.get("resources", []), key=lambda r: ("francais" not in _text(r),)):
            if r.get("url") and r["url"] not in seen:
                seen.add(r["url"])
                resources.append(r)
        resources.sort(key=_resource_date, reverse=True)
        zips = [r for r in resources if "zip" in _text(r)]
        ordered += [(ds, [r]) for r in zips if "xml" in _text(r)]
        ordered += [(ds, [r]) for r in zips if "xml" not in _text(r)]
        xmls = [r for r in resources if "xml" in _text(r) and "zip" not in _text(r)]
        picked = []
        for kind in ("alim", "compo", "const"):
            match = next((r for r in xmls if kind in _text(r) and not (kind == "alim" and "grp" in _text(r))), None)
            if match:
                picked.append(match)
        grp = next((r for r in xmls if "alim" in _text(r) and "grp" in _text(r)), None)
        if len(picked) == 3:
            ordered.append((ds, picked + ([grp] if grp else [])))
    ordered.sort(key=lambda c: max(_resource_date(r) for r in c[1]), reverse=True)
    return ordered


def _download_urls(r: dict) -> list[tuple[str, str]]:
    """Adresses essayées pour une ressource : l'adresse officielle, le lien stable data.gouv.fr,
    puis la copie brute (« id_ ») du même fichier officiel archivée par Internet Archive."""
    urls = [(r["url"], "adresse officielle de la ressource")]
    urls.append((f"https://www.data.gouv.fr/fr/datasets/r/{r['id']}", "lien stable data.gouv.fr"))
    if r.get("latest") and r["latest"] not in (u for u, _ in urls):
        urls.append((r["latest"], "lien « latest » data.gouv.fr"))
    stamp = _resource_date(r).replace("-", "") or "2020"
    urls.append((f"https://web.archive.org/web/{stamp}id_/{r['url']}",
                 "copie brute du fichier officiel archivée par Internet Archive (adresse officielle hors ligne)"))
    return urls


def _check_published_checksum(r: dict, data: bytes) -> str | None:
    """Compare à l'empreinte publiée par data.gouv.fr si elle existe. Renvoie un texte ou None."""
    checksum = r.get("checksum") or {}
    kind, value = (checksum.get("type") or "").lower(), (checksum.get("value") or "").lower()
    if kind not in ("sha1", "sha256", "md5") or not value:
        return None
    actual = hashlib.new(kind, data).hexdigest()
    if actual != value:
        raise CiqualError(f"Empreinte {kind} publiée par data.gouv.fr différente : {value} != {actual}")
    return f"{kind} {value} (publiée par data.gouv.fr, vérifiée)"


def _download(r: dict, validate: bool, errors: list[str]) -> tuple[str, str, bytes] | None:
    """Télécharge une ressource à la première adresse qui répond. Avec validate (source d'un seul
    fichier), le contenu doit être un fichier Ciqual lisible, sinon l'adresse suivante est essayée."""
    for url, via in _download_urls(r):
        try:
            data = http_get(url)
            if validate:
                Tables({url: data})
        except Exception as exc:  # noqa: BLE001 - adresse suivante
            errors.append(f"{url} : {exc}")
            print(f"  échec : {url} : {exc}")
            continue
        return url, via, data
    return None


def _version_and_date(dataset: dict, resources: list[dict]) -> tuple[str, str]:
    texts = [urllib.parse.unquote(f"{r.get('title', '')} {r.get('url', '')}") for r in resources]
    version = None
    for t in texts + [dataset.get("title", "")]:
        m = re.search(r"ciqual\D{0,12}(20\d\d)", t, re.I)
        if m:
            version = m.group(1)
            break
    date = None
    for t in texts:
        m = re.search(r"(20\d\d)[ _.-](\d\d)[ _.-](\d\d)", t)
        if m:
            date = f"{m.group(1)}-{m.group(2)}-{m.group(3)}"
            break
    date = date or _resource_date(resources[0])
    return version or date[:4], date


def discover() -> None:
    datasets = find_datasets()
    for ds in datasets:
        print(f"Jeu de données : {ds.get('title')} — {ds.get('page')}")
        for r in ds.get("resources", []):
            print(f"  ressource : {r.get('title')} | {r.get('format')} | {_resource_date(r)} | {r.get('url')}"
                  f" | checksum {r.get('checksum')}")
    errors: list[str] = []
    for dataset, resources in _candidates(datasets):
        got = []
        for r in resources:
            result = _download(r, len(resources) == 1, errors)
            if result is None:
                break
            got.append((r, *result))
        if len(got) != len(resources):
            continue
        try:
            tables = Tables({url: data for _, url, _, data in got})
            checks = [_check_published_checksum(r, data) for r, _, _, data in got]
        except CiqualError as exc:
            errors.append(str(exc))
            continue
        page = dataset.get("page") or f"https://www.data.gouv.fr/fr/datasets/{dataset.get('slug', DATASET_SLUG)}/"
        version, date = _version_and_date(dataset, resources)
        source = {
            "dataset": {"id": dataset.get("id"), "title": dataset.get("title"), "page": page},
            "version": version,
            "date": date,
            "files": [
                {
                    "title": r.get("title"),
                    "official_url": r["url"],
                    "stable_url": f"https://www.data.gouv.fr/fr/datasets/r/{r['id']}",
                    "url": url,
                    "via": via,
                    "published_checksum": check,
                    "sha256": sha256(data),
                    "size": len(data),
                }
                for (r, url, via, data), check in zip(got, checks)
            ],
        }
        SOURCE_JSON.write_text(json.dumps(source, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        CATALOG_TSV.write_text(render_catalog(tables), encoding="utf-8")
        print(f"Source retenue : Ciqual {version} ({date}), {len(tables.alims)} aliments, via {got[0][2]}.")
        print("Constituants :")
        for code in sorted(tables.consts):
            print(f"  {code}\t{tables.consts[code]}")
        return
    raise CiqualError("Aucune ressource XML Ciqual exploitable. " + " | ".join(errors or ["aucune ressource zip ou XML"]))


def generate_from_network() -> None:
    if not SOURCE_JSON.exists():
        raise CiqualError("source.json absent : lancer d'abord la phase « discover ».")
    if not SELECTION_CSV.exists():
        raise CiqualError("selection.csv absent : choisir les aliments dans catalog.tsv.")
    source = json.loads(SOURCE_JSON.read_text(encoding="utf-8"))
    downloaded = {f["url"]: http_get(f["url"]) for f in source["files"]}
    sql, rows, excluded = generate(source, downloaded, SELECTION_CSV.read_text(encoding="utf-8"))
    MIGRATION.write_text(sql, encoding="utf-8")
    print(f"Migration écrite : {MIGRATION.relative_to(REPO)} ({len(rows)} aliments).")
    for code, name, reasons in excluded:
        print(f"  écarté : {code} {name} ({' ; '.join(reasons)})")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=("discover", "generate"))
    args = parser.parse_args(argv)
    try:
        discover() if args.mode == "discover" else generate_from_network()
    except CiqualError as exc:
        print(f"::error::{exc}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
