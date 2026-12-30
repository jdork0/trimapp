#!/usr/bin/env python3
"""Extracts data/thekeg.csv from sources/thekeg.pdf, The Keg's nutrition guide
(November 2023; the PDF has no later edition).

Usage:
    python3 tools/restaurants/extract_thekeg.py \
        tools/restaurants/sources/thekeg.pdf tools/restaurants/data/thekeg.csv

Each row is a name and 15 values at one height, but PDFKit merges some cells
that aren't neighbours ("40 9" is carbs and calcium), as wide as the space
between them. So the first value of a line is placed by its left edge, the
last by its right edge, and any between them in the columns left empty. The
script stops unless that fills the row exactly.

The lunch menu repeats dishes of the dinner menu. SAME gives them the dinner
menu's name, so common.finish keeps one and stops if the values differ. Pages
10 to 18 are the same guide in French. Vitamins A and C have no CSV column.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

# Each column's middle, left to right, and its CSV column.
COLUMNS = [(182.5, "serving_g"), (225.4, "kcal"), (265, "fat_g"), (303.7, "sat_fat_g"), (343.4, "trans_fat_g"),
           (382.9, "cholesterol_mg"), (421.6, "sodium_mg"), (460.4, "carbs_g"), (499, "fiber_g"),
           (538.6, "sugars_g"), (578.3, "protein_g"), (617.8, None), (657.4, None), (697, "calcium_dv"),
           (735.8, "iron_dv")]
DIGIT = 3.33  # the width of one digit
NAMES_END, HEADER_END = 165, 52
PAGES = range(2, 10)
ROWS = 139
SECTIONS = {
    (2, "APPETIZERS"): "Appetizers",
    (2, "SALADS + SOUPS"): "Salads + Soups",
    (2, "STEAK + PRIME RIB"): "Steak + Prime Rib",
    (3, "KEG CLASSICS"): "Keg Classics",
    (3, "ADD TO YOUR MEAL"): "Add to Your Meal",
    (4, "MAINS"): "Mains",
    (4, "ACCOMPANIMENTS"): "Accompaniments",
    (5, "CASUAL BITES"): "Casual Bites",
    (5, "SHAREABLE SIDES"): "Shareable Sides",
    (6, "APPETIZERS + SOUPS + SALADS"): "Lunch: Appetizers + Soups + Salads",
    (6, "MAINS"): "Lunch: Mains",
    (7, "STEAKS + PRIME RIB"): "Lunch: Steaks + Prime Rib",
}
WHOLE_PAGE = {8: "Kids", 9: "Desserts"}  # pages without section headings

NAMES = {
    "Iceberg Wedge Salad Ranch Option": "Iceberg Wedge Salad with Ranch",
    "Iceberg Wedge Salad Blue": "Iceberg Wedge Salad with Blue Cheese",
    "Teriyaki Sirloin (8oz)": "Teriyaki Sirloin (8 oz)",
    "Bleu Cheese Filet (7 oz)": "Blue Cheese Filet (7 oz)",
    "Oven Baked Salmon (SEM)": "Oven Baked Salmon",
    "Lobster tail dinner (two tails)": "Lobster Tail Dinner (two tails)",
    "Baked Potato works": "Baked Potato with the Works",
    "with Ketchup": "Keg Fries with Ketchup",
    "Side of Bearnaise": "Béarnaise Sauce (side)",
    "Side of Peppercorn": "Peppercorn Sauce (side)",
    "Side of Garlic Confit Butter": "Garlic Confit Butter (side)",
    "Loaded Nachos (Regular)": "Loaded Nachos",
    "Add Spicy Chicken": "Spicy Chicken (add-on for nachos)",
    "Add Spicy Beef": "Spicy Beef (add-on for nachos)",
    "Nachos + Chicken": "Loaded Nachos with Spicy Chicken",
    "Nachos + Beef": "Loaded Nachos with Spicy Beef",
    "Atlantic Lobster Tail": "Atlantic Lobster Tail (add-on)",
    "Shrimp & Scallop Oscar": "Shrimp & Scallop Oscar (add-on)",
    "Single Crab Cake": "Single Crab Cake (add-on)",
    "Keg Burger": "Keg Burger with Fries",
    "Caesar Salad": "Keg Caesar Salad",
    "6 oz Sirloin For Kids": "Kids 6 oz Sirloin",
    "Burst O'Berry": "Burst O'Berry (kids drink)",
    "Just Peachy": "Just Peachy (kids drink)",
    "Kids Milk Chocolate": "Kids Chocolate Milk",
    "Crème Brule": "Crème Brûlée",
    "Mini Crème Brule": "Mini Crème Brûlée",
}
# Lunch dishes: (page, printed name) → the dinner menu's name.
SAME = {
    (6, "Three Pepper Wings"): "3 Pepper Wings",
    (6, "Crispy Fried Cauliflower"): "Crispy Cauliflower",
    (6, "Wedge Salad - Ranch"): "Iceberg Wedge Salad with Ranch",
    (6, "Wedge Salad - Blue Cheese"): "Iceberg Wedge Salad with Blue Cheese",
    (6, "Prime Rib Sandwich"): "Prime Rib Sandwich (lunch menu)",
    (5, "Prime Rib Sandwich"): "Prime Rib Sandwich (dinner menu)",
    (7, "Top Sirloin (6 oz)"): "Grilled Top Sirloin (6 oz)",
    (7, "Top Sirloin (8 oz)"): "Grilled Top Sirloin (8 oz)",
    (7, "Teriyaki Sirloin"): "Teriyaki Sirloin (8 oz)",
    (7, "Filet Mignon"): "Filet Mignon (7 oz)",
    (7, "Prime Rib (10 oz)"): "Prime Rib Classic (10 oz)",
}
BLANKS = {"Kids Ice Cream - Chocolate": ["carbs_g"]}  # cells the guide leaves empty

NOTES = {
    "Loaded Nachos": "Regular size.",
}
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Prime Rib (18 oz)": (
        ["carbs_g", "fiber_g", "sugars_g", "calcium_dv"],
        "The guide prints 0 for the carbs, fibre, sugars and calcium, unlike the smaller sizes; they're left empty."),
    "BBQ Rib Dinner, Half": (
        ["serving_g"], "The guide prints 1280 Calories, but its fat, carbs and protein add up to about 860. It gives "
                       "the full dinner's weight, so the weight is left empty."),
    "Keg Caesar Salad with Chicken": (
        ["fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g", "sugars_g",
         "protein_g", "calcium_dv", "iron_dv"],
        "The guide repeats the plain salad's values except the calories, so they're left empty."),
    "Rigatoni": (
        ["fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g", "sugars_g",
         "protein_g", "calcium_dv", "iron_dv"], "The guide prints 0 for everything but the calories."),
    "Just Peachy (kids drink)": (
        ["sugars_g"], "The guide prints 77 g of sugars, more than the 67 g of carbs; it's left empty."),
    "Billy Miner Pie": (
        ["sugars_g"], "The guide prints 76 g of sugars, more than the 68 g of carbs; it's left empty."),
    "Kids Pop - Root Beer": (
        ["sugars_g"], "The guide prints 0 g of sugars, but 26 g of carbs; the sugars are left empty."),
    "Kids Ice Cream - Chocolate": ([], "The guide leaves the carbs empty."),
}
# Rows left out: why.
LEFT_OUT = {
    "Carrot Cake (USA only)": "sold only in the US",
    "Grilled Jumbo Shrimp": "prints 150 Calories, but its fat, carbs and protein add up to about 657",
    "Keg Caesar Salad with Shrimp": "prints 490 Calories, but its fat, carbs and protein add up to about 984",
}


def split_cells(line):
    """[(text, middle or None)]: None for a value between the first and last."""
    words = line.text.split()
    cells = [(word, None) for word in words]
    cells[0] = (words[0], line.x + len(words[0]) * DIGIT / 2)
    if len(words) > 1:
        cells[-1] = (words[-1], line.x + line.width - len(words[-1]) * DIGIT / 2)
    return cells


def read_row(name, lines):
    """The row's 15 cells, left to right; None for one the guide leaves empty."""
    cells = [None] * len(COLUMNS)
    between = []
    for line in lines:
        placed = []
        for text, middle in split_cells(line):
            if middle is None:
                between.append((text, placed[0]))
                continue
            column = min(range(len(COLUMNS)), key=lambda index: abs(COLUMNS[index][0] - middle))
            if abs(COLUMNS[column][0] - middle) > 6 or cells[column] is not None:
                raise SystemExit(f"error: {name}: can't place {text!r} of {line}")
            cells[column] = text
            placed.append(column)
    for text, after in between:
        column = next((index for index in range(after, len(COLUMNS)) if cells[index] is None), None)
        if column is None:
            raise SystemExit(f"error: {name}: no column for {text!r}")
        cells[column] = text
    empty = [COLUMNS[index][1] for index, cell in enumerate(cells) if cell is None]
    if empty != BLANKS.get(name, []):
        raise SystemExit(f"error: {name}: the columns {empty} are empty: {cells}")
    return cells


def read_rows(pdf_path):
    """[(page, category, name, {column: value})], as printed."""
    rows, category = [], None
    lines = [line for line in pdf_positioned_lines(pdf_path) if line.page in PAGES and line.y > HEADER_END]
    for name in (line for line in lines if line.x < NAMES_END):
        text = " ".join(name.text.split())
        if (name.page, text) in SECTIONS:
            category = SECTIONS[name.page, text]
            continue
        values = [line for line in lines
                  if line.page == name.page and abs(line.y - name.y) < 2 and line.x >= NAMES_END
                  and re.fullmatch(r"(?:[\d.]+|N/A)(?: (?:[\d.]+|N/A))*", line.text)]
        if len(values) < 5:
            continue  # a heading, a footnote or a hidden copy of another page's row
        cells = read_row(text, values)
        rows.append((name.page, WHOLE_PAGE.get(name.page, category), text,
                     {column: exact_number(cell) for (_, column), cell in zip(COLUMNS, cells)
                      if column and cell not in (None, "N/A")}))
    if len(rows) != ROWS:
        raise SystemExit(f"error: read {len(rows)} rows, expected {ROWS}")
    return rows


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped = [], []
    for page, category, name, values in read_rows(argv[1]):
        item = SAME.get((page, name)) or NAMES.get(name, name)
        if item in LEFT_OUT:
            skipped.append(f"{item}: {LEFT_OUT[item]}")
            continue
        if values["serving_g"] == 188.25:  # the lunch menu's; the dinner menu prints 188
            values["serving_g"] = 188
        note = check_values(item, values, SOURCE_ERRORS)
        warning = energy_warning({**dict.fromkeys(("protein_g", "carbs_g", "fat_g")), **values})
        if warning and item not in SOURCE_ERRORS:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        items.append(dict(category=category, item=item, note=" ".join(filter(None, [NOTES.get(item), note])), **values))
    finish(items, skipped, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
