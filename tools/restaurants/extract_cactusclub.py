#!/usr/bin/env python3
"""Extracts data/cactusclub.csv from sources/cactusclub.pdf, Cactus Club
Cafe's nutrition information for Canada (last updated October 28, 2026).

Usage:
    python3 tools/restaurants/extract_cactusclub.py \
        tools/restaurants/sources/cactusclub.pdf tools/restaurants/data/cactusclub.csv

Each row is a name and 11 values at one height. PDFKit merges some
neighbouring cells ("1 180" is trans fat and cholesterol), but no cell is
empty, so the row's numbers are read left to right and must be exactly 11.

Dips, dressings and sides are rows of their own, printed again in each
section that offers them. The repeats are kept once; when the portion
differs, the name says which one it is.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

EDITION = "LAST UPDATED: OCTOBER 28, 2026"
COLUMNS = [("SERVING SIZE (G)", "serving_g"), ("CALS (KCAL)", "kcal"), ("TOTAL FAT (G)", "fat_g"),
           ("SATURATED FAT (G)", "sat_fat_g"), ("TRANSFAT (G)", "trans_fat_g"), ("CHOLESTEROL (MG)", "cholesterol_mg"),
           ("SODIUM (MG)", "sodium_mg"), ("CARB (G)", "carbs_g"), ("DIETARY FIB (G)", "fiber_g"),
           ("SUGAR (G)", "sugars_g"), ("PROTEIN (G)", "protein_g")]
PAGES = range(2, 7)
NAMES_END, HEADER_END = 205, 125
ROWS = 142  # 30 + 38 + 27 + 35 + 12
TEST = "Test Locations Only"
SECTIONS = {
    "START + SHARE": "Start + Share",
    "HANDHELDS": "Handhelds",
    "SALADS": "Salads",
    "BOWLS": "Bowls",
    "SUSHI": "Sushi",
    "BURGERS": "Burgers",
    "MAINS": "Mains",
    "STEAKS": "Steaks",
    "DESSERTS": "Desserts",
    "TEST LOCATIONS ONLY": TEST,
}
# Headings inside a section. The test page's rows all stay in its section.
SUBSECTIONS = {
    "Sides:": "Sides",
    "Proteins:": "Salad Proteins",
    "Toppings/Sauces:": "Steak Toppings + Sauces",
    "Protein:": None,
}

# Printed name, or (printed name, grams) when portions differ → name in the
# app. Other names are kept, with capitals if they have none.
NAMES = {
    "Sea Salted Fries": "Sea Salted Fries (appetizer)",
    "Crispy Yam Fries": "Crispy Yam Fries (appetizer)",
    "Truffle Fries": "Truffle Fries (appetizer)",
    "sea salted fries": "Sea Salted Fries (side)",
    "yam fries": "Yam Fries (side)",
    "truffle fries": "Truffle Fries (side)",
    "Wagyu Beef Carpaccio w/ Garlic Butter Crostinis": "Wagyu Beef Carpaccio with Garlic Butter Crostinis",
    "Wagyu Beef Carpaccio w/ Grilled Crostini": "Wagyu Beef Carpaccio with Grilled Crostini",
    "Avocado Dip": "Avocado Dip (appetizer)",
    ("avocado dip", 45): "Avocado Dip (45 g, with fajitas)",
    ("avocado dip", 40): "Avocado Dip (40 g, with tacos)",
    "kale salad (no dressing)": "Side Kale Salad (no dressing)",
    ("kale dressing", 20): "Kale Dressing (20 g, for a side salad)",
    ("kale dressing", 45): "Kale Dressing (45 g, for a full salad)",
    "fresh greens": "Fresh Greens (side)",
    ("maple mustard vinaigrette", 7.5): "Maple Mustard Vinaigrette (7.5 g, for a side salad)",
    ("maple mustard vinaigrette", 30): "Maple Mustard Vinaigrette (30 g, for a full salad)",
    "mango lime puree": "Mango Lime Purée",
    "seared tuna": "Seared Tuna (salad protein)",
    "lemon thyme chicken": "Lemon Thyme Chicken (salad protein)",
    "grilled chicken": "Grilled Chicken (salad protein)",
    "cajun chicken": "Cajun Chicken (salad protein)",
    "lemongrass chicken": "Lemongrass Chicken (salad protein)",
    "baked salmon": "Baked Salmon (salad protein)",
    "soy sauce (30ml)": "Soy Sauce (30 mL)",
    "8 oz sirloin (steak only)": "8 oz Sirloin (steak only)",
    "6oz filet mignon (steak only)": "6 oz Filet Mignon (steak only)",
    "14oz ribeye (steak only)": "14 oz Ribeye (steak only)",
    "mashed potatoes": "Mashed Potatoes (side)",
    "seasonal vegetables": "Seasonal Vegetables (side)",
    "atlantic lobster tail": "Atlantic Lobster Tail (side)",
    "mushrooms + red wine jus": "Mushrooms + Red Wine Jus",
    "London Fog Crème Brulee": "London Fog Crème Brûlée",
    "Pumpkin Spice Pot de Creme": "Pumpkin Spice Pot de Crème",
    "Chocolate Peanut Butter Crunch Bar (TEST)": "Chocolate Peanut Butter Crunch Bar",  # the same values
    "Caesar dressing": "Caesar Dressing (60 g, for a full salad)",
    "Caesar Dressing": "Caesar Dressing (20 g, for a side salad)",
    "Honey Mustard": "Honey Mustard (test locations)",
}

TEST_NOTE = "Sold only at test locations."
NOTES = {
    "Chicken Tenders & Caesar": "The guide doesn't mention the dressing, but prints less fat than a 60 g Caesar "
                                "dressing has, so it doesn't seem to be included.",
}
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Fire Roasted Salsa": (
        ["trans_fat_g"], "The guide prints 3 g of trans fat, more than the 0.4 g of fat; it's left empty."),
    "Chocolate Lava Cake": (
        ["fiber_g", "sugars_g"], "The guide prints 30 g of fibre and 90 g of sugars, together more than the 111 g of "
                                 "carbs; they're left empty."),
}


def read_rows(pdf_path):
    """[(category, printed name, {column: value})], as printed."""
    lines = pdf_positioned_lines(pdf_path)
    if not any(line.page == 1 and line.text == EDITION for line in lines):
        raise SystemExit(f"error: page 1 doesn't say {EDITION!r}")
    rows = []
    for page in PAGES:
        on_page = [line for line in lines if line.page == page]
        headers = sorted((line for line in on_page if line.y < HEADER_END), key=lambda line: line.x)
        if [line.text for line in headers] != [header for header, _ in COLUMNS]:
            raise SystemExit(f"error: page {page}: the columns are {[line.text for line in headers]}")
        section = category = None
        body = [line for line in on_page if line.y >= HEADER_END]
        used = 0
        for name in (line for line in body if line.x < NAMES_END):
            cells = sorted((line for line in body if line.x >= NAMES_END and abs(line.y - name.y) < 2),
                           key=lambda line: line.x)
            used += 1 + len(cells)
            if not cells:
                if name.text in SECTIONS:
                    section = category = SECTIONS[name.text]
                elif name.text in SUBSECTIONS:
                    category = section if section == TEST else SUBSECTIONS[name.text]
                else:
                    raise SystemExit(f"error: page {page}: unknown heading {name.text!r}")
                continue
            numbers = " ".join(line.text for line in cells).split()
            if len(numbers) != len(COLUMNS):
                raise SystemExit(f"error: page {page}: {name.text!r} has {len(numbers)} values: {numbers}")
            rows.append((category, name.text,
                         {column: exact_number(text) for (_, column), text in zip(COLUMNS, numbers)}))
        if used != len(body):
            raise SystemExit(f"error: page {page}: {len(body) - used} lines belong to no row")
    if len(rows) != ROWS:
        raise SystemExit(f"error: read {len(rows)} rows, expected {ROWS}")
    return rows


def item_name(name, grams):
    known = NAMES.get((name, grams)) or NAMES.get(name)
    if known:
        return known
    if any(key[0] == name for key in NAMES if isinstance(key, tuple)):
        raise SystemExit(f"error: {name!r} has a new portion, {grams} g; add it to NAMES")
    return " ".join(word.capitalize() for word in name.split()) if name == name.lower() else name


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items = []
    for category, name, values in read_rows(argv[1]):
        item = item_name(name, values["serving_g"])
        warning = energy_warning(values)
        note = check_values(item, values, SOURCE_ERRORS)
        if warning and item not in SOURCE_ERRORS:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        notes = [TEST_NOTE if category == TEST else "", NOTES.get(item, ""), note]
        items.append(dict(category=category, item=item, note=" ".join(filter(None, notes)), **values))
    unused = set(NAMES.values()) | set(NOTES)
    unused -= {row["item"] for row in items}
    if unused:
        raise SystemExit(f"error: NAMES or NOTES lists items the guide doesn't have: {sorted(unused)}")
    finish(items, [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
