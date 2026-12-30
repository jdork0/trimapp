#!/usr/bin/env python3
"""Extracts data/jackastors.csv from sources/jackastors/, the menu of
jackastors.com and the nutrition of its items, saved by
fetch_jackastors.py.

Usage:
    python3 tools/restaurants/extract_jackastors.py \
        tools/restaurants/sources/jackastors tools/restaurants/data/jackastors.csv

menu.html gives the sections, the items in order and their allergens;
items.json, the page of each item. A page has the values of the item
("item"), or of each choice of a dish that comes in several ("groupItem"), and
those of the sides, sauces and extras that can be added to it ("side",
"add"). The website adds these up as they're ticked, so an item's values
don't include them; a note says so.

"Serving For" is the number of servings, not grams, when it is 1 or 2. For 2,
the values are for one of the two: the menu says that such a dish serves 2,
and gives 990 Calories for a cookie whose page says 469.

When it is more than 2, it is the grams in the serving, and the values are
for ONE GRAM: 478 g of chicken fingers with "2.0" Calories. The macros agree
(0.15 g of fat, 0.06 of carbs and 0.10 of protein are 2.0 Calories). They are
multiplied by the grams here, with a note.

Calories that only the menu's text gives (soft drinks, toppings, the table of
alcoholic drinks) are items with calories only.

The script stops on a page or a value it doesn't know, an option that isn't
the side with the same name, calories far from what the macros give and not
in SOURCE_ERRORS, and on the problems common.check_values and common.finish
look for.
"""

import html
import json
import os
import re
import sys

from common import check_values, exact_number, finish

# The page's field, its CSV column and unit. The page shows calcium and iron
# in mg, though the data has no unit for them.
VALUES = [("Calories", "kcal", ""), ("Total_Fat", "fat_g", " g"), ("Saturated_Fat", "sat_fat_g", " g"),
          ("Trans_Fat", "trans_fat_g", " g"), ("Cholesterol", "cholesterol_mg", " mg"), ("Sodium", "sodium_mg", " mg"),
          ("Total_Carbohydrates", "carbs_g", " g"), ("Dietary_Fiber", "fiber_g", " g"), ("Sugars", "sugars_g", " g"),
          ("Protein", "protein_g", " g"), ("Calcium", "calcium_mg", ""), ("Iron", "iron_mg", "")]

# Better names, by the number in the page's address: for those that repeat, or
# don't say what the item is. For a dish with choices, what goes before them.
NAMES = {
    "42120": "Sticky Toffee Pudding",
    "35010": "Guacamole (nachos add-on)",
    "45910": "Double the Beef (nachos add-on)",
    "45920": "Double the Chicken (nachos add-on)",
    "18000": "Naked & Afraid Chicken Fingers",
    "18010": "Sauced & Tossed Chicken Fingers",
    "18250": "Chicken Wings, 1 lb",
    "18300": "Chicken Wings, 2 lb",
    "16420": "Hold the Beef Burger",
    "28370": "Street Chicken Tacos (3)",
    "28390": "Fish Tacos (3)",
    "27350": "Chipotle Sirloin, 6 oz",
    "63": "Steak Frites",
    "81": "Classic Steak",
    "45": "The Memphis Steak",
    "54": "Truffle Steak",
    "38180": "Russet Fries (side)",
    "38779": "House Salad (side)",
    "38769": "Caesar Salad (side)",
    "34200": "Seasonal Vegetables (side)",
    "37920": "Sweet Potato Fries (side)",
    "34630": "Truffle Fries (side)",
    "38020": "Buddha Salad (side)",
    "37830": "Fiesta Salad (side)",
    "47930": "Mac & Cheese (side)",
    "37930": "Classic Poutine (side)",
    "45800": "Loaded Poutine (side)",
    "52193": "Shark Attack Dirty Soda",  # the same drink, on the kids' menu
    "56684": "Shark Attack Dirty Soda",
    "57035": "Piña Colada Dirty Soda",
    "56682": "The OG Dirty Soda",
    "33360": "Chicken Fingers (kids)",
    "33230": "Burger (kids)",
    "33530": "Chicken Wings (kids)",
    "33580": "Cheese Pita Pit-za (kids)",
    "42100": "Take Home Cookie (kids)",
    "42260": "Brownie (kids)",
    "42250": "Orange Sorbet (kids)",
    "34010": "Apples with Caramel Dip (kids)",
    "43610": "Vanilla Ice Cream Brownie Sliders (kids)",
}
# The two pages of sauces, by address: which order the amounts are for.
SAUCES = {"183": "for chicken fingers or 1 lb of wings", "219": "for 2 lb of wings"}

# Options that aren't on the menu as items: their name in the page, the name
# here and the category.
OPTIONS = {
    "Mashed Potatoes": ("Mashed Potatoes (side)", "Sides"),
    "Vanilla Ice Cream": ("Vanilla Ice Cream (dessert add-on)", "Desserts"),
    "Add Fish Taco": ("Fish Taco (1, added to an order)", "Smashed Burgers & Handhelds"),
    "Coconut Curry": ("Coconut Curry sauce (63 g, for chicken fingers or 1 lb of wings)", "Jack's Chicken"),
}
# Options that are: they must have the same values as the item.
SAME = {"Russet Fries", "Caesar Salad", "House Salad", "Truffle Fries", "Buddha Salad", "Fiesta Salad",
        "Mac & Cheese", "Classic Poutine", "Loaded Poutine", "Sweet Potato Fries"}
SAUCE_OPTIONS = {"Buffalo: Hot", "Buffalo: Medium", "Buffalo: Mild", "Honey Garlic"}
OPTIONS_LEFT_OUT = {
    "Cheddar Bacon Biscuits": "an extra on the page of the birria tacos, where the menu has \"Add a Taco\" at the "
                              "same price; its 281 Calories are a third of the 3 tacos', so the name is probably wrong",
    "Jack's Pasta": "an extra on the pages of the tacos, with exactly the values of the truffle fries",
}

BUN_NOTE = ("The page prints {} g of protein, about 65 g more than its calories, fat and carbs leave room for, "
            "as for the other burgers and crispy chicken sandwiches; it's left empty.")
# Items the pages print wrong: (columns left empty, note).
SOURCE_ERRORS = {
    **{item: (["protein_g"], BUN_NOTE.format(protein)) for item, protein in {
        "The OB (Original Boring) Burger": 99,
        "Cheeseburger": 107,
        "Bacon Cheeseburger": 110,
        "Holy Smoke BBQ Burger": 113,
        "Hold the Beef Burger": 86,
        "Mushroom Truffle Cheeseburger": 103,
        "Crispy Chicken Sandwich": 107,
        "Buffalo Blue Crispy Chicken Sandwich": 105,
        "Burger (kids)": 84,
    }.items()},
    "Sticky Toffee Pudding (1 of 2 servings)": (
        ["iron_mg"], "The page prints 62 mg of iron, more than 20 times the other desserts'; it's left empty."),
    # Any of the values could be the wrong one, so all are kept.
    "Cranberry Apple Cobbler": (
        [], "The page prints 1,898 Calories, but its fat, carbs and protein add up to about 1,510."),
    "Spinach & Artichoke Dip": (
        [], "The page prints 410 g of carbs, about four times those of the other dips with nacho chips. The calories "
            "agree with it, so all the values are kept, but they may be too high."),
    "Buffalo: Hot sauce (100 g, for 2 lb of wings)": (
        [], "Its fibre and sugars add up to more than its carbs."),
}
# Items without calories that can be trusted, by the number in the address.
LEFT_OUT = {
    "40990": "the page prints 2,701 Calories, but its fat, carbs and protein add up to about 1,020",
    "56682": "the page prints 0 for every value, but the drink has coconut syrup and cream",
}
# Calories only in the menu's text: the text before them, the name here and
# the category. Each must be there, and the text can't have others.
TEXTS = [
    ("Grilled Chicken with herb oil (+140 Cals)", "Grilled Chicken with Herb Oil (salad or bowl add-on)", "Salads & Bowls"),
    ("Sweet & Spicy Tofu (+170 Cals)", "Sweet & Spicy Tofu (salad or bowl add-on)", "Salads & Bowls"),
    ("Asiago Crusted Chicken (+190 Cals)", "Asiago Crusted Chicken (salad or bowl add-on)", "Salads & Bowls"),
    ("Grilled 6oz Sirloin Steak (+400 Cals)", "Grilled 6oz Sirloin Steak (salad or bowl add-on)", "Salads & Bowls"),
    ("SUBSTITUTE Shrimp (1200 Cals)", "Shrimp Pad Thai", "Salads & Bowls"),
    ("SUBSTITUTE Shrimp (1460 Cals)", "Thai Coconut Curry Shrimp Bowl", "Salads & Bowls"),
    ("ADD Bacon and mushrooms (+340 Cals)", "Bacon and Mushrooms (Asiago Chicken Bow-ties add-on)", "Mains"),
    ("Apple (110 Cals)", "Apple Juice (kids)", "Kids Meals"),
    ("Orange (230 Cals)", "Orange Juice (kids)", "Kids Meals"),
    ("Cranberry cocktail (130 Cals)", "Cranberry Cocktail (kids)", "Kids Meals"),
    ("White milk (170 Cals)", "White Milk (kids)", "Kids Meals"),
    ("Chocolate milk (230 Cals)", "Chocolate Milk (kids)", "Kids Meals"),
    ("Orange (170 Cals)", "Orange Soft Drink (kids)", "Kids Meals"),
    ("Coca-Cola® (140 Cals)", "Coca-Cola", "Non-Alcoholic Drinks"),
    ("Diet Coke® (10 Cals)", "Diet Coke", "Non-Alcoholic Drinks"),
    ("Coke Zero Sugar® (0 Cals)", "Coke Zero Sugar", "Non-Alcoholic Drinks"),
    ("Sprite® (140 Cals)", "Sprite", "Non-Alcoholic Drinks"),
    ("FUZE® Iced Tea (130 Cals)", "Fuze Iced Tea", "Non-Alcoholic Drinks"),
    ("GINGER ALE (130 Cals)", "Canada Dry Ginger Ale", "Non-Alcoholic Drinks"),
]
# The same drinks on the kids' menu, and calories of items that have a page.
TEXTS_LEFT_OUT = {
    "Fuze® Iced Tea (130 Cals)": None,
    "Canada Dry Ginger Ale® (130 Cals)": None,
    "Garlic Pan Bread to your entrée for (1230 Cals)":
        "Garlic Pan Bread's 1230 Calories in the menu's text: its page gives 418 for each of 2 servings",
    "Garlic Pan Bread to your entrée +9.99 (1230 Cals)": None,
    "Add melted three-cheese blend (+170 Cals)": "the three-cheese blend for it (+170): the Cheese Garlic Pan Bread has it",
    "Upgrade to a Garlic Cheese Pan Bread for +2.00 (+170 Cals)": None,
    "chocolate chip cookie. (990 Cals)":
        "My Cookie Ate Your Brownie's 990 Calories in the menu's text: its page gives 469 for each of 2 servings",
}
TEXT_NOTE = "The menu gives only the calories."
ALCOHOL_NOTE = "The menu's approximate average for a standard serving, before any mix; it gives only the calories."

SECTION = re.compile(r'<h2 class="sir-menu__title">(.*?)</h2>', re.S)
ITEM = re.compile(r"<div class='sir-menuitem ([^>]*)>(.*?)<h4 class='sir-menuitem__title'>(.*?)</h4>", re.S)
ADDRESS = re.compile(r"<a href='(https://jackastors\.com/items?/[^']*/en/(\d+)/921/)'")
GROUP_CALORIES = re.compile(r"groupitem_name'>(.*?)</div><div class=\"sir-menuitem__nutritional\">\((\d+) KCals\)")
NUTRITION = re.compile(r"let Nutrition_(\d+)= \{(.*?)\};", re.S)
CHOICE = re.compile(r'item_id="(\d+)"[^>]*>(.*?)</a>', re.S)
PRICE = re.compile(r" \(\$ [\d.]+\)$")
CALORIES = re.compile(r"\(\+?(\d+) Cals\)")
ALCOHOL = re.compile(r"<tr>\s*<td>([^<]*%)</td>\s*<td>([^<]*)</td>\s*<td>(\d+)</td>\s*</tr>")


def clean(text):
    """HTML text without tags, entities, repeated spaces or curly
    apostrophes."""
    return " ".join(html.unescape(re.sub(r"<[^>]*>", " ", text)).replace("’", "'").split())


def multiply(amount, column, grams):
    """The values are for one gram, with two or three digits."""
    places = None if column == "kcal" or column.endswith("_mg") and column != "iron_mg" else 1
    total = round(amount * grams, places)
    return int(total) if total == int(total) else total


def read_values(place, text):
    """(type, servings, values, note) of a page's "let Nutrition_1= {…}"."""
    fields = dict(re.findall(r'(\w+):"([^"]*)"', text))
    values = {}
    for field, column, unit in VALUES:
        amount = fields[field]
        if not amount.endswith(unit):
            raise SystemExit(f"error: {place}: expected{unit}, got {amount!r}")
        values[column] = exact_number(amount[:len(amount) - len(unit)])
    if not fields["Serving_Size"].endswith(" g"):
        raise SystemExit(f"error: {place}: unknown serving {fields['Serving_Size']!r}")
    serving = exact_number(fields["Serving_Size"][:-2])
    if serving in (1, 2):
        return fields["Type"], serving, values, ""
    if values["kcal"] > 9 or serving < 50:
        raise SystemExit(f"error: {place}: {serving} g with {values['kcal']} Calories aren't values for one gram")
    note = (f"The page prints {fields['Calories']} Calories for {serving} g, which are the values for 1 g; "
            f"they're multiplied by {serving}, so they're approximate.")
    values = {column: multiply(amount, column, serving) for column, amount in values.items()}
    return fields["Type"], 1, dict(serving_g=serving, **values), note


def check_energy(item, values):
    macros = 9 * values["fat_g"] + 4 * values["carbs_g"] + 4 * values["protein_g"]
    if item not in SOURCE_ERRORS and abs(macros - values["kcal"]) > max(40, 0.15 * values["kcal"]):
        raise SystemExit(f"error: {item}: {values['kcal']} Calories, but the macros give {macros:g}")


def row(category, item, servings, values, notes, allergens=""):
    if servings == 2:
        item += " (1 of 2 servings)"
        notes = ["The page's values are for 1 of the dish's 2 servings."] + notes
    values = dict(values)
    check_energy(item, values)
    error = check_values(item, values, SOURCE_ERRORS)
    return dict(category=category, item=item, allergens=allergens,
                note=" ".join(note for note in notes + [error] if note), **values)


def extract(menu, pages):
    menu = re.sub(r"<script.*?</script>", "", menu, flags=re.S)
    rows, left_out, unread, options, plain = [], [], dict(pages), {}, {}
    without = []
    # The menu's text from one section's title to the next.
    parts = SECTION.split(menu)
    for title, body in zip(parts[1::2], parts[2::2]):
        category = clean(title)
        for block in re.split(r"(?=<div class='sir-menuitem )", body)[1:]:
            attributes, _, name = ITEM.match(block).groups()
            name = clean(name)
            address = ADDRESS.search(re.sub(r"\s+", " ", block))
            if not address:
                without.append((category, name))
                continue
            url, number = address.groups()
            page = pages[url]
            unread.pop(url, None)
            allergens = re.search(r'data-allergens="([^"]*)"', attributes)
            allergens = ", ".join(html.unescape(allergens.group(1)).split(",")) if allergens else ""
            choices = {key: PRICE.sub("", clean(text)) for key, text in CHOICE.findall(page)}
            notes = []
            if "Sides (CHOOSE 1)" in page:
                notes.append("Doesn't include the side chosen with it.")
            if "Sauce (CHOOSE 1)" in page:
                notes.append("Doesn't include the sauce or a side." if "Mashed Potatoes" in choices.values()
                             else "Doesn't include the sauce.")
            menu_calories = [int(calories) for _, calories in GROUP_CALORIES.findall(block)]
            group_calories = []
            for key, text in NUTRITION.findall(page):
                kind, servings, values, scaled = read_values(url, text)
                if kind == "item":
                    item = NAMES.get(number, name)
                    if number in LEFT_OUT:
                        left_out.append(f"{item}: {LEFT_OUT[number]}")
                    else:
                        rows.append(row(category, item, servings, values, [scaled] + notes, allergens))
                        plain[item] = values
                elif kind == "groupItem" and number in SAUCES:
                    item = f"{choices[key]} sauce ({values['serving_g']} g, {SAUCES[number]})"
                    rows.append(row(category, item, servings, values, [scaled], allergens))
                    plain[choices[key], values["serving_g"], values["kcal"]] = values
                elif kind == "groupItem":
                    group_calories.append(values["kcal"])
                    rows.append(row(category, f"{NAMES[number]}, {choices[key]}", servings, values, notes, allergens))
                elif kind in ("side", "add"):
                    options.setdefault(choices[key], []).append((servings, values, scaled))
                else:
                    raise SystemExit(f"error: {url} has the unknown type {kind!r}")
            if menu_calories != group_calories:
                raise SystemExit(f"error: {url} has {group_calories} Calories, but the menu {menu_calories}")
    if unread:
        raise SystemExit(f"error: pages that aren't on the menu: {sorted(unread)}")

    for name, found in options.items():
        if name in SAUCE_OPTIONS:
            wrong = [values for _, values, _ in found if plain.get((name, values["serving_g"], values["kcal"])) != values]
        elif name in SAME:
            wrong = [values for _, values, _ in found if plain[f"{name} (side)"] != values]
        elif name in OPTIONS_LEFT_OUT:
            left_out.append(f"{name}: {OPTIONS_LEFT_OUT[name]}")
            continue
        else:
            item, category = OPTIONS[name]
            wrong = [values for _, values, _ in found if values != found[0][1]]
            rows.append(row(category, item, *found[0][:2], [found[0][2]]))
        if wrong:
            raise SystemExit(f"error: the option {name!r} has other values elsewhere: {wrong}")

    rows += text_rows(menu, left_out)
    left_out.append(f"{len(without)} entries without values on the menu: " + "; ".join(name for _, name in without))
    order = list(dict.fromkeys(clean(title) for title in parts[1::2]))
    return sorted(rows, key=lambda entry: order.index(entry["category"])), left_out


def text_rows(menu, left_out):
    """The items whose calories are only in the menu's text."""
    text, rows = clean(menu), []
    rest = text
    for found, reason in TEXTS_LEFT_OUT.items():
        if found not in rest:
            raise SystemExit(f"error: the menu doesn't say {found!r}")
        rest = rest.replace(found, "")
        if reason:
            left_out.append(reason)
    for found, item, category in TEXTS:
        if found not in rest:
            raise SystemExit(f"error: the menu doesn't say {found!r}")
        rest = rest.replace(found, "")
        rows.append(dict(category=category, item=item, note=TEXT_NOTE, kcal=int(CALORIES.search(found).group(1))))
    if CALORIES.search(rest):
        raise SystemExit(f"error: the menu's text has other calories: {CALORIES.findall(rest)}")
    drinks = ALCOHOL.findall(menu)
    if len(drinks) != 5:
        raise SystemExit(f"error: expected 5 standard alcoholic drinks, got {drinks}")
    for name, serving, calories in drinks:
        category = "Wine" if "Wine" in name else "Beer" if "Beer" in name else "Cocktails"
        rows.append(dict(category=category, item=f"{clean(name)}, {clean(serving)}", kcal=int(calories),
                         note=ALCOHOL_NOTE))
    return rows


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    with open(os.path.join(argv[1], "menu.html"), encoding="utf-8") as handle:
        menu = handle.read()
    with open(os.path.join(argv[1], "items.json"), encoding="utf-8") as handle:
        pages = json.load(handle)
    print(f"Read {len(pages)} pages.")
    rows, left_out = extract(menu, pages)
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
