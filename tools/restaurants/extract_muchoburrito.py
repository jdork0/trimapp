#!/usr/bin/env python3
"""Extracts data/muchoburrito.csv from sources/muchoburrito.csv, the published
Google Sheet that the calculator on https://muchoburrito.com/nutrition/ loads
(its address is in the page's fetchCSVData function), saved as served.

Usage:
    python3 tools/restaurants/extract_muchoburrito.py \
        tools/restaurants/sources/muchoburrito.csv tools/restaurants/data/muchoburrito.csv

Most rows are one ingredient in one size of a burrito, bowl, salad, taco or
quesadilla, so the name says which: "Grilled Chicken, Small Burrito".

The "Salt" column is in grams and is read as sodium: its values fit sodium
(0.62 for a 12 inch tortilla), and the kids' tortilla has 190, which is a
label's milligrams of sodium. The site gives no trans fat or cholesterol.

Some cells say "undefined". Such a value is taken from another row of the same
ingredient and weight whose other values are all the same, with a note, or
else left empty.

The script stops on a section or allergen code it doesn't know, and on the
problems common.check_values and common.finish look for.
"""

import csv
import re
import sys

from common import check_values, exact_number, finish

HEADER = ["Category", "Serving Size", "Item Type", "Item Name", "Weight", "Calories", "Fat", "Saturated Fat",
          "Protein", "Carbs", "Sugar", "Fibre", "Salt", "Category Image"]
VALUES = {"Weight": "serving_g", "Calories": "kcal", "Fat": "fat_g", "Saturated Fat": "sat_fat_g",
          "Protein": "protein_g", "Carbs": "carbs_g", "Sugar": "sugars_g", "Fibre": "fiber_g", "Salt": "sodium_mg"}

# The CSV's category for the sheet's (category, serving size), and what it
# adds to an item's name.
SECTIONS = {
    **{("honeychillipepper", size): ("Honey Chilli Pepper", size)
       for size in ("Small Burrito", "Regular Burrito", "MUCHO Burrito", "Bowl")},
    ("burritos", "small"): ("Small Burrito", "Small Burrito"),
    ("burritos", "regular"): ("Regular Burrito", "Regular Burrito"),
    ("burritos", "MUCHO"): ("MUCHO Burrito", "MUCHO Burrito"),
    ("burritos", "kids"): ("Kids Burrito", "Kids Burrito"),
    ("bowls", "Bowl"): ("Bowl", "Bowl"),
    ("bowls", "Salad"): ("Salad", "Salad"),
    ("tacos", ""): ("Tacos", "Taco"),
    ("quesadillas", "Veggie"): ("Veggie Quesadilla", "Veggie Quesadilla"),
    ("quesadillas", "Meat"): ("Meat Quesadilla", "Meat Quesadilla"),
    ("quesadillas", "kids Quesadilla"): ("Kids Quesadilla", "Kids Quesadilla"),
    **{("sides", size): ("Sides", size) for size in ("Regular", "MUCHO", "Family Size")},
    ("dessert", ""): ("Desserts", ""),
}

# The page's allergen legend. G (gluten-friendly) and V (vegan) aren't allergens.
ALLERGENS = {"N": "May Contain Nuts", "NT": "Nut", "SES": "Sesame", "M": "Milk", "E": "Egg", "F": "Fish", "S": "Soy",
             "W": "Wheat", "SU": "Sulphite", "MSG": "Monosodium Glutamate", "C": "Corn", "MTD": "Mustard",
             "G": None, "V": None}
CODES = re.compile(rf"\s*\(((?:{'|'.join(ALLERGENS)})(?: (?:{'|'.join(ALLERGENS)}))*)\)")

# Names that are misspelled, or don't say what the item is.
NAMES = {
    "Romain Lettuce": "Romaine Lettuce",
    "Jalapenos": "Jalapeños",
    "Kids Quesadilla": "Kids' Tortilla",
    "Veggies": "Veggies as the Protein",
}

# Values corrected, by (item, the sheet's column): (what it has, what's meant, note).
SALT_IN_MG = ("190", "0.19", "")
HOT_SALSA = ("65", "35", "The site gives 65 calories, but 35 for the same portion in a burrito, "
                         "which is what the other values add up to.")
CORRECTIONS = {
    ("Kids' Tortilla, Kids Burrito", "Salt"): SALT_IN_MG,
    ("Kids' Tortilla, Kids Quesadilla", "Salt"): SALT_IN_MG,
    ("Hot Salsa, Bowl", "Calories"): HOT_SALSA,
    ("Hot Salsa, Salad", "Calories"): HOT_SALSA,
}

BURRITOS = ["Small Burrito", "Regular Burrito", "MUCHO Burrito", "Kids Burrito"]
FILLED = BURRITOS + ["Bowl", "Salad", "Taco"]


def each(name, places, columns, note):
    return {f"{name}, {place}": (columns, note) for place in places}


# Items the sheet has wrong: (columns left empty, note).
SOURCE_ERRORS = {
    **each("Roasted Chickpeas", FILLED, ["carbs_g", "sugars_g", "fiber_g"],
           "The site gives more sugar and fibre than carbs, so all three are left out."),
    **each("Spicy Rancho", FILLED, ["fat_g", "sat_fat_g", "protein_g", "carbs_g", "sugars_g", "fiber_g", "sodium_mg"],
           "The site's other values contradict the calories, so only the calories are kept."),
    **each("Pickled Onions", ["Regular Burrito", "Bowl", "Salad"], ["sugars_g", "fiber_g"],
           "The site seems to swap the sugar and fibre, so they're left out."),
    **each("Sour Cream", ["MUCHO Burrito"], ["sodium_mg"],
           "The site gives ten times the sodium of the other sizes, so it's left out."),
    **each("Guacamole", ["Taco"], ["sodium_mg"],
           "The site gives far more sodium than for a larger portion, so it's left out."),
    **each("Amarillo Sauce", ["Kids Burrito"], ["sat_fat_g"],
           "The site gives a tenth of the saturated fat of the same portion in a taco, so it's left out."),
    **each("Veggies as the Protein", ["Kids Burrito"], ["sodium_mg"],
           "The site gives a tenth of the sodium of the same portion in a small burrito, so it's left out."),
    **each("Fajita Veggies", ["Kids Quesadilla"], ["sodium_mg"],
           "The site gives far less sodium than for other portions, so it's left out."),
    **each("Mango Salsa", ["Regular Burrito", "Bowl", "Salad"], [],
           "The site gives the values of a 30 g portion for 40 g."),
    **each("Crispy Chicken Tenders", ["Small Burrito", "Regular Burrito", "Bowl", "Salad"], [],
           "The site gives the same values as for grilled chicken, which may be a mistake."),
    **each("Crispy Chicken Tenders", ["MUCHO Burrito"], [],
           "The site gives the values of a small burrito's steak, which may be a mistake."),
    **each("Plant-Based Cheese", ["Taco"], [], "The site lists milk for this only in tacos."),
    **each("Loaded Nachos (Veggies)", ["MUCHO", "Family Size"], [],
           "The site gives a smaller weight than for the regular size, which may be a mistake."),
    **each("Loaded Nachos (Protein)", ["Regular", "MUCHO", "Family Size"], [],
           "The site gives the same values for every size, which may be a mistake."),
    **{name: (["protein_g"], "The site gives more protein than the weight and calories allow, so it's left out.")
       for name in ("Churro Fries", "Churro Fries With Sauce")},
}


def describe(row):
    """The row's CSV category, ingredient, item name and allergens."""
    place = (row["Category"], row["Serving Size"])
    if place not in SECTIONS:
        raise SystemExit(f"error: unknown section {place}")
    category, where = SECTIONS[place]
    codes = {code for group in CODES.findall(row["Item Name"]) for code in group.split()}
    name = " ".join(CODES.sub("", row["Item Name"]).split())
    if re.search(r"\([A-Z ]+\)", name):
        raise SystemExit(f"error: unknown allergen code in {name!r}")
    if name == "Romaine Lettuce" and row["Item Type"] == "base":
        name = "Romaine Lettuce Base"  # lettuce is also a topping
    name = re.sub(r" (\d) ?oz$", r", \1 oz", NAMES.get(name, name))
    allergens = ", ".join(text for code, text in ALLERGENS.items() if text and code in codes)
    return category, name, f"{name}, {where}" if where else name, allergens


def read_items(rows):
    items, corrected = [], set()
    for row in rows:
        if not row["Item Name"]:
            if any(row[label] for label in VALUES):
                raise SystemExit(f"error: values without a name: {row}")
            continue
        category, ingredient, item, allergens = describe(row)
        notes = []
        for label in VALUES:
            if (item, label) in CORRECTIONS:
                wrong, right, note = CORRECTIONS[item, label]
                if row[label] != wrong:
                    raise SystemExit(f"error: {item}: {label} is {row[label]!r}, not {wrong!r}; check CORRECTIONS")
                row[label] = right
                notes.append(note)
                corrected.add((item, label))
        values = {column: exact_number(row[label]) for label, column in VALUES.items() if row[label] != "undefined"}
        sodium = round(values["sodium_mg"] * 1000, 1)
        if sodium > 10000:
            raise SystemExit(f"error: {item}: {sodium} mg of sodium")
        values["sodium_mg"] = int(sodium) if sodium == int(sodium) else sodium
        items.append((category, ingredient, item, allergens, notes, values))
    if corrected != set(CORRECTIONS):
        raise SystemExit(f"error: CORRECTIONS lists items the sheet doesn't have: {set(CORRECTIONS) - corrected}")
    return items


def fill_missing(items):
    """Fills "undefined" values from the same portion elsewhere, and returns
    what stays empty."""
    names = {"carbs_g": "carbs", "fat_g": "fat", "sat_fat_g": "saturated fat"}
    complete = [(ingredient, item, values) for _, ingredient, item, _, _, values in items
                if len(values) == len(VALUES)]
    empty = []
    for _, ingredient, item, _, notes, values in items:
        missing = [column for column in VALUES.values() if column not in values]
        if not missing:
            continue
        label = " and ".join(names[column] for column in missing)
        matches = [(other_item, other) for other_ingredient, other_item, other in complete
                   if other_ingredient == ingredient and all(other[column] == values[column] for column in values)]
        found = {tuple(other[column] for column in missing) for _, other in matches}
        if len(found) == 1:
            values.update(zip(missing, found.pop()))
            if not set(missing) & set(SOURCE_ERRORS.get(item, ([], ""))[0]):
                notes.append(f"The site leaves out the {label} here; "
                             f"it's from the same portion under {matches[0][0]}.")
        else:
            notes.append(f"The site doesn't give the {label}.")
            empty.append(f"{item}: {label}")
    return empty


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    with open(argv[1], newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames != HEADER:
            raise SystemExit("error: the sheet's columns have changed")
        rows = [{key: value.strip() for key, value in row.items()} for row in reader]
    items = read_items(rows)
    empty = fill_missing(items)
    results = []
    for category, _, item, allergens, notes, values in items:
        # check_values needs every macro.
        complete = {"fat_g": 0, "sat_fat_g": 0, "carbs_g": values["fiber_g"] + values["sugars_g"], **values,
                    "trans_fat_g": 0}
        error = check_values(item, complete, SOURCE_ERRORS)
        values = {column: value for column, value in values.items() if column in complete}
        results.append(dict(category=category, item=item, allergens=allergens,
                            note=" ".join(filter(None, [error, *notes])), **values))
    finish(results, [], SOURCE_ERRORS, argv[2])
    for text in empty:
        print("Not given:", text)


if __name__ == "__main__":
    main(sys.argv)
