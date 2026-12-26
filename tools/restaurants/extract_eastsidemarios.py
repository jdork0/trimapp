#!/usr/bin/env python3
"""Extracts data/eastsidemarios.csv from sources/eastsidemarios.html, the
nutrition page of eastsidemarios.com as a browser saved it ("HTML only").

Usage:
    python3 tools/restaurants/extract_eastsidemarios.py \
        tools/restaurants/sources/eastsidemarios.html tools/restaurants/data/eastsidemarios.csv

The page has sections (h2), some with sub-sections (h3), and for each item a
heading, its allergens and a list of 14 values with their units. The same
name often appears in several places with different values: a pizza in two
sizes, a pasta for dinner, lunch or kids. LABELS adds the size or menu to the
name, from the heading the item is under. "Family" and "Group" dishes are
for the whole dish, as their weights show.

The script stops on an item without exactly the values and units below, a
sub-section it doesn't know, and on the problems common.check_values and
common.finish look for.
"""

import string
import sys
from html.parser import HTMLParser

from common import check_values, exact_number, finish

# Each value's label, its CSV column and its unit, in the page's order.
VALUES = [("Serving Size", "serving_g", "g"), ("Calories", "kcal", "Cals"), ("Cholesterol", "cholesterol_mg", "mg"),
          ("Fat", "fat_g", "g"), ("Trans Fat", "trans_fat_g", "g"), ("Saturated Fat", "sat_fat_g", "g"),
          ("Sodium", "sodium_mg", "mg"), ("Carbohydrates", "carbs_g", "g"), ("Fiber", "fiber_g", "g"),
          ("Sugars", "sugars_g", "g"), ("Protein", "protein_g", "g"), ("Calcium", "calcium_mg", "mg"),
          ("Potassium", "potassium_mg", "mg"), ("Iron", "iron_mg", "mg")]

# What to add to the names under each (section, sub-section); None when they
# already say what the item is.
LABELS = {
    ("STARTERS", None): None,
    ("SOUPS & SALADS", None): None,
    ("ENTRÉES", None): None,
    ("MARIO'S PARMIGIANAS", None): None,
    ("SIGNATURE PASTAS", None): None,
    ("BUILD YOUR OWN PASTA", "PASTA OPTIONS"): None,
    ("BUILD YOUR OWN PASTA", "SAUCE OPTIONS"): None,
    ("BUILD YOUR OWN PASTA", "TOPPINGS"): "pasta topping",
    ("PIZZA & CALZONES", '10" PIZZAS'): '10"',
    ("PIZZA & CALZONES", '14" PIZZAS'): '14"',
    ("PIZZA & CALZONES", "CALZONES"): None,
    ("BUILD YOUR OWN PIZZA", "CRUST, SAUCE AND CHEESE"): None,
    # Lunch and kids' pizzas share the 8" base, and their toppings' values.
    ("BUILD YOUR OWN PIZZA", "TOPPINGS (LUNCH)"): '8" pizza topping',
    ("BUILD YOUR OWN PIZZA", 'TOPPINGS (10")'): '10" pizza topping',
    ("BUILD YOUR OWN PIZZA", 'TOPPINGS (14")'): '14" pizza topping',
    ("SANDWICHES", None): None,
    ("LUNCH", "PASTAS"): "lunch",
    ("LUNCH", "HANDHELDS"): None,
    ("MINI MARIOS", None): "kids",
    ("MINI MARIOS", "PASTA OPTIONS (KIDS)"): "kids",
    ("MINI MARIOS", "SAUCE OPTIONS (KIDS)"): "kids",
    ("MINI MARIOS", "TOPPINGS (KIDS)"): "kids pasta topping",
    ("MINI MARIOS", "PIZZA TOPPINGS (KIDS)"): '8" pizza topping',
    ("SWEETS", None): None,
    ("ADD-ONS", None): None,
    ("DIPS", None): None,
    ("SIDES", None): "side",
    ("EAST COAST & QUÉBEC REGIONAL ITEMS", None): "East Coast & Québec",
    ("WEST COAST REGIONAL ITEMS", None): "West Coast",
    ("FAMILY & GROUP MEALS", None): None,
    ("BEVERAGES", "CHILLERS"): None,
    ("BEVERAGES", "MARIO'S FAVES"): None,
    ("BEVERAGES", "COCKTAILS"): None,
    ("BEVERAGES", "SANGRIA"): None,
    ("Buy One, Take One Home® FREE!", None): "Take One Home",
    ("CHEESE FEST", None): None,
}
ALCOHOL = {"COCKTAILS", "SANGRIA"}
ALCOHOL_NOTE = "Contains alcohol, whose calories aren't part of the fat, carbs or protein."

# Items the page prints wrong: (columns left empty, note). The sangrias'
# "protein" is close to the grams of alcohol in that much wine; every other
# drink has 1 g or less.
SANGRIA_NOTE = ("The page prints {} g of protein, which looks like the grams of alcohol instead; it's left empty. "
                + ALCOHOL_NOTE)
SOURCE_ERRORS = {
    "Raspberry Blush Sangria 2.5oz": (["protein_g"], SANGRIA_NOTE.format(6)),
    "Raspberry Blush Sangria Pitcher 7.5oz": (["protein_g"], SANGRIA_NOTE.format(17)),
    "Peach Rosé Frozen Sangria 3oz": (["protein_g"], SANGRIA_NOTE.format(8)),
}
# Items whose calories can't be trusted, by the page's own id, since their
# names repeat: why.
LEFT_OUT = {
    "DESSE-014": "it has exactly the weight and values of 1 piece",
    "BYOPZATOP10E-002": 'it prints 5 Calories for 28 g; the 8" topping has 30 for the same weight',
    "KBYOPZATOPE-002": 'it prints 5 Calories for 28 g; the 8" topping has 30 for the same weight',
    "KBYOPZATOPE-015": "it prints 15 Calories for 62 g; the others have 60 for the same weight",
}


class Page(HTMLParser):
    """Collects the page's items: id, section, sub-section, name, allergens
    and the (label, value) pairs of its list."""

    def __init__(self):
        super().__init__()
        self.items, self.section, self.subsection = [], None, None
        self.reading, self.text, self.label = None, "", None

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        classes = (attributes.get("class") or "").split()
        if tag == "h2" and "nutritional-heading" in classes:
            self.start("section")
        elif tag == "h3" and "nutrition-product-heading" in classes:
            self.start("name")
        elif tag == "h3" and "text-secondary" in classes:
            self.start("subsection")
        elif "nutrition-product-content" in classes:
            self.items[-1]["id"] = attributes["id"]
        elif tag == "small" and self.items and not self.items[-1]["allergens"] and not self.items[-1]["values"]:
            self.start("allergens")
        elif tag == "ul" and "nutrition-info" in classes:
            self.start("values")
        elif tag == "li" and self.reading == "values":
            self.text = ""
        elif tag == "span" and self.reading == "values":
            self.label, self.text = self.clean(), ""

    def handle_data(self, data):
        self.text += data

    def handle_endtag(self, tag):
        if self.reading == "section" and tag == "h2":
            self.section, self.subsection, self.reading = self.clean(), None, None
        elif self.reading == "subsection" and tag == "h3":
            self.subsection, self.reading = self.clean(), None
        elif self.reading == "name" and tag == "h3":
            self.items.append(dict(section=self.section, subsection=self.subsection, name=self.clean(),
                                   allergens="", values=[]))
            self.reading = None
        elif self.reading == "allergens" and tag == "small":
            self.items[-1]["allergens"], self.reading = self.clean(), None
        elif self.reading == "values" and tag == "span":
            self.items[-1]["values"].append((self.label, self.clean()))
        elif self.reading == "values" and tag == "ul":
            self.reading = None

    def start(self, part):
        self.reading, self.text = part, ""

    def clean(self):
        return " ".join(self.text.split())


def allergens(text):
    """"ALLERGENS: Contains Milk, Wheat." → "Milk, Wheat"."""
    if not text:
        return ""
    prefix = "ALLERGENS: Contains "
    if not (text.startswith(prefix) and text.endswith(".")):
        raise SystemExit(f"error: can't read the allergens {text!r}")
    return text[len(prefix):-1]


def extract(printed):
    items, left_out = [], []
    for entry in printed:
        place = (entry["section"], entry["subsection"])
        if place not in LABELS:
            raise SystemExit(f"error: no label for the section {place}")
        label = LABELS[place]
        item = f"{entry['name']} ({label})" if label else entry["name"]
        if entry["id"] in LEFT_OUT:
            left_out.append(f"{item}, under {entry['section']}: {LEFT_OUT[entry['id']]}")
            continue
        if [name for name, _ in entry["values"]] != [name for name, _, _ in VALUES]:
            raise SystemExit(f"error: {item} has the values {entry['values']}")
        values = {}
        for (_, text), (_, column, unit) in zip(entry["values"], VALUES):
            amount, _, printed_unit = text.partition(" ")
            if printed_unit != unit:
                raise SystemExit(f"error: {item}: expected {unit}, got {text!r}")
            values[column] = exact_number(amount)
        note = check_values(item, values, SOURCE_ERRORS)
        if not note and entry["subsection"] in ALCOHOL:
            note = ALCOHOL_NOTE
        items.append(dict(category=string.capwords(entry["section"]), item=item,
                          allergens=allergens(entry["allergens"]), note=note, **values))
    missing = sorted(set(LEFT_OUT) - {entry["id"] for entry in printed})
    if missing:
        raise SystemExit(f"error: LEFT_OUT lists ids the page doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    page = Page()
    with open(argv[1], encoding="utf-8") as handle:
        page.feed(handle.read())
    print(f"Read {len(page.items)} items.")
    items, left_out = extract(page.items)
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
