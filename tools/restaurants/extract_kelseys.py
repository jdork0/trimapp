#!/usr/bin/env python3
"""Extracts data/kelseys.csv from sources/kelseys.html, the nutrition page of
kelseys.ca as a browser received it.

Usage:
    python3 tools/restaurants/extract_kelseys.py \
        tools/restaurants/sources/kelseys.html tools/restaurants/data/kelseys.csv

Kelseys and East Side Mario's belong to the same company and their pages are
built alike, so this uses extract_eastsidemarios.py's reader. SECTIONS gives
each section's category, what to add to its names ("side", "kids", "lunch"),
and the heading's "excludes sides" as a note.

The script stops on a section it doesn't know, an item without exactly the
expected values and units, and on the problems common.check_values and
common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish
from extract_eastsidemarios import VALUES, Page, allergens

NO_SIDES = "Without sides."

# (section, sub-section): (category, what to add to the names, note).
SECTIONS = {
    ("ON-RAMP APPIES", None): ("On-Ramp Appies", None, ""),
    ("CHICKEN YOUR WAY (EXCLUDES SIDES, SEASONINGS/SAUCES)", None):
        ("Chicken Your Way", None, "Without sides, seasonings or sauces."),
    ("CHICKEN YOUR WAY (EXCLUDES SIDES, SEASONINGS/SAUCES)", "CHICKEN SAUCES & SEASONINGS"):
        ("Chicken Sauces & Seasonings", None, ""),
    ("SMOOTH RIDING SALADS", None): ("Smooth Riding Salads", None, ""),
    ("BURLY BURGERS (EXCLUDES SIDES)", None): ("Burly Burgers", None, NO_SIDES),
    ("BURLY BURGERS (EXCLUDES SIDES)", "MAKE IT YOUR OWN"): ("Make It Your Own Burger", None, ""),
    ("HEARTY HANDHELDS (EXCLUDES SIDES)", None): ("Hearty Handhelds", None, NO_SIDES),
    ("ROADHOUSE CLASSICS", None): ("Roadhouse Classics", None, ""),
    ("SIRLOIN STEAKS (EXCLUDES SIDES)", None): ("Sirloin Steaks", None, NO_SIDES),
    ("BIG OL' BOWLS", None): ("Big Ol' Bowls", None, ""),
    ("SIZZLIN 'FAJITAS", None): ("Sizzlin' Fajitas", None, ""),
    ("DESSERT", None): ("Dessert", None, ""),
    ("KIDS (EXCLUDES SIDES)", None): ("Kids", "kids", NO_SIDES),
    ("KIDS (EXCLUDES SIDES)", "SIDES"): ("Kids", "kids side", ""),
    ("KIDS (EXCLUDES SIDES)", "DESSERTS"): ("Kids", "kids", ""),
    ("KIDS (EXCLUDES SIDES)", "DRINKS"): ("Kids", "kids", ""),
    ("SIDES", None): ("Sides", "side", ""),
    ("SOUP (SELECTION VARIES BY LOCATION)", None): ("Soup", None, ""),
    ("SAUCES, DRESSINGS & ADD-ONS", None): ("Sauces, Dressings & Add-Ons", None, ""),
    ("BRUNCH", None): ("Brunch", None, ""),
    ("LUNCH", None): ("Lunch", "lunch", ""),
    ("HELLO HOLIDAYS! 2026", None): ("Hello Holidays! 2026", None, ""),
}

# Items the page gives no potassium for, by the page's own id.
NO_POTASSIUM = {"KBYOB-003", "KKIDSD-004"}

# Items the page prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Pink Lemonade (kids)": ([], "The page prints 18 g of fibre, which is unlikely for a lemonade."),
}


def item_name(name, label):
    """The page's name with its label. "Cajun Spice - 10 Piece Wings" is the
    spice alone, so it becomes "Cajun Spice (for 10 wings)"; the soups'
    " - Side" is written like the other sides."""
    name = re.sub(r" - (\d+) Piece Wings$", r" (for \1 wings)", name)
    name = re.sub(r" - Side$", " (side)", name)
    if not label or name.lower().startswith(label + " "):
        return name
    return f"{name[:-1]}, {label})" if name.endswith(")") else f"{name} ({label})"


def extract(printed):
    items = []
    for entry in printed:
        place = (entry["section"], entry["subsection"])
        if place not in SECTIONS:
            raise SystemExit(f"error: unknown section {place}")
        category, label, section_note = SECTIONS[place]
        item = item_name(entry["name"], label)
        expected = [value for value in VALUES
                    if not (value[0] == "Potassium" and entry["id"] in NO_POTASSIUM)]
        if [name for name, _ in entry["values"]] != [name for name, _, _ in expected]:
            raise SystemExit(f"error: {item} has the values {entry['values']}")
        values = {}
        for (_, text), (_, column, unit) in zip(entry["values"], expected):
            amount, _, printed_unit = text.partition(" ")
            if printed_unit != unit:
                raise SystemExit(f"error: {item}: expected {unit}, got {text!r}")
            values[column] = exact_number(amount)
        notes = [section_note, check_values(item, values, SOURCE_ERRORS)]
        items.append(dict(category=category, item=item, allergens=allergens(entry["allergens"]),
                          note=" ".join(filter(None, notes)), **values))
    missing = sorted(NO_POTASSIUM - {entry["id"] for entry in printed})
    if missing:
        raise SystemExit(f"error: NO_POTASSIUM lists ids the page doesn't have: {missing}")
    return items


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
    finish(extract(page.items), [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
