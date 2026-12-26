"""Tests for build_cnf.py on a small made-up CNF in the 2026 format. Run:

    python3 tools/test_build_cnf.py
"""

import datetime
import os
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cnf  # noqa: E402

# Written as UTF-8 with a byte-order mark, like the real files.
FILES = {
    "Food_Name.csv": "Food_Code,Food_Description_EN,Food_Description_FR\n"
                     "1,\"Apple, raw, with skin\",\"Pomme, crue, avec pelure\"\n"
                     "2,\"Egg, whole, raw, fresh\",\"Oeuf, entier, cru, frais\"\n"
                     "3,\"Pâté, chicken liver, canned\",\"Pâté\"\n"
                     "4,\"Water, tap\",\"Eau\"\n",
    "Nutrient_Name.csv": "Nutrient_Code,Nutrient_Symbol,Nutrient_Name_EN\n"
                         "203,PROCNT,Protein\n204,FAT,Fat (total lipids)\n"
                         "205,CHOCDF,\"Carbohydrate, total (by difference)\"\n208,ENERC_KCAL,Energy (kilocalories)\n"
                         "268,ENERC_KJ,Energy (kilojoules)\n"
                         "606,FASAT,\"Fatty acids, saturated, total\"\n605,FATRN,\"Fatty acids, trans, total\"\n"
                         "291,FIBTG,\"Fibre, total dietary\"\n269,SUGAR,\"Sugars, total\"\n601,CHOLE,Cholesterol\n"
                         "307,NA,Sodium\n306,K,Potassium\n301,CA,Calcium\n303,FE,Iron\n"
                         "320,RAE,Retinol activity equivalents\n328,D3+D2-µg,Vitamin D (D2 + D3)\n"
                         "401,VITC,Vitamin C\n435,DFE,Dietary folate equivalents\n418,B12,Vitamin B-12\n",
    "Nutrient_Amount.csv": "Food_Code,Nutrient_Code,Nutrient_Amount,STD_Error\n"
                           "1,208,52,0\n1,203,0.26,0\n1,204,0.17,0\n1,205,13.81,0\n1,268,218,0\n"
                           "1,291,2.4,0\n1,307,1,0\n1,306,107,0\n1,401,4.6,0\n1,435,3,0\n"
                           "2,208,143,0\n2,203,12.56,0\n2,204,9.51,0\n"
                           "3,208,201,0\n3,204,13,0\n"
                           "4,203,0,0\n",
    "Measure_Name.csv": "Measure_Code,Measure_Description_and_Unit_EN\n"
                        "1,1 medium fruit (7cm dia)\n2,250 ml slices\n3,1 large\n4,core and stem\n5,amount to make 250ml\n",
    "Measure_Weight_Conversion.csv": "Food_Code,Measure_Type_Code,Measure_Code,Measure_Weight_Conversion\n"
                                     "1,6,1,182\n1,6,2,115.179\n1,3,4,10\n1,9,5,21.959\n2,6,3,50\n4,6,2,237\n",
}


class BuildCNFTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.csv_dir = os.path.join(self.folder.name, "csv")
        os.mkdir(self.csv_dir)
        for name, text in FILES.items():
            self.write(name, text)
        self.aliases = os.path.join(self.folder.name, "aliases.csv")
        with open(self.aliases, "w", encoding="utf-8") as handle:
            handle.write("term,food_id\n# a comment line\negg,2\n")
        self.out = os.path.join(self.folder.name, "out", "cnf.sqlite")

    def tearDown(self):
        self.folder.cleanup()

    def write(self, name, text):
        with open(os.path.join(self.csv_dir, name), "w", encoding="utf-8-sig") as handle:
            handle.write(text)

    def build(self, **options):
        return build_cnf.build(self.csv_dir, self.aliases, self.out, min_foods=1,
                               today=datetime.date(2026, 12, 8), **options)

    def test_builds_every_table(self):
        counts = self.build()
        self.assertEqual(counts, {"foods": 3, "skipped": 1, "measures": 3, "aliases": 1})
        db = sqlite3.connect(self.out)
        self.assertEqual(db.execute("PRAGMA journal_mode").fetchone()[0], "delete")
        self.assertEqual(db.execute("SELECT name, kcal, protein, fat, carbs FROM cnf_food WHERE id = 3").fetchone(),
                         ("Pâté, chicken liver, canned", 201.0, None, 13.0, None))
        self.assertEqual(db.execute("SELECT key, value FROM cnf_meta ORDER BY key").fetchall(),
                         [("built_at", "2026-12-08"), ("edition", "CNF 2026")])
        self.assertEqual(db.execute(
            "SELECT food_id FROM cnf_search WHERE cnf_search MATCH '\"pate\"*'").fetchall(), [(3,)])
        self.assertEqual(db.execute(
            "SELECT kind FROM cnf_search WHERE cnf_search MATCH '\"egg\"' ORDER BY kind").fetchall(),
            [("alias",), ("name",)])

    def test_label_nutrients_in_app_units(self):
        self.build()
        db = sqlite3.connect(self.out)
        self.assertEqual(db.execute(
            "SELECT fibre, sodium, potassium, iron, saturated_fat, vitamin_c, folate, vitamin_b12"
            " FROM cnf_food WHERE id = 1").fetchone(),
            (2.4, 1.0, 107.0, None, None, 4.6, 3.0, None))

    def test_only_eaten_portions_in_grams(self):
        self.build()
        db = sqlite3.connect(self.out)
        # Refuse ("core and stem") and yield ("amount to make") rows are left out.
        self.assertEqual(db.execute("SELECT label, grams FROM cnf_measure WHERE food_id = 1 ORDER BY rowid").fetchall(),
                         [("1 medium fruit (7cm dia)", 182.0), ("250 ml slices", 115.18)])

    def test_food_without_energy_is_skipped_with_its_measures(self):
        self.build()
        db = sqlite3.connect(self.out)
        self.assertIsNone(db.execute("SELECT 1 FROM cnf_food WHERE id = 4").fetchone())
        self.assertIsNone(db.execute("SELECT 1 FROM cnf_measure WHERE food_id = 4").fetchone())

    def test_missing_column_names_it(self):
        self.write("Measure_Name.csv", "Measure_Code,Description\n1,1 medium\n")
        with self.assertRaisesRegex(build_cnf.BuildError, "Measure_Description_and_Unit_EN"):
            self.build()

    def test_missing_nutrient_names_it(self):
        self.write("Nutrient_Name.csv", "Nutrient_Code,Nutrient_Name_EN\n203,Protein\n")
        with self.assertRaisesRegex(build_cnf.BuildError, "ENERGY"):
            self.build()

    def test_alias_to_missing_food_fails_and_keeps_old_output(self):
        self.build()
        before = os.path.getmtime(self.out)
        with open(self.aliases, "w", encoding="utf-8") as handle:
            handle.write("term,food_id\nwater,4\n")
        with self.assertRaisesRegex(build_cnf.BuildError, "water -> 4"):
            self.build()
        self.assertEqual(os.path.getmtime(self.out), before)
        self.assertEqual(sorted(os.listdir(os.path.dirname(self.out))), ["cnf.sqlite"])

    def test_too_few_foods_fails(self):
        with self.assertRaisesRegex(build_cnf.BuildError, "at least 5000"):
            build_cnf.build(self.csv_dir, self.aliases, self.out)
        self.assertFalse(os.path.exists(self.out))


if __name__ == "__main__":
    unittest.main()
