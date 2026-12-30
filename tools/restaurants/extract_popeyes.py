#!/usr/bin/env python3
"""Extracts data/popeyes.csv from sources/popeyes.pdf, "Popeyes® Canada
Nutrition Guide" (current as of November 2025).

Usage:
    python3 tools/restaurants/extract_popeyes.py \
        tools/restaurants/sources/popeyes.pdf tools/restaurants/data/popeyes.csv

Each table row is a name, a portion ("1 Pc", "Reg", "Each", "1/4 lb") and 10
numbers. A line in capitals is a section; the drinks run on to page 3. The
guide gives no serving weights: the shrimp's "1/4 lb" is a portion name, so
it goes in the item's name.

The script stops on a page whose columns differ, a row without exactly 10
numbers, an unknown portion, and on the problems common.check_values and
common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The header of each column, left to right, and its CSV column.
COLUMNS = [("Calories", "kcal"), ("Total fat (g)", "fat_g"), ("Saturated Fat (g)", "sat_fat_g"),
           ("Trans Fat (g)", "trans_fat_g"), ("Cholesterol (mg)", "cholesterol_mg"), ("Sodium (mg)", "sodium_mg"),
           ("Total Carb (g)", "carbs_g"), ("Dietary Fiber (g)", "fiber_g"), ("Total Sugar (g)", "sugars_g"),
           ("Protein (g)", "protein_g")]
SECTIONS = {
    "SIGNATURE CHICKEN": "Signature Chicken",
    "WINGS": "Wings",
    "BONELESS WINGS": "Boneless Wings",
    "TENDERS & NUGGETS": "Tenders & Nuggets",
    "SEAFOOD": "Seafood",
    "SANDWICHES": "Sandwiches",
    "SIGNATURE SIDES": "Signature Sides",
    "SIGNATURE DIPPING SAUCES": "Signature Dipping Sauces",
    "DESSERTS": "Desserts",
    "FOUNTAIN DRINKS": "Fountain Drinks",
}
SIZES = {"Reg": "Regular", "Medium": "Medium", "Lg": "Large"}
NAME_X = 60  # names start left of this; portions and numbers are right of it
FOOTNOTE = "▲Please note:"  # below the last row

GRAVY_NOTE = ("The guide prints the same number for carbs and protein, and more than the calories allow, "
              "so one may be a copy of the other.")
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Cajun Fries (Large)": (
        ["sodium_mg"], "The guide prints 1310 mg of sodium, less than the Medium size's 1960 mg; it's left empty."),
    # Either value could be the wrong one, so both are kept.
    "Cajun Gravy (Regular)": ([], GRAVY_NOTE),
    "Cajun Gravy (Large)": ([], GRAVY_NOTE),
}


def item_name(name, category, portion):
    """The name in the app: says what the item is on its own, and how much
    of it one portion is."""
    name = {"Teders - Spicy": "Tenders - Spicy", "Tartar": "Tartar Sauce",
            "Iced Tea Fuze": "Fuze Iced Tea"}.get(name, name)
    if category in ("Signature Chicken", "Tenders & Nuggets"):
        name = f"Chicken {name}"
    elif category == "Boneless Wings" and not name.startswith("Boneless"):
        name = f"Boneless {name}"
    elif category == "Signature Dipping Sauces" and not name.endswith("Sauce"):
        name += " Dipping Sauce"
    if portion == "Each":
        return name
    if portion in SIZES:
        return f"{name} ({SIZES[portion]})"
    pieces = re.fullmatch(r"(\d+) Pc", portion)
    if pieces:
        return f"{name} ({pieces.group(1)} piece{'' if pieces.group(1) == '1' else 's'})"
    if portion == "1/4 lb":
        return f"{name} ({portion})"
    raise SystemExit(f"error: {name}: unknown portion {portion!r}")


def rows_of(lines):
    """Lines grouped into rows: same page, tops within 3 points."""
    rows = []
    for line in lines:
        if rows and rows[-1][0].page == line.page and abs(rows[-1][0].y - line.y) < 3:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [sorted(row, key=lambda line: line.x) for row in rows]


def table_lines(lines):
    """The lines of the table's body: below each page's column headers,
    which are checked, and above the footnote and the page footers."""
    result = []
    for page in sorted({line.page for line in lines}):
        on_page = [line for line in lines if line.page == page]
        headers = sorted((line for line in on_page if line.height > line.width * 1.5), key=lambda line: line.x)
        expected = ["Portion Size", *(header for header, _ in COLUMNS)]
        # Page 3 goes on without headers.
        if [line.text for line in headers] != expected and (headers or page < 3):
            raise SystemExit(f"error: page {page}: the columns are {[line.text for line in headers]}")
        top = max((line.y + line.height for line in headers), default=0)
        for line in on_page:
            if line.text == FOOTNOTE:
                return result
            if line.y > top - 3 and line not in headers and not line.text.startswith("Popeyes® Canada 20"):
                result.append(line)
    raise SystemExit("error: the footnote that ends the table is missing")


def extract(lines):
    items, category = [], None
    for row in rows_of(table_lines(lines)):
        if len(row) == 1 and row[0].text in SECTIONS:
            category = SECTIONS[row[0].text]
            continue
        numbers = " ".join(line.text for line in row[2:]).split()
        if category is None or row[0].x > NAME_X or len(numbers) != len(COLUMNS):
            raise SystemExit(f"error: can't read the row {[line.text for line in row]}")
        item = item_name(row[0].text, category, row[1].text)
        values = dict(zip((field for _, field in COLUMNS), map(exact_number, numbers)))
        note = check_values(item, values, SOURCE_ERRORS)
        items.append(dict(category=category, item=item, note=note, **values))
    return items


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    finish(extract(pdf_positioned_lines(argv[1])), [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
