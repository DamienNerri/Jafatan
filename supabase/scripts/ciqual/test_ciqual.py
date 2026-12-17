"""Tests hors ligne de ciqual.py (JAF-41), sur une petite fixture fictive (fixtures/).

Lancement : python3 -m unittest discover -s supabase/scripts/ciqual -p 'test_*.py'
Les valeurs des fixtures sont des données de test inventées, pas des valeurs Ciqual.
"""

import io
import sys
import unittest
import zipfile
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ciqual  # noqa: E402

FIXTURES = Path(__file__).resolve().parent / "fixtures"
URL = "https://example.test/ciqual_test.zip"


def fixture_zip(const_label_fix=None) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for path in sorted(FIXTURES.glob("*.xml")):
            data = path.read_bytes()
            if const_label_fix and path.name.startswith("const_"):
                data = data.replace(*const_label_fix)
            archive.writestr(f"Table Ciqual test/{path.name}", data)
    return buffer.getvalue()


def source_for(data: bytes, sha=None) -> dict:
    return {
        "dataset": {"id": "test", "title": "Jeu de test", "page": "https://example.test/jeu"},
        "version": "2099",
        "date": "2099-01-02",
        "files": [{"title": "test", "url": URL, "stable_url": URL, "sha256": sha or ciqual.sha256(data), "size": len(data)}],
    }


SELECTION = "alim_code,aisle,unit_weight_g,density_g_per_ml\n102,fruitsVegetables,120,\n101,fruitsVegetables,,1.03\n103,grocery,,\n"


class ParseValueTests(unittest.TestCase):
    def test_traces_is_zero(self):
        self.assertEqual(ciqual.parse_value("traces"), Decimal(0))
        self.assertEqual(ciqual.parse_value(" Traces "), Decimal(0))

    def test_less_than_is_zero(self):
        self.assertEqual(ciqual.parse_value("< 0,5"), Decimal(0))

    def test_decimal_comma(self):
        self.assertEqual(ciqual.parse_value("12,345"), Decimal("12.345"))

    def test_missing_is_none(self):
        self.assertIsNone(ciqual.parse_value("-"))
        self.assertIsNone(ciqual.parse_value(""))
        self.assertIsNone(ciqual.parse_value(None))

    def test_unreadable_fails(self):
        with self.assertRaises(ciqual.CiqualError):
            ciqual.parse_value("beaucoup")


class GenerateTests(unittest.TestCase):
    def run_generate(self, data=None, source=None, selection=SELECTION):
        data = data if data is not None else fixture_zip()
        source = source or source_for(data)
        return ciqual.generate(source, {URL: data}, selection, min_foods=2)

    def test_rows_and_rules(self):
        sql, rows, excluded = self.run_generate()
        self.assertEqual([r["alim_code"] for r in rows], [101, 102])
        legume, fruit = rows
        self.assertEqual(legume["name"], "Légume de test, cru")  # décodage windows-1252
        self.assertEqual(legume["kcal"], Decimal("23.4"))
        self.assertEqual(legume["protein"], Decimal("1.25"))
        self.assertEqual(legume["carbs"], Decimal("0.00"))  # traces
        self.assertEqual(legume["fat"], Decimal("0.00"))  # < 0,5 non échappé
        self.assertEqual(fruit["protein"], Decimal("0.00"))  # &lt; 0,2
        self.assertEqual(fruit["carbs"], Decimal("12.35"))  # arrondi à l'échelle numeric(5,2)
        self.assertEqual(fruit["kcal"], Decimal("52.4"))  # arrondi à l'échelle numeric(6,1)
        self.assertEqual(excluded, [(103, "Aliment incomplet", ["protéines : valeur absente"])])

    def test_sql_content(self):
        sql, _, _ = self.run_generate()
        self.assertIn("(101, 'Légume de test, cru', 'fruitsVegetables', 23.4, 1.25, 0.00, 0.00, null, 1.030, 'Ciqual 2099 (ANSES)')", sql)
        self.assertIn("(102, 'Fruit d''essai , sucré', 'fruitsVegetables', 52.4, 0.00, 12.35, 0.30, 120.00, null, 'Ciqual 2099 (ANSES)')", sql)
        self.assertIn("on conflict (id) do nothing;", sql)
        self.assertIn("Etalab 2.0", sql)
        self.assertIn("ne pas éditer à la main", sql)
        self.assertIn(source_for(fixture_zip())["files"][0]["sha256"], sql)
        self.assertNotIn("Aliment incomplet'", sql)
        body = "\n".join(line for line in sql.splitlines() if not line.startswith("--"))
        self.assertEqual(body.count(";"), 1, "un seul « ; » : celui de fin d'instruction")
        for word in ("update", "delete", "drop", "truncate"):
            self.assertNotIn(word, body.lower())

    def test_out_of_bounds_is_excluded(self):
        data = fixture_zip()
        tables = ciqual.Tables({URL: data})
        tables.values[101]["kcal"] = "901,0"
        rows, excluded = ciqual.build_rows(tables, ciqual.read_selection(SELECTION), min_foods=1)
        self.assertEqual([r["alim_code"] for r in rows], [102])
        self.assertEqual(excluded[0], (101, "Légume de test, cru", ["énergie : 901.0 hors des bornes de la table (0 à 900)"]))

    def test_deterministic(self):
        first, _, _ = self.run_generate()
        second, _, _ = self.run_generate()
        self.assertEqual(first, second)

    def test_wrong_sha_fails(self):
        data = fixture_zip()
        with self.assertRaisesRegex(ciqual.CiqualError, "SHA-256"):
            self.run_generate(data, source_for(data, sha="0" * 64))

    def test_unexpected_label_fails(self):
        data = fixture_zip((b"Glucides (g/100 g)", b"Fibres (g/100 g)"))
        with self.assertRaisesRegex(ciqual.CiqualError, "Libellé inattendu pour le constituant 31000"):
            self.run_generate(data)

    def test_unknown_alim_code_fails(self):
        with self.assertRaisesRegex(ciqual.CiqualError, "alim_code absents du fichier Ciqual : 999"):
            self.run_generate(selection=SELECTION + "999,grocery,,\n")

    def test_minimum_count(self):
        data = fixture_zip()
        with self.assertRaisesRegex(ciqual.CiqualError, "Seulement 2 aliments retenus"):
            ciqual.generate(source_for(data), {URL: data}, SELECTION, min_foods=3)

    def test_selection_errors(self):
        for selection, message in (
            ("alim_code,aisle,unit_weight_g,density_g_per_ml\n101,garage,,\n", "rayon inconnu"),
            ("alim_code,aisle,unit_weight_g,density_g_per_ml\n101,grocery,,\n101,grocery,,\n", "en double"),
            ("alim_code,aisle,unit_weight_g,density_g_per_ml\n101,grocery,0,\n", "non positive"),
            ("alim_code,aisle\n101,grocery\n", "En-tête"),
        ):
            with self.subTest(message=message), self.assertRaisesRegex(ciqual.CiqualError, message):
                self.run_generate(selection=selection)

    def test_missing_table_fails(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("alim_test.xml", (FIXTURES / "alim_test.xml").read_bytes())
        with self.assertRaisesRegex(ciqual.CiqualError, "introuvables"):
            self.run_generate(buffer.getvalue())

    def test_catalog(self):
        tables = ciqual.Tables({URL: fixture_zip()})
        lines = ciqual.render_catalog(tables).splitlines()
        self.assertEqual(lines[0].split("\t")[0], "alim_code")
        self.assertEqual(lines[1].split("\t")[0], "101")
        self.assertEqual(lines[1].split("\t")[-1], "oui")
        self.assertEqual(lines[3].split("\t")[-1], "non")


if __name__ == "__main__":
    unittest.main()
