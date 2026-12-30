#!/usr/bin/env python3
"""Extracts data/whitespot.csv from sources/whitespot.pdf, White Spot's
"Nutritional Guide" (September 2026 file, effective as of April 2026).

Usage:
    python3 tools/restaurants/extract_whitespot.py \
        tools/restaurants/sources/whitespot.pdf tools/restaurants/data/whitespot.csv

Each table row is a name, sometimes a variant ("Only", "No Sauce", "Half
Rack") and 15 numbers. A name can span two lines, and can have several
variants, each with its own numbers; the name is then centred beside them.
So the names and the numbers are each split into groups by the space between
them, and paired in order.

Extras are printed again in each section they go with ("Add Garlic Prawns").
They get the same name everywhere, so common.finish keeps one, and stops if
the values differ. Vitamins A and C have no CSV column.

The script stops on a page whose columns differ, a row without exactly 15
numbers, names and numbers that don't line up, calories far from the fat,
carbs and protein, and on the problems common.check_values and common.finish
look for.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

# The header of each column, left to right, and its CSV column.
COLUMNS = [("*Serving Size (g)", "serving_g"), ("Calories (kcal)", "kcal"), ("Total Fat (g)", "fat_g"),
           ("Saturated Fat (g)", "sat_fat_g"), ("Trans Fat (g)", "trans_fat_g"),
           ("Cholesterol (mg)", "cholesterol_mg"), ("Sodium (mg)", "sodium_mg"), ("Carbohydrate (g)", "carbs_g"),
           ("Dietary Fibre (g)", "fiber_g"), ("Sugars (g)", "sugars_g"), ("Protein (g)", "protein_g"),
           ("Vitamin A (%DV)", None), ("Vitamin C (% DV)", None), ("Calcium (%DV)", "calcium_dv"),
           ("Iron (%DV)", "iron_dv")]
SECTIONS = {
    "BREAKFAST": "Breakfast",
    "ON THE SIDE": "On the Side",
    "SNACK & SHARE": "Snack & Share",
    "SANDWICHES & MORE": "Sandwiches & More",
    "OUR FAMOUS BURGERS": "Our Famous Burgers",
    "PIRATE PAKS": "Pirate Paks",
    "GREENS": "Greens",
    "PASTA & BOWLS": "Pasta & Bowls",
    "SPOT CLASSICS": "Spot Classics",
    "DESSERTS": "Desserts",
    "BEVERAGES": "Beverages",
}
PAGES = 6
VARIANT_X, NUMBER_X = 160, 240  # where the second column and the numbers start
FOOTER_Y = 700  # the page number and the notes on the edition are below this
GROUP_GAP = 10  # lines of one group are closer than this; groups are further apart
EFFECTIVE = "The information in this guide is effective as of April 2026"
RIBS_FOOTNOTE = "†Half rack of ribs is cooked with 1 fl oz of sauce and comes with sauce on the side (1 fl oz)."

# Rows whose printed name isn't clear on its own: (name, variant) as printed,
# and the name in the app. Other names follow item_name's rules.
NAMES = {
    ("NAT'S HEARTY BREAKFAST (no smashbrown potatoes; no protein)", "With Toast"):
        "Nat's Hearty Breakfast With Toast (No Smashbrown Potatoes, No Protein)",
    # The breakfast table swaps the names of the two bacons: On the Side has
    # the same values the other way around, and 60 g with 3 g of fat is back
    # bacon. finish() checks that these rows match the ones there.
    ("Choice of protein", "Bacon"): "Back Bacon (3 Slices)",
    ("Choice of protein", "Back Bacon"): "Bacon (4 Slices)",
    ("Choice of protein", "Sausage"): "Sausage (3 Links)",
    ("SUBSTITUTE EGG WHITES", ""): "Egg Whites",
    ("CLAM CHOWDER", "Bowl (10 fl oz)"): "Clam Chowder (10 fl oz Bowl)",
    ("CLAM CHOWDER", "1 Pack of Crackers"): "Crackers (1 Pack)",
    ("VEGGIE BEEF", "Bowl (10 fl oz)"): "Veggie Beef Soup (10 fl oz Bowl)",
    ("VEGGIE BEEF", "1 Pack of Crackers"): "Crackers (1 Pack)",
    ("DIPPIN' CHICKEN", "Add Half Caesar"): "Half Caesar Salad",
    ("ADD HALF CAESAR", ""): "Half Caesar Salad",
    ("SOUTHWEST CHICKEN QUESADILLA", "Sour Cream"): "Sour Cream",
    ("SOUTHWEST CHICKEN QUESADILLA", "Pico de Gallo"): "Pico de Gallo",
    ("THE WHITE SPOT CLUB", "Only"): "The White Spot Club Sandwich",
    ("THE WHITE SPOT CLUB", "Without Sauce"): "The White Spot Club Sandwich (Without Sauce)",
    ("AVOCADO IMPOSSIBLE BURGER", "Vegan - GF Bun & No Ranch"):
        "Avocado Impossible Burger (Vegan: Gluten Friendly Bun, No Ranch)",
    ("DOUBLE DOUBLE", "Only"): "Double Double Burger",
    ("ADD CLASSIC PLATE", ""): "Classic Plate (Sides Only)",
    ("ADD SWEET POTATO FRIES", ""): "Sweet Potato Fries (No Sauce)",
    ("ADD TOPPINGS", "Cheese – 1 Slice"): "Cheese Topping (1 Slice)",
    ("ADD TOPPINGS", "Bacon – 2 Slices"): "Bacon Topping (2 Slices)",
    ("ADD TOPPINGS", "Mushrooms, Sautéed"): "Sautéed Mushrooms Topping",
    ("ADD TOPPINGS", "Gravy"): "Gravy",
    ("FISH & CHIPS", "Fries & Coleslaw"): "Fish & Chips (With Fries & Coleslaw)",
    ("FISH & CHIPS", "Side Tartar"): "Tartar Sauce (Side)",
    ("COCA-COLA, COKE, SODA", "12 fl oz"): "Coca-Cola, Coke or Soda (12 fl oz)",
    ("NAT'S BEST SHAKES IN TOWN", "Small"): "Nat's Best Shake in Town (Small)",
    ("NAT'S BEST SHAKES IN TOWN", "Large"): "Nat's Best Shake in Town (Large)",
}
SAUCES = "SAUCES & DIPS 1.5 fl oz portions"
PLATTER = "ADD PLATTER (FRIES & COLESLAW)"  # its values differ between two sections

ONLY_NOTE = "The item only, without a side."
RIBS_NOTE = "Includes the sauce it's cooked with and the sauce on the side."
NOTES = {
    "Baby Back Ribs (Full Rack)": RIBS_NOTE,
    "Baby Back Ribs (Half Rack)": RIBS_NOTE,
    "Classic Plate (Sides Only)": "What a Classic Plate adds to a burger; the guide doesn't say what the sides are.",
    "Pirate Pak Sweet Potato Fries (3 oz)": "The guide says 3 oz, but gives the weight as 130 g.",
}
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Crackers (1 Pack)": (
        [], "The guide's fat, carbs and protein add up to slightly more than the 6 g it prints, likely from rounding."),
    "Sour Cream": (
        [], "The guide prints 42 Calories, but its fat, carbs and protein add up to about 67; the 8 g of carbs looks "
            "too high."),
    "Avocado Impossible Burger (Vegan: Gluten Friendly Bun, No Ranch)": (
        [], "The guide prints 520 Calories, but its fat, carbs and protein add up to about 400."),
    "Honey Mustard (1.5 fl oz)": (
        ["cholesterol_mg"], "The guide prints 26 mg of cholesterol in one table and 23 mg in another; it's left empty."),
    "Garlic Prawns": (
        ["calcium_dv", "iron_dv"], "The guide prints 10% calcium and 15% iron in two tables, but 8% and 11% in "
                                   "another; they're left empty."),
}
# Rows whose calories can't be trusted: why.
LEFT_OUT = {
    "BBQ Sauce (1.5 fl oz)": "prints 316 Calories, but its fat, carbs and protein add up to about 70",
    "Sirloin Steak Dinner": "prints 280 Calories, but its fat, carbs and protein add up to about 805",
    "Pirate Spaghetti & Meat Sauce (No Bread)":
        "says 340 g, but 130 Calories and 7 g of carbs, too little for a dish with pasta",
}


def item_name(name, variant, category):
    """The name in the app: says what the item is on its own."""
    if (name, variant) in NAMES:
        return NAMES[name, variant]
    if name == SAUCES:
        return f"{variant} (1.5 fl oz)"
    if name == PLATTER:
        return f"Fries & Coleslaw Platter Side ({category})"
    if not re.fullmatch(r"[A-Z0-9&',\- ]+", name):
        raise SystemExit(f"error: {name!r} ({variant!r}) needs an entry in NAMES")
    if name.startswith("ADD "):
        name = name.removeprefix("ADD ")
        if category == "Pirate Paks" and not name.startswith("PIRATE "):
            name = f"PIRATE PAK {name}"
    item = " ".join({"BC": "BC", "OF": "of"}.get(word, word.capitalize()) for word in name.split())
    if variant in ("", "Only"):
        return item
    return f"{item} ({variant.replace('slices', 'Slices')})"


def groups_of(entries):
    """(y, ...) entries, sorted by y, split where the space is wide."""
    groups = []
    for entry in entries:
        if groups and entry[0] - groups[-1][-1][0] < GROUP_GAP:
            groups[-1].append(entry)
        else:
            groups.append([entry])
    return groups


def page_columns(on_page, page):
    """The page's sections, names and variants as (y, text), and its numbers
    as (y, x, text)."""
    if not any(line.text.startswith(EFFECTIVE) for line in on_page):
        raise SystemExit(f"error: page {page}: not the edition effective as of April 2026")
    headers = sorted((line for line in on_page if line.x > NUMBER_X and line.height > 20 and line.width < 20),
                     key=lambda line: line.x)
    if [line.text for line in headers] != [header for header, _ in COLUMNS]:
        raise SystemExit(f"error: page {page}: the columns are {[line.text for line in headers]}")

    sections, names, variants, numbers = [], [], [], []
    for line in on_page:
        text = line.text.replace("’", "'").replace("™", "")
        if (line in headers or line.y > FOOTER_Y or text == "NUTRITIONAL GUIDE"
                or text.startswith(RIBS_FOOTNOTE)):
            continue
        if line.height > 15:
            if text not in SECTIONS:
                raise SystemExit(f"error: page {page}: unknown section {text!r}")
            sections.append((line.y, SECTIONS[text]))
        elif line.x < VARIANT_X:
            names.append((line.y, text))
        elif line.x < NUMBER_X:
            # PDFKit gives one row's variant and numbers as a single line.
            merged = re.fullmatch(r"(.*[A-Za-z]) ((?:[\d.]+ ){14}[\d.]+)", text)
            if merged:
                text = merged.group(1)
                numbers.append((line.y, line.x, merged.group(2)))
            variants.append((line.y, text))
        else:
            numbers.append((line.y, line.x, text))
    return sections, names, variants, numbers


def table_rows(on_page, page):
    """(category, name, variant, numbers) for each row of numbers on a page."""
    sections, names, variants, numbers = page_columns(on_page, page)
    rows = []  # (y, [(x, text)])
    for y, x, text in sorted(numbers):
        if rows and y - rows[-1][0] < 3:
            rows[-1][1].append((x, text))
        else:
            rows.append((y, [(x, text)]))
    # A variant's second line goes with the row it's nearest to.
    variant_of = {y: [] for y, _ in rows}
    for y, text in variants:
        nearest = min(variant_of, key=lambda row_y: abs(row_y - y))
        if abs(nearest - y) > GROUP_GAP:
            raise SystemExit(f"error: page {page}: {text!r} has no numbers beside it")
        variant_of[nearest].append(text)

    name_groups, row_groups = groups_of(names), groups_of(rows)
    if len(name_groups) != len(row_groups):
        raise SystemExit(f"error: page {page}: {len(name_groups)} names for {len(row_groups)} groups of numbers")
    result = []
    for name_group, row_group in zip(name_groups, row_groups):
        name = " ".join(text for _, text in name_group)
        name_middle, row_middle = ((group[0][0] + group[-1][0]) / 2 for group in (name_group, row_group))
        if abs(name_middle - row_middle) > 5:
            raise SystemExit(f"error: page {page}: {name!r} isn't beside its numbers")
        category = [title for y, title in sections if y < row_group[0][0]][-1]
        for y, cells in row_group:
            values = " ".join(text for _, text in sorted(cells)).split()
            if len(values) != len(COLUMNS):
                raise SystemExit(f"error: page {page}: {name!r} has the numbers {values}")
            if len(row_group) > 1 and not variant_of[y]:
                raise SystemExit(f"error: page {page}: a row of {name!r} has no variant")
            result.append((category, name, " ".join(variant_of[y]), values))
    return result


def extract(lines):
    if {line.page for line in lines} != set(range(1, PAGES + 1)):
        raise SystemExit(f"error: the guide doesn't have {PAGES} pages")
    items, left_out, names, printed = [], [], set(), set()
    for page in range(1, PAGES + 1):
        for category, name, variant, cells in table_rows([line for line in lines if line.page == page], page):
            item = item_name(name, variant, category)
            names.add(item)
            printed.add((name, variant))
            if item in LEFT_OUT:
                left_out.append(f"{item}: {LEFT_OUT[item]}")
                continue
            # ".5" is printed for 0.5.
            values = {field: exact_number(re.sub(r"^\.", "0.", cell))
                      for (_, field), cell in zip(COLUMNS, cells) if field}
            warning = energy_warning(values)
            error_note = check_values(item, values, SOURCE_ERRORS)
            if warning and not error_note:
                raise SystemExit(f"error: {item}: {warning} Check the page; add it to SOURCE_ERRORS or LEFT_OUT")
            notes = [ONLY_NOTE if variant == "Only" else "", NOTES.get(item, ""), error_note]
            items.append(dict(category=category, item=item, note=" ".join(filter(None, notes)), **values))
    unknown = sorted((set(LEFT_OUT) | set(NOTES)) - names) + sorted(set(NAMES) - printed)
    if unknown:
        raise SystemExit(f"error: LEFT_OUT, NOTES or NAMES lists rows the guide doesn't have: {unknown}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, left_out = extract(pdf_positioned_lines(argv[1]))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
