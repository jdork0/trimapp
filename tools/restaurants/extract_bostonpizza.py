#!/usr/bin/env python3
"""Extracts data/bostonpizza.csv from sources/bostonpizza.html, the
nutrition page of bostonpizza.com as the site sends it (every value is in
the page itself; its menu only hides and shows sections).

Usage:
    python3 tools/restaurants/extract_bostonpizza.py \
        tools/restaurants/sources/bostonpizza.html tools/restaurants/data/bostonpizza.csv

The page has sections, items (h3) and, for each size or version of an item,
a label (h4, often empty) with a list of 14 values. LABELS says how each
label goes in the name. "Indy" is the individual 8" pizza: the kids' menu
prints the same values under 'Hungry Kids' Pizza (8")'. Other pizza sizes
are per slice, and the page doesn't say how many slices a pizza has.

Several items have versions the page leaves unlabelled. VERSIONS names them,
by their calories when nothing on the page tells them apart.

The script stops on a label or section it doesn't know, on an item without
exactly the values and units below, on a VERSIONS or LEFT_OUT entry the page
doesn't have, and on the problems common.check_values and common.finish look
for. Vitamins A and C have no column.
"""

import re
import sys
from html.parser import HTMLParser

from common import check_values, exact_number, finish

# Each value's label, its CSV column (None: no column) and its unit, in the
# page's order.
VALUES = [("Calories", "kcal", "kcal"), ("Protein", "protein_g", "g"), ("Carbohydrates", "carbs_g", "g"),
          ("Dietary Fiber", "fiber_g", "g"), ("Total Sugars", "sugars_g", "g"), ("Fat", "fat_g", "g"),
          ("Saturated Fat", "sat_fat_g", "g"), ("Trans Fatty Acid", "trans_fat_g", "g"),
          ("Cholesterol", "cholesterol_mg", "mg"), ("Vitamin A - RE", None, "%"), ("Vitamin C", None, "%"),
          ("Calcium", "calcium_dv", "%"), ("Iron", "iron_dv", "%"), ("Sodium", "sodium_mg", "mg")]

SECTIONS = ["Apps and Shareables", "Mains", "Bowls and Salads", "Sandwiches & Burgers", "Desserts", "Sides",
            "GlutenWise®", "Kids", "Pasta", "Pizza"]

# What each label adds to the name.
LABELS = {
    "": "",
    "Indy": ' (8" Indy)',
    "Small (per slice)": ", small (1 slice)",
    "Medium (per slice)": ", medium (1 slice)",
    "Large (per slice)": ", large (1 slice)",
    "Per slice": "",  # "Garlic Toast (1 slice)"
    "Medium": " (medium)",
    "Starter size": " (starter size)",
    "Entrée size": " (entrée size)",
    "Double order": " (double order)",
    "half-portion": " (half portion)",
    "Half portion": " (half portion)",
    "Full size": " (full size)",
    "Full": " (full portion)",
    "Full rack": " (full rack)",
    "Half rack": " (half rack)",
    "Original": " (original)",
    "Crispy chicken": " (crispy chicken)",
    "Grilled chicken": " (grilled chicken)",
    "Grilled chicken (GlutenWise)": " (grilled chicken)",
    "With ice cream": " (with ice cream)",
    "Without ice cream": " (without ice cream)",
    "Pepperoni Pizza, with bolognese sauce": " (pepperoni pizza, with bolognese sauce)",
    "Québécoise Pizza, with no sauce": " (Québécoise pizza, with no sauce)",
    "Pepperoni Pizza, with no sauce": " (pepperoni pizza, with no sauce)",
}

KIDS_PIZZA = 'Hungry Kids\' Pizza (8")'
CAULIFLOWER = {'Create Your Own 8" Cauliflower Crust Pizza', KIDS_PIZZA}

# Names the page misspells, or that only make sense in their section.
RENAMED = {
    ("Pasta", "Mac & Cheese5"): "Mac & Cheese",
    ("Mains", "NY Striploin steak"): "NY Striploin Steak",
    ("Sandwiches & Burgers", "Kick'n Memphis Chicken"): "Kick'n Memphis Chicken Sandwich",
    ("Sides", "Sante Fe Ranch Dip"): "Santa Fe Ranch Dip",
    ("Sides", "Add Bacon"): "Bacon (add-on)",
    ("Sides", "Caesar Salad"): "Caesar Salad (side)",
    ("Sides", "Garden Salad"): "Garden Salad (side)",
    ("Sides", "Substitute Cactus Cuts Potatoes"): "Cactus Cut Potatoes (substitute side)",
}

TACOS = ("The page lists four versions of the tacos without saying which protein each one has; "
         "this is the one with {} Calories.")
QUESADILLAS = ("The page lists two versions without saying which is which; the menu offers grilled chicken "
               "or barbacoa beef.")
OTHER_WINGS = ("The page doesn't name this version, but it isn't the oven-roasted wings. The menu also offers "
               "fried and all meat bites wings.")
COMBO = "The page prints the same values as for the wings alone, so the side doesn't seem to be included."
HONEY_DILL = "The page lists this version and another one, besides grilled chicken, without saying what differs."
BROWNIE = ("The page gives no portion. It prints one version with twice these values; the menu describes "
           "that dessert as two brownies.")
NO_PORTION = "The page doesn't say the portion. The values are close to those of one slice of its large pizzas."

# Versions whose label doesn't tell them apart: (item, label, calories) →
# (name, note).
VERSIONS = {
    ("Wings", "Starter size", 780): ("Oven-Roasted Wings (starter size)", ""),
    ("Wings", "Double order", 1560): ("Oven-Roasted Wings (double order)", ""),
    ("Wings", "Starter size", 830): ("Wings (starter size, 830 kcal version)", OTHER_WINGS),
    ("Wings", "Double order", 1650): ("Wings (double order, 1650 kcal version)", OTHER_WINGS),
    ("Wings Combo", "Starter size", 780): ("Oven-Roasted Wings Combo (starter size)", COMBO),
    ("Wings Combo", "Double order", 1560): ("Oven-Roasted Wings Combo (double order)", COMBO),
    ("Wings Combo", "Starter size", 830): ("Wings Combo (starter size, 830 kcal version)", f"{OTHER_WINGS} {COMBO}"),
    ("Wings Combo", "Double order", 1650): ("Wings Combo (double order, 1650 kcal version)", f"{OTHER_WINGS} {COMBO}"),
    ("Bandera Pizza Bread", "", 950): ("Bandera Pizza Bread",
                                       "The page doesn't say the size; it lists a medium separately."),
    ("Quesadillas", "", 820): ("Quesadillas (820 kcal version)", QUESADILLAS),
    ("Quesadillas", "", 790): ("Quesadillas (790 kcal version)", QUESADILLAS),
    ("Tacos", "", 870): ("Tacos (870 kcal version)", TACOS.format(870)),
    ("Tacos", "", 760): ("Tacos (760 kcal version)", TACOS.format(760)),
    ("Tacos", "", 740): ("Tacos (740 kcal version)", TACOS.format(740)),
    ("Tacos", "", 890): ("Tacos (890 kcal version)", TACOS.format(890)),
    ("Honey Dill Fried Chicken Sandwich", "", 760): ("Honey Dill Fried Chicken Sandwich (760 kcal version)",
                                                     HONEY_DILL),
    ("Honey Dill Fried Chicken Sandwich", "", 860): ("Honey Dill Fried Chicken Sandwich (860 kcal version)",
                                                     HONEY_DILL),
    ("Honey Dill Fried Chicken Sandwich", "Grilled chicken", 630): (
        "Honey Dill Chicken Sandwich (grilled chicken)", ""),
    ("Chocolate Brownie Addiction", "With ice cream", 500): (
        "Chocolate Brownie Addiction (500 kcal portion, with ice cream)", BROWNIE),
    ("Chocolate Brownie Addiction", "Without ice cream", 390): (
        "Chocolate Brownie Addiction (390 kcal portion, without ice cream)", BROWNIE),
    ("GlutenWise® Chocolate Brownie Addiction", "With ice cream", 550): (
        "GlutenWise Chocolate Brownie Addiction (550 kcal portion, with ice cream)", BROWNIE),
    ("GlutenWise® Chocolate Brownie Addiction", "Without ice cream", 440): (
        "GlutenWise Chocolate Brownie Addiction (440 kcal portion, without ice cream)", BROWNIE),
    ("Guacamole", "", 160): ("Guacamole (160 kcal portion)", "The page lists two portions without their sizes."),
    ("Guacamole", "", 80): ("Guacamole (80 kcal portion)", "The page lists two portions without their sizes."),
    # The other three rows are the Alfredo, marinara and Bolognese sauces,
    # with the values the sides have.
    ("Create Your Own Glutenwise Pasta", "", 540): (
        "Create Your Own GlutenWise Pasta (without sauce)",
        "The page doesn't label this row; the ones after it have the values of its Alfredo, marinara and Bolognese sauces."),
    ("Create Your Own Glutenwise Pasta", "", 270): ("Creamy Alfredo Sauce", ""),
    ("Sweet & Savoury Italian Pizza", "", 280): (
        "Sweet & Savoury Italian Pizza, large (1 slice)",
        "The page doesn't label this size; it's the only one missing from the others (Indy, small and medium)."),
    ("Buffalo Chicken Pizza", "", 350): ("Buffalo Chicken Pizza (350 kcal portion)", NO_PORTION),
    ("Halftime Squarefooter™", "", 320): ("Halftime Squarefooter Pizza (320 kcal portion)", NO_PORTION),
    ("Loaded Pepperoni & Bacon Pizza", "", 370): ("Loaded Pepperoni & Bacon Pizza (370 kcal portion)", NO_PORTION),
    ("Loaded Pepperoni & Bacon Pizza", "", 1010): (
        "Loaded Pepperoni & Bacon Pizza (1010 kcal portion)",
        'The page doesn\'t say the portion. The values are close to those of its whole 8" (Indy) pizzas.'),
    (KIDS_PIZZA, "Indy", 1020): (
        "Hungry Kids' Pizza (8\", 1020 kcal version)",
        'The page doesn\'t name this pizza. The other kids\' pizzas have the values of the 8" Indy pizzas.'),
}
VEGETARIAN_NOTE = "The page prints two sets of values for this pizza: 690 Calories in two sections, 730 in another."

# Marinara and Bolognese have the same calories, so they are told apart by fat.
PASTA_SAUCES = {9: "Marinara Sauce", 7: "Bolognese Sauce"}

LEFT_OUT = {
    ("Sides", "Half Marinara - Half Bolognese Sauce"):
        "its values are those of another sauce, half Alfredo and half marinara (the site's French page prints "
        "them for its rosé sauce)",
}

SUGARS_NOTE = "The page prints {} g of fibre and sugars together but {} g of carbs; at least one is wrong."
SODIUM_NOTE = ("The page prints this sodium, about four times that of its similar pizzas, for every size; "
               "it may be a mistake.")
SOURCE_ERRORS = {
    "Caesar Dressing": ([], SUGARS_NOTE.format(10, 6)),
    "GlutenWise Chicken Caesar Salad (entrée size)": ([], SUGARS_NOTE.format(14, 11)),
    "Garden Salad (side)": ([], "The page prints exactly the values of the side Caesar salad; they may be copied from it."),
    'Carbonara Pizza (8" Indy)': ([], SODIUM_NOTE),
    "Carbonara Pizza, small (1 slice)": ([], SODIUM_NOTE),
    "Carbonara Pizza, medium (1 slice)": ([], SODIUM_NOTE),
    "Carbonara Pizza, large (1 slice)": ([], SODIUM_NOTE),
}


class Page(HTMLParser):
    """Collects the page's versions: section, name, label and the texts of
    its list, and the sections' names by their key."""

    def __init__(self):
        super().__init__()
        self.names, self.items, self.section, self.name = {}, [], None, None
        self.key, self.reading, self.text, self.in_list = None, None, "", False

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        classes = (attributes.get("class") or "").split()
        if tag == "span" and "data-recipekey" in attributes:
            self.key = attributes["data-recipekey"]
            self.start("key")
        elif "individual-accordion" in classes:
            self.section = attributes["data-id"]
        elif "nutrition-recipe-accordian--card-header" in classes:
            self.start("name")
        elif tag == "h4" and "text-bp-blue" in classes:
            self.start("label")
        elif tag == "ul" and "recipe-description--lists" in classes:
            self.in_list = True
        elif tag == "p" and self.in_list:
            self.start("value")

    def handle_data(self, data):
        self.text += data

    def handle_endtag(self, tag):
        text = " ".join(self.text.split())
        if self.reading == "key" and tag == "span":
            self.names[self.key] = text
        elif self.reading == "name" and tag == "h3":
            self.name = text
        elif self.reading == "label" and tag == "h4":
            self.items.append(dict(section=self.section, name=self.name, label=text, texts=[]))
        elif self.reading == "value" and tag == "p":
            self.items[-1]["texts"].append(text)
        elif tag == "ul":
            self.in_list = False
            return
        else:
            return
        self.reading = None

    def start(self, part):
        self.reading, self.text = part, ""


def read_values(entry):
    texts = entry["texts"]
    if texts[::2] != [label for label, _, _ in VALUES] or len(texts) != 2 * len(VALUES):
        raise SystemExit(f"error: {entry['name']} has the values {texts}")
    values = {}
    for text, (label, column, unit) in zip(texts[1::2], VALUES):
        if not text.endswith(unit) or not text[:-len(unit)][-1:].isdigit():
            raise SystemExit(f"error: {entry['name']}: expected {label} in {unit}, got {text!r}")
        amount = exact_number(text[:-len(unit)])
        if column:
            values[column] = amount
    return values


def plain(name):
    return re.sub("[™®]", "", name)


def item_name(section, name, label, values, indy, used):
    """The version's name and a note about it."""
    key = (name, label, values["kcal"])
    if key in VERSIONS:
        used.add(key)
        return VERSIONS[key]
    if name == "Create Your Own Glutenwise Pasta":
        return PASTA_SAUCES[values["fat_g"]], ""
    if name in CAULIFLOWER and label.lower().startswith("cauliflower crust"):
        if label == "Cauliflower crust 8''":
            return 'Create Your Own Pizza, 8" cauliflower crust', ""
        kind = re.fullmatch(r"Cauliflower Crust Pizza [-–] (.+)", label).group(1)
        if kind == "Vegetarian":
            return f'Vegetarian Pizza, 8" cauliflower crust ({values["kcal"]} kcal version)', VEGETARIAN_NOTE
        return f'{kind} Pizza, 8" cauliflower crust', ""
    if name == KIDS_PIZZA:
        matches = [pizza for pizza, pizza_values in indy.items() if pizza_values == values]
        if label != "Indy" or len(matches) != 1:
            raise SystemExit(f"error: {name}, {label!r}, {values} matches the pizzas {matches}")
        return matches[0], ""
    if label not in LABELS:
        raise SystemExit(f"error: no name for the label {label!r} of {name}")
    if (section, name) in RENAMED:
        name = RENAMED[section, name]
    elif name.startswith("Substitute "):
        name = f"{name[len('Substitute '):]} (substitute side)"
    elif name.endswith(" - Kids"):
        name = f"{name[:-len(' - Kids')]} (kids)"
    elif name.lower().endswith(" - starter size"):
        name = name[:-len(" - Starter size")]
    elif section == "Kids":
        name += " (kids)"
    elif section == "Pizza" and not name.endswith("Pizza"):
        name += " Pizza"
    return plain(name) + LABELS[label], ""


def extract(page):
    if list(page.names.values()) != SECTIONS:
        raise SystemExit(f"error: the page has the sections {list(page.names.values())}")
    printed = [(page.names[entry["section"]], entry["name"], entry["label"], read_values(entry))
               for entry in page.items]
    indy = {plain(name) + ("" if name.endswith("Pizza") else " Pizza") + LABELS[label]: values
            for section, name, label, values in printed if section == "Pizza" and label == "Indy"}
    items, left_out, used, regular = [], [], set(), {}
    for section, name, label, values in printed:
        if (section, name) in LEFT_OUT:
            used.add((section, name))
            left_out.append(f"{name}, under {section}: {LEFT_OUT[section, name]}")
            continue
        item, note = item_name(section, name, label, values, indy, used)
        # A GlutenWise item with the regular one's values is the same item.
        if section == "GlutenWise®" and "GlutenWise" not in item and "cauliflower" not in item:
            same = item.replace("&", "and").replace("Beet and", "Beet, and")
            if regular.get(same) == values:
                item = same
            elif regular.get(item) != values:
                item = f"GlutenWise {item}"
        else:
            regular[item] = dict(values)
        note = " ".join(filter(None, [note, check_values(item, values, SOURCE_ERRORS)]))
        # Whole pizzas are also under Kids and GlutenWise; keep them with the
        # other pizzas.
        category = "Pizza" if name in CAULIFLOWER else plain(section)
        items.append(dict(category=category, item=item, note=note, **values))
    missing = (set(VERSIONS) | set(LEFT_OUT)) - used
    if missing:
        raise SystemExit(f"error: VERSIONS or LEFT_OUT lists items the page doesn't have: {missing}")
    return items, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    page = Page()
    with open(argv[1], encoding="utf-8") as handle:
        page.feed(handle.read())
    print(f"Read {len(page.items)} versions of items.")
    items, left_out = extract(page)
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
