#!/usr/bin/env python3
"""Extracts data/beavertails.csv from sources/beavertails/, the products page
of beavertails.com and the panel it opens for each product, saved by
fetch_beavertails.py.

Usage:
    python3 tools/restaurants/extract_beavertails.py \
        tools/restaurants/sources/beavertails tools/restaurants/data/beavertails.csv

The page lists the products; a panel has one product's values and allergens.
The site gives no serving weights, calcium, iron or potassium. A panel leaves
out some nutrients, probably those that are 0, but it doesn't say so: they
stay empty.

Pastries are named after their toppings ("Apple Pie"), so "Pastry" is added.
Products with calorie ranges, or without values, are left out and printed.
The new products above the list ("Your new favorites") have no panel.

The script stops on a label, unit, allergen or missing value it doesn't know,
and the problems common.check_values and common.finish look for.
"""

import html
import os
import re
import sys

from common import check_values, exact_number, finish

# Each label's CSV column and unit. The calories have no label.
VALUES = {
    "": ("kcal", "kcal"),
    "Total Fat": ("fat_g", "g"),
    "Saturated Fat": ("sat_fat_g", "g"),
    "Trans Fat": ("trans_fat_g", "g"),
    "Cholesterol": ("cholesterol_mg", "mg"),
    "Sodium": ("sodium_mg", "mg"),
    "Carbohydrate": ("carbs_g", "g"),
    "Fibre": ("fiber_g", "g"),
    "Sugar": ("sugars_g", "g"),
    "Protein": ("protein_g", "g"),
}
ALLERGENS = {"Peanuts", "Eggs", "Gluten", "Nuts", "Soy", "Tropical oil", "Dairy"}

# Nutrients any panel may leave out, and the others one product's does.
OPTIONAL = {"trans_fat_g", "cholesterol_mg"}
MISSING = {"Coffee": {"fat_g", "sat_fat_g", "fiber_g", "sugars_g"}}

PASTRIES = "BeaverTails® Pastry"
# Products without a value for one serving, by the calories their panel gives.
RANGES = {
    "Ice cream - Cone": "Calories: 90-170 kcal",
    "Ice cream cup": "Calories: 90-170 kcal",
    "Lemonade Float": "280-440 kcal",
    "Beaver Minis™": "calories (box of 6): 1140-1980 kcal",
}
NO_VALUES = {"Lemonade", "Strawberry Lemonade", "Cherry lime Lemonade"}

SOURCE_ERRORS = {
    "Pistach-OH!™ Pastry": ([], "The site gives 510 Calories, but its fat, carbs and protein add up to about 430."),
}


def clean(markup):
    """The markup's text on one line; the site writes ® as "[®]"."""
    text = html.unescape(re.sub(r"<[^>]+>", " ", markup))
    return " ".join(text.replace("[®]", "®").replace("’", "'").split())


def one(pattern, text, what):
    found = re.findall(pattern, text, re.DOTALL)
    if len(found) != 1:
        raise SystemExit(f"error: {what}: found {len(found)} times")
    return found[0]


def read(folder, name):
    with open(os.path.join(folder, f"{name}.html"), encoding="utf-8") as handle:
        return handle.read()


def list_after(title, panel, name):
    """The lines of the list under a title, or [] when the panel has no such title."""
    if title not in panel:
        return []
    items = one(rf"{title}\s*</p>\s*<ul[^>]*>(.*?)</ul>", panel, f"{name}: {title}")
    return [clean(item) for item in re.findall(r"<li\b.*?</li>", items, re.DOTALL)]


def read_values(name, lines):
    values = {}
    for line in lines:
        label, _, amount = line.rpartition(": ")
        if label not in VALUES:
            raise SystemExit(f"error: {name}: unknown line {line!r}")
        column, unit = VALUES[label]
        figure, _, printed_unit = amount.partition(" ")
        if printed_unit != unit or column in values:
            raise SystemExit(f"error: {name}: can't read {line!r}")
        values[column] = exact_number(figure)
    absent = {column for column, _ in VALUES.values()} - set(values)
    if absent - OPTIONAL != MISSING.get(name, set()):
        raise SystemExit(f"error: {name} has no {sorted(absent)}")
    return values


def checked(item, values):
    """The values and note from check_values, which needs every nutrient: the
    absent ones count as 0 for the check only."""
    filled = {column: values.get(column, 0) for column, _ in VALUES.values()}
    note = check_values(item, filled, SOURCE_ERRORS)
    return {column: value for column, value in filled.items() if column in values}, note


def extract(folder):
    page = read(folder, "products")
    cards = re.split(r'(?=<div class="product-tile )', page)[1:]
    if len(cards) != page.count("data-product-id="):
        raise SystemExit("error: the page has a product outside a card")
    rows, left_out, seen = [], [], set()
    for card in cards:
        product = one(r'data-product-id="(\d+)"', card, "product id")
        panel = read(folder, product)
        name = clean(one(r"<h4>(.*?)</h4>", panel, f"{product}: name"))
        category = clean(one(r'<span\s+class="tag[^>]*>(.*?)</span>', panel, f"{product}: category"))
        if name != clean(one(r"<h5>(.*?)</h5>", card, f"{product}: card name")):
            raise SystemExit(f"error: {product}'s panel is for {name!r}")
        seen.add(name)
        lines = list_after("Nutritional Information", panel, name)
        if name in NO_VALUES:
            if lines:
                raise SystemExit(f"error: {name} has values now")
            left_out.append(f"{name}: no values")
            continue
        if name in RANGES:
            if not lines or lines[0] != RANGES[name]:
                raise SystemExit(f"error: {name}'s values changed: {lines}")
            left_out.append(f"{name}: given as ranges ({lines[0]})")
            continue
        allergens = list_after("Allergens", panel, name)
        if not allergens or not set(allergens) <= ALLERGENS:
            raise SystemExit(f"error: {name} has the allergens {allergens}")
        item = f"{name} Pastry" if category == PASTRIES else name
        values, note = checked(item, read_values(name, lines))
        rows.append(dict(category=category, item=item, allergens=", ".join(allergens), note=note, **values))
    unknown = (NO_VALUES | set(RANGES) | set(MISSING)) - seen
    if unknown:
        raise SystemExit(f"error: the page doesn't have {sorted(unknown)}")
    print(f"Read {len(cards)} products.")
    return rows, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows, left_out = extract(argv[1])
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
