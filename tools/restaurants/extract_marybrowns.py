#!/usr/bin/env python3
"""Extracts data/marybrowns.csv from sources/marybrowns.pdf, Mary Brown's
"Nutritional Information" table. The PDF has no printed date; its metadata
says it was created in March 2026.

Usage:
    python3 tools/restaurants/extract_marybrowns.py \
        tools/restaurants/sources/marybrowns.pdf tools/restaurants/data/marybrowns.csv

Each table row is a name, a serving ("1 serving", "2 pieces") and 11
numbers. A centred line in capitals is a section.

For an item of several servings, the values are for ONE serving, not the
whole item. The boxes of chicken show it: the pieces of the 4 PC box add up
to 461 g and 731 Calories, and its row, "2 servings", says 230 g and 366.
The name says so: "4 PC Chicken: … (1 of 2 servings)".

The script stops on a row without exactly 11 numbers, and on the problems
common.check_values and common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The table's columns after the name and the serving, left to right.
FIELDS = ["serving_g", "kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg",
          "carbs_g", "fiber_g", "sugars_g", "protein_g"]
SECTIONS = {"SIDES", "CHICKEN", "SANDWICHES & EXTRAS", "SNACK MENU", "SAUCES", "DESSERTS"}
NAME_X = 30  # names start left of this; servings and numbers are right of it
SERVING = re.compile(r"(\d+) (servings?|pieces?|packet|container)")
# Text cut off by its cell, over the next row: the end of the 6 PC's name.
HIDDEN = "Breast"

# Sauces printed as "2 serving" and "3 serving", but with the same 28 g as
# the "1 serving" ones around them: the number counts up by mistake.
ONE_SERVING = {"Mango Habanero", "EH Sauce"}
# Items the table prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Taters (Large, 1 of 2 servings)": (
        ["fat_g"], "The table prints 437.0 g of fat in a 354 g serving; it's left empty."),
    "13 PC Chicken: 3 Thigh, 3 Drum, 3 Wing, 3 Side Breast, Centre (1 of 6 servings)": (
        ["sat_fat_g"], "The table prints 9.42 g of saturated fat, about twice what its pieces add up to; "
                       "it's left empty."),
    "Chicken Pop-ins (Kids)": (
        ["fiber_g"], "The table prints 4.7 g of fibre, more than three times the Large size's; it's left empty."),
    "Apple Pies": (
        ["fat_g"], "The table prints 4.10 g of fat, less than its 5.30 g of saturated fat; it's left empty."),
    # Any of the four values could be the wrong one, so all are kept.
    "Chicken Wings": (
        [], "The table prints 533 Calories, but its fat, carbs and protein add up to about 650."),
}
# Rows whose calories can't be trusted: (name as printed, why).
LEFT_OUT = {
    "Fan Favorite 6PC: 2 Thighs, Drum, 2 Wing, and Side":
        "says 4 servings of 352 g and 725 Calories, but its pieces add up to 680 g and 1131 Calories in all",
}


def rows_of(lines):
    """Lines grouped into rows: same page, tops within 3 points."""
    rows = []
    for line in lines:
        if rows and rows[-1][0].page == line.page and abs(rows[-1][0].y - line.y) < 3:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [sorted(row, key=lambda line: line.x) for row in rows]


def item_name(name, section, count, unit):
    """The name in the app: says what the item is on its own, and what one
    serving is when that isn't the whole item."""
    name = re.sub(r"^(\d+ PC): (?=Chicken|Buffalo)", r"\1 ", name)
    name = re.sub(r"^(\d+ PC): ", r"\1 Chicken: ", name)
    if section == "CHICKEN" and unit == "piece":
        name = f"Chicken {name}"
    if section == "SAUCES" and unit == "serving" and not name.endswith("Sauce"):
        name += " Sauce"
    if unit in ("piece", "pieces", "packet"):
        return f"{name} ({count} {unit})"
    if count == 1:
        return name
    size = re.fullmatch(r"(.*) \((.*)\)", name)
    part = f"1 of {count} servings"
    return f"{size.group(1)} ({size.group(2)}, {part})" if size else f"{name} ({part})"


def extract(lines):
    items, left_out, section, names = [], [], None, set()
    for row in rows_of(line for line in lines if line.text != HIDDEN):
        if len(row) == 1 and row[0].text in SECTIONS:
            section = row[0].text
            continue
        if section is None:  # the title and the column headers
            continue
        name = row[0].text
        serving = SERVING.fullmatch(row[1].text) if len(row) > 1 else None
        numbers = " ".join(line.text for line in row[2:] if not SERVING.fullmatch(line.text)).split()
        if row[0].x > NAME_X or not serving or len(numbers) != len(FIELDS):
            raise SystemExit(f"error: can't read the row {[line.text for line in row]}")
        names.add(name)
        if name in LEFT_OUT:
            left_out.append(f"{name}: {LEFT_OUT[name]}")
            continue
        count = 1 if name in ONE_SERVING else int(serving.group(1))
        item = item_name(name, section, count, serving.group(2))
        values = dict(zip(FIELDS, map(exact_number, numbers)))
        note = check_values(item, values, SOURCE_ERRORS)
        items.append(dict(category=section.title(), item=item, note=note, **values))
    missing = sorted((set(LEFT_OUT) | ONE_SERVING) - names)
    if missing:
        raise SystemExit(f"error: LEFT_OUT or ONE_SERVING lists names the table doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, left_out = extract(pdf_positioned_lines(argv[1]))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
