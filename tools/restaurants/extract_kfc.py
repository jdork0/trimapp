#!/usr/bin/env python3
"""Extracts data/kfc.csv from sources/kfc.pdf, "KFC Canada Nutrition
Information" (updated October 15, 2026).

Usage:
    python3 tools/restaurants/extract_kfc.py \
        tools/restaurants/sources/kfc.pdf tools/restaurants/data/kfc.csv

Each table row is a name, a serving ("1 piece", "Large size", "591ml") and
10 numbers. A line in capitals is a section. The guide gives no serving
weights.

The English pages are read. In the French ones after them a few rows have
other values, such as the Original Recipe keel (290 Calories in English, 280
in French), and the fries have a size that the English table leaves out.
Only that row is taken from the French table (FRENCH_FRIES).

A row with ranges ("500-530") has no single value, so it's left out and
printed. The script stops on a page whose columns differ, a row without
exactly 10 values, and on the problems common.check_values and common.finish
look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The header of each column, left to right, and its CSV column.
COLUMNS = [("Calories", "kcal"), ("Total Fat (g)", "fat_g"), ("Saturated Fat (g)", "sat_fat_g"),
           ("Trans Fat (g)", "trans_fat_g"), ("Cholesterol (mg)", "cholesterol_mg"), ("Sodium (mg)", "sodium_mg"),
           ("Carbohydrates (g)", "carbs_g"), ("Dietary Fiber (g)", "fiber_g"), ("Sugars (g)", "sugars_g"),
           ("Protein (g)", "protein_g")]
# Each section's category, and whether its rows need the category in their
# name: the three kinds of chicken list the same pieces.
SECTIONS = {
    "ORIGINAL RECIPE® CHICKEN": ("Original Recipe® Chicken", True),
    "HOT & SPICY CHICKEN*": ("Hot & Spicy Chicken", True),
    "EXTRA CRISPY CHICKEN*": ("Extra Crispy Chicken", True),
    "SANDWICHES & WRAPS": ("Sandwiches & Wraps", False),
    "SNACKABLES & SIDES": ("Snackables & Sides", False),
    "SALADS": ("Salads", False),
    "DIPS": ("Dips", False),
    "DESSERTS": ("Desserts", False),
    "BEVERAGES (FOUNTAIN/BOTTLE)": ("Beverages", False),
}
NAME_X = 60  # names and sections start left of this
VALUE = r"[\d.]+(?:-[\d.]+)?"
ROW = re.compile(rf"(1 [A-Za-z ]+|\d+ wings|\w+ size|\d+ml) ({VALUE}(?: {VALUE}){{9}})")

# Items whose values don't add up: (columns left empty, note). Both language
# versions print these, and any of the four values could be the wrong one, so
# all are kept.
SOURCE_ERRORS = {
    "Pickle Chips (Individual)": (
        [], "The guide prints 270 Calories, but its fat, carbs and protein add up to about 205."),
    "Pickle Chips (Large)": (
        [], "The guide prints 800 Calories, but its fat, carbs and protein add up to about 610."),
}

# The fries' middle size, as the French table prints it, and the item it
# follows here.
FRENCH_FRIES = "Frites Assaisonnées"
FRENCH_SIZE = "format maxi"
MAXI_FRIES = "Seasoned French Fries (Maxi)"
MAXI_AFTER = "Seasoned French Fries (Individual)"
MAXI_NOTE = "Only the guide's French table lists this size."


def item_name(name, category, in_name, serving):
    """The name in the app: the kind of chicken, and the size."""
    name = {"Keel": "Keel (Breast)", "Deluxe It Up": "Deluxe It Up (add-on)"}.get(name, name)
    if in_name:
        name = f"{category} {name}"
    if serving.endswith(" size"):
        return f"{name} ({serving.removesuffix(' size')})"
    if serving.endswith("ml"):
        return f"{name} ({serving.removesuffix('ml')} mL)"
    return f"{name} ({serving})" if serving.endswith(("wings", "slice")) else name


def maxi_fries(lines):
    """The values of the fries size that only the French table has."""
    names = [(line.page, line.y) for line in lines if line.text == FRENCH_FRIES]
    found = [line.text.removeprefix(FRENCH_SIZE).split() for line in lines
             if line.text.startswith(FRENCH_SIZE + " ")
             and any(page == line.page and abs(y - line.y) < 3 for page, y in names)]
    if len(found) != 1 or len(found[0]) != len(COLUMNS):
        raise SystemExit(f"error: expected one French row for {MAXI_FRIES}, found {found}")
    return dict(zip((field for _, field in COLUMNS), map(exact_number, found[0])))


def extract(lines):
    items, left_out, section = [], [], None
    # The French table starts with its own title.
    last = next(line.page for line in lines if line.text.startswith("PFK® CANADA")) - 1
    headers = sorted((line for line in lines if line.page == 1 and line.height > line.width * 1.5),
                     key=lambda line: line.x)
    if [line.text for line in headers] != ["Serving Size", *(header for header, _ in COLUMNS)]:
        raise SystemExit(f"error: the columns are {[line.text for line in headers]}")
    table_top = max(line.y + line.height for line in headers)  # page 1 has a title and a logo above it
    for page in range(1, last + 1):
        names, rows = [], []
        for line in (line for line in lines if line.page == page):
            if line.text.startswith("NOTE:"):
                break
            match = ROW.fullmatch(line.text)
            if match:
                rows.append((line.y, *match.groups()))
            elif line.x < NAME_X and line.text in SECTIONS:
                names.append((line.y, line.text, True))
            elif page > 1 or (line.x < NAME_X and line.y > table_top):
                names.append((line.y, line.text, False))
        for y, text, is_section in names:
            if is_section:
                section = SECTIONS[text]
                continue
            found = [row for row in rows if abs(row[0] - y) < 3]
            if len(found) != 1 or section is None:
                raise SystemExit(f"error: page {page}: {text!r} has {len(found)} rows of values beside it")
            rows.remove(found[0])
            _, serving, numbers = found[0]
            category, in_name = section
            item = item_name(text, category, in_name, serving)
            if "-" in numbers:
                left_out.append(f"{item}: printed as ranges ({numbers.split()[0]} Calories)")
                continue
            values = dict(zip((field for _, field in COLUMNS), map(exact_number, numbers.split())))
            note = check_values(item, values, SOURCE_ERRORS)
            items.append(dict(category=category, item=item, note=note, **values))
        if rows:
            raise SystemExit(f"error: page {page}: rows without a name: {rows}")
    if any(row["item"] == MAXI_FRIES for row in items):
        raise SystemExit(f"error: the English table has {MAXI_FRIES} now; stop reading the French one")
    values = maxi_fries(lines)
    check_values(MAXI_FRIES, values, SOURCE_ERRORS)
    position = [row["item"] for row in items].index(MAXI_AFTER)
    items.insert(position + 1, dict(category=items[position]["category"], item=MAXI_FRIES, note=MAXI_NOTE, **values))
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, left_out = extract(pdf_positioned_lines(argv[1]))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
