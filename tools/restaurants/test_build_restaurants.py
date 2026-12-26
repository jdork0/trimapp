"""Tests for build_restaurants.py on small made-up CSVs. Run:

    python3 tools/restaurants/test_build_restaurants.py
"""

import csv
import datetime
import os
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_restaurants  # noqa: E402
from build_restaurants import BuildError  # noqa: E402
from common import COLUMNS  # noqa: E402

BURGER = {"category": "Burgers", "item": "Angus Burger", "serving_g": "157", "kcal": "410", "fat_g": "23",
          "sat_fat_g": "6", "carbs_g": "32", "protein_g": "18", "sodium_mg": "700", "calcium_mg": "75",
          "allergens": "Soy, Wheat"}
FRIES = {"category": "Sides", "item": "Fries", "serving_g": "114", "kcal": "320", "fat_g": "13",
         "carbs_g": "48", "protein_g": "4", "calcium_dv": "2"}


class BuildRestaurantsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name
        os.mkdir(os.path.join(self.dir, "data"))
        self.out = os.path.join(self.dir, "out", "restaurants.sqlite")
        self.write_manifest([["harveys", "Harvey's", "https://example.org", "2026"]])
        self.write_data("harveys", [BURGER, FRIES])

    def tearDown(self):
        self.tmp.cleanup()

    def write_manifest(self, rows):
        with open(os.path.join(self.dir, "restaurants.csv"), "w", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(["id", "name", "source", "edition"])
            writer.writerows(rows)

    def write_data(self, restaurant_id, rows, columns=COLUMNS):
        with open(os.path.join(self.dir, "data", f"{restaurant_id}.csv"), "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=columns)
            writer.writeheader()
            for row in rows:
                writer.writerow({column: row.get(column, "") for column in columns})

    def build(self):
        return build_restaurants.build(self.dir, self.out, today=datetime.date(2026, 12, 9))

    def query(self, sql, *args):
        connection = sqlite3.connect(self.out)
        try:
            return connection.execute(sql, args).fetchall()
        finally:
            connection.close()

    def test_keeps_every_value_and_leaves_unreported_ones_null(self):
        counts, warnings = self.build()
        self.assertEqual(counts, {"Harvey's": 2})
        self.assertEqual(warnings, [])
        row = self.query(
            "SELECT restaurant_id, category, serving_g, kcal, fat_g, sat_fat_g, trans_fat_g, sodium_mg, calcium_mg,"
            " calcium_dv, allergens, note FROM restaurant_item WHERE name = 'Angus Burger'")[0]
        self.assertEqual(row, ("harveys", "Burgers", 157, 410, 23, 6, None, 700, 75, None, "Soy, Wheat", None))
        self.assertEqual(self.query("SELECT calcium_mg, calcium_dv FROM restaurant_item WHERE name = 'Fries'"),
                         [(None, 2)])
        self.assertEqual(self.query("SELECT * FROM restaurant"),
                         [("harveys", "Harvey's", "https://example.org", "2026")])
        self.assertEqual(self.query("SELECT value FROM restaurant_meta WHERE key = 'built_at'"), [("2026-12-09",)])
        self.assertEqual(self.query("PRAGMA journal_mode"), [("delete",)])

    def test_search_finds_the_restaurant_with_or_without_its_apostrophe(self):
        self.build()
        for match in ['"harveys"* "angus"*', '"harvey\'s"* "angus"*', '"burg"*', '"sides"*']:
            hits = self.query(
                "SELECT i.name FROM restaurant_search JOIN restaurant_item i ON i.id = restaurant_search.rowid"
                " WHERE restaurant_search MATCH ?", match)
            self.assertEqual(len(hits), 1, match)

    def test_warns_when_calories_dont_match_the_macros(self):
        self.write_data("harveys", [dict(BURGER, kcal="900")])
        _, warnings = self.build()
        self.assertEqual(len(warnings), 1)
        self.assertIn("Angus Burger", warnings[0])

    def test_refuses_bad_input_and_leaves_the_output_alone(self):
        os.makedirs(os.path.dirname(self.out))
        with open(self.out, "w") as handle:
            handle.write("old")
        cases = {
            "negative": lambda: self.write_data("harveys", [dict(BURGER, fat_g="-1")]),
            "not a number": lambda: self.write_data("harveys", [dict(BURGER, fat_g="n/a")]),
            "no kcal": lambda: self.write_data("harveys", [dict(BURGER, kcal="")]),
            "zero serving": lambda: self.write_data("harveys", [dict(BURGER, serving_g="0")]),
            "no name": lambda: self.write_data("harveys", [dict(BURGER, item=" ")]),
            "repeated name": lambda: self.write_data("harveys", [BURGER, dict(BURGER, item="angus burger")]),
            "empty": lambda: self.write_data("harveys", []),
            "missing column": lambda: self.write_data("harveys", [BURGER], columns=COLUMNS[:-1]),
            "unlisted CSV": lambda: self.write_data("subway", [FRIES]),
            "missing CSV": lambda: self.write_manifest(
                [["harveys", "Harvey's", "x", "2026"], ["wendys", "Wendy's", "x", "2026"]]),
        }
        for name, setup in cases.items():
            with self.subTest(name):
                for file in os.listdir(os.path.join(self.dir, "data")):
                    os.remove(os.path.join(self.dir, "data", file))
                self.write_manifest([["harveys", "Harvey's", "https://example.org", "2026"]])
                self.write_data("harveys", [BURGER, FRIES])
                setup()
                with self.assertRaises(BuildError):
                    self.build()
                with open(self.out) as handle:
                    self.assertEqual(handle.read(), "old")
                self.assertEqual(os.listdir(os.path.dirname(self.out)), ["restaurants.sqlite"])


if __name__ == "__main__":
    unittest.main()
