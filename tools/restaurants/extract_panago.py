#!/usr/bin/env python3
"""Extracts data/panago.csv from sources/panago/, panago.com's nutrition page
saved from a browser: products.tsv lists the products, <number>.html is the
panel each one opens (saved by fetch_panago.py), and allergens.tsv is the
page's allergen chart.

Usage:
    python3 tools/restaurants/extract_panago.py \
        tools/restaurants/sources/panago tools/restaurants/data/panago.csv

A panel has one table with a column per crust, or a single column. It doesn't
say what a pizza's or a bread's serving is, only its weight. Other listings of
Panago's values give the same weights as one medium slice and one stick, so
the names say that, with a note. Nothing says what part of a pan pizza the
values are for, so those names give the weight.

Drinks have no values on the site. The "calories from fat" are mostly 0 and
have no CSV column.
"""

import html
import os
import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish

ROWS = [("Serving Size (g)*", "serving_g"), ("Cal. (kcal)", "kcal"), ("Cal. from fat (kcal)", None),
        ("Protein (g)", "protein_g"), ("Total fat (g)", "fat_g"), ("Saturated fat (g)", "sat_fat_g"),
        ("Trans fat (g)", "trans_fat_g"), ("Carbohydrates (g)", "carbs_g"), ("Sodium (mg)", "sodium_mg"),
        ("Sugars (g)", "sugars_g"), ("Dietary fibre (g)", "fiber_g")]
CRUSTS = {"OC": "Original", "TC": "Thin", "MC": "Multigrain", "MG": "Multigrain", "MT": "Multigrain Thin",
          "GS": "Gluten-Smart Round"}
ALLERGENS = {"Milk products": "Milk", "Soy products": "Soy", "Eggs": "Egg", "Fish": "Fish",
             "Wheat and gluten": "Wheat and Gluten", "Mustard seeds": "Mustard",
             "Naturally occurring sulphites": "Sulphites", "Peanuts": "Peanuts", "Tree nuts": "Tree Nuts",
             "Shellfish": "Shellfish", "Sesame seeds": "Sesame"}
# Products the allergen chart doesn't list.
NOT_IN_CHART = {"Cheese Pan Pizza", "Churro Bites (16 PC)"}

SLICE_NOTE = "The site gives only the weight; other listings of the same values call it one medium slice."
STICK_NOTE = "The site gives only the weight; another listing of the same values calls it one stick."
PAN_NOTE = "The site doesn't say how much of the 8\" pizza this is."
JAR_NOTE = "One serving, not the whole jar."

NAMES = {
    "Deluxe (pepperoni)": "Deluxe (Pepperoni)",
    "Plant Based Pepperoni Pan Pizza": "Plant-based Pepperoni Pan Pizza",
    "NEW Spicy Avocado Ranch Dip (vegan)": "Spicy Avocado Ranch Dip (vegan)",
    "Chicken Bites": "Chicken Bites (10 pc)",
    "Hot Honey Chicken Bites": "Hot Honey Chicken Bites (10 pc)",
    "BBQ Chicken Bites": "BBQ Chicken Bites (10 pc)",
    "Churro Bites": "Churro Bites (8 pc)",
    "Churro Bites (16 PC)": "Churro Bites (16 pc)",
}
# Items the site prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    **{f"Hot Honey Brooklyn Pepperoni Pizza, {crust} Crust (1 medium slice)": (
        ["carbs_g"], f"The site prints {carbs} g of carbs, less than the {sugars} g of sugars and too little for the "
                     "calories, so it seems to miss the honey; it's left empty.")
       for crust, carbs, sugars in [("Original", 26, 27), ("Thin", 18, 26), ("Multigrain", 25, 26),
                                    ("Multigrain Thin", 17, 26)]},
    "Hot Honey Brooklyn Pepperoni Pizza, Gluten-Smart Round Crust (1 medium slice)": (
        ["carbs_g"], "The site prints 26 g of carbs, too little for the calories, so it seems to miss the honey; it's "
                     "left empty."),
    "Butter Chicken Pizza, Thin Crust (1 medium slice)": (
        ["sat_fat_g"], "The site prints 26 g of saturated fat, more than the 10 g of fat; it's left empty."),
    "Sweet Cupperoni Heat Pizza, Thin Crust (1 medium slice)": (
        ["protein_g"], "The site prints 20 g of protein, twice the other crusts'; it's left empty."),
    "Spicy Paneer Pizza, Original Crust (1 medium slice)": (
        ["sat_fat_g"], "The site prints 0.5 g of saturated fat; the other crusts have 3.5 to 4 g. It's left empty."),
    "Spicy Capicollo Pizza, Multigrain Thin Crust (1 medium slice)": (
        [], "The site prints 260 Calories and 37 g of carbs; the regular thin crust has 200 and 19 g."),
    "Everyday Meat Trio Pizza, Gluten-Smart Round Crust (1 medium slice)": (
        ["trans_fat_g"], "The site prints 1 g of trans fat, ten times the other crusts'; it's left empty."),
    "Hawaiian Pan Pizza, 8\" (122 g)": (
        ["sat_fat_g"], "The site prints 205 g of saturated fat; it's left empty."),
    "Plant-based Pepperoni Pan Pizza, 8\"": (
        ["serving_g"], "The site prints a weight of 11 g, which is impossible; it's left empty."),
}
CALORIES = "prints {} Calories, but its fat, carbs and protein add up to about {}"
# Items whose calories can't be trusted: why.
LEFT_OUT = {
    "Tuscan Pesto Chicken Pizza, Gluten-Smart Round Crust (1 medium slice)": CALORIES.format(18, 171),
    "Pesto Garden Medley Pizza, Multigrain Thin Crust (1 medium slice)": CALORIES.format(16, 158),
    "Garden Veggie Pizza, Thin Crust (1 medium slice)": CALORIES.format(15, 153),
    "BBQ Chicken Bites (10 pc)": CALORIES.format(57, 583),
}


def clean(text):
    return " ".join(html.unescape(re.sub(r"<[^>]+>", "", text)).split())


def read_panel(path):
    """[(column heading, {column: value})], or None when the site has no data."""
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    if "missing-data-container" in text:
        return None
    rows = [[clean(cell) for cell in re.findall(r"<t[hd][^>]*>(.*?)</t[hd]>", row, re.DOTALL)]
            for row in re.findall(r"<tr>(.*?)</tr>", text, re.DOTALL)]
    if [row[0] for row in rows[1:len(ROWS) + 1]] != [label for label, _ in ROWS]:
        raise SystemExit(f"error: {path} has the rows {[row[0] for row in rows]}")
    if len({len(row) for row in rows}) != 1:
        raise SystemExit(f"error: {path} has rows of different lengths")
    return [(heading, {column: exact_number(row[index]) for row, (_, column) in zip(rows[1:], ROWS) if column})
            for index, heading in enumerate(rows[0]) if index]


def read_allergens(path):
    chart = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            _, name, listed = line.rstrip("\n").split("\t")
            names = [ALLERGENS[allergen.strip()] for allergen in listed.split(",") if allergen.strip()]
            chart[name] = ", ".join(sorted(names))
    return chart


def describe(sections, name, heading, values):
    """(category, item, note)"""
    category = sections[-1]
    item = NAMES.get(name, name)
    if category == "Pan Pizzas":
        weight = "" if values["serving_g"] == 11 else f" ({values['serving_g']} g)"  # 11: see SOURCE_ERRORS
        return category, f'{item}, 8"{weight}', PAN_NOTE
    if sections[0] == "Pizzas":
        pizza = item if item.endswith("Pizza") else f"{item} Pizza"
        return category, f"{pizza}, {CRUSTS[heading]} Crust (1 medium slice)", SLICE_NOTE
    if category == "Cheezy Breads":
        return category, f"{item} (1 stick)", STICK_NOTE
    if category.startswith("Fire Grilled Wings"):
        return "Fire Grilled Wings", item, ""
    if name.endswith(" Jar"):
        return category, f"{item} ({values['serving_g']} g)", JAR_NOTE
    return category, item, ""


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    chart = read_allergens(os.path.join(argv[1], "allergens.tsv"))
    items, skipped, without_values, problems = [], [], [], []
    with open(os.path.join(argv[1], "products.tsv"), encoding="utf-8") as handle:
        products = [line.rstrip("\n").split("\t") for line in handle]
    for path, name, number in products:
        columns = read_panel(os.path.join(argv[1], f"{number}.html"))
        if columns is None:
            without_values.append(name)
            continue
        if name not in chart and name not in NOT_IN_CHART:
            raise SystemExit(f"error: the allergen chart doesn't have {name!r}")
        for heading, values in columns:
            category, item, note = describe(path.split(" > "), name, heading, values)
            if item in LEFT_OUT:
                skipped.append(f"{item}: {LEFT_OUT[item]}")
                continue
            try:
                error_note = check_values(item, values, SOURCE_ERRORS)
            except SystemExit as error:
                problems.append(str(error))
                continue
            warning = energy_warning({**dict.fromkeys(("protein_g", "carbs_g", "fat_g")), **values})
            if warning and item not in SOURCE_ERRORS:
                problems.append(f"error: {item}: {warning} Check the panel and add it to SOURCE_ERRORS")
            items.append(dict(category=category, item=item, allergens=chart.get(name, ""),
                              note=" ".join(filter(None, [note, error_note])), **values))
    if problems:
        raise SystemExit("\n".join(problems))
    skipped.append(f"no values on the site: {', '.join(without_values)}")
    finish(items, skipped, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
