#!/usr/bin/env python3
"""Extracts data/burgerking.csv from sources/burgerking.json, the data of
burgerking.ca's Nutrition Explorer, saved by fetch_burgerking.py.

Usage:
    python3 tools/restaurants/extract_burgerking.py \
        tools/restaurants/sources/burgerking.json tools/restaurants/data/burgerking.csv

The values are the ones the page displays: `nutritionWithModifiers`, the item
as it's made by default, sauces and toppings included. They are rounded as
the page rounds them: calories to 1, the rest to 0.1.

The data also has a weight, which the page doesn't display. It's left out,
because many are impossible (397 g for the small hash browns, 31 g for a
carton of milk). The page gives no calcium, iron or potassium, and no
volumes for the drinks.

The script stops on a kind of entry, nutrient or allergen code it doesn't
know, a missing value that MISSING doesn't list, and the problems
common.check_values and common.finish look for.
"""

import json
import sys
from decimal import ROUND_HALF_UP, Decimal

from common import check_values, finish, number

# Each nutrient's CSV column, and what the page rounds it to.
VALUES = {
    "calories": ("kcal", "1"),
    "fat": ("fat_g", "0.1"),
    "saturatedFat": ("sat_fat_g", "0.1"),
    "transFat": ("trans_fat_g", "0.1"),
    "cholesterol": ("cholesterol_mg", "0.1"),
    "sodium": ("sodium_mg", "0.1"),
    "carbohydrates": ("carbs_g", "0.1"),
    "fiber": ("fiber_g", "0.1"),
    "sugar": ("sugars_g", "0.1"),
    "proteins": ("protein_g", "0.1"),
}
IGNORED = {"weight"}

# The allergens as the page names them, in its order.
ALLERGENS = {
    "milk": "Milk", "eggs": "Eggs", "fish": "Fish", "peanuts": "Peanuts", "shellfish": "Shellfish",
    "treeNuts": "Tree Nuts", "soy": "Soy", "wheat": "Wheat", "mustard": "Mustard", "sesame": "Sesame",
    "celery": "Celery", "lupin": "Lupin", "gluten": "Gluten", "sulphurDioxide": "Sulphites",
}
# What each allergen code means on the page.
CODES = {3: "", 2: "May contain: ", 1: "May contain via shared equipment: "}

# Values the page doesn't have either: (item, column).
MISSING = {("Marinara Sauce Dip Cup", "cholesterol_mg")}
SOURCE_ERRORS = {}


def clean(text):
    return " ".join(text.replace("’", "'").split())


def read_values(name, nutrition):
    if set(nutrition) != set(VALUES) | IGNORED:
        raise SystemExit(f"error: {name} has the nutrients {sorted(nutrition)}")
    values = {}
    for key, (column, step) in VALUES.items():
        if nutrition[key] is None:
            if (name, column) not in MISSING:
                raise SystemExit(f"error: {name} has no {key}")
        else:
            rounded = Decimal(str(nutrition[key])).quantize(Decimal(step), ROUND_HALF_UP)
            if rounded < 0:
                raise SystemExit(f"error: {name}: {key} is {nutrition[key]}")
            values[column] = number(str(rounded))
    return values


def allergen_statement(name, codes):
    if set(codes) != set(ALLERGENS) or not set(codes.values()) <= {None, 0, *CODES}:
        raise SystemExit(f"error: {name} has the allergens {codes}")
    parts = []
    for code, label in CODES.items():
        found = [ALLERGENS[key] for key in ALLERGENS if codes[key] == code]
        if found:
            parts.append(label + ", ".join(found))
    return ". ".join(parts)


def extract(answer):
    widget, = [widget for widget in answer["data"]["StaticPage"]["widgets"] if widget]
    rows = []
    for section in widget["menu"]["options"]:
        if section["__typename"] != "Section":
            raise SystemExit(f"error: the menu has a {section['__typename']}")
        for entry in section["options"]:
            if entry["__typename"] != "Item":
                raise SystemExit(f"error: {section['name']['locale']} has a {entry['__typename']}")
            name = clean(entry["name"]["locale"])
            values = read_values(name, entry["nutritionWithModifiers"])
            note = check_values(name, values, SOURCE_ERRORS)
            rows.append(dict(category=clean(section["name"]["locale"]), item=name,
                             allergens=allergen_statement(name, entry["allergens"]), note=note, **values))
    return rows


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    with open(argv[1], encoding="utf-8") as handle:
        rows = extract(json.load(handle))
    print(f"Read {len(rows)} entries.")
    finish(rows, [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
