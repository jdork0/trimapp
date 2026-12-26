#!/usr/bin/env python3
"""Builds an offline copy of the Open Food Facts products sold in one
country (Canada by default) from the Open Food Facts CSV export.

Usage:
    python3 tools/build_off.py --csv path/to/en.openfoodfacts.org.products.csv.gz \
        --out off.sqlite [--country en:canada]

The export (about 1.6 GB, rebuilt daily) is at
https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz.
It is tab-separated UTF-8 with no quoting; a .gz file is read without
unpacking it.

A product is kept when its `countries_tags` include --country, its barcode
normalizes to a product key exactly as the app's `BarcodeNormalizer` does
for a typed code, it has a name, and it has an energy value per 100 g or
100 ml. The first row for a key wins. The columns kept are the ones
`OFFMapper` reads, so the app can map a row the same way as a live reply.
The export has no per-serving nutrient columns, so products with only
per-serving values are left out and counted. The Nutrition Facts nutrients
and vitamins (NUTRIENT_COLUMNS) are kept in g, as in the export; the app
converts them to mg and µg.

Standard library only. The script stops with an error, and leaves --out
untouched, when a column is missing, FTS5 is unavailable, fewer than
--min-products products are written, or "peanut butter" finds nothing.
"""

import argparse
import csv
import datetime
import gzip
import io
import math
import os
import sqlite3
import sys
import tempfile

COLUMNS = [
    "code", "product_name", "brands", "quantity", "countries_tags", "serving_size", "serving_quantity",
    "energy-kcal_100g", "energy-kj_100g", "energy_100g", "proteins_100g", "fat_100g", "carbohydrates_100g",
]

# off_product column -> export columns, the first non-empty one wins. In g,
# as in the export. OFFDatabase maps each column back to the first key.
NUTRIENT_COLUMNS = [
    ("satfat_100", ["saturated-fat_100g"]),
    ("transfat_100", ["trans-fat_100g"]),
    ("fiber_100", ["fiber_100g"]),
    ("sugars_100", ["sugars_100g"]),
    ("cholesterol_100", ["cholesterol_100g"]),
    ("sodium_100", ["sodium_100g"]),
    ("potassium_100", ["potassium_100g"]),
    ("calcium_100", ["calcium_100g"]),
    ("iron_100", ["iron_100g"]),
    ("vita_100", ["vitamin-a_100g"]),
    ("vitd_100", ["vitamin-d_100g"]),
    ("vitc_100", ["vitamin-c_100g"]),
    ("folate_100", ["vitamin-b9_100g", "folates_100g"]),
    ("vitb12_100", ["vitamin-b12_100g"]),
]
COLUMNS += [key for _, keys in NUTRIENT_COLUMNS for key in keys]

SCHEMA = """
CREATE TABLE off_product(
    id INTEGER PRIMARY KEY,
    barcode TEXT NOT NULL UNIQUE,  -- the 13-digit key, as BarcodeNormalizer gives it
    name TEXT NOT NULL,
    brands TEXT,                   -- comma-separated, as in the export
    quantity TEXT,
    serving_size TEXT,
    serving_quantity REAL,
    kcal_100 REAL,                 -- energy-kcal_100g
    kj_100 REAL,                   -- energy-kj_100g, else energy_100g (kJ)
    protein_100 REAL,
    fat_100 REAL,
    carbs_100 REAL,
    -- the Nutrition Facts nutrients and vitamins, in g (NUTRIENT_COLUMNS)
    satfat_100 REAL, transfat_100 REAL, fiber_100 REAL, sugars_100 REAL, cholesterol_100 REAL,
    sodium_100 REAL, potassium_100 REAL, calcium_100 REAL, iron_100 REAL, vita_100 REAL, vitd_100 REAL,
    vitc_100 REAL, folate_100 REAL, vitb12_100 REAL
);
CREATE VIRTUAL TABLE off_search USING fts5(
    name, brands, content = 'off_product', content_rowid = 'id',
    tokenize = 'unicode61 remove_diacritics 2');
CREATE TABLE off_meta(key TEXT PRIMARY KEY, value TEXT);
"""


class BuildError(Exception):
    pass


# MARK: Barcodes, as BarcodeNormalizer.normalize(_, symbology: nil)

def check_digit(data):
    """The GS1 mod-10 check digit: weights 3, 1, 3, … from the rightmost data digit."""
    total = sum(digit * (3 if offset % 2 == 0 else 1) for offset, digit in enumerate(reversed(data)))
    return (10 - total % 10) % 10


def _valid(digits):
    return check_digit(digits[:-1]) == digits[-1]


def _product(digits):
    """The 13-digit key, or None for in-store codes (`02…` and `2…`)."""
    key = "".join(map(str, digits))
    return None if key.startswith("2") or key.startswith("02") else key


def _expand_upce(d):
    if d[5] in (0, 1, 2):
        return [d[0], d[1], d[5], 0, 0, 0, 0, d[2], d[3], d[4]]
    if d[5] == 3:
        return [d[0], d[1], d[2], 0, 0, 0, 0, 0, d[3], d[4]]
    if d[5] == 4:
        return [d[0], d[1], d[2], d[3], 0, 0, 0, 0, 0, d[4]]
    return [d[0], d[1], d[2], d[3], d[4], 0, 0, 0, 0, d[5]]


def _upce(digits):
    if len(digits) == 6:
        number_system, body = 0, digits
    elif len(digits) in (7, 8):
        number_system, body = digits[0], digits[1:7]
    else:
        return None
    if number_system > 1:
        return None
    upca11 = [number_system] + _expand_upce(body)
    check = check_digit(upca11)
    if len(digits) == 8 and digits[7] != check:
        return None
    return _product([0] + upca11 + [check])


def _ean8(digits):
    if not _valid(digits) or digits[0] in (0, 2):
        return None
    return _product([0] * 5 + digits)


def normalize(code):
    """The product key for a typed code, or None when it is invalid or in-store."""
    code = code.strip()
    if not code or not (code.isascii() and code.isdigit()):
        return None
    digits = [int(c) for c in code]
    if len(digits) == 13:
        return _product(digits) if _valid(digits) else None
    if len(digits) == 12:
        return _product([0] + digits) if _valid(digits) else None
    if len(digits) == 8:
        if digits[0] <= 1 and _upce(digits) is not None:
            return _upce(digits)
        return _ean8(digits)
    if len(digits) in (6, 7):
        return _upce(digits)
    return None


# MARK: Reading

def number(text):
    """A finite, non-negative number, or None."""
    try:
        value = float(text.strip())
    except ValueError:
        return None
    return value if math.isfinite(value) and value >= 0 else None


def text(value):
    value = value.strip()
    return value or None


def open_export(path):
    if not os.path.exists(path):
        raise BuildError(f"Missing file: {path}")
    raw = gzip.open(path, "rb") if path.endswith(".gz") else open(path, "rb")
    return io.TextIOWrapper(raw, encoding="utf-8", errors="replace", newline="")


def first_number(row, at, keys):
    """The first of `keys` with a number in `row`, else None."""
    for key in keys:
        value = number(row[at[key]])
        if value is not None:
            return value
    return None


def read_products(path, country, stats):
    """Yields one row tuple per kept product, in export order."""
    csv.field_size_limit(sys.maxsize)
    with open_export(path) as handle:
        # The export has stray NUL bytes, which the csv module refuses.
        lines = (line.replace("\0", "") for line in handle)
        reader = csv.reader(lines, delimiter="\t", quoting=csv.QUOTE_NONE)
        try:
            header = next(reader)
        except StopIteration:
            raise BuildError(f"Empty file: {path}")
        missing = [column for column in COLUMNS if column not in header]
        if missing:
            raise BuildError(f"The export has no column(s) {missing}.")
        at = {column: header.index(column) for column in COLUMNS}
        width = max(at.values()) + 1
        seen = set()
        for row in reader:
            stats["rows"] += 1
            if len(row) < width:
                stats["short_rows"] += 1
                continue
            if country not in row[at["countries_tags"]].split(","):
                continue
            stats["in_country"] += 1
            key = normalize(row[at["code"]])
            if key is None:
                stats["bad_barcode"] += 1
                continue
            name = text(row[at["product_name"]])
            if name is None:
                stats["no_name"] += 1
                continue
            kcal = number(row[at["energy-kcal_100g"]])
            kj = number(row[at["energy-kj_100g"]])
            if kj is None:
                kj = number(row[at["energy_100g"]])
            if kcal is None and kj is None:
                stats["no_energy"] += 1
                continue
            if key in seen:
                stats["duplicate"] += 1
                continue
            seen.add(key)
            yield (
                key, name, text(row[at["brands"]]), text(row[at["quantity"]]), text(row[at["serving_size"]]),
                number(row[at["serving_quantity"]]), kcal, kj, number(row[at["proteins_100g"]]),
                number(row[at["fat_100g"]]), number(row[at["carbohydrates_100g"]]),
                *(first_number(row, at, keys) for _, keys in NUTRIENT_COLUMNS))


# MARK: Writing

def check_fts5():
    connection = sqlite3.connect(":memory:")
    try:
        connection.execute("CREATE VIRTUAL TABLE t USING fts5(x)")
    except sqlite3.OperationalError:
        raise BuildError("This Python's sqlite3 module has no FTS5. Use another Python 3.")
    finally:
        connection.close()


def build(csv_path, out_path, country="en:canada", min_products=20000, today=None):
    check_fts5()
    stats = dict.fromkeys(["rows", "short_rows", "in_country", "bad_barcode", "no_name", "no_energy", "duplicate"], 0)

    out_dir = os.path.dirname(os.path.abspath(out_path))
    os.makedirs(out_dir, exist_ok=True)
    handle, temp_path = tempfile.mkstemp(suffix=".sqlite", dir=out_dir)
    os.close(handle)
    os.remove(temp_path)
    try:
        connection = sqlite3.connect(temp_path)
        connection.executescript(SCHEMA)
        connection.executemany(
            "INSERT INTO off_product(barcode, name, brands, quantity, serving_size, serving_quantity,"
            " kcal_100, kj_100, protein_100, fat_100, carbs_100, "
            + ", ".join(column for column, _ in NUTRIENT_COLUMNS)
            + ") VALUES (" + ", ".join("?" * (11 + len(NUTRIENT_COLUMNS))) + ")",
            read_products(csv_path, country, stats))
        written = connection.execute("SELECT count(*) FROM off_product").fetchone()[0]
        if written < min_products:
            raise BuildError(f"Only {written} products were written; at least {min_products} are expected.")
        connection.execute("INSERT INTO off_search(off_search) VALUES ('rebuild')")
        built_at = (today or datetime.date.today()).isoformat()
        connection.executemany(
            "INSERT INTO off_meta VALUES (?, ?)", [("country", country), ("built_at", built_at)])
        connection.commit()

        found = connection.execute(
            "SELECT count(*) FROM off_search WHERE off_search MATCH '\"peanut\" \"butter\"'").fetchone()[0]
        if found == 0:
            raise BuildError('Searching "peanut butter" found nothing.')

        connection.execute("PRAGMA journal_mode = DELETE")
        connection.execute("ANALYZE")
        connection.execute("VACUUM")
        connection.close()
        os.replace(temp_path, out_path)
    except BaseException:
        if os.path.exists(temp_path):
            os.remove(temp_path)
        raise

    stats["written"] = written
    return stats


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build an offline Open Food Facts database for one country.")
    parser.add_argument("--csv", required=True, help="the Open Food Facts CSV export, .csv or .csv.gz")
    parser.add_argument("--out", required=True)
    parser.add_argument("--country", default="en:canada")
    parser.add_argument("--min-products", type=int, default=20000, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    try:
        stats = build(args.csv, args.out, args.country, args.min_products)
    except BuildError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    size = os.path.getsize(args.out)
    print(f"Wrote {args.out}: {stats['written']:,} products, {size / 1e6:.1f} MB.")
    print(f"Read {stats['rows']:,} rows; {stats['in_country']:,} in {args.country}. Left out: "
          f"{stats['bad_barcode']:,} invalid or in-store barcodes, {stats['no_name']:,} with no name, "
          f"{stats['no_energy']:,} with no energy per 100, {stats['duplicate']:,} repeated barcodes, "
          f"{stats['short_rows']:,} short rows.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
