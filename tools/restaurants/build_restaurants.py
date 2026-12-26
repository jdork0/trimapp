#!/usr/bin/env python3
"""Builds the app's restaurant nutrition database from the reviewed CSVs.

Usage:
    python3 tools/restaurants/build_restaurants.py \
        [--dir tools/restaurants] [--out Trim/Resources/restaurants.sqlite]

Reads `restaurants.csv` (one row per restaurant: id, name, source, edition)
and `data/<id>.csv` for each, in the columns `common.COLUMNS` lists. Every
value is kept, so later app features can use nutrients the app ignores
today. An empty cell is stored as NULL ("not reported"), never 0.

Standard library only. The script stops with an error, and leaves --out
untouched, when a restaurant has no CSV or a CSV no restaurant, a header
differs from COLUMNS, a cell isn't a non-negative number, a name or kcal is
missing, a name repeats within a restaurant, or a restaurant can't be
found by searching its name. It warns, without stopping, about items whose
calories are far from 4 × (protein + carbs) + 9 × fat: usually a row
paired with the wrong item's values.
"""

import argparse
import csv
import datetime
import math
import os
import re
import sqlite3
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import COLUMNS  # noqa: E402

TEXT_COLUMNS = {"category", "item", "allergens", "note"}
NUMBER_COLUMNS = [column for column in COLUMNS if column not in TEXT_COLUMNS]

SCHEMA = f"""
CREATE TABLE restaurant(
    id TEXT PRIMARY KEY,           -- the CSV's file name, e.g. harveys
    name TEXT NOT NULL,            -- shown as the brand, e.g. Harvey's
    source TEXT NOT NULL,          -- where the values come from: a URL or document
    edition TEXT NOT NULL          -- when the source was published or saved
);
CREATE TABLE restaurant_item(
    id INTEGER PRIMARY KEY,        -- in manifest order, then CSV order
    restaurant_id TEXT NOT NULL REFERENCES restaurant(id),
    category TEXT NOT NULL,
    name TEXT NOT NULL,
    {", ".join(f"{column} REAL" for column in NUMBER_COLUMNS)},
    allergens TEXT,
    note TEXT,
    UNIQUE (restaurant_id, name)
);
CREATE VIRTUAL TABLE restaurant_search USING fts5(
    name, restaurant, category, tokenize = 'unicode61 remove_diacritics 2');
CREATE TABLE restaurant_meta(key TEXT PRIMARY KEY, value TEXT);
"""


class BuildError(Exception):
    pass


def read_csv(path):
    if not os.path.exists(path):
        raise BuildError(f"Missing file: {path}")
    with open(path, newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        return reader.fieldnames or [], list(reader)


def parse_number(text, where):
    text = text.strip()
    if not text:
        return None
    try:
        value = float(text)
    except ValueError:
        raise BuildError(f"{where}: {text!r} isn't a number.")
    if not math.isfinite(value) or value < 0:
        raise BuildError(f"{where}: {text!r} isn't a non-negative number.")
    return value


def read_restaurants(directory):
    """[(restaurant row, [item rows])], validated; and the energy warnings."""
    header, restaurants = read_csv(os.path.join(directory, "restaurants.csv"))
    if header != ["id", "name", "source", "edition"]:
        raise BuildError(f"restaurants.csv has columns {header}; expected id, name, source, edition.")
    data_dir = os.path.join(directory, "data")
    listed = {row["id"] for row in restaurants}
    unlisted = sorted(name[:-4] for name in os.listdir(data_dir) if name.endswith(".csv") and name[:-4] not in listed)
    if unlisted:
        raise BuildError(f"data/ has CSVs that restaurants.csv doesn't list: {unlisted}")

    result, warnings = [], []
    for restaurant in restaurants:
        if not all(restaurant[key].strip() for key in ("id", "name", "source", "edition")):
            raise BuildError(f"restaurants.csv has an empty cell: {restaurant}")
        file = f"data/{restaurant['id']}.csv"
        header, rows = read_csv(os.path.join(directory, file))
        if header != COLUMNS:
            raise BuildError(f"{file} has columns {header}; expected {COLUMNS}.")
        if not rows:
            raise BuildError(f"{file} has no items.")
        items, names = [], set()
        for line, row in enumerate(rows, start=2):
            where = f"{file} line {line}"
            name, category = row["item"].strip(), row["category"].strip()
            if not name or not category:
                raise BuildError(f"{where}: the item or category is empty.")
            if name.casefold() in names:
                raise BuildError(f"{where}: {name!r} repeats; names must be unique within a restaurant.")
            names.add(name.casefold())
            item = {column: parse_number(row[column], f"{where}, {column}") for column in NUMBER_COLUMNS}
            if item["kcal"] is None:
                raise BuildError(f"{where}: {name!r} has no kcal.")
            if item["serving_g"] == 0:
                raise BuildError(f"{where}: serving_g is 0; leave it empty when there's no weight.")
            item.update(name=name, category=category,
                        allergens=row["allergens"].strip() or None, note=row["note"].strip() or None)
            items.append(item)
            warning = energy_warning(item)
            if warning:
                warnings.append(f"{where}: {name}: {warning}")
        result.append((restaurant, items))
    return result, warnings


def energy_warning(item):
    """Text when kcal is far from what the macros give, else None."""
    protein, carbs, fat, kcal = item["protein_g"], item["carbs_g"], item["fat_g"], item["kcal"]
    if None in (protein, carbs, fat):
        return None
    estimate = 4 * (protein + carbs) + 9 * fat
    if abs(estimate - kcal) > max(40, 0.2 * kcal):
        return f"{kcal:g} kcal, but the macros give {estimate:g}."
    return None


def search_terms(name):
    """The name, plus the name without punctuation, so "harveys" finds "Harvey's"."""
    compact = re.sub(r"[^\w\s]", "", name)
    return name if compact == name else f"{name} {compact}"


def build(directory, out_path, today=None):
    restaurants, warnings = read_restaurants(directory)

    out_dir = os.path.dirname(os.path.abspath(out_path))
    os.makedirs(out_dir, exist_ok=True)
    handle, temp_path = tempfile.mkstemp(suffix=".sqlite", dir=out_dir)
    os.close(handle)
    os.remove(temp_path)
    try:
        connection = sqlite3.connect(temp_path)
        connection.executescript(SCHEMA)
        columns = ["restaurant_id", "category", "name", *NUMBER_COLUMNS, "allergens", "note"]
        insert = (f"INSERT INTO restaurant_item({', '.join(columns)}) "
                  f"VALUES ({', '.join('?' for _ in columns)})")
        for restaurant, items in restaurants:
            connection.execute(
                "INSERT INTO restaurant VALUES (?, ?, ?, ?)",
                [restaurant[key].strip() for key in ("id", "name", "source", "edition")])
            terms = search_terms(restaurant["name"].strip())
            for item in items:
                item_id = connection.execute(
                    insert, [restaurant["id"], *(item[column] for column in columns[1:])]).lastrowid
                connection.execute(
                    "INSERT INTO restaurant_search(rowid, name, restaurant, category) VALUES (?, ?, ?, ?)",
                    (item_id, item["name"], terms, item["category"]))
        built_at = (today or datetime.date.today()).isoformat()
        connection.execute("INSERT INTO restaurant_meta VALUES ('built_at', ?)", (built_at,))
        connection.commit()

        for restaurant, _ in restaurants:
            first_word = re.sub(r"[^\w\s]", "", restaurant["name"]).split()[0]
            found = connection.execute(
                "SELECT count(*) FROM restaurant_search WHERE restaurant_search MATCH ?",
                (f'"{first_word}"*',)).fetchone()[0]
            if found == 0:
                raise BuildError(f"Searching {first_word!r} found no {restaurant['name']} items.")

        connection.execute("PRAGMA journal_mode = DELETE")
        connection.execute("VACUUM")
        connection.close()
        os.replace(temp_path, out_path)
    except BaseException:
        if os.path.exists(temp_path):
            os.remove(temp_path)
        raise
    counts = {restaurant["name"]: len(items) for restaurant, items in restaurants}
    return counts, warnings


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser(description="Build the restaurant nutrition database.")
    parser.add_argument("--dir", default=here, help="the folder with restaurants.csv and data/")
    parser.add_argument(
        "--out", default=os.path.join(here, "..", "..", "Trim", "Resources", "restaurants.sqlite"))
    args = parser.parse_args(argv)
    try:
        counts, warnings = build(args.dir, args.out)
    except BuildError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    for warning in warnings:
        print(f"warning: {warning}")
    summary = ", ".join(f"{name} {count}" for name, count in counts.items())
    print(f"Wrote {os.path.normpath(args.out)}: {sum(counts.values())} items ({summary}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
