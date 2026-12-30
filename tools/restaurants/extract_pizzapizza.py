#!/usr/bin/env python3
"""Extracts data/pizzapizza.csv from sources/pizzapizza.html, the page
https://www.pizzapizza.ca/about-us/nutrition/plant-based-chicken-sandwiches/
saved as the server sends it.

Usage:
    python3 tools/restaurants/extract_pizzapizza.py \
        tools/restaurants/sources/pizzapizza.html tools/restaurants/data/pizzapizza.csv

Every category's nutrition page holds the same table of all the products, and
displays only its own. Most of the copies drop some decimal points (3.5 g of
saturated fat becomes 35), or the calcium. This page's copy has the calcium,
and drops only the two points in CORRECTIONS, found by comparing it with the
other pages' copies. Do that again when saving a new edition.

A pizza's values are for one slice, and its name says of how many. Those come
from the text of each size's page, which isn't in the table: SLICES. The
serving column is in grams for some products and a count for others: SERVINGS
says what it is.

The table gives potassium only as a percent of the daily value, which the CSV
has no column for. The site lists allergens for its foods in general, not by
product. Products without values, or marked discontinued, are left out.

The script stops on a category or serving it doesn't know, and on the problems
common.check_values and common.finish look for.
"""

import re
import sys
from html.parser import HTMLParser

from common import check_values, exact_number, finish

HEADER = ["Category", "SubCategory", "Product Name", "Serving Size (g)", "Serving Size", "Weight Per Slice (g)",
          "Calories (Cals)", "Protein (g)", "Carbs (g)", "Fibre (g)", "Sugars (g)", "Total Fat (g)", "Sat. Fat (g)",
          "Trans Fat (g)", "Cholesterol (mg)", "Sodium (mg)", "Potassium (% DV)", "Calcium (% DV)", "Iron (% DV)",
          "Last updated"]
VALUES = {
    "Calories (Cals)": "kcal", "Protein (g)": "protein_g", "Carbs (g)": "carbs_g", "Fibre (g)": "fiber_g",
    "Sugars (g)": "sugars_g", "Total Fat (g)": "fat_g", "Sat. Fat (g)": "sat_fat_g", "Trans Fat (g)": "trans_fat_g",
    "Cholesterol (mg)": "cholesterol_mg", "Sodium (mg)": "sodium_mg", "Calcium (% DV)": "calcium_dv",
    "Iron (% DV)": "iron_dv",
}

# Each size's name and its slices, by the table's sub-category.
SLICES = {"Small": ("Small", 6), "Medium": ("Medium", 8), "Large": ("Large", 10), "XLarg": ("X-Large", 12),
          "XXLa": ("XXL", 8)}

# The CSV's category for the table's (category, sub-category).
CATEGORIES = {
    ("Pizza", "Walkin"): "Walk-In Slices",
    ("Pizza", "Square"): "Square Slices",
    ("Pizza", "Alternatives"): "Alternative Crusts",
    ("Apps and Sides", "Tater Tots"): "Loaded Tots",
    ("Apps and Sides", "Sides"): "Sides",
    ("Apps and Sides", "Poutine"): "Poutine",
    ("Bread", ""): "Bread",
    ("Chicken", ""): "Chicken",
    ("Chicken", "Sandwiches"): "Sandwiches",
    ("Plant", "Sandwiches"): "Sandwiches",
    ("Plant", "Bites"): "Chicken",
    ("Panzerottis", ""): "Panzerottis",
    ("Calzone", ""): "Calzones",
    ("Desserts", ""): "Desserts",
    ("Dips", "Wing Sauces"): "Wing Sauces",
    ("Dips", ""): "Dips & Sauces",
    ("Donair", ""): "Donair",
    ("Drinks", ""): "Drinks",
    **{("Pizza", size): f"{name} Pizza" for size, (name, _) in SLICES.items()},
    **{("Stuffed", size): "Stuffed Crust Pizza" for size in SLICES},
    **{("Donair", size): "Donair" for size in SLICES},
}

# Categories whose serving is in grams, and the unit of the others' count.
IN_GRAMS = {"Loaded Tots", "Panzerottis", "Calzones"}
CHIPS = {"Lay's Classic", "Doritos Nachos Cheese", "Ruffles"}
COUNTED = {"Bread": "pieces", "Chicken": "pieces", "Sides": "pieces", "Desserts": "pieces",
           "Wing Sauces": "oz", "Dips & Sauces": "oz"}

# What the serving's words add to a name; "" when the name is the serving.
SERVINGS = {
    "": "",
    "Per Poutine": "",
    "Per sandwich": "",
    "Per 1/2 poutine": "1/2 poutine",
    "1/4": "1/4 order",
    "1/2, 1/3": "1/2 or 1/3 order",
    "1/2, 1/4": "1/2 or 1/4 order",
}
# The tots' servings are in the "Weight Per Slice" column. This copy reads their
# text as a number; the poutine page's has "Full Serving", "2 Servings per" and
# "3 Servings per".
TOTS = {"0": "whole order", "2": "1 of 2 servings", "3": "1 of 3 servings"}
TWO_SIZES = 'The site gives the serving as "{}", which looks like that share of the smaller and of the larger order.'

# Names that don't say what the item is, or are misspelled, by the table's name.
NAMES = {
    "Cauli Pesto": "Cauli Pesto Pizza",
    "Chicken Bruschetta": "Chicken Bruschetta Pizza",
    "Plain tots with dip cup": "Plain Tater Tots with Dip Cup",
    "Portion for snack box": "Tater Tots, Snack Box Portion",
    "Vitamine Water XXX 591mL": "Vitamin Water XXX 591mL",
}
# The donair menu's own poutine has other values than the poutine menu's.
DONAIR_POUTINE = "Donair Poutine"

COMBO_NOTE = "Includes a drink with the values of a 355 mL Coca-Cola."
POPCORN_NOTE = 'The site gives the serving as "0.5" without a unit, which looks like half an order.'

# Values whose decimal point this copy drops, by (item, the table's column):
# (what it has, what the poutine page's copy has).
CORRECTIONS = {
    ("Large Poutine (1/2 poutine)", "Cholesterol (mg)"): ("275", "27.5"),
    ("Large Popcorn Chicken Poutine (1/2 poutine)", "Cholesterol (mg)"): ("325", "32.5"),
}

# Items the table has wrong: (columns left empty, note).
LARGE_STUFFED = ([column for column in VALUES.values() if column != "kcal"],
                 "The site gives about ten times the carbs and sodium of the other sizes, "
                 "so only the calories are kept.")
CHEESE_STUFFED = (["protein_g"], "The site gives more protein than the calories allow, so it's left out.")
DILL_STUFFED = (["protein_g", "sat_fat_g", "trans_fat_g"],
                "The site gives more protein than the calories allow, and as much saturated and trans fat as fat "
                "or more, so they're left out.")
SMOKEY_TOTS = (["trans_fat_g"],
               "The site gives 16 g of trans fat for the whole order, against 1 g or less for the other tots, "
               "so it's left out.")
SOURCE_ERRORS = {
    "Large Classic Stuffed Crust Pizza (1 slice of 10)": LARGE_STUFFED,
    "Large Dill Pickle Cheese Stuffed Crust Pizza (1 slice of 10)": LARGE_STUFFED,
    "Large Spicy Habanero Cheese Stuffed Crust Pizza (1 slice of 10)": LARGE_STUFFED,
    "Medium Dill Pickle Cheese Stuffed Crust Pizza (1 slice of 8)": DILL_STUFFED,
    "X-Large Dill Pickle Cheese Stuffed Crust Pizza (1 slice of 12)": DILL_STUFFED,
    "XXL Dill Pickle Cheese Stuffed Crust Pizza (1 slice of 8)": DILL_STUFFED,
    "X-Large Spicy Habanero Cheese Stuffed Crust Pizza (1 slice of 12)": CHEESE_STUFFED,
    "XXL Spicy Habanero Cheese Stuffed Crust Pizza (1 slice of 8)": CHEESE_STUFFED,
    "Smokey BBQ Bacon and Cheese Tots (whole order)": SMOKEY_TOTS,
    "Smokey BBQ Bacon and Cheese Tots (1 of 2 servings)": SMOKEY_TOTS,
    "Smokey BBQ Bacon and Cheese Tots (1 of 3 servings)": SMOKEY_TOTS,
}


class Table(HTMLParser):
    """Collects the text of the nutrition table's cells, by row."""

    def __init__(self):
        super().__init__()
        self.rows, self.inside, self.cell = [], False, None

    def handle_starttag(self, tag, attributes):
        if tag == "table":
            self.inside = dict(attributes).get("id") == "table_1"
        elif self.inside and tag == "tr":
            self.rows.append([])
        elif self.inside and tag in ("td", "th"):
            self.cell = ""

    def handle_data(self, data):
        if self.cell is not None:
            self.cell += data

    def handle_endtag(self, tag):
        if tag == "table":
            self.inside = False
        elif tag in ("td", "th") and self.cell is not None:
            self.rows[-1].append(" ".join(self.cell.replace("’", "'").split()))
            self.cell = None


def describe(row):
    """The row's CSV category, item name, serving in grams (or None) and note."""
    place = (row["Category"], row["SubCategory"])
    if place not in CATEGORIES:
        raise SystemExit(f"error: unknown category {place}")
    category = CATEGORIES[place]
    name = NAMES.get(row["Product Name"], row["Product Name"])
    amount, serving = row["Serving Size (g)"], row["Serving Size"]

    if serving.lower() == "per slice":
        if amount:
            raise SystemExit(f"error: {name}: a slice with the serving {amount!r}")
        if row["SubCategory"] not in SLICES:
            kind = {"Walk-In Slices": ", Walk-In Slice", "Square Slices": ", Square Slice"}.get(category, " (1 slice)")
            return category, name + kind, None, ""
        size, slices = SLICES[row["SubCategory"]]
        if not name.startswith(size):
            name = f"{name}, {size}"
        return category, f"{name} (1 slice of {slices})", None, ""

    if serving not in SERVINGS:
        raise SystemExit(f"error: {name}: unknown serving {serving!r}")
    note = TWO_SIZES.format(serving) if "," in serving else ""
    grams, label = None, SERVINGS[serving]
    if amount:
        if category in IN_GRAMS or name in CHIPS:
            grams = exact_number(amount)
        elif name == "Popcorn Chicken" and amount == "0.5":
            label, note = "1/2 order", POPCORN_NOTE
        elif category in COUNTED:
            label = f"{exact_number(amount)} {COUNTED[category]}"
        else:
            raise SystemExit(f"error: {name}: unknown serving {amount!r}")
    if (category == "Loaded Tots") != bool(row["Weight Per Slice (g)"]):
        raise SystemExit(f"error: {name}: unknown weight per slice {row['Weight Per Slice (g)']!r}")
    if category == "Loaded Tots" and name != NAMES["Portion for snack box"]:
        label = TOTS[row["Weight Per Slice (g)"]]
    if category == "Donair":
        if name == DONAIR_POUTINE:
            label = "donair menu"
        if name.endswith(" Combo"):
            note = COMBO_NOTE
    if category == "Drinks":
        name, found = re.subn(r"(\d) ?ml$", r"\1 mL", name, flags=re.IGNORECASE)
        if not found:
            raise SystemExit(f"error: {name}: a drink without a volume")
    return category, f"{name} ({label})" if label else name, grams, note


def extract(rows):
    if not rows or rows[0] != HEADER or rows[-1] != HEADER:
        raise SystemExit("error: the table's columns have changed")
    items, left_out, corrected = [], [], set()
    for cells in rows[1:-1]:
        if len(cells) != len(HEADER):
            raise SystemExit(f"error: a row has {len(cells)} cells: {cells}")
        row = dict(zip(HEADER, cells))
        if not row["Calories (Cals)"]:
            if any(row[column] for column in VALUES):
                raise SystemExit(f"error: {row['Product Name']} has values but no calories")
            why = "discontinued" if row["Serving Size"] == "Discontinued" else "it has no values"
            left_out.append(f"{' '.join(filter(None, cells[:3]))}: {why}")
            continue
        category, item, grams, note = describe(row)
        for (corrected_item, label), (wrong, right) in CORRECTIONS.items():
            if corrected_item == item:
                if row[label] != wrong:
                    raise SystemExit(f"error: {item}: {label} is {row[label]!r}, not {wrong!r}; check CORRECTIONS")
                row[label] = right
                corrected.add((corrected_item, label))
        values = {column: exact_number(row[label].removesuffix("%"))
                  for label, column in VALUES.items() if row[label]}
        if grams:
            values["serving_g"] = grams
        # check_values needs every macro; the drinks don't give them all.
        complete = {"sat_fat_g": 0, "trans_fat_g": 0, "fiber_g": 0, **values}
        error = check_values(item, complete, SOURCE_ERRORS)
        values = {column: value for column, value in values.items() if column in complete}
        items.append(dict(category=category, item=item, note=" ".join(filter(None, [error, note])), **values))
    if corrected != set(CORRECTIONS):
        raise SystemExit(f"error: CORRECTIONS lists items the page doesn't have: {set(CORRECTIONS) - corrected}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    table = Table()
    with open(argv[1], encoding="utf-8") as handle:
        table.feed(handle.read())
    print(f"Read {len(table.rows) - 2} products.")
    items, left_out = extract(table.rows)
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
