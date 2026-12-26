#!/usr/bin/env python3
"""Extracts data/subway.csv from sources/subway.pdf, Subway's "Canada
Nutrition Information" table (October 2026 edition).

Usage:
    python3 tools/restaurants/extract_subway.py \
        tools/restaurants/sources/subway.pdf tools/restaurants/data/subway.csv

Each item is one text line: its name and 13 numbers. A section header sets
the category, the name pattern and the note for the rows under it, from
SECTIONS below; the same filling appears as a sub, a wrap and a salad, so
the pattern keeps the names apart. Lines that are neither are footnotes and
page furniture; they are printed, so a header a new edition adds can be
spotted and added to SECTIONS.
"""

import re
import sys

from common import number, pdf_lines, write_csv

# The PDF's columns: Serving Size (g), Calories, Total Fat, Sat. Fat, Trans
# Fat, Chol., Sodium, Carb., Dietary Fiber, Sugars, Protein, Calcium % DV,
# Iron % DV.
FIELDS = ["serving_g", "kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg",
          "carbs_g", "fiber_g", "sugars_g", "protein_g", "calcium_dv", "iron_dv"]
ROW = re.compile(r"^(.*?)\s+((?:\d+(?:\.\d+)?\s+){12}\d+(?:\.\d+)?)$")

SUB = "Values are for a 6\" sub. A footlong is 2 servings."
SALAD = ("Values include lettuce, spinach, tomatoes, onions, green peppers, cucumbers and olives, "
         "and no dressing unless noted.")
# (header prefix, category, name pattern, note). Matched in order, case-sensitive.
SECTIONS = [
    ('6" Steak Subs', "6\" Steak Subs", '6" {}', SUB),
    ('6" Chicken Subs', "6\" Chicken Subs", '6" {}', SUB),
    ('6" Classics Subs', "6\" Classic Subs", '6" {}', SUB),
    ('6" Deli Subs', "6\" Deli Subs", '6" {}', SUB),
    ('6" Veggie Subs', "6\" Veggie Subs", '6" {}', SUB),
    ('6" Fresh Fit', "6\" Fresh Fit Subs", '6" {} (Fresh Fit)', SUB),
    ("Snackwiches", "Snackwiches", "{} Snackwich",
     "Values include ciabatta, select vegetables and sauces as noted."),
    ("Classics Wraps", "Classic Wraps", "{} Wrap",
     "Values include the wrap, processed cheddar, mayonnaise, lettuce, tomato, onion and cucumber."),
    ("SALADS", "Salads", "{} Salad", SALAD),
    ('6" Limited Time Offer/Regional Salads', "Limited Time and Regional Salads", "{} Salad",
     SALAD + " Available only in some regions or at some times."),
    ("Power Bowls", "Power Bowls", "{} Power Bowl", None),
    ('6" Breakfast Sandwiches', "Breakfast Sandwiches", '6" {} Breakfast Sandwich',
     "Values include 6\" Italian bread, scrambled egg patty and Canadian cheddar. A footlong is 2 servings."),
    ("Breakfast Wraps", "Breakfast Wraps", "{} Breakfast Wrap",
     "Values include the wrap, scrambled egg patty and Canadian cheddar."),
    ("Breakfast Ciabatta", "Breakfast Ciabatta", "{} Breakfast Ciabatta",
     "Values include ciabatta, scrambled egg patty and Canadian cheddar."),
    ("Breads", "Breads", "{} (bread)", "A footlong is 2 servings of the 6\" bread."),
    ("Sandwich Condiments & Add ons", "Condiments and Add-ons", "{}", None),
    ("Seasonings", "Seasonings", "{}", "The amount on a 6\" sub, salad or wrap."),
    ("Vegetables", "Vegetables", "{}",
     "The amount on a 6\" sub or wrap; a footlong or salad has 2 servings."),
    ("Cheese (", "Cheese", "{}", "The amount on a 6\" sandwich, salad or wrap."),
    ("Individual Proteins", "Proteins", "{}",
     "The amount on a 6\" sub, wrap or salad; a footlong has 2 servings."),
    ("Cookies & Desserts", "Cookies and Desserts", "{}", None),
    ("Sides", "Sides", "{}", None),
    ("Soup", "Soups", "{} Soup", "An 8 oz (255 mL) bowl."),
]
# Breads whose names already say what they are.
PLAIN_BREADS = re.compile(r'^6"|Bread')


def clean(name):
    """Drops footnote markers: "Chicken, Grilled **", "Gluten Free Bread (as packaged)1**"."""
    return re.sub(r"\s*1?\*+", "", name).strip()


def extract(lines):
    rows, ignored, section = [], [], None
    for line in lines:
        if not line:
            continue
        match = ROW.match(line)
        if match:
            if section is None:
                raise SystemExit(f"error: an item before any section header: {line}")
            _, category, pattern, note = section
            name = clean(match.group(1))
            if category == "Breads" and PLAIN_BREADS.search(name):
                pattern = "{}"
            values = dict(zip(FIELDS, (number(value) for value in match.group(2).split())))
            if values["serving_g"] == 0:  # salt and pepper: too little to weigh
                values["serving_g"] = ""
            rows.append(dict(category=category, item=pattern.format(name), note=note or "", **values))
            continue
        header = next((s for s in SECTIONS if line.startswith(s[0])), None)
        if header:
            section = header
        else:
            ignored.append(line)
    return rows, ignored


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows, ignored = extract(pdf_lines(argv[1]))
    names = [row["item"] for row in rows]
    repeated = sorted({name for name in names if names.count(name) > 1})
    if repeated:
        raise SystemExit(f"error: repeated names {repeated}; give their sections distinct patterns.")
    write_csv(rows, argv[2])
    print(f"Wrote {argv[2]}: {len(rows)} items.")
    print("Ignored lines (footnotes and page furniture; add any section header to SECTIONS):")
    for line in ignored:
        print("   ", line[:110])


if __name__ == "__main__":
    main(sys.argv)
