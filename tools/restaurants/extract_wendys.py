#!/usr/bin/env python3
"""Extracts data/wendys.csv from sources/wendys/, the data of Wendy's Canadian
menu (https://order.wendys.com/ca/en/national/menu), saved by fetch_wendys.py.

Usage:
    python3 tools/restaurants/extract_wendys.py \
        tools/restaurants/sources/wendys tools/restaurants/data/wendys.csv

menu.json lists the items and sizes, and nutrition.json has the values each
item's page displays. They are for the item as it's made by default: salads
include their dressing, which the page shows in a column of its own, and
nuggets and strips come without a sauce. A packet of each sauce and dressing is
its own row.

Combos and kids' meals aren't rows, because their calories depend on the side
and drink; the items in them are. The site gives no serving weights, and no
volumes for the drinks. It gives potassium only as a percent of the daily
value, which has no column. The menu's own nutrition values aren't used: they
have no carbohydrates, and give all cholesterol as 0.

The script stops if the menu isn't the Canadian one, if the two files disagree,
on a kind of value, size or name it doesn't know, and on the problems
common.check_values and common.finish look for.
"""

import json
import os
import sys

from common import check_values, exact_number, finish

SITE = "99000"  # Canada's national menu; 0 is the United States

VALUES = {
    "calories": "kcal", "totalFat": "fat_g", "saturated": "sat_fat_g", "transFattyAcids": "trans_fat_g",
    "cholesterol": "cholesterol_mg", "sodium": "sodium_mg", "carbohydrates": "carbs_g",
    "dietaryFiber": "fiber_g", "sugars": "sugars_g", "protein": "protein_g",
    "calcium": "calcium_dv", "iron": "iron_dv",
}
# The rest of an answer. calorieRange isn't always the item as it's made
# (it can leave out a component), and the page shows none of the others but
# potassium.
IGNORED = {"servingSize", "calorieRange", "caloriesFromFat", "vitaminA", "vitaminC", "vitaminD", "potassium",
           "disclaimers"}
# The allergens in the page's order.
ALLERGENS = {
    "hasCrustacean": "Crustaceans", "hasMilk": "Milk", "hasEgg": "Eggs", "hasFish": "Fish", "hasMustard": "Mustard",
    "hasPeanut": "Peanuts", "hasSesame": "Sesame", "hasShellfish": "Shellfish", "hasSoy": "Soy",
    "hasSulphites": "Sulphites", "hasTreenut": "Tree Nuts", "hasWheat": "Wheat",
}
# What the menu gives for each item that must agree with nutrition.json.
SHARED = set(VALUES) - {"carbohydrates", "cholesterol"}

SIZES = {"KIDS": "Kids'", "JUNIOR": "Jr.", "SMALL": "Small", "MEDIUM": "Medium", "LARGE": "Large"}

# The parts of the menu that list meals. An item that is also sold on its own
# is read there first. The few sold only in a combo get the category of similar
# items.
KIDS_MEALS = "Wendy's Kids' Meals"
COMBOS = {"Combos", "Breakfast Combos"}
COMBO_ONLY = {
    "3622": "Chicken, Wraps & More",  # Spicy Chicken Club
    "3393": "Sides & Sweets",  # Chicken Strips & French Toast Sticks
    "3641": "Coffee", "3642": "Coffee",  # Caramel Iced Coffee
    "3643": "Coffee", "3644": "Coffee",  # Vanilla Iced Coffee
    "3645": "Coffee", "3646": "Coffee",  # Chocolate Iced Coffee
}

LEFT_OUT = {
    "2312": "not food", "2313": "not food", "3266": "a bag of ice",
    "3911": "the All-Day Classics copy has 650 Cals, less than a Dave's Double, which has the same beef and no "
            "bacon; the Cheeseburgers one, with the same ingredients, has 900",
}
NO_CONDIMENT = {"No Sauce", "No Dressing"}

# Names that don't say what the item is on its own, or differ between copies.
RENAMED = {
    "Bacon Deluxe 3/4lb. Triple": "Bacon Deluxe ¾ lb. Triple",
    "Bacon Deluxe ¾lb. Triple": "Bacon Deluxe ¾ lb. Triple",
    "EGG BLT": "Egg BLT",
    "French Toast Sticks Kids' Meal, 3 PC": "Kids' French Toast Sticks, 3 PC",
    "Ketchup, 1 Packet": "Ketchup",
    "Classic Ranch": "Classic Ranch Dressing",
    "Mighty Caesar dressing": "Mighty Caesar Dressing",
}
NOTES = {
    "Homestyle French Toast Sticks, 4 PC": "Includes the syrup.",
    "Homestyle French Toast Sticks, 6 PC": "Includes the syrup.",
    "Kids' French Toast Sticks, 3 PC": "Includes the syrup, without the side and drink.",
    "Chicken Strips & French Toast Sticks": "Includes the syrup.",
    "Cinnabon® Pull-Apart 6-Pack": "The values are for the whole pack.",
}
SOURCE_ERRORS = {
    "Classic Chicken Wrap": ((), "The site gives the Duo, which is two of these wraps, only 720 kcal."),
}


def clean(text):
    name = " ".join(text.replace("’", "'").replace("*", "").split())
    return RENAMED.get(name, name)


def read_answer(name, answer):
    """The answer's values by column, and its allergen statement."""
    data = answer["data"]
    if answer["serviceStatus"] != "SUCCESS" or set(data) != set(VALUES) | IGNORED | set(ALLERGENS):
        raise SystemExit(f"error: {name} has the answer {answer}")
    values = {column: exact_number(str(data[key])) for key, column in VALUES.items()}
    if not {data[key] for key in ALLERGENS} <= {True, False}:
        raise SystemExit(f"error: {name} has an allergen that isn't true or false")
    return values, ", ".join(label for key, label in ALLERGENS.items() if data[key])


def sold_items(menu):
    """(category, menu item, sales item) for everything on the menu: items sold
    on their own, then kids' meals, then combos. A meal gives its main item and
    its choices."""
    items = {item["menuItemId"]: item for item in menu["menuItems"]}
    sales = {sale["salesItemId"]: sale for sale in menu["salesItems"]}
    sections = {section["subMenuId"]: section for section in menu["subMenus"]}
    shown, = menu["menus"]
    listed = [(clean(section["displayName"]), items[key])
              for section in (sections[key] for key in shown["subMenus"]) for key in section["menuItems"]]
    listed.sort(key=lambda pair: ("salesGroups" in pair[1]) * (1 if pair[0] == KIDS_MEALS else 2))
    for category, item in listed:
        keys = list(item["salesItemIds"])
        for group in item.get("salesGroups", []):
            keys += group["salesItemIds"]
        for key in dict.fromkeys(keys):
            yield category, item, sales[key]


def item_name(item, sale):
    """The menu item's name with the size, or the sales item's own name for
    something chosen in a combo or a kids' meal."""
    if "salesGroups" in item:
        return clean(sale["displayName"])
    if item["selectionMode"] == "SIZE":
        size, name = SIZES[sale["shortDescription"].upper()], clean(item["displayName"])
        return f"{size} {name}"
    if item["selectionMode"] != "NONE" or len(item["salesItemIds"]) != 1:
        raise SystemExit(f"error: {item['displayName']} has a choice of {item['selectionMode']}")
    return clean(item["displayName"])


def extract(menu, nutrition):
    if (menu["country"], menu["siteNumber"], menu["language"]) != ("CA", SITE, "en"):
        raise SystemExit(f"error: this isn't the Canadian menu: {menu['country']}, site {menu['siteNumber']}")
    groups = {group["modifierGroupId"]: group for group in menu["modifierGroups"]}
    modifiers = {modifier["modifierId"]: modifier for modifier in menu["modifiers"]}
    rows, left_out, seen, condiments = [], [], set(), {}

    for category, item, sale in sold_items(menu):
        product = sale["productId"]
        if product in seen:
            continue
        seen.add(product)
        name = item_name(item, sale)
        if product in LEFT_OUT:
            left_out.append(f"{name}: {LEFT_OUT[product]}")
            continue
        if category in COMBOS:
            if product not in COMBO_ONLY:
                raise SystemExit(f"error: {name} ({product}) is only in {category}; add it to COMBO_ONLY")
            category = COMBO_ONLY[product]

        answer = nutrition["products"][product]
        values, allergens = read_answer(name, answer)
        different = [key for key in SHARED if sale["nutrition"][key] != answer["data"][key]]
        if different:
            raise SystemExit(f"error: {name}: the menu has another {different}")
        notes = [check_values(name, values, SOURCE_ERRORS), NOTES.get(name, "")]

        # The sauce or dressing the item comes with, if it has a choice.
        choices = [key for group in sale["modifierGroups"] if groups[group].get("displayCode") == "SELECTION"
                   for key in groups[group]["modifiers"]]
        if choices:
            chosen = [clean(modifiers[option["modifierId"]]["displayName"]) for option in sale["defaultOptions"]
                      if option["modifierId"] in choices]
            notes.append(f"Includes the {' and '.join(chosen)}." if chosen else "Without a sauce.")
        for key in choices:
            condiments[modifiers[key]["componentId"]] = clean(modifiers[key]["displayName"])

        rows.append(dict(category=category, item=name, allergens=allergens,
                         note=" ".join(note for note in notes if note), **values))

    for component, name in condiments.items():
        if name not in NO_CONDIMENT:
            name += " (1 packet)"
            values, allergens = read_answer(name, nutrition["components"][component])
            note = check_values(name, values, SOURCE_ERRORS)
            rows.append(dict(category="Sauces & Dressings", item=name, allergens=allergens, note=note, **values))

    unused = {sale["productId"]: clean(sale["displayName"]) for sale in menu["salesItems"]
              if sale["productId"] not in seen}
    left_out += [f"{name}: in the data, but not on the menu" for name in unused.values()]
    for listed in (LEFT_OUT, COMBO_ONLY):
        if not set(listed) <= seen:
            raise SystemExit(f"error: the menu no longer has {sorted(set(listed) - seen)}")
    if not set(NOTES) <= {row["item"] for row in rows}:
        raise SystemExit("error: NOTES lists items the menu doesn't have")
    return rows, left_out


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    contents = []
    for name in ("menu", "nutrition"):
        with open(os.path.join(argv[1], f"{name}.json"), encoding="utf-8") as handle:
            contents.append(json.load(handle))
    rows, left_out = extract(contents[0]["menuLists"], contents[1])
    print(f"Read {len(rows)} entries.")
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
