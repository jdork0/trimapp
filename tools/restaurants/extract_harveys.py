#!/usr/bin/env python3
"""Extracts data/harveys.csv from sources/harveys.pdf, a browser "print to
PDF" of https://www.harveys.ca/en/nutrition.html (the site refuses
scripted downloads).

Usage:
    python3 tools/restaurants/extract_harveys.py \
        tools/restaurants/sources/harveys.pdf tools/restaurants/data/harveys.csv

The PDF's text lists each page's item names (with their allergen lines)
first, then that page's nutrition blocks: 14 values, then the 14 labels.
Names and blocks are paired in order across the whole document, which is
safe only when the counts match; the script stops when they don't. Check
a few rows against the web page after running it.
"""

import re
import sys

from common import number, pdf_lines, write_csv

LABELS = ["Serving Size", "Calories", "Cholesterol", "Fat", "Trans Fat", "Saturated Fat", "Sodium",
          "Carbohydrates", "Fiber", "Sugars", "Protein", "Calcium", "Potassium", "Iron"]
# The CSV column for each label, in the PDF's order.
FIELDS = ["serving_g", "kcal", "cholesterol_mg", "fat_g", "trans_fat_g", "sat_fat_g", "sodium_mg",
          "carbs_g", "fiber_g", "sugars_g", "protein_g", "calcium_mg", "potassium_mg", "iron_mg"]
VALUE = re.compile(r"^[\d.]+ (g|mg|Cals)$")
# Page furniture: the disclaimer, the site header and footer, and debris
# from the sticky search bar printed over the page breaks.
SKIP_PREFIXES = ("NUTRITION & ALLERGEN", "POSSIBILITY", "MENU ITEM", "CAUTION", "Please be advised",
                 "VIEW MENU", "Nutritional analysis", "Search by", "SELECT A", "LOCATIONS MENUS", "S i Si",
                 "SiSi")


def extract(lines):
    items, blocks, values = [], [], []
    category = None
    for line in lines:
        if not line or line.startswith(SKIP_PREFIXES) or len(line) < 3 or re.fullmatch(r"\d+ \d+", line):
            continue
        if line.startswith("MORE HARVEY"):  # the site footer: nothing after it is menu
            break
        if VALUE.match(line):
            values.append(number(line))
            continue
        if line in LABELS:
            if line == "Serving Size":
                if len(values) != len(LABELS):
                    raise SystemExit(f"error: a nutrition block has {len(values)} values: {values}")
                blocks.append(dict(zip(FIELDS, values)))
                values = []
            continue
        if line.startswith("ALLERGENS"):
            # A line cut by a page break is unreadable ("ALLERGENSCtiMilk…");
            # the next page repeats it in full.
            match = re.fullmatch(r"ALLERGENS: Contains (.+?)\.?", line)
            if match and items and not items[-1].get("allergens"):
                items[-1]["allergens"] = match.group(1)
            continue
        if line == line.upper() and re.search("[A-Z]{3}", line):
            category = line.title()
            continue
        items.append({"category": category, "item": line})
    if len(items) != len(blocks):
        raise SystemExit(f"error: {len(items)} names but {len(blocks)} nutrition blocks; "
                         "a page-furniture line is probably being read as a name.")
    return [dict(item, **block) for item, block in zip(items, blocks)]


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows = extract(pdf_lines(argv[1]))
    write_csv(rows, argv[2])
    print(f"Wrote {argv[2]}: {len(rows)} items.")


if __name__ == "__main__":
    main(sys.argv)
