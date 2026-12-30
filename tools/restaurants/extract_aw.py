#!/usr/bin/env python3
"""Extracts data/aw.csv from sources/aw/, the data of A&W Canada's menu pages
(https://web.aw.ca/en/our-menu), saved by fetch_aw.py. A&W in the United
States (awrestaurants.com) is another company with another menu.

Usage:
    python3 tools/restaurants/extract_aw.py \
        tools/restaurants/sources/aw tools/restaurants/data/aw.csv

Every size and version of an item is a row. The pages print every serving as
grams, but a drink's is its cup or carton in mL (355 is 12 oz, 237 the milk's
"237ml"), so it goes in the name.

The pages give calcium and iron as a percent of the daily value. The data
also has calcium in mg, which they don't display. It's left out, because it
is 0 for many items with 10% or more. There's no potassium.

The allergens are the ones "in product" for any ingredient, then those only
"in manufacturing facility". The table of the drinks in SHIFTED has cells in
the wrong columns, so their allergens are left empty.

The script stops on an unknown category, an allergen mark it doesn't know,
an item without values that isn't in NO_VALUES, and the problems
common.check_values and common.finish look for.
"""

import json
import os
import re
import sys

from common import check_values, exact_number, finish

VALUES = {
    "calories": "kcal", "fat": "fat_g", "satfat": "sat_fat_g", "transfat": "trans_fat_g",
    "cholesterol": "cholesterol_mg", "sodium": "sodium_mg", "carbohydrates": "carbs_g", "fibre": "fiber_g",
    "sugar": "sugars_g", "protein": "protein_g", "calcium_pct": "calcium_dv", "iron_pct": "iron_dv",
}
CATEGORIES = {name: name for name in (
    "Breakfast", "Burgers", "Chicken", "Cold Drinks", "Featured", "Hot Drinks", "Sides", "Value")}
CATEGORIES["Kidspack"] = "Kids' Pack"
DRINKS = {"Cold Drinks", "Hot Drinks"}

# The allergens as the page names them, in its order.
ALLERGENS = {
    "peanuts": "Peanuts", "treenuts": "Tree Nuts", "sesame": "Sesame Seeds", "milk": "Milk",
    "wheat": "Wheat & Other Gluten", "soy": "Soy", "eggs": "Eggs", "fish": "Fish", "shellfish": "Shellfish",
    "sulphites": "Sulphites", "mustard": "Mustard",
}
INGREDIENTS = range(1, 11)  # the page's table has up to 10
# In these, the second ingredient's last cell holds the third's name, and the
# third's cells are one column off.
SHIFTED = re.compile(r"(iced-)?(vanilla|caramel)-latte-.*|mocha-.*")

# Entries whose values are all 0 because the site has none.
NO_VALUES = {
    **dict.fromkeys(("rodeo-rooty", "paddling-rooty", "hiking-rooty", "poutine-rooty", "fishing-rooty"),
                    "a mascot, not a food"),
    "kraft-table-spreads": "several spreads, without values",
}
# What a kids' pack option is on its own. The packs share the last three.
KIDS_OPTIONS = {
    "Kids' Buddy Burger™ (Buddy Burger)": "Kids' Buddy Burger™",
    "Kids' Buddy Burger™ with Cheese (Kids Buddy Burger)": "Kids' Buddy Burger™ with Cheese",
    "Kids' Chicken Strips (Chicken Strips - 2)": "Kids' Chicken Strips (2 pieces)",
    "Kids' Chicken Buddy Burger™ (Chicken Buddy Burger™)": "Kids' Chicken Buddy Burger™",
    "Apple Slices": "Kids' Pack Apple Slices",
    "MadeGood Bar": "Kids' Pack MadeGood Bar",
    "Milk2Go": "Kids' Pack Milk2Go (200 mL)",
}
RENAMED = {
    "Sausage & Cheddar": "Sausage & Cheddar Breakfast Sandwich",
    "Sausage & Cheddar (English Muffin)": "Sausage & Cheddar Breakfast Sandwich (English Muffin)",
    "Chicken & Cheddar": "Chicken & Cheddar Breakfast Sandwich",
    "Spicy Chipotle Chicken & Cheddar": "Spicy Chipotle Chicken & Cheddar Breakfast Sandwich",
    "Pancakes with Syrup (3pc)": "Pancakes with Syrup (3 pieces)",
    "Chicken Strips (3)": "Chicken Strips (3 pieces)",
    "Chicken Strips (5)": "Chicken Strips (5 pieces)",
    "Chipotle Mayonnaise (60ml)": "Chipotle Mayonnaise (60 mL)",
}

ENERGY_NOTE = "The site's calories don't match its fat, carbs and protein, so one of them may be wrong."
# Items the site has wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Bacon & Egger™": (
        ["fat_g"], "The site gives 30 g of fat, too much for the calories and for the English Muffin version's 21 g; "
                   "it's left empty."),
    "Cheese & Egger™": (
        ["fat_g"], "The site gives 25 g of fat, too much for the calories and for the English Muffin version's 18 g; "
                   "it's left empty."),
    "Grandpa Burger™": (
        ["fat_g"], "The site gives 58 g of fat, more than with cheese (54 g) and too much for the calories; "
                   "it's left empty."),
    # Any of the values could be the wrong one, so they are kept.
    "A&W Root Beer Shake (Small, 355 mL)": ([], ENERGY_NOTE),
    "Strawberry Shake (Small, 355 mL)": ([], ENERGY_NOTE),
    "Strawberry Shake (Regular, 591 mL)": ([], ENERGY_NOTE),
    "Hot Chocolate (250 mL)": ([], ENERGY_NOTE),
    "Mango Passionfruit Shake (Regular, 591 mL)": (
        [], "The site gives more sugars than carbs, and its calories don't match, so one of them may be wrong."),
    "Flat White (295 mL)": (
        [], "The site gives no fat, though it lists 2% milk, so the fat may be wrong."),
    "Spicy Habanero Chicken Burger (lettuce-wrapped)": (
        [], "The site gives the same values as for the lettuce-wrapped Chubby Chicken Burger, "
            "so they may be a copy."),
}


def item_name(item, category):
    """The name in the app, with a drink's volume."""
    name = " ".join(item["item"].replace("’", "'").split())
    if category == "Kidspack":
        option = re.fullmatch(r".*\((.+)\)", name)
        name = KIDS_OPTIONS.get(name) or KIDS_OPTIONS.get(option and option.group(1))
        if not name:
            raise SystemExit(f"error: unknown kids' pack option {item['item']!r}")
        return name
    if category not in DRINKS:
        return RENAMED.get(name, name)
    volume = f"{exact_number(str(item['servingsize']))} mL"
    size = re.fullmatch(r"(.+) \((.+)\)", name)
    if not size:
        return f"{name} ({volume})"
    if size.group(2) == volume.replace(" mL", "ml"):
        return f"{size.group(1)} ({volume})"
    portion = re.sub(r"^(\d+)oz$", r"\1 oz", size.group(2)).replace(" - ", ", ")
    return f"{size.group(1)} ({portion}, {volume})"


def allergen_statement(item):
    if SHIFTED.fullmatch(item["slug"]):
        if item["mustard2"] in ("", "P", "M"):
            raise SystemExit(f"error: {item['slug']}: the allergens are no longer shifted; update SHIFTED")
        return ""
    marks = {}
    for key, name in ALLERGENS.items():
        found = {item[f"{key}{index}"].strip() for index in INGREDIENTS}
        if not found <= {"", "P", "M"}:
            raise SystemExit(f"error: {item['slug']} has the allergen marks {found}")
        marks[name] = "P" if "P" in found else "M" if "M" in found else ""
    parts = []
    for mark, label in (("P", ""), ("M", "In manufacturing facility: ")):
        names = [name for name in marks if marks[name] == mark]
        if names:
            parts.append(label + ", ".join(names))
    return ". ".join(parts)


def extract(menu, items):
    rows, left_out = [], []
    listed = {entry["slug"] for category in menu.values() for entry in category["items"]}
    shown = {slug for item in items.values() for slug in [item["slug"], *(o["slug"] for o in item["options"])]}
    if shown != set(items) or len(listed) > len(items):
        raise SystemExit("error: items.json doesn't have every size and version")
    # The menu's order, with an item's sizes and versions together.
    order = list(items)
    for item in list(items.values()):
        slugs = [option["slug"] for option in item["options"]]
        if slugs and item["slug"] == next(slug for slug in items if slug in slugs):
            start = order.index(item["slug"])
            order = [slug for slug in order if slug not in slugs]
            order[start:start] = slugs
    if sorted(order) != sorted(items):
        raise SystemExit("error: an item is lost in sorting")
    for slug in order:
        item = items[slug]
        category = item["category"]
        if category not in CATEGORIES or item["publishingstatus"] != "Yes":
            raise SystemExit(f"error: {slug}: category {category!r}, published {item['publishingstatus']!r}")
        values = {column: exact_number(str(item[key])) for key, column in VALUES.items()}
        serving = exact_number(str(item["servingsize"]))
        if serving == 0:
            if slug not in NO_VALUES or any(values.values()):
                raise SystemExit(f"error: {slug} has no serving size")
            left_out.append(f"{item['item'].strip()} ({NO_VALUES[slug]})")
            continue
        name = item_name(item, category)
        if not name.endswith(" mL)"):
            values["serving_g"] = serving
        note = check_values(name, values, SOURCE_ERRORS)
        rows.append(dict(category=CATEGORIES[category], item=name, allergens=allergen_statement(item),
                         note=note, **values))
    return rows, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    data = []
    for name in ("menu.json", "items.json"):
        with open(os.path.join(argv[1], name), encoding="utf-8") as handle:
            data.append(json.load(handle))
    rows, left_out = extract(*data)
    print(f"Read {len(data[1])} sizes and versions.")
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
