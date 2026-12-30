#!/usr/bin/env python3
"""Extracts data/landmark.csv from sources/landmark.pdf, Landmark Cinemas'
"Nutritional Information" table. The PDF has no printed date; its metadata
says it was created in September 2026.

Usage:
    python3 tools/restaurants/extract_landmark.py \
        tools/restaurants/sources/landmark.pdf tools/restaurants/data/landmark.csv

Each table row is a name and 17 cells: gluten-free and vegan (Y or N), the
serving, and 14 numbers, where "-" is "not reported". A line in capitals is a
section, which can continue on the next page. The gluten-free, vegan, vitamin
A and vitamin C columns have no place in the CSV and are left out.

A serving in mL or oz goes in the name, since the serving column is in grams.
The values of a big bag of candy are for one serving of it, not the bag, and
the name says so: "Fuzzy Peach (40 g of 185 g)".

The script stops on a row it can't read, and on the problems
common.check_values and common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

# The numbers after the serving, left to right. None: not kept.
FIELDS = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g",
          "sugars_g", "protein_g", None, None, "calcium_dv", "iron_dv"]
SECTIONS = {
    "POPCORN": "Popcorn", "POPCORN TOPPING": "Popcorn Topping", "HOT FOODS": "Hot Foods",
    "PIZZA PIZZA": "Pizza Pizza", "NESTLÉ® ICE CREAM": "Nestlé® Ice Cream", "COTTON CANDY": "Cotton Candy",
    "POP N TOPS": "Pop N Tops", "SMALL CANDY": "Small Candy", "PEG TREATS": "Peg Treats",
    "DIPPIN' DOTS ICE CREAM": "Dippin' Dots Ice Cream", "THE CHEESECAKE FACTORY": "The Cheesecake Factory",
    "OLIVIA'S CAKE POP": "Olivia's Cake Pop", "JERKY": "Jerky", "ICEE": "Icee",
    "FOUNTAIN DRINKS": "Fountain Drinks", "STARBUCKS DRINKS": "Starbucks Drinks", "PRETZELMAKER": "Pretzelmaker",
}
NAME_X = 45  # names start left of this; cells are right of it
HEADER_Y = 100  # each page's title and rotated column headers start above this
CELLS = re.compile(r"[YN] [YN] ([\d.]+) ?(g|kg|ml|mL|oz) (.+)")
PACK = re.compile(r"(.*?) \(?(\d+)g\)?")  # "Fuzzy Peach (185g)", "McSweeney Original 70g"

# Items the table prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Cheddar Smokie": (
        ["sugars_g", "protein_g"],
        "The table prints 23.2 g of sugars and 0 g of protein, probably the protein in the wrong column; "
        "both are left empty."),
    "Sliced Jalapeno Peppers": (
        ["carbs_g"], "The table prints 2 g of carbs, less than its 3 g of fibre and 2 g of sugars; it's left empty."),
    "Hawaiian Pizza Slice": (
        ["carbs_g"], "The table prints 12 g of carbs, less than its fibre and sugars and far too few for "
                     "560 Calories; it's left empty."),
    "Cheese Pizza Slice": (
        [field for field in FIELDS if field and field != "kcal"],
        "The table's fat, carbs and protein add up to 230 Calories, exactly half of the 460 it prints for the "
        "slice, so its nutrients seem to be for half a slice; they're left empty."),
    "Smart Sweets Sour (50g)": (
        ["calcium_dv"], "The table prints 125% of the daily value of calcium, and 6% for the other Smart Sweets; "
                        "it's left empty."),
    "Dare Juicee (41 g of 200 g)": (
        ["fiber_g"], "The table prints 19 g of fibre, the same as its sugars and together more than its carbs; "
                     "it's left empty."),
}
# Rows whose calories can't be trusted: (name as printed, why).
LEFT_OUT = {
    "Dairy Milk Bar": "says 99 g and 150 Calories, but its values are for a serving of under 30 g",
    "Smarties (45g)": "says 45 g and 70 Calories, but its values are for a serving of about 15 g",
}


def rows_of(lines):
    """Lines grouped into rows: same page, tops within 4 points."""
    rows = []
    for line in lines:
        if rows and rows[-1][0].page == line.page and abs(rows[-1][0].y - line.y) < 4:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [sorted(row, key=lambda line: line.x) for row in rows]


def item_name(name, section, amount, unit):
    """The name in the app: says what the item is on its own, and what one
    serving is when that isn't its weight or isn't the whole pack."""
    if section == "POPCORN":
        name = f"Popcorn - {name}"
    elif section == "PIZZA PIZZA":
        name = name.replace(" Slice", " Pizza Slice")
    elif section == "POP N TOPS":
        name = f"{name} Pop N Tops"
    elif section == "OLIVIA'S CAKE POP":
        name = f"{name} Cake Pop"
    elif section == "STARBUCKS DRINKS":
        name = re.sub(r"^Coffee – ?", "", name).replace("Pike Place", "Pike Place Coffee")
    elif section in ("FOUNTAIN DRINKS", "ICEE"):
        name = re.sub(r" (Small|Medium|Large)$", r" - \1", name)
        if section == "ICEE" and "Icee" not in name:
            name = name.replace(" - ", " Icee - ")
    if unit == "kg":
        return f"{name} (whole)"
    if unit != "g":
        return f"{name} ({amount} {'mL' if unit.lower() == 'ml' else unit})"
    pack = PACK.fullmatch(name)
    if pack and float(pack.group(2)) != amount:
        kind = " Jerky" if section == "JERKY" else ""
        return f"{pack.group(1)}{kind} ({amount} g of {pack.group(2)} g)"
    if section == "PEG TREATS" and not pack:
        return f"{name} ({amount} g serving)"
    return name


def extract(lines):
    items, left_out, section, names = [], [], None, set()
    for row in rows_of(line for line in lines if line.y >= HEADER_Y):
        name = " ".join(row[0].text.replace("’", "'").replace("”", '"').split())
        if len(row) == 1 and name in SECTIONS:
            section = name
            continue
        cells = CELLS.fullmatch(" ".join(line.text for line in row[1:]))
        numbers = cells.group(3).split() if cells else []
        if row[0].x > NAME_X or section is None or len(numbers) != len(FIELDS):
            raise SystemExit(f"error: can't read the row {[line.text for line in row]}")
        names.add(name)
        if name in LEFT_OUT:
            left_out.append(f"{name}: {LEFT_OUT[name]}")
            continue
        amount, unit = exact_number(cells.group(1)), cells.group(2)
        item = item_name(name, section, amount, unit)
        values = {field: exact_number(text) for field, text in zip(FIELDS, numbers) if field and text != "-"}
        if unit in ("g", "kg"):
            values["serving_g"] = amount if unit == "g" else round(amount * 1000)
        note = check_values(item, values, SOURCE_ERRORS)
        items.append(dict(category=SECTIONS[section], item=item, note=note, **values))
    missing = sorted(set(LEFT_OUT) - names)
    if missing:
        raise SystemExit(f"error: LEFT_OUT lists names the table doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, left_out = extract(pdf_positioned_lines(argv[1]))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
