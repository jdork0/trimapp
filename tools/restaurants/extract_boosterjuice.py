#!/usr/bin/env python3
"""Extracts data/boosterjuice.csv from sources/boosterjuice.pdf, Booster
Juice's "Nutrition Guide" (updated September 2026), which boosterjuice.com,
the Canadian site, links to.

Usage:
    python3 tools/restaurants/extract_boosterjuice.py \
        tools/restaurants/sources/boosterjuice.pdf tools/restaurants/data/boosterjuice.csv

Each table row is a name, a serving ("710 mL", "2 oz", "1 item") and 14
numbers, which PDFKit merges in different ways, so a row is read as one text.
The letter after a drink's name is its size: (S) is Snack for a smoothie and
Small for a juice. The serving column is in grams, so a volume goes in the
name. The guide also gives caffeine, which the CSV has no column for.

The script stops on a page whose columns or size legend differ, a row it
can't read, an unknown section or size, and on the problems
common.check_values and common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The header of each column, left to right, and its CSV column.
COLUMNS = [("Calories (kcal)", "kcal"), ("Total Fat (g)", "fat_g"), ("Saturated Fat (g)", "sat_fat_g"),
           ("Trans Fat (g)", "trans_fat_g"), ("Protein (g)", "protein_g"), ("Carbohydrate (g)", "carbs_g"),
           ("Fibre (g)", "fiber_g"), ("Sugar (g)", "sugars_g"), ("Cholesterol (mg)", "cholesterol_mg"),
           ("Sodium (mg)", "sodium_mg"), ("Potassium (mg)", "potassium_mg"), ("Calcium (mg)", "calcium_mg"),
           ("Iron (mg)", "iron_mg"), ("Caffeine (mg)", None)]
HEADERS = ["Serving Size", *(header for header, _ in COLUMNS)]
# Section heading: (category, what the item is, added to names that don't say).
SECTIONS = {
    "CLASSICS": ("Smoothies - Classics", "Smoothie"),
    "HIGH PROTEIN": ("Smoothies - High Protein", "Smoothie"),
    "SPIRIT": ("Smoothies - Spirit", "Smoothie"),
    "SUPERFOOD": ("Smoothies - Superfood", "Smoothie"),
    "SUPERFOOD+": ("Smoothies - Superfood+", "Smoothie"),
    "REFRESH": ("Smoothies - Refresh", "Smoothie"),
    "BOOSTER MIX'RS": ("Booster Mix'rs", "Booster Mix'r"),
    "FRESH JUICES": ("Fresh Juices", "Juice"),
    "SHOTS": ("Shots", "Shot"),
    "BOWLS": ("Bowls", "Bowl"),
    "BOOSTER BALLS": ("Booster Balls", "Booster Ball"),
    "BOOSTER BARS": ("Booster Bars", "Booster Bar"),
    "PANINIS": ("Paninis", "Panini"),
    "WRAPS": ("Wraps", "Wrap"),
}
PARENT_HEADINGS = {"SMOOTHIES", "GRILLED FRESH"}  # always followed by one of the sections
SIZES = {"Smoothie": {"R": "Regular", "S": "Snack"}, "Juice": {"S": "Small", "L": "Large"}}
# The line under each page's table, which ends it.
LEGENDS = {
    1: "(R): Regular Size | (S) Snack Size",
    2: "(R): Regular Size | (S) Snack Size",
    3: "(S) Small Size | (L): Large Size",
    4: "All wrap nutrition information is based on whole wheat tortilla shells.",
}
WRAP_NOTE = "Based on a whole wheat tortilla."
# A name printed on two lines, whose values are on the second.
SPLIT_NAME = "Lemon, Ginger, Turmeric"

ROW = re.compile(r"(?P<name>.+?)(?: \((?P<size>[A-Z])\))? "
                 r"(?P<serving>\d+ m[lL]|\d+ oz|1 item)(?P<numbers>(?: [\d.]+){%d})" % len(COLUMNS))

# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Grilled Cheese Panini": (
        ["cholesterol_mg"], "The guide prints 0 mg of cholesterol, which cheese can't have; it's left empty. "
                            "Its 10 mg of calcium also looks too low."),
    "Egg & Cheese Wrap": (
        ["cholesterol_mg"], "The guide prints 0 mg of cholesterol, which eggs and cheese can't have; it's left empty."),
    "Chipotle Chicken Wrap": (
        ["trans_fat_g"], "The guide prints 2.0 g of trans fat, 10 times the Chipotle Chicken panini's; "
                         "it's left empty."),
}


def item_name(name, kind, size, serving):
    """The name in the app: says what the item is on its own, its size and
    its volume."""
    if kind not in name and name != "Chicken Quesadilla":
        name = f"{name} {kind}"
    if (size is None) != (kind not in SIZES) or (size and size not in SIZES[kind]):
        raise SystemExit(f"error: {name}: unexpected size {size!r}")
    if size:
        name += f" - {SIZES[kind][size]}"
    return name if serving == "1 item" else f"{name} ({serving.replace('ml', 'mL')})"


def table_rows(lines):
    """The text of each row in the tables' bodies: below each page's column
    headers and above its legend, both of which are checked."""
    result = []
    if {line.page for line in lines} != set(LEGENDS):
        raise SystemExit("error: the guide doesn't have 4 pages")
    for page, legend in LEGENDS.items():
        # Pictures come out as object replacement characters.
        on_page = [line for line in lines if line.page == page and line.text.strip("\ufffc ")]
        if "Updated: September 2026" not in [line.text for line in on_page]:
            raise SystemExit(f"error: page {page}: another edition")
        headers = sorted((line for line in on_page if 140 < line.y < 195), key=lambda line: line.x)
        if [line.text for line in headers] != HEADERS:
            raise SystemExit(f"error: page {page}: the columns are {[line.text for line in headers]}")
        ends = [line.y for line in on_page if line.text == legend]
        if len(ends) != 1:
            raise SystemExit(f"error: page {page}: the line under the table is missing")
        rows = []
        for line in on_page:
            if line.y > ends[0] + 3:
                raise SystemExit(f"error: page {page}: text below the table: {line.text!r}")
            if 195 <= line.y < ends[0] - 3:
                if rows and line.y - rows[-1][0].y < 3:
                    rows[-1].append(line)
                else:
                    rows.append([line])
        for row in rows:
            text = " ".join(line.text for line in sorted(row, key=lambda line: line.x))
            result.append(re.sub(r"\s+", " ", text.replace("\u2018", "'").replace("\u2019", "'")))
    return result


def extract(lines):
    items, section, first_half = [], None, None
    for text in table_rows(lines):
        if first_half:
            text, first_half = f"{first_half} {text}", None
        if text in PARENT_HEADINGS:
            section = None
            continue
        if text in SECTIONS:
            section = SECTIONS[text]
            continue
        if text == SPLIT_NAME:
            first_half = text
            continue
        row = ROW.fullmatch(text)
        if section is None or not row:
            raise SystemExit(f"error: can't read the row {text!r}")
        category, kind = section
        item = item_name(row["name"], kind, row["size"], row["serving"])
        numbers = [exact_number(value) for value in row["numbers"].split()]
        values = {field: value for (_, field), value in zip(COLUMNS, numbers) if field}
        notes = [WRAP_NOTE if kind == "Wrap" else "", check_values(item, values, SOURCE_ERRORS)]
        items.append(dict(category=category, item=item, note=" ".join(filter(None, notes)), **values))
    return items


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    finish(extract(pdf_positioned_lines(argv[1])), [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
