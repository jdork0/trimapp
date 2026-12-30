#!/usr/bin/env python3
"""Extracts data/dairyqueen.csv from sources/dairyqueen.html, the page
https://www.dairyqueen.com/en-ca/nutrition/food-treats/ as a browser shows it
(the document's HTML once loaded: the site refuses scripted downloads).

Usage:
    python3 tools/restaurants/extract_dairyqueen.py \
        tools/restaurants/sources/dairyqueen.html tools/restaurants/data/dairyqueen.csv

The page has one table per section, under an h3, with one row per item and
size. Three tables have no header row; their columns are the same. Add-ons get
"(add-on)" in their name, since "Ranch" or "Mayo" doesn't say what it is.

Allergens are codes ("E\\M\\(SS)"), or words in the limited-time table. The page's
legend leaves out Md and Sp; Orange Julius' Canadian page, by the same company
with the same codes, has them: mustard and sulphites.

The page gives no serving weights or volumes, calcium, iron or potassium.

The script stops on a section, header, allergen or number of cells it doesn't
know, and on the problems common.check_values and common.finish look for.
"""

import re
import sys
from html.parser import HTMLParser

from common import check_values, exact_number, finish

HEADER = ["Menu Item", "Calories (kcal)", "Total Fat (g)", "Saturated Fat (g)", "Trans Fat (g)", "Cholesterol (mg)",
          "Sodium (mg)", "Carbohydrates (g)", "Fibre (g)", "Sugars (g)", "Protein (g)", "Allergens"]
VALUES = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g",
          "sugars_g", "protein_g"]

# Each section as the page's HTML has it: the category.
ADD_ONS = "Mobile Add Ons"
SECTIONS = {
    "Limited Time": "Limited Time",
    "Signature StackburgersTM (precooked weight)": "Signature Stackburgers",
    "Chicken & Salads": "Chicken & Salads",
    "Hot Dogs": "Hot Dogs",
    "Kids' Meals": "Kids' Meals",
    "Snacks and Sides": "Snacks and Sides",
    "Dressing, Sauces, and Dips": "Dressing, Sauces, and Dips",
    "Blizzard® Treats": "Blizzard® Treats",
    "Shakes": "Shakes",
    "MooLatté® Frozen Beverages": "MooLatté® Frozen Beverages",
    "Misty Slush & Soda Floats": "Misty Slush & Soda Floats",
    "Curl on Top Treats": "Curl on Top Treats",
    "Sundaes": "Sundaes",
    "Cones": "Cones",
    "DQ Cakes": "DQ Cakes",
    "DQ Treatzza Pizza": "DQ Treatzza Pizza",
    "Novelties": "Novelties",
    "Premium Fruit Smoothies": "Premium Fruit Smoothies",
    "Julius® Originals": "Julius® Originals",
    ADD_ONS: "Add-Ons",
}

ALLERGENS = {"E": "Eggs", "F": "Fish", "M": "Milk", "P": "Peanuts", "SF": "Shellfish", "S": "Soy", "T": "Tree Nuts",
             "W": "Wheat", "SS": "Sesame", "Md": "Mustard", "Sp": "Sulphites"}

# Rows with a cell too few: the column that's missing. The Skor pizza's first
# value after the calories is 36: eight times a slice's saturated fat (4.5),
# not its fat (7). The rest fit their columns the same way.
MISSING = {"DQ Treatzza Pizza - Skor® - Whole Pizza": "fat_g"}

OREO_NOTE = "The page's calories are higher than its fat, carbs and protein give (about {}); all are kept as printed."
SOURCE_ERRORS = {
    "DQ Treatzza Pizza - Skor® - Whole Pizza": ([], "The page leaves out the total fat."),
    "DQ Sandwich": (
        ["cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g", "sugars_g", "protein_g"],
        "The page prints the store-made Dilly Bar 6 Pack's values from cholesterol to protein; they're left empty."),
    "Honey Mustard Dressing Packet": (
        [], "The page prints more sugars (16 g) than carbs (12 g); one of them is wrong. Both are kept as printed."),
    "OREO® Cookie Pieces - Medium/Large Blizzard (add-on)": ([], OREO_NOTE.format(180)),
    "OREO® Cookie Pieces - Mini/Small Blizzard (add-on)": ([], OREO_NOTE.format(120)),
}


class Page(HTMLParser):
    """Collects the rows of the page's tables: (section, [cell texts])."""

    def __init__(self):
        super().__init__()
        self.rows, self.section, self.cells, self.text = [], None, None, ""

    def handle_starttag(self, tag, attributes):
        if tag == "tr":
            self.cells = []
        elif tag in ("h3", "td", "th"):
            self.text = ""

    def handle_data(self, data):
        self.text += data

    def handle_endtag(self, tag):
        text = " ".join(self.text.split())
        if tag == "h3":
            self.section = text
        elif tag in ("td", "th"):
            self.cells.append(text)
        elif tag == "tr":
            self.rows.append((self.section, self.cells))


def item_name(section, text):
    """The printed name with its dashes and spaces put right."""
    name = text.replace("’", "'").replace("ChocolateTopping", "Chocolate Topping")
    name = re.sub(r"- (Slice|Whole Pizza)$", r" - \1", name).replace(" -XLarge", " - XLarge")
    if section == ADD_ONS:
        name += " (add-on)"
    elif section == "DQ Cakes":
        name += " (whole cake)"
    return name


def allergen_statement(item, text):
    """"M\\W\\(Sp)" → "Milk, Wheat. May contain: Sulphites"."""
    contains, may_contain = [], []
    for code in re.split(r"\\|, ", text) if text else []:
        found = re.fullmatch(r"\((\w+)\)", code)
        name = ALLERGENS.get(found.group(1) if found else code, code)
        if name not in ALLERGENS.values():
            raise SystemExit(f"error: {item} has the allergens {text!r}")
        (may_contain if found else contains).append(name)
    parts = [", ".join(contains)] if contains else []
    if may_contain:
        parts.append("May contain: " + ", ".join(may_contain))
    return ". ".join(parts)


def extract(printed):
    if list(dict.fromkeys(section for section, _ in printed)) != list(SECTIONS):
        raise SystemExit("error: the page's sections aren't the ones in SECTIONS")
    rows = []
    for section, cells in printed:
        if cells[0] == HEADER[0]:
            if cells != HEADER:
                raise SystemExit(f"error: {section} has the header {cells}")
            continue
        item = item_name(section, cells[0])
        columns = [column for column in VALUES if column != MISSING.get(item)]
        if len(cells) != len(columns) + 2:
            raise SystemExit(f"error: {item} has the cells {cells}")
        values = {column: exact_number(cell) for column, cell in zip(columns, cells[1:-1])}
        note = check_values(item, values, SOURCE_ERRORS)
        rows.append(dict(category=SECTIONS[section], item=item, allergens=allergen_statement(item, cells[-1]),
                         note=note, **values))
    return rows


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    page = Page()
    with open(argv[1], encoding="utf-8") as handle:
        page.feed(handle.read())
    rows = extract(page.rows)
    print(f"Read {len(rows)} rows.")
    finish(rows, [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
