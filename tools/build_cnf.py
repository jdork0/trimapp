#!/usr/bin/env python3
"""Builds Trim/Resources/cnf.sqlite from Health Canada's Canadian
Nutrient File 2026 CSV files (cnf_fcen_all-files-data_2026.zip).

Usage:
    python3 tools/build_cnf.py --csv-dir tools/cnf-csv \
        --aliases tools/cnf_aliases.csv --out Trim/Resources/cnf.sqlite \
        [--encoding utf-8-sig]

Standard library only. The script stops with an error, and leaves --out
untouched, when a file or column is missing, a nutrient can't be found by
name, FTS5 is unavailable, an alias points to a missing food, fewer than
--min-foods foods are written, or "apple" finds nothing.
"""

import argparse
import csv
import datetime
import os
import sqlite3
import sys
import tempfile

EDITION = "CNF 2026"

# file name -> columns the script reads
INPUTS = {
    "Food_Name.csv": ["Food_Code", "Food_Description_EN"],
    "Nutrient_Name.csv": ["Nutrient_Code", "Nutrient_Name_EN"],
    "Nutrient_Amount.csv": ["Food_Code", "Nutrient_Code", "Nutrient_Amount"],
    "Measure_Name.csv": ["Measure_Code", "Measure_Description_and_Unit_EN"],
    "Measure_Weight_Conversion.csv": ["Food_Code", "Measure_Type_Code", "Measure_Code", "Measure_Weight_Conversion"],
}

# Measure_Type_Code of the portions a person eats. The other types are
# refuse (3, the inedible part, such as "core and stem") and yield (9,
# "amount to make 250ml"), which are not portions.
PORTION_MEASURE_TYPE = "6"

# column in cnf_food -> Nutrient_Name_EN in Nutrient_Name.csv, compared
# upper-cased. After kcal and the macros come the other nutrients on a
# Canadian Nutrition Facts table, in its order, then 5 vitamins. CNF gives
# them in the units the app uses: g for saturated fat, trans fat, fibre and
# sugars; µg for vitamin A (RAE), vitamin D, folate (DFE) and vitamin B12;
# mg for the rest.
NUTRIENTS = {
    "kcal": "ENERGY (KILOCALORIES)",
    "protein": "PROTEIN",
    "fat": "FAT (TOTAL LIPIDS)",
    "carbs": "CARBOHYDRATE, TOTAL (BY DIFFERENCE)",
    "saturated_fat": "FATTY ACIDS, SATURATED, TOTAL",
    "trans_fat": "FATTY ACIDS, TRANS, TOTAL",
    "fibre": "FIBRE, TOTAL DIETARY",
    "sugars": "SUGARS, TOTAL",
    "cholesterol": "CHOLESTEROL",
    "sodium": "SODIUM",
    "potassium": "POTASSIUM",
    "calcium": "CALCIUM",
    "iron": "IRON",
    "vitamin_a": "RETINOL ACTIVITY EQUIVALENTS",
    "vitamin_d": "VITAMIN D (D2 + D3)",
    "vitamin_c": "VITAMIN C",
    "folate": "DIETARY FOLATE EQUIVALENTS",
    "vitamin_b12": "VITAMIN B-12",
}

# The nullable columns after kcal, in NUTRIENTS order.
OPTIONAL_COLUMNS = [column for column in NUTRIENTS if column != "kcal"]

SCHEMA = """
CREATE TABLE cnf_food(id INTEGER PRIMARY KEY, name TEXT NOT NULL, kcal REAL NOT NULL,
                      protein REAL, fat REAL, carbs REAL,
                      saturated_fat REAL, trans_fat REAL, fibre REAL, sugars REAL, cholesterol REAL,
                      sodium REAL, potassium REAL, calcium REAL, iron REAL,
                      vitamin_a REAL, vitamin_d REAL, vitamin_c REAL, folate REAL, vitamin_b12 REAL);
CREATE TABLE cnf_measure(food_id INTEGER NOT NULL, label TEXT NOT NULL, grams REAL NOT NULL);
CREATE TABLE cnf_alias(term TEXT NOT NULL, food_id INTEGER NOT NULL);
CREATE VIRTUAL TABLE cnf_search USING fts5(
    food_id UNINDEXED, kind UNINDEXED, text, tokenize = 'unicode61 remove_diacritics 2');
CREATE TABLE cnf_meta(key TEXT PRIMARY KEY, value TEXT);
"""


class BuildError(Exception):
    pass


def clean(name):
    """A header name without spaces or a byte-order mark."""
    return name.strip().lstrip("﻿").lstrip("ï»¿").strip()


def read_csv(csv_dir, file_name, encoding):
    path = os.path.join(csv_dir, file_name)
    if not os.path.exists(path):
        raise BuildError(f"Missing file: {path}")
    with open(path, newline="", encoding=encoding) as handle:
        reader = csv.reader(handle)
        try:
            header = [clean(name) for name in next(reader)]
        except StopIteration:
            raise BuildError(f"Empty file: {path}")
        for column in INPUTS[file_name]:
            if column not in header:
                raise BuildError(f"{file_name} has no column {column!r}. Columns found: {header}")
        index = {name: header.index(name) for name in INPUTS[file_name]}
        rows = []
        for row in reader:
            if not any(cell.strip() for cell in row):
                continue
            rows.append({name: row[position].strip() if position < len(row) else "" for name, position in index.items()})
        return rows


def number(text):
    text = text.strip()
    return float(text) if text else None


def nutrient_ids(rows):
    by_name = {row["Nutrient_Name_EN"].strip().upper(): int(row["Nutrient_Code"]) for row in rows}
    ids = {}
    for column, name in NUTRIENTS.items():
        if name not in by_name:
            raise BuildError(f"Nutrient_Name.csv has no nutrient named {name!r}")
        ids[by_name[name]] = column
    return ids


def check_fts5():
    connection = sqlite3.connect(":memory:")
    try:
        connection.execute("CREATE VIRTUAL TABLE t USING fts5(x)")
    except sqlite3.OperationalError:
        raise BuildError("This Python's sqlite3 module has no FTS5. Use another Python 3.")
    finally:
        connection.close()


def read_aliases(path, encoding="utf-8-sig"):
    if not os.path.exists(path):
        raise BuildError(f"Missing alias file: {path}")
    with open(path, newline="", encoding=encoding) as handle:
        reader = csv.DictReader(handle)
        fields = [clean(name) for name in (reader.fieldnames or [])]
        if fields[:2] != ["term", "food_id"]:
            raise BuildError(f"{path} must start with the header 'term,food_id'")
        aliases = []
        for row in reader:
            values = [(value or "").strip() for value in row.values()]
            term = values[0] if values else ""
            if not term or term.startswith("#"):
                continue
            food_id = values[1] if len(values) > 1 else ""
            if not food_id.isdigit():
                raise BuildError(f"{path}: alias {term!r} has no food_id")
            aliases.append((term, int(food_id)))
        return aliases


def build(csv_dir, aliases_path, out_path, encoding="utf-8-sig", min_foods=5000, today=None):
    check_fts5()
    tables = {name: read_csv(csv_dir, name, encoding) for name in INPUTS}

    ids = nutrient_ids(tables["Nutrient_Name.csv"])
    values = {}
    for row in tables["Nutrient_Amount.csv"]:
        column = ids.get(int(row["Nutrient_Code"]))
        if column is not None:
            values.setdefault(int(row["Food_Code"]), {})[column] = number(row["Nutrient_Amount"])

    foods = []
    skipped = 0
    for row in tables["Food_Name.csv"]:
        food_id = int(row["Food_Code"])
        nutrients = values.get(food_id, {})
        if nutrients.get("kcal") is None:
            skipped += 1
            continue
        foods.append((food_id, row["Food_Description_EN"], nutrients["kcal"],
                      *(nutrients.get(column) for column in OPTIONAL_COLUMNS)))
    food_ids = {food[0] for food in foods}

    measure_names = {
        int(row["Measure_Code"]): row["Measure_Description_and_Unit_EN"] for row in tables["Measure_Name.csv"]}
    measures = []
    for row in tables["Measure_Weight_Conversion.csv"]:
        if row["Measure_Type_Code"] != PORTION_MEASURE_TYPE:
            continue
        food_id = int(row["Food_Code"])
        label = measure_names.get(int(row["Measure_Code"]))
        grams = number(row["Measure_Weight_Conversion"])
        if food_id in food_ids and label and grams and grams > 0:
            # The 2026 files give grams directly; rounded to 0.01 g.
            measures.append((food_id, label, round(grams, 2)))

    aliases = read_aliases(aliases_path)
    missing = [f"{term} -> {food_id}" for term, food_id in aliases if food_id not in food_ids]
    if missing:
        raise BuildError("Aliases point to foods that aren't written: " + ", ".join(missing))

    if len(foods) < min_foods:
        raise BuildError(f"Only {len(foods)} foods were written; at least {min_foods} are expected.")

    out_dir = os.path.dirname(os.path.abspath(out_path))
    os.makedirs(out_dir, exist_ok=True)
    handle, temp_path = tempfile.mkstemp(suffix=".sqlite", dir=out_dir)
    os.close(handle)
    os.remove(temp_path)
    try:
        connection = sqlite3.connect(temp_path)
        connection.executescript(SCHEMA)
        connection.executemany(
            f"INSERT INTO cnf_food VALUES ({', '.join('?' * (3 + len(OPTIONAL_COLUMNS)))})", foods)
        connection.executemany("INSERT INTO cnf_measure VALUES (?, ?, ?)", measures)
        connection.executemany("INSERT INTO cnf_alias VALUES (?, ?)", aliases)
        connection.executemany(
            "INSERT INTO cnf_search(food_id, kind, text) VALUES (?, 'name', ?)",
            [(food[0], food[1]) for food in foods])
        connection.executemany(
            "INSERT INTO cnf_search(food_id, kind, text) VALUES (?, 'alias', ?)",
            [(food_id, term) for term, food_id in aliases])
        built_at = (today or datetime.date.today()).isoformat()
        connection.executemany("INSERT INTO cnf_meta VALUES (?, ?)", [("edition", EDITION), ("built_at", built_at)])
        connection.commit()

        apples = connection.execute("SELECT count(*) FROM cnf_search WHERE cnf_search MATCH '\"apple\"*'").fetchone()[0]
        if apples == 0:
            raise BuildError('Searching "apple" found nothing.')

        connection.execute("PRAGMA journal_mode = DELETE")
        connection.execute("ANALYZE")
        connection.execute("VACUUM")
        connection.close()
        os.replace(temp_path, out_path)
    except BaseException:
        if os.path.exists(temp_path):
            os.remove(temp_path)
        raise

    return {"foods": len(foods), "skipped": skipped, "measures": len(measures), "aliases": len(aliases)}


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build cnf.sqlite from the CNF 2026 CSV files.")
    parser.add_argument("--csv-dir", required=True)
    parser.add_argument("--aliases", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--encoding", default="utf-8-sig")
    parser.add_argument("--min-foods", type=int, default=5000, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    try:
        counts = build(args.csv_dir, args.aliases, args.out, args.encoding, args.min_foods)
    except BuildError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    print(f"Wrote {args.out}: {counts['foods']} foods, {counts['measures']} measures, "
          f"{counts['aliases']} aliases. Skipped {counts['skipped']} foods with no energy value.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
