#!/usr/bin/env python3
"""Extracts data/arbys.csv from sources/arbys.pdf, "Arby's Nutrition &
Allergen Information (CAN)" (effective January 2024).

Usage:
    python3 tools/restaurants/extract_arbys.py \
        tools/restaurants/sources/arbys.pdf tools/restaurants/data/arbys.csv

Each table row is a name, its allergens ("Contains: Milk, Wheat † Egg") and
11 numbers; PDFKit gives it as one line, or as two side by side. A drink has
a cup size ("22 oz") and 10 numbers instead. A line in capitals is a
section. The tables end where the ingredient lists begin.

The script stops on a page whose columns differ, a row without exactly the
numbers it should have, and on the problems common.check_values and
common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The header of each column, left to right, and its CSV column.
COLUMNS = [("Serving Weight (g)", "serving_g"), ("Calories", "kcal"), ("Fat - Total (g)", "fat_g"),
           ("Saturated Fat (g)", "sat_fat_g"), ("Trans Fat (g)", "trans_fat_g"),
           ("Cholesterol (mg)", "cholesterol_mg"), ("Sodium (mg)", "sodium_mg"), ("Carbohydrate (g)", "carbs_g"),
           ("Dietary Fibre (g)", "fiber_g"), ("Sugars (g)", "sugars_g"), ("Protein (g)", "protein_g")]
FIELDS = [field for _, field in COLUMNS]
SECTIONS = {"SLOW ROASTED BEEF", "CRISPY JUICY CHICKEN", "SAVOURY SELECTIONS", "LOADED FRIES", "EVERYDAY VALUE",
            "SIDES & SNACKS", "DESSERTS", "KIDS MEALS", "BEVERAGES"}
NAME_X = (30, 50)  # names start here; the ones that go with an item are indented
NUMBERS = re.compile(r"(?:(.*) )?((?:[\d.]+ ){10}[\d.]+)")
DRINK = re.compile(r"(.*)- (Regular|Large) (\d+ oz) ((?:[\d.]+ ){5})([\d.]+)\+ ((?:[\d.]+ ){3}[\d.]+)")
DRINK_NOTE = "Values are for a full cup with no ice. The sodium varies with the local water supply."
PORTION_NOTE = "Values are for the recommended portion; the actual one varies by restaurant."  # items marked ◆
# Notes on single items.
NOTES = {
    "Triple Cheese Turkey BLT": "The guide prints no allergens for this item, though it has cheese.",
}

# Items the table prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Vanilla Shake 16 oz": (
        ["protein_g"], "The table prints 1 g of protein; the other shakes, from the same mix, have 11 and 12 g. "
                       "It's left empty."),
    "Marinara Sauce": (
        ["carbs_g"], "The table prints 1 g of carbs, less than its 1 g of fibre and 2 g of sugars; it's left empty."),
    # Any of the four values could be the wrong one, so all are kept.
    "Jr Beef ‘n Cheddar": (
        [], "The table prints 240 Calories, but its fat, carbs and protein add up to about 310."),
}
# Rows whose calories can't be trusted: why.
LEFT_OUT = {
    "Mozzarella Sticks – Large (6)":
        "its values are another item's: no cholesterol, and a third of the protein of the Regular size",
}


def printed_row(lines, y):
    """(name with its allergens, numbers or None) of the row at this height."""
    name, numbers = None, None
    for line in lines:
        if abs(line.y - y) < 3:
            match = NUMBERS.fullmatch(line.text)
            if match:
                numbers = match.group(2).split()
            if NAME_X[0] < line.x < NAME_X[1]:
                name = match.group(1) if match else line.text
    return name, numbers


def allergens(text):
    """"Contains: Milk, Wheat † Egg, Fish" → "Milk, Wheat; cooked in the same
    oil as items with Egg, Fish"."""
    contains, _, shared_oil = text.partition("†")
    contains = contains.replace("Contains:", "").strip()
    return contains + (f"; cooked in the same oil as items with {shared_oil.strip()}" if shared_oil else "")


def extract(lines):
    items, left_out, section, names = [], [], None, set()
    for line in lines:  # PDFKit leaves control characters in one row
        line.text = re.sub(r"[\x00-\x1f]", "", line.text).strip()
    tables = [page for page in sorted({line.page for line in lines})
              if any(line.page == page and line.text in SECTIONS for line in lines)]
    for page in tables:
        on_page = [line for line in lines if line.page == page]
        headers = sorted((line for line in on_page if line.height > line.width * 1.5), key=lambda line: line.x)
        # "Total" is the first half of "Total Carbohydrate (g)"; the drinks
        # page prints "Cup Size" over "Serving Weight (g)".
        found = [line.text for line in headers if line.text not in ("Total", "Cup Size")]
        if found != [header for header, _ in COLUMNS]:
            raise SystemExit(f"error: page {page} has columns {found}")
        top = next(line.y for line in on_page if line.text in SECTIONS)  # below the logo and the headers
        for line in on_page:
            if line.y < top or not NAME_X[0] < line.x < NAME_X[1]:
                continue
            if line.text in SECTIONS:
                section = line.text
                continue
            drink = DRINK.fullmatch(line.text)
            if section == "BEVERAGES" and drink:
                name, size, cup, before, sodium, after = drink.groups()
                item, statement, note = f"{name} - {size} ({cup})", "", DRINK_NOTE
                values = dict(zip(FIELDS[1:], map(exact_number, [*before.split(), sodium, *after.split()])))
            else:
                text, numbers = printed_row(on_page, line.y)
                if numbers is None and "See carton label" in text:
                    left_out.append(f"{text.split(':')[0].removesuffix(' Varies')}: no values, see its carton")
                    continue
                if numbers is None:
                    raise SystemExit(f"error: page {page}: can't read the row {text!r}")
                name, _, statement = text.partition("Contains:")
                item = re.sub(r"\s*◆|\s+Adds\b", "", name).strip()
                note = PORTION_NOTE if "◆" in name else NOTES.get(item, "")
                values = dict(zip(FIELDS, map(exact_number, numbers)))
            names.add(item)
            if item in LEFT_OUT:
                left_out.append(f"{item}: {LEFT_OUT[item]}")
                continue
            note = check_values(item, values, SOURCE_ERRORS) or note
            items.append(dict(category=section.title(), item=item, allergens=allergens(statement), note=note,
                              **values))
    missing = sorted((set(LEFT_OUT) | set(NOTES)) - names)
    if missing:
        raise SystemExit(f"error: LEFT_OUT or NOTES lists items the guide doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, left_out = extract(pdf_positioned_lines(argv[1]))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
