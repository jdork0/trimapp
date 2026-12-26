"""Tests for build_off.py on a small made-up export. Run:

    python3 tools/test_build_off.py
"""

import gzip
import os
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_off  # noqa: E402

# The real export has about 200 columns; these are enough, in another order.
HEADER = ["code", "url", "product_name", "brands", "quantity", "countries_tags", "serving_size",
          "serving_quantity", "energy-kj_100g", "energy-kcal_100g", "energy_100g", "fat_100g",
          "carbohydrates_100g", "proteins_100g"] + [
    key for _, keys in build_off.NUTRIENT_COLUMNS for key in keys]


def row(code, name="Peanut butter", brands="Kraft,Kraft Heinz", countries="en:canada,en:united-states",
        kcal="600", kj="", energy="", quantity="500 g", serving_size="1 tbsp (15 g)", serving_quantity="15",
        fat="50", carbs="20", protein="25", nutrients=None):
    values = {
        "code": code, "url": "https://example.org", "product_name": name, "brands": brands, "quantity": quantity,
        "countries_tags": countries, "serving_size": serving_size, "serving_quantity": serving_quantity,
        "energy-kj_100g": kj, "energy-kcal_100g": kcal, "energy_100g": energy, "fat_100g": fat,
        "carbohydrates_100g": carbs, "proteins_100g": protein,
    }
    values.update(nutrients or {})
    return [values.get(column, "") for column in HEADER]


class NormalizeTests(unittest.TestCase):
    """The same cases as BarcodeNormalizerTests, for typed codes."""

    def test_products(self):
        self.assertEqual(build_off.normalize("0068100084245"), "0068100084245")
        self.assertEqual(build_off.normalize("068100084245"), "0068100084245")
        self.assertEqual(build_off.normalize("425261"), "0042100005264")
        self.assertEqual(build_off.normalize("0425261"), "0042100005264")
        self.assertEqual(build_off.normalize("1123455"), "0112345000055")
        self.assertEqual(build_off.normalize("40063812"), "0000040063812")
        self.assertEqual(build_off.normalize("04252614"), "0042100005264")

    def test_invalid_and_in_store(self):
        for code in ["", "06810008424a", "2123455", "10068100084242", "6810008424", "06810008424",
                     "68100084245", "068100084244", "212345678909", "0212345678909", "2012345678903",
                     "21234569"]:
            self.assertIsNone(build_off.normalize(code), code)


class BuildOFFTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.csv = os.path.join(self.dir.name, "products.csv.gz")
        self.out = os.path.join(self.dir.name, "off.sqlite")

    def tearDown(self):
        self.dir.cleanup()

    def write(self, rows, header=HEADER):
        with gzip.open(self.csv, "wt", encoding="utf-8", newline="") as handle:
            for line in [header] + rows:
                handle.write("\t".join(line) + "\n")

    def build(self, **kwargs):
        return build_off.build(self.csv, self.out, min_products=1, **kwargs)

    def products(self):
        connection = sqlite3.connect(self.out)
        try:
            return connection.execute(
                "SELECT barcode, name, brands, quantity, serving_size, serving_quantity, kcal_100, kj_100,"
                " protein_100, fat_100, carbs_100 FROM off_product ORDER BY id").fetchall()
        finally:
            connection.close()

    def test_keeps_canadian_products_with_a_name_energy_and_product_barcode(self):
        self.write([
            row("068100084245"),                                         # UPC-A, kept as 13 digits
            row("5000112546415", name="Oat bar", countries="en:france"),  # not sold in Canada
            row("2012345678903", name="Store label"),                    # in-store
            row("0068100084246", name="Bad check digit"),
            row("4006381333931", name=" "),                             # no name
            row("5901234123457", name="No energy", kcal=""),
            row("0068100084245", name="Repeat"),                         # same key as the first
            row("0062111000140", name="Juice", kcal="", kj="200", quantity="1 L", fat="", carbs="11",
                protein=""),
            row("0062111000157", name="Tea\0", kcal="", energy="4"),      # energy_100g is kJ; stray NUL
            ["0062111000164", "short row"],
        ])
        stats = self.build()

        self.assertEqual(self.products(), [
            ("0068100084245", "Peanut butter", "Kraft,Kraft Heinz", "500 g", "1 tbsp (15 g)", 15.0, 600.0, None,
             25.0, 50.0, 20.0),
            ("0062111000140", "Juice", "Kraft,Kraft Heinz", "1 L", "1 tbsp (15 g)", 15.0, None, 200.0, None, None,
             11.0),
            ("0062111000157", "Tea", "Kraft,Kraft Heinz", "500 g", "1 tbsp (15 g)", 15.0, None, 4.0, 25.0, 50.0,
             20.0),
        ])
        self.assertEqual(stats["written"], 3)
        self.assertEqual(stats["rows"], 10)
        self.assertEqual(stats["in_country"], 8)
        self.assertEqual(stats["bad_barcode"], 2)
        self.assertEqual(stats["no_name"], 1)
        self.assertEqual(stats["no_energy"], 1)
        self.assertEqual(stats["duplicate"], 1)
        self.assertEqual(stats["short_rows"], 1)

    def test_keeps_label_nutrients_and_vitamins_in_grams(self):
        self.write([
            row("068100084245", nutrients={"sodium_100g": "0.433", "fiber_100g": "6.7", "vitamin-c_100g": "0.0015",
                                           "folates_100g": "0.00004"}),
            row("0062111000140", name="Juice", nutrients={"vitamin-b9_100g": "0.0001", "folates_100g": "0.00004"}),
        ])
        self.build()
        connection = sqlite3.connect(self.out)
        try:
            self.assertEqual(connection.execute(
                "SELECT sodium_100, fiber_100, vitc_100, folate_100, iron_100 FROM off_product ORDER BY id").fetchall(),
                [(0.433, 6.7, 0.0015, 0.00004, None), (None, None, None, 0.0001, None)])
        finally:
            connection.close()

    def test_search_matches_name_and_brand_without_accents(self):
        self.write([
            row("068100084245"),
            row("0062111000140", name="Pâté de foie", brands="Président"),
        ])
        self.build()
        connection = sqlite3.connect(self.out)
        try:
            def search(query):
                return [name for (name,) in connection.execute(
                    "SELECT p.name FROM off_search JOIN off_product p ON p.id = off_search.rowid"
                    " WHERE off_search MATCH ? ORDER BY rank", (query,))]
            self.assertEqual(search('"pate"'), ["Pâté de foie"])
            self.assertEqual(search('"president"'), ["Pâté de foie"])
            self.assertEqual(search('"kraft" "peanut"'), ["Peanut butter"])
            meta = dict(connection.execute("SELECT key, value FROM off_meta"))
            self.assertEqual(meta["country"], "en:canada")
        finally:
            connection.close()

    def test_other_country(self):
        self.write([row("5000112546415", name="Peanut butter", countries="en:france")])
        stats = self.build(country="en:france")
        self.assertEqual(stats["written"], 1)

    def test_missing_column_leaves_output_untouched(self):
        with open(self.out, "w") as handle:
            handle.write("old")
        # Without proteins_100g.
        at = HEADER.index("proteins_100g")
        full = row("068100084245")
        self.write([full[:at] + full[at + 1:]], header=HEADER[:at] + HEADER[at + 1:])
        with self.assertRaisesRegex(build_off.BuildError, "proteins_100g"):
            self.build()
        with open(self.out) as handle:
            self.assertEqual(handle.read(), "old")

    def test_too_few_products_or_no_peanut_butter_fails(self):
        self.write([row("068100084245", name="Oat bar")])
        with self.assertRaisesRegex(build_off.BuildError, "peanut butter"):
            self.build()
        with self.assertRaisesRegex(build_off.BuildError, "Only 1 products"):
            build_off.build(self.csv, self.out, min_products=2)
        self.assertFalse(os.path.exists(self.out))


if __name__ == "__main__":
    unittest.main()
