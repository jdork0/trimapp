#!/usr/bin/env python3
"""Extracts data/thaiexpress.csv from sources/thaiexpress.pdf, Thaï Express'
"Nutritional Facts" (created 2024-10-18).

Usage:
    python3 tools/restaurants/extract_thaiexpress.py \
        tools/restaurants/sources/thaiexpress.pdf tools/restaurants/data/thaiexpress.csv

The guide gives a meal's parts, not meals: a sauce or broth with its
vegetables, plus a protein (and egg), plus rice or noodles. The parts are kept
as printed, and the names and notes say what to add.

Versions of a dish are told apart only by icons, gluten friendly (GF) and
vegan (V), which aren't text, so VERSIONS lists them in the page's order. The
guide gives potassium as a percent, which the CSV has no column for.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

VALUES = ["serving_g", "kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g",
          "sugars_g", "fiber_g", "protein_g", "potassium_dv", "calcium_dv", "iron_dv"]
FIRST_COLUMN, COLUMN_WIDTH = 185.5, 31.6  # the serving's center, in points
ROWS = 105  # in the guide, with the repeat and the row left out

EGG = "Sauce and vegetables only. For the whole meal, add a protein, the egg and the {}, listed separately."
# heading → (category, what the names add, note)
SECTIONS = {
    "1. SAUCES & VEGETABLES": (
        "Sauces & Vegetables", ", Sauce & Vegetables",
        "Sauce and vegetables only. For the whole meal, add a protein and rice or noodles, listed separately."),
    "2. BROTHS & VEGETABLES": (
        "Broths & Vegetables", ", Broth & Vegetables",
        "Broth and vegetables only. For the whole soup, add a protein and the noodles, listed separately."),
    "3. PROTEIN": ("Protein", " (meal protein)", "One portion, to add to a meal's sauce or broth."),
    "4. RICE & NOODLES": ("Rice & Noodles", "", "One portion, to add to a meal's sauce or broth."),
    "5. EXTRAS": ("Extras", "", ""),
    "6. APPETIZERS": ("Appetizers", "", "Sauces are listed separately."),
    "7. APPETIZER SAUCES & SIDE SAUCES": ("Appetizer Sauces & Side Sauces", "", ""),
    "8. DESSERTS & DRINKS": ("Desserts & Drinks", "", ""),
}
NOTES = {
    "Thaï Fried Rice": EGG.format("rice for fried rice"),
    "Basil Fried Rice": EGG.format("rice for fried rice"),
    "Pad Thaï": EGG.format("noodles for Pad Thaï"),
    "Pad See Ew": EGG.format("noodles for Pad See Ew"),
}
SHAK_A_BOWL_NOTE = ("Sauce and vegetables only. For the whole meal, add a protein, the vermicelli noodles and the "
                    "lettuce, listed separately.")
VEGETABLE_PARTS = {"Green Pepper", "Onion", "Carrot", "Broccoli", "Baby Corn", "Chinese Broccoli"}
VEGETABLE_NOTE = "Already counted in the Vegetables portion."

GF, V, GF_V = " (gluten friendly)", " (vegan)", " (gluten friendly & vegan)"
# The icons beside the rows that share a name, top to bottom.
VERSIONS = {
    "Green Curry": ["", GF],
    "Thaï Fried Rice": ["", V, GF],
    "Basil Fried Rice": ["", V, GF],
    "Stir-Fry Basil": ["", GF_V],
    "Stir-Fry Cashew": ["", GF_V],
    "Stir-Fry Ginger": ["", GF_V],
    "Stir-Fry Soya Garlic": ["", GF_V],
    "Stir-Fry Sweet & Sour": ["", GF_V],
    "Stir-Fry Peanut": ["", GF],
    "Stir-Fry Lemongrass": ["", GF_V],
    "Pad Thaï": ["", GF_V],
    "Pad See Ew": ["", V, GF],
}

PEANUT_SAUCE = "Peanut Sauce for Spring Roll or Steamed Dumplings"  # printed once for each
EGG_ITEM = "Egg for Fried Rice, Pad Thaï or Pad See Ew"
NAMES = {
    "Fried Rice - Thaï": "Thaï Fried Rice",
    "Fried Rice - Basil": "Basil Fried Rice",
    "Rice": "Rice (meal portion)",
    "Cauliflower Rice": "Cauliflower Rice (meal portion)",
    "Extra Coconut milk for soup (meal)": "Extra Coconut Milk for Soup (Meal)",
    "Extra coconut milk for mini-soup": "Extra Coconut Milk for Mini Soup",
    "Steamed Dumplings (4)": "Steamed Dumplings (4 pieces)",
    "Fried Dumplings (4)": "Fried Dumplings (4 pieces)",
    "Mango Salad (8oz)": "Mango Salad (8 oz)",
    "Peanut Sauce for Spring Roll": PEANUT_SAUCE,
    "Peanut Sauce for Steamed Dumplings": PEANUT_SAUCE,
    "Roasted Crushed Peanuts (as condiment)": "Roasted Crushed Peanuts, Condiment",
}

# Rows with far more fibre than the vegetables hold (2 g in 160 g), and less
# sugars than fibre in a sweet sauce. Where another version of the sauce has
# plausible values (Stir-Fry Cashew: 11 g and 2 g), they are the other way round.
# The script swaps them back, and the note says so.
SWAPPED = [f"{name}, Sauce & Vegetables{version}" for name, versions in {
    "Tom Yum Fried Rice": [""],
    "Stir-Fry Cashew": [""],
    "Shak-a-Bowl Cashew": [""],
    "Stir-Fry Eggplant": [""],
    "Shak-a-Bowl Eggplant": [""],
    "Stir-Fry Ginger": [""],
    "Shak-a-Bowl Ginger": [""],
    "Stir-Fry Soya Garlic": ["", GF_V],
    "Shak-a-Bowl Soya Garlic": [""],
    "Stir-Fry Sweet & Sour": ["", GF_V],
    "Shak-a-Bowl Sweet & Sour": [""],
    "Stir-Fry Peanut": ["", GF],
    "Shak-a-Bowl Peanut": [""],
    "Stir-Fry Lemongrass": ["", GF_V],
}.items() for version in versions] + ["Thaïracha Sauce (30 mL)"]
SWAPPED_NOTE = "The guide's sugars and fibre look swapped here, so they are swapped back."
CALORIES = "The guide prints {} Calories, but its fat, carbs and protein add up to about {}."

# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    # Swapped back, it still has 38 g of sugars and 5 g of fibre in 38 g of carbs.
    f"Stir-Fry Soya Garlic, Sauce & Vegetables{GF_V}": (
        ["sugars_g"], "The 38 g it gives for sugars is as much as all the carbs, so the sugars are left empty."),
    "Shak-a-Bowl Ginger, Sauce & Vegetables": (
        [], "The guide prints 12 g of protein; the ginger stir-fries have 1 to 2 g."),
    "Thaï Fried Rice, Sauce & Vegetables (gluten friendly)": (
        ["sugars_g"], "The guide prints 12 g of sugars, more than the 11 g of carbs, which fit the Calories; "
                      "the sugars are left empty."),
    **{f"{name}, Sauce & Vegetables": ([], CALORIES.format(380, 473))
       for name in ("General Thaïracha", "Stir-Fry Thaïracha", "Shak-a-Bowl Thaïracha")},
    "Shak-a-Bowl Tamarind Chili (Pad Prik Pao), Sauce & Vegetables": ([], CALORIES.format(300, 165)),
    "Battered Fish (meal protein)": (
        ["carbs_g"], "The guide prints 0 g of carbs, but batter has some, and the Calories are 45 more than the fat "
                     "and protein give; the carbs are left empty."),
    EGG_ITEM: (
        ["sat_fat_g"], "The guide prints 0 g of saturated fat beside 5.4 g of fat, which doesn't fit an egg; "
                       "it's left empty."),
}
# Rows whose calories can't be trusted: why.
LEFT_OUT = {
    "Cashews": "prints the Pad Thaï noodles' 200 g, 270 Calories, 63 g of carbs and 5 g of protein, and 0 g of fat",
}


def table_rows(pdf_path):
    """The page's lines grouped by row, each from left to right, without the
    column headings."""
    rows = []
    for line in pdf_positioned_lines(pdf_path):
        if line.y < 100:
            continue
        if rows and rows[-1][0].page == line.page and abs(rows[-1][0].y - line.y) < 2:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [sorted(row, key=lambda line: line.x) for row in rows]


def read_rows(pdf_path):
    """(heading, name, serving text, {column: value}) for each table row."""
    heading = None
    for row in table_rows(pdf_path):
        name = " ".join(line.text for line in row if line.x < 160)
        height = row[0].height  # headings 8.8, items 5.8 to 6.4; the rest are footers
        if 8.5 < height < 9:
            heading = name
            if heading not in SECTIONS:
                raise SystemExit(f"error: unknown heading {heading!r}")
        if not 5.5 < height < 6.6:
            continue
        cells = {}
        for line in row:
            if line.x < 160:
                continue
            for word, center in line.words():
                index = round((center - FIRST_COLUMN) / COLUMN_WIDTH)
                if not 0 <= index < len(VALUES) or index in cells and index > 0:
                    raise SystemExit(f"error: {name}: {word!r} isn't in a column of its own")
                cells[index] = cells.get(index, "") + word  # a serving can be "30 ml"
        if len(cells) != len(VALUES) or not name:
            raise SystemExit(f"error: {name!r} has {len(cells)} values, not {len(VALUES)}")
        yield heading, name, cells[0], {VALUES[index]: exact_number(cells[index]) for index in range(1, len(VALUES))}


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped, count = [], [], 0
    versions = {name: list(icons) for name, icons in VERSIONS.items()}
    for heading, printed, serving, values in read_rows(argv[1]):
        count += 1
        category, suffix, note = SECTIONS[heading]
        name = re.sub(r"^[A-H]\) ", "", re.sub(r"\s+", " ", printed.replace("™", "")))
        name = NAMES.get(name, name)
        note = SHAK_A_BOWL_NOTE if name.startswith("Shak-a-Bowl") else NOTES.get(name, note)
        if name in LEFT_OUT:
            skipped.append(f"{name}: {LEFT_OUT[name]}")
            continue
        if name in VEGETABLE_PARTS:
            item, note = f"{name} (part of the Vegetables portion)", VEGETABLE_NOTE
        elif name.startswith("Egg ("):
            item = EGG_ITEM
        elif name == "Shrimp (6 pcs)":
            item = "Shrimp (6 pieces, meal protein)"
        else:
            item = name.replace(" pcs)", " pieces)") + suffix
        if name in VERSIONS:
            if not versions[name]:
                raise SystemExit(f"error: {name}: more rows than VERSIONS lists")
            version = versions[name].pop(0)
            item += version
            if "vegan" in version:
                note = note.replace(" protein, the egg and", " protein and")
        unit = re.fullmatch(r"([\d.]+)(oz|ml)", serving)
        if unit:
            item += f" ({unit[1]} {unit[2].replace('ml', 'mL')})"
        else:
            values["serving_g"] = exact_number(serving)
        del values["potassium_dv"]
        swapped_note = ""
        if item in SWAPPED:
            values["sugars_g"], values["fiber_g"] = values["fiber_g"], values["sugars_g"]
            swapped_note = SWAPPED_NOTE
        note = " ".join(filter(None, [note, swapped_note, check_values(item, values, SOURCE_ERRORS)]))
        warning = energy_warning({**dict.fromkeys(("protein_g", "carbs_g", "fat_g")), **values})
        if warning and item not in SOURCE_ERRORS:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        items.append(dict(category=category, item=item, note=note, **values))
    if count != ROWS or any(versions.values()):
        raise SystemExit(f"error: read {count} rows, not {ROWS}, or fewer versions than listed: {versions}")
    unknown = set(SWAPPED) - {row["item"] for row in items}
    if unknown:
        raise SystemExit(f"error: SWAPPED lists items the guide doesn't have: {sorted(unknown)}")
    finish(items, skipped, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
