#!/usr/bin/env python3
"""Extracts data/swisschalet.csv from sources/swisschalet.html, the nutrition
page of swisschalet.com as a browser received it.

Usage:
    python3 tools/restaurants/extract_swisschalet.py \
        tools/restaurants/sources/swisschalet.html tools/restaurants/data/swisschalet.csv

Swiss Chalet and East Side Mario's belong to the same company and their pages
are built alike, so this uses extract_eastsidemarios.py's reader. SECTIONS
gives each section's category, what to add to its names ("kids") and a note.

The page doesn't say what a "dinner" or a "pak" includes, but its other items
do: the quarter chicken dinner less the kids' quarter chicken is 199 g with
32 g of carbs, and a roll and a 4 oz chalet sauce are 194 g with 32 g. So
there is no side in it, and the ribs and paks add up the same way.

The script stops on a section it doesn't know, an item without exactly the
expected values and units, and on the problems common.check_values and
common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish
from extract_eastsidemarios import VALUES, Page, allergens

DINNER = ("The page doesn't say what's included; the weight and carbs match the meat with a roll and chalet sauce, "
          "without a side such as fries.")
PAK = "For the whole pack, to share. Its weight and carbs leave no room for sides such as fries."
FAMILY_SOUP = "For the whole family size, to share."
GLAZE = "The glaze alone, without the chicken."

# (section, sub-section): (category, what to add to the names, note).
SECTIONS = {
    ("STARTERS", None): ("Starters", None, ""),
    ("ROTISSERIE CHICKEN", None): ("Rotisserie Chicken", None, DINNER),
    ("BBQ RIBS", None): ("BBQ Ribs", None, DINNER),
    ("WINGS & TENDERS (EXCLUDES SAUCES & SIDES)", None):
        ("Wings & Tenders", None, "Without sauces or sides."),
    ("HANDHELDS", None): ("Handhelds", None, ""),
    ("BOWLS & MORE", None): ("Bowls & More", None, ""),
    ("KIDS", None): ("Kids", "kids", "Sides, desserts and drinks are listed separately."),
    ("KIDS", "SIDES"): ("Kids", "kids side", ""),
    ("KIDS", "DESSERTS"): ("Kids", "kids", ""),
    ("KIDS", "BEVERAGES"): ("Kids", "kids", ""),
    ("DESSERTS", None): ("Desserts", None, ""),
    ("SIDES", None): ("Sides", None, ""),
    ("FAMILY & PARTY PAKS", None): ("Family & Party Paks", None, PAK),
    ("ADD-ONS & SAUCES", None): ("Add-Ons & Sauces", None, ""),
}

# Names to change, by the page's own id: (the page's name, the name to use).
# The starter and side Caesar salads are the same; the one under Bowls & More
# is twice the size. The two garden salads differ slightly.
NAMES = {
    "APP-003": ("House Garden Salad (no dressing)", "House Garden Salad (no dressing, starter)"),
    "SIDE-011": ("House Garden Salad (no dressing)", "House Garden Salad (no dressing, side)"),
    "APP-004": ("Caesar Salad", "Caesar Salad (with bacon)"),
    "BOWL-006": ("Caesar Salad", "Caesar Salad (main size)"),
    "RW-005": ("Chicken & Third Rack Combo - White Meat)", "Chicken & Third Rack Combo - White Meat"),
    "FAM-004": ("Deluxe Family Pak (exludes choice of Appetizer)", "Deluxe Family Pak (excludes choice of appetizer)"),
    "ADDON-054": ("Make it Loaded", "Make it Loaded (add-on)"),
}

# Items the page prints wrong or doubtfully: (columns left empty, note).
SOURCE_ERRORS = {
    "Garlic Cheese Loaf": ([], "The page prints 233 g but only 210 Calories, and 190 mg of cholesterol, which don't "
                               "fit together; the Calories may be for a part of the loaf."),
    "Chicken & Wings Family PAK": ([], "The page's values are only 72 g and 180 Calories more than the Classic Family "
                                       "PAK's, about 2 wings, so they may not count all the wings."),
    "Southwest Ranch Dressing": ([], "The page prints 0 g of saturated fat, which is unlikely with 17 g of fat."),
}
# Items whose calories can't be trusted, by the page's own id: why.
LEFT_OUT = {
    "FAM-005": "its 10 more wings in the Deluxe pack add only 72 g and 170 Calories; "
               "10 wings are 363 g and 870 Calories elsewhere on the page",
    "FAM-006": "it prints 612 g and 1380 Calories, less than 20 wings alone (726 g and 1740 Calories)",
}

GLAZE_NAME = re.compile(r"(.+ Glaze) (?:- ?|\()"
                        r"(dark meat|white meat|double leg|half chicken|whole chicken)\)?", re.IGNORECASE)


def item_name(entry, label):
    """The page's name, corrected by NAMES, with its label. The glazes'
    "- Dark Meat" or "(Dark Meat)" says which chicken the amount is for."""
    name = entry["name"]
    if entry["id"] in NAMES:
        printed, name = NAMES[entry["id"]]
        if entry["name"] != printed:
            raise SystemExit(f"error: {entry['id']} is now {entry['name']!r}; check NAMES")
    glaze = GLAZE_NAME.fullmatch(name)
    if glaze:
        return f"{glaze[1]} (for {glaze[2].lower()})"
    if not label or name.lower().startswith(label + " "):
        return name
    return f"{name[:-1]}, {label})" if name.endswith(")") else f"{name} ({label})"


def extract(printed):
    items, left_out = [], []
    for entry in printed:
        place = (entry["section"], entry["subsection"])
        if place not in SECTIONS:
            raise SystemExit(f"error: unknown section {place}")
        category, label, note = SECTIONS[place]
        item = item_name(entry, label)
        if entry["id"] in LEFT_OUT:
            left_out.append(f"{item}: {LEFT_OUT[entry['id']]}")
            continue
        if [name for name, _ in entry["values"]] != [name for name, _, _ in VALUES]:
            raise SystemExit(f"error: {item} has the values {entry['values']}")
        values = {}
        for (_, text), (_, column, unit) in zip(entry["values"], VALUES):
            amount, _, printed_unit = text.partition(" ")
            if printed_unit != unit:
                raise SystemExit(f"error: {item}: expected {unit}, got {text!r}")
            values[column] = exact_number(amount)
        if item.endswith(" - Family Size"):
            note = FAMILY_SOUP
        elif GLAZE_NAME.fullmatch(entry["name"]):
            note = GLAZE
        notes = [note, check_values(item, values, SOURCE_ERRORS)]
        items.append(dict(category=category, item=item, allergens=allergens(entry["allergens"]),
                          note=" ".join(filter(None, notes)), **values))
    missing = sorted((set(LEFT_OUT) | set(NAMES)) - {entry["id"] for entry in printed})
    if missing:
        raise SystemExit(f"error: LEFT_OUT or NAMES lists ids the page doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    with open(argv[1], encoding="utf-8") as handle:
        text = handle.read()
    page = Page()
    page.feed(text)
    lists = text.count('class="nutrition-info"')
    if len(page.items) != lists:
        raise SystemExit(f"error: read {len(page.items)} items, but the page has {lists} lists of values")
    print(f"Read {len(page.items)} items.")
    items, left_out = extract(page.items)
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
