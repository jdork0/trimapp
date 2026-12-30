#!/usr/bin/env python3
"""Extracts data/starbucks.csv from sources/starbucks/, the menu data of
starbucks.ca, saved by fetch_starbucks.py.

Usage:
    python3 tools/restaurants/extract_starbucks.py \
        tools/restaurants/sources/starbucks tools/restaurants/data/starbucks.csv

Every size is an item. A drink's serving is in mL, so it goes in the name,
since the CSV's serving is in grams. The values are for the drink as it's
made by default; the note says which milk that is, when the recipe has one.

The site also gives caffeine, which the CSV has no column for. It doesn't
give calcium, iron or potassium, or any drink's allergens.

Coffee beans, tea boxes and the shopping bag have no nutrition values, and
are left out with everything else that has none.

The script stops on a unit, nutrient or size it doesn't know, a value the page
displays differently, and the problems common.check_values and common.finish
look for.
"""

import json
import os
import re
import sys

from common import check_values, exact_number, finish

# Each nutrient's id: its CSV column and unit.
VALUES = {
    "totalFat": ("fat_g", "g"),
    "saturatedFat": ("sat_fat_g", "g"),
    "transFat": ("trans_fat_g", "g"),
    "cholesterol": ("cholesterol_mg", "mg"),
    "sodium": ("sodium_mg", "mg"),
    "totalCarbs": ("carbs_g", "g"),
    "dietaryFiber": ("fiber_g", "g"),
    "sugars": ("sugars_g", "g"),
    "protein": ("protein_g", "g"),
}
IGNORED = {"caffeine"}

# Size names that go in the item's name. The others are one-size items.
SIZES = {"Kids", "Short", "Tall", "Grande", "Venti", "Trenta", "Solo", "Doppio", "Triple", "Quad"}
ONE_SIZE = re.compile(r"1 (Piece|Serving)|\d+ (ml|mL|fl oz)|Traveler")

# The menu's promotional category: used only for items that no other has.
PROMOTIONS = "The Latest"

# The milk in a default recipe: how the note says it.
MILKS = {
    "2% Milk Base Milk Option": "2% milk",
    "Whole Milk Base Milk Option": "whole milk",
    "Oat Beverage Base Milk Option": "oat beverage",
    "Coconut Milk Base Milk Option": "coconut milk",
    "Sweet Cream Milk Base Milk Option": "sweet cream",
}

# The Travellers hold 2.8 L, twelve cups, and the values are for one cup.
PER_CUP = re.compile(r"^Coffee Traveller\b")

# Items the site has wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Gluten-Free Marshmallow Dream Bar": (
        ["serving_g"], "The site gives 28 g, less than the bar's fat, carbs and protein, so the weight is left out."),
    "Ginger Molasses Cookie": (
        ["serving_g"], "The site gives 70 g, less than the cookie's fat, carbs and protein, so the weight is left out."),
    "Well Lemon + Ginger + Honey Elixir (60 mL)": (
        ["carbs_g", "sugars_g"], "The site gives more sugars (8 g) than carbs (6 g), so both are left out."),
    "Double-Smoked Bacon, Cheddar & Egg Sandwich": (
        ["trans_fat_g"], "The site gives 4 g of trans fat, about ten times the similar sandwiches, so it's left out."),
}
# Items not worth having, by uri: why.
LEFT_OUT = {"/product/2121590/single": "its values are for one bar, which is an item already"}


def clean(text):
    """The text with plain spaces, and one kind of dash with spaces around it."""
    return re.sub(r"\s*–\s*", " - ", " ".join(text.split()))


def categories(menu):
    """{uri: category}: the menu's second level, such as Hot Coffee & Espresso,
    of the first place that lists the product."""
    result, promoted = {}, {}

    def add(category, title, found):
        for product in category["products"]:
            found.setdefault(product["uri"], clean(title))
        for child in category["children"]:
            add(child, title, found)

    for top in menu["menus"]:
        found = promoted if top["name"] == PROMOTIONS else result
        add({"products": top["products"], "children": []}, top["name"], found)
        for child in top["children"]:
            add(child, child["name"], found)
    return {**promoted, **result}


def displayed(fact, name, unit):
    """The fact's value, when the page displays the same."""
    if fact["unitOfMeasure"] != unit:
        raise SystemExit(f"error: {name}: {fact['id']} is in {fact['unitOfMeasure']!r}, not {unit!r}")
    text = fact["displayValue"].strip().removesuffix(unit).strip()
    value = exact_number(text)
    if value != fact["value"]:
        raise SystemExit(f"error: {name}: {fact['id']} is {fact['value']} but the page displays {text!r}")
    return value


def read_values(name, nutrition):
    """The CSV's values, and the serving in mL (None for food)."""
    values = {"kcal": exact_number(str(nutrition["calories"]["displayValue"]).strip())}
    for fact in nutrition["additionalFacts"]:
        for part in [fact, *fact.get("subfacts", [])]:
            if part["id"] in IGNORED:
                continue
            if part["id"] not in VALUES:
                raise SystemExit(f"error: {name} has the unknown nutrient {part['id']!r}")
            column, unit = VALUES[part["id"]]
            values[column] = displayed(part, name, unit)
    missing = [column for column, _ in VALUES.values() if column not in values]
    if missing:
        raise SystemExit(f"error: {name} has no {missing}")
    amount, unit = nutrition["servingSize"]["displayValue"].split()
    if unit == "ml":
        return values, exact_number(amount)
    if unit != "g":
        raise SystemExit(f"error: {name}: the serving is in {unit!r}")
    values["serving_g"] = exact_number(amount)
    return values, None


def item_name(name, size, volume):
    """The product's name with its size and volume."""
    if size in SIZES:
        name = f"{name} - {size}"
    elif not ONE_SIZE.fullmatch(size):
        raise SystemExit(f"error: {name} has the unknown size {size!r}")
    if PER_CUP.search(name):
        return f"{name} (one {volume} mL cup)"
    if volume is None or re.search(r"\d ?ml\b", name, re.IGNORECASE):
        return name
    return f"{name} ({volume} mL)"


def milk_note(size, name):
    milks = []
    for part in size["recipe"]["default"]:
        option = part.get("skuName") or ""
        if option.endswith("Base Milk Option"):
            if option not in MILKS:
                raise SystemExit(f"error: {name} has the unknown milk {option!r}")
            milks.append(MILKS[option])
    return f"Made the default way, with {' and '.join(milks)}." if milks else ""


def extract(menu, products):
    places = categories(menu)
    if set(places) != set(products):
        raise SystemExit(f"error: not in both the menu and the products: {sorted(set(places) ^ set(products))}")
    if not set(LEFT_OUT) <= set(products):
        raise SystemExit(f"error: LEFT_OUT lists products the menu doesn't have: {sorted(set(LEFT_OUT) - set(products))}")

    rows, left_out = [], []
    for uri, product in products.items():
        name = clean(product["name"])
        if uri in LEFT_OUT:
            left_out.append(f"{name}: {LEFT_OUT[uri]}")
            continue
        for size in product["sizes"]:
            if not size["nutrition"]:
                left_out.append(f"{name}, {size['name']}: it has no nutrition values")
                continue
            values, volume = read_values(name, size["nutrition"])
            item = item_name(name, size["name"], volume)
            allergens = size["allergens"]["text"].strip()
            notes = [check_values(item, values, SOURCE_ERRORS), milk_note(size, name)]
            rows.append(dict(category=places[uri], item=item,
                             allergens="" if allergens in ("N/A", "None") else allergens,
                             note=" ".join(note for note in notes if note), **values))
    return rows, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    with open(os.path.join(argv[1], "menu.json"), encoding="utf-8") as handle:
        menu = json.load(handle)
    with open(os.path.join(argv[1], "products.json"), encoding="utf-8") as handle:
        products = json.load(handle)
    print(f"Read {len(products)} products.")
    rows, left_out = extract(menu, products)
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
