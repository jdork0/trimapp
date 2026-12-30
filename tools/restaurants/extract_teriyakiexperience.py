#!/usr/bin/env python3
"""Extracts data/teriyakiexperience.csv from sources/teriyakiexperience/, the
menu of teriyakiexperience.com: its three category pages (signature-meals.html,
sides.html, sauces.html) and menu_item.json, the site's WordPress data for
every item (wp-json/wp/v2/menu_item), with the content of each item's page.

Usage:
    python3 tools/restaurants/extract_teriyakiexperience.py \
        tools/restaurants/sources/teriyakiexperience \
        tools/restaurants/data/teriyakiexperience.csv

An item's content holds its values and, for the meals, the amounts for five
proteins. The "Change Protein" menu takes the meal's own protein off the
meal's values and adds the chosen one; this does the same sum. The site gives
no serving weights, allergens, calcium, iron or potassium.

- Cholesterol is left empty after a change of protein. The meals hold more
  than the site's amount for their protein (a chicken meal has 35 mg, chicken
  15), so the page would show 20 mg for tofu; or less (beef: 45 and 80).
- For the two beef meals the page shows 80 mg of cholesterol, though their own
  value is 45: left empty.
- Classic Chicken and Classic Beef Teriyaki are the same meal with another
  protein. Each has its own values, so neither is made from the other, and the
  other proteins are only taken from the chicken one.

The data has older copies of some nutrients ("totalFat": 123) that the page
doesn't show; only the shown ones are read. Items without real values (all 0,
or 123 as a placeholder) are left out and printed.

The script stops on a label, unit, protein or missing value it doesn't know,
and the problems common.check_values and common.finish look for.
"""

import html
import json
import os
import re
import sys
from decimal import Decimal

from common import check_values, exact_number, finish

CATEGORIES = [("signature-meals", "Signature Meals"), ("sides", "Sides"), ("sauces", "Sauces")]

# What the page shows, in order: each label's key in the data, unit and column.
SHOWN = [
    ("Calories", "calories", "cal", "kcal"),
    ("Fat", "fat", "g", "fat_g"),
    ("Saturated Fat", "saturatedFat", "g", "sat_fat_g"),
    ("Trans Fat", "transFat", "g", "trans_fat_g"),
    ("Carbohydrates", "carbohydrates", "g", "carbs_g"),
    ("Fibre", "fibre", "g", "fiber_g"),
    ("Sugars", "sugars", "g", "sugars_g"),
    ("Protein", "protein", "g", "protein_g"),
    ("Cholesterol", "cholesterol", "mg", "cholesterol_mg"),
    ("Sodium", "sodium", "mg", "sodium_mg"),
]
COLUMN = {key: column for _, key, _, column in SHOWN}
PROTEINS = ["Beef", "Chicken", "Salmon", "Shrimp", "Tofu"]

# Items whose shown values are all this number or absent.
NO_VALUES = {
    "Side Rice": 0, "Side Mixed Veggies": 123, "Edamame": 0,
    "Gyoza Dumpling": 0, "Tempura Shrimp": 0, "Spring Roll": 0,
}
# Meals named without a protein: it goes in the name.
ANY_PROTEIN = {"Bento Box", "Protein Bowl"}
# Proteins not to work out for a meal (see above).
SKIPPED = {"Classic Chicken Teriyaki": {"Beef"}, "Classic Beef Teriyaki": set(PROTEINS) - {"Beef"}}

BASES = ["steamed rice", "udon noodles", "yakisoba noodles"]
PORTION = "Serving size 2 - 3 portions."
SOURCE_ERRORS = {
    meal: (["cholesterol_mg"], f"With {base}. The site gives two values for cholesterol, so it's left out.")
    for meal, base in [("Classic Beef Teriyaki", "steamed rice"), ("Ginger Sesame Beef", "udon noodles")]
}


def clean(markup):
    return " ".join(html.unescape(re.sub(r"<[^>]+>", " ", markup)).split())


def one(pattern, text, what):
    found = re.findall(pattern, text, re.DOTALL)
    if len(found) != 1:
        raise SystemExit(f"error: {what}: found {len(found)} times")
    return found[0]


def parse(argument):
    """The value of a JSON.parse('...') call, whose string has \\u0022 for quotes."""
    text = one(r"^JSON\.parse\('([^']*)'\)$", argument, f"data {argument[:60]!r}")
    return json.loads(json.loads(f'"{text}"'))


def listed(folder, page, category):
    """The names on a category page."""
    with open(os.path.join(folder, f"{page}.html"), encoding="utf-8") as handle:
        text = handle.read()
    main = text[text.index("<main"):text.index("</main>")]
    if clean(one(r"<h2\b.*?</h2>", main, f"{page}: title")) != category:
        raise SystemExit(f"error: {page} isn't {category}")
    return [clean(name) for name in re.findall(r"<h3\b.*?</h3>", main, re.DOTALL)]


def amounts(name, data):
    """The shown values as decimals."""
    result = {}
    for key in COLUMN:
        text = str(data[key]) if data.get(key) is not None else ""
        exact_number(text)
        result[key] = Decimal(text)
    return result


def read_item(name, content):
    """(values, proteins by name, the meal's own protein, texts)"""
    shown = [(clean(label), key, clean(unit)) for key, label, unit in re.findall(
        r"nutrient: '(\w+)'.*?<div class=\"min-w[^>]*>(.*?)</div>.*?x-text=\"total[^>]*></span><span>(.*?)</span>",
        content, re.DOTALL)]
    if shown != [(label, key, unit) for label, key, unit, _ in SHOWN]:
        raise SystemExit(f"error: {name} shows {shown}")
    values = parse(one(r"nutrition: (JSON\.parse\(.*?\)),\n", content, f"{name}: values"))
    raw = one(r"proteins: (.*?),\n", content, f"{name}: proteins")
    proteins = [] if raw == "[]" else parse(raw)
    own = one(r"protein\.id == '(\d+)'", content, f"{name}: own protein")
    own = next((protein["name"] for protein in proteins if str(protein["id"]) == own), None)
    texts = [clean(text) for text in re.findall(r"<p\b.*?</p>", content, re.DOTALL)]
    return values, {protein["name"]: protein for protein in proteins}, own, texts


def with_base(name, texts):
    """The note saying what the meal's rice or noodles are."""
    found = [base for base in BASES if base in texts[-1]]
    if len(found) != 1 and name != "Protein Bowl":
        raise SystemExit(f"error: {name} comes with {found}")
    return f"With {found[0]}." if found else "Without rice or noodles."


def meals(name, values, proteins, own, texts):
    """(item, values, note) for the meal and for each other protein."""
    if sorted(proteins) != PROTEINS or own is None:
        raise SystemExit(f"error: {name} has the proteins {sorted(proteins)}, its own is {own}")
    if name not in ANY_PROTEIN and own not in name:
        raise SystemExit(f"error: {name} is made with {own}")
    note = with_base(name, texts)
    yield f"{name} with {own}" if name in ANY_PROTEIN else name, values, note
    taken = amounts(own, proteins[own])
    for protein in PROTEINS:
        if protein == own or protein in SKIPPED.get(name, ()):
            continue
        added = amounts(protein, proteins[protein])
        changed = {key: values[key] - taken[key] + added[key] for key in COLUMN if key != "cholesterol"}
        if any(values[key] < taken[key] for key in changed):
            raise SystemExit(f"error: {name} has less than its {own}")
        item = f"{name} with {protein}" if name in ANY_PROTEIN else f"{name}, {protein} instead of {own}"
        yield item, changed, f"{note} The site works these values out by changing the protein; approximate."


def extract(folder):
    with open(os.path.join(folder, "menu_item.json"), encoding="utf-8") as handle:
        data = json.load(handle)
    contents = {clean(item["title"]["rendered"]): item["content"]["rendered"] for item in data}
    names = {name: category for page, category in CATEGORIES for name in listed(folder, page, category)}
    if len(contents) != len(data) or set(names) != set(contents):
        raise SystemExit(f"error: the pages and the data differ: {sorted(set(names) ^ set(contents))}")
    if set(NO_VALUES) - set(names):
        raise SystemExit("error: NO_VALUES lists items the menu doesn't have")

    rows, left_out = [], []
    for name, category in names.items():
        raw, proteins, own, texts = read_item(name, contents[name])
        if name in NO_VALUES:
            if {raw.get(key) for key in COLUMN} - {None} != {NO_VALUES[name]}:
                raise SystemExit(f"error: {name} has values now")
            left_out.append(f"{name}: no values (the data has only {NO_VALUES[name]})")
            continue
        values = amounts(name, raw)
        if category == "Signature Meals":
            found = meals(name, values, proteins, own, texts)
        elif proteins:
            raise SystemExit(f"error: {name} has a choice of protein")
        elif category == "Sauces":
            found = [(f"{name} Sauce", values, "The site doesn't say how much sauce this is. Meals already include theirs.")]
        else:
            if texts != [PORTION]:
                raise SystemExit(f"error: {name} is described as {texts}")
            found = [(name, values, "The site says \"Serving size 2 - 3 portions\", not whether the values are for one.")]
        for item, amount, note in found:
            row = {COLUMN[key]: exact_number(str(value)) for key, value in amount.items()}
            note = check_values(item, row, SOURCE_ERRORS) or note
            rows.append(dict(category=category, item=item, note=note, **row))
    print(f"Read {len(names)} items.")
    return rows, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows, left_out = extract(argv[1])
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
