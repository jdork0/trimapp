#!/usr/bin/env python3
"""Extracts data/cora.csv from sources/cora.pdf, Cora's nutrition guide
(October 2026, "EN_1026" in the margin).

Usage:
    python3 tools/restaurants/extract_cora.py \
        tools/restaurants/sources/cora.pdf tools/restaurants/data/cora.csv

Each row is a name and 13 values at one height, but PDFKit merges some cells,
even ones that aren't neighbours. So a line's first value is placed by its
left edge, its last by its right edge, and any between them in the columns
left empty between those two. The script stops unless that fills the row in
only one way.

The guide gives no serving sizes, and rounds carbs, fibre, sugars, protein
and iron to 5 (larger carbs to 10). Its asterisk marks plates served with
toast that the values don't count. "(GS)" only says that a gluten sensitive
version exists, so it's dropped. Sides printed in several sections get one
name, so common.finish keeps one, and stops if the values differ. The Feast to
Share has smaller portions of some of them, so its rows say so.
"""

import re
import sys

from build_restaurants import energy_warning
from common import Line, check_values, exact_number, finish, pdf_positioned_lines

VALUES = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g",
          "sugars_g", "protein_g", "potassium_mg", "calcium_mg", "iron_mg"]
# Each column's middle on page 2; the other pages are shifted by a few points.
MIDDLES = [250.9, 291.2, 331.2, 370, 410, 449.7, 489.3, 528.4, 567.8, 605.6, 642.5, 680, 718.5]
DIGIT = 5  # the width of one digit, about
EDITION, FOOTER = "EN_1026", "Note for all the table page:"
PAGES = range(2, 12)
NAMES_END, HEADER_END, MARGIN = 235, 85, 750
ROWS = 298

# Printed heading → (category, how a row's name is completed). "{}" is the
# name and "{rest}" what follows it: "(2 eggs)", "with pizza sauce", "- Custard".
SECTIONS = {
    "Beverages": ("Beverages", "{}{rest}"),
    "Cora Cocktails": ("Cora Cocktails", "{} Cora Cocktail{rest}"),
    "Smoothies made with yogurt": ("Smoothies", "{} Smoothie{rest}"),
    "Refreshing beverages": ("Refreshing Beverages", "{}{rest}"),
    "Coffee": ("Coffee", "{}{rest}"),
    "Mocktails": ("Mocktails", "{} (mocktail){rest}"),
    "Fresh fruit": ("Fresh Fruit", "{}{rest}"),
    "French Toast": ("French Toast", "{} French Toast{rest}"),
    "Fruit crêpes": ("Fruit Crêpes", "{} Crêpe{rest}"),
    "Pancakes": ("Pancakes", "{} Pancakes{rest}"),
    "Waffles": ("Waffles", "{} Waffle{rest}"),
    "Savoury crêpes": ("Savoury Crêpes", "{} Crêpe{rest}"),
    "Egg skillets": ("Egg Skillets", "{} Egg Skillet{rest}"),
    "Sweet' n salty": ("Sweet'n Salty", "{}{rest}"),
    "Ben et Dictine": ("Ben et Dictine", "{} Ben et Dictine{rest}"),
    "Ben's Duo": ("Ben's Duo", "{}{rest}"),
    "Teen's favourites!": ("Teens' Favourites", "{}{rest}"),
    "Eggs": ("Eggs", "{}{rest}"),
    "Omelettes": ("Omelettes", "{} Omelette{rest}"),
    "Crêpomelettes": ("Crêpomelettes", "{} Crêpomelette{rest}"),
    "Feast to share": ("Feast to Share", "{}{rest} (Feast to Share)"),
    "The breakfast pizzas": ("Breakfast Pizzas", "{} Breakfast Pizza{rest}"),
    "Sandwiches & Co.": ("Sandwiches & Co.", "{}{rest}"),
    "Extras": ("Extras", "{}{rest}"),
    "Value Menu": ("Value Menu", "{}{rest}"),
    "Lunch Menu": ("Lunch Menu", "{}{rest}"),
    "Kid's menu": ("Kids' Menu", "Kids {}{rest}"),
    "Bread": ("Bread", "{}{rest}"),
}
REST = re.compile(r"( \((?:2 eggs|egg white option)\)| with (?:pizza|hollandaise) sauce|, (?:Custard|Cocoa-Hazelnut))$",
                  re.IGNORECASE)
SMALL_WORDS = {"and", "with", "for", "of", "the", "to", "in", "a"}

MEATS = {"pulled ham": "Pulled Ham", "bacon": "Bacon", "ham": "Ham", "sausages": "Sausages",
         "frunkfurters": "Sausages", "turkey sausages": "Turkey Sausages", "black bean patty": "Black Bean Patty",
         "plant-based breakfast sausage patty": "Plant-Based Breakfast Sausage Patty"}
# Rows whose printed name isn't clear on its own: (category, printed name
# without its marks) → the name in the app.
NAMES = {
    ("Refreshing Beverages", "Orange juice"): "Orange Juice",
    ("Refreshing Beverages", "Bleu raspberry with sparkling water"): "Blue Raspberry with Sparkling Water",
    ("Refreshing Beverages", "Bleu raspberry with lemonade"): "Blue Raspberry with Lemonade",
    ("Refreshing Beverages", "Lime refreshing beverage with sparkling water"): "Lime with Sparkling Water",
    ("Refreshing Beverages", "Lime refreshing beverage with lemonade"): "Lime with Lemonade",
    ("Coffee", "Coffee Flavor - Vanilla"): "Vanilla Coffee Flavour (add-on)",
    ("Coffee", "Coffee Flavor - Caramel"): "Caramel Coffee Flavour (add-on)",
    ("Coffee", "Coffee Flavor - Cookies and cream"): "Cookies and Cream Coffee Flavour (add-on)",
    ("Coffee", "Coffee Flavor - Toasted hazelnut"): "Toasted Hazelnut Coffee Flavour (add-on)",
    ("Fresh Fruit", "Large bowl of fresh fruit with toast"): "Large Bowl of Fresh Fruit (without toast)",
    ("Fresh Fruit", "Ode to oatmeal"): "Ode to Oatmeal (without toast)",
    ("French Toast", "Surprise with ham"): "Surprise French Toast with Ham",
    ("French Toast", "Surprise with bacon"): "Surprise French Toast with Bacon",
    ("Fruit Crêpes", "Gourmet crêpe"): "Gourmet Crêpe",
    ("Fruit Crêpes", "13-inch buckwheat crepe"): "Buckwheat Crêpe (13-inch)",
    ("Fruit Crêpes", "13-inch plain crepe"): "Plain Crêpe (13-inch)",
    ("Fruit Crêpes", "13-inch cocoa crepe"): "Cocoa Crêpe (13-inch)",
    ("Waffles", "S'mores Waffle"): "S'mores Waffle",
    ("Waffles", "Fresh fruits"): "Fresh Fruit Waffle",
    ("Waffles", "Strawberries"): "Strawberry Waffle",
    ("Waffles", "Bananes custard and salted caramel"): "Banana, Custard and Salted Caramel Waffle",
    ("Waffles", "Bananes cocoa-hazelnut custard"): "Banana and Cocoa-Hazelnut Custard Waffle",
    ("Savoury Crêpes", "Sunshine panini-crêpe with bacon"): "Sunshine Panini-Crêpe with Bacon",
    ("Savoury Crêpes", "Sunshine panini-crêpe with ham"): "Sunshine Panini-Crêpe with Ham",
    ("Egg Skillets", "Burger in a skillet"): "Burger in a Skillet",
    ("Sweet'n Salty", "Jessica born in 89 cocoa-hazelnut"): "Jessica Born in 89 with Cocoa-Hazelnut",
    ("Ben et Dictine", "Steak with cheesy and slightly spicy hollandaise"):
        "Steak Ben et Dictine with Cheesy and Slightly Spicy Hollandaise",
    ("Ben's Duo", "Louis' ham ben"): "Ben's Duo: Louis' Ham Ben",
    ("Ben's Duo", "Paul's smoked salmon and avocado ben"): "Ben's Duo: Paul's Smoked Salmon and Avocado Ben",
    ("Teens' Favourites", "THE Club"): "THE Club",
    ("Eggs", "Festin Gargantua- HorsQuébec"): "Gargantuan Breakfast, outside Quebec",
    ("Eggs", "Gargantuan Breakfast-Québec"): "Gargantuan Breakfast, Quebec",
    ("Eggs", "2 eggs, potatoes"): "2 Eggs with Potatoes",
    ("Eggs", "2 eggs, fruit"): "2 Eggs with Fruit",
    ("Eggs", "Grated Cheddar Cheese"): "Grated Cheddar Cheese (topping)",
    ("Eggs", "Caramelized Onions"): "Caramelized Onions (topping)",
    ("Eggs", "Mushrooms"): "Mushrooms (topping)",
    ("Eggs", "Three Toppings"): "Three Toppings (cheddar, onions and mushrooms)",
    ("Eggs", "Poutine style"): "Poutine Style (topping)",
    ("Feast to Share", "Theo omelette"): "Théo Omelette (Feast to Share)",
    ("Sandwiches & Co.", "2 avocado toast"): "2 Avocado Toasts",
    ("Sandwiches & Co.", "2 avocado toast smoke salmon"): "2 Avocado Toasts with Smoked Salmon",
    ("Sandwiches & Co.", "Pizza grilleed cheese with salad"): "Pizza Grilled Cheese with Salad",
    ("Extras", "English cream Cora Style"): "English Cream Cora-Style",
    ("Extras", "Single portion of maple syrup"): "Maple Syrup (single portion)",
    ("Extras", "An Egg"): "1 Egg",
    ("Extras", "Canadian peameal bacon"): "Canadian Peameal Bacon (side)",
    ("Extras", "Potatoes"): "Potatoes (side)",
    ("Value Menu", "Eggs, fruit and toast"): "Eggs, Fruit and Toast",
    ("Value Menu", "Morning sandwich bacon"): "Morning Sandwich with Bacon",
    ("Value Menu", "Morning sandwich ham"): "Morning Sandwich with Ham",
    ("Lunch Menu", "Aurélie's salad chicken breast"): "Aurélie's Salad with Chicken Breast",
    ("Lunch Menu", "Aurélie's salad smoked salmon"): "Aurélie's Salad with Smoked Salmon",
    ("Lunch Menu", "Aurélie's salad tuna"): "Aurélie's Salad with Tuna",
    ("Lunch Menu", "Chicken and asparagus skillet poutine"): "Chicken and Asparagus Skillet with Poutine",
    ("Kids' Menu", "French toast with fruits"): "Kids French Toast with Fruit",
    ("Kids' Menu", "Waffle for Austin fruits and english cream"): "Kids Waffle for Austin with Fruit and English Cream",
    ("Kids' Menu", "Pancakes with fruits"): "Kids Pancakes with Fruit",
    ("Kids' Menu", "Blueberry pancakes with fruits"): "Kids Blueberry Pancakes with Fruit",
    ("Kids' Menu", "Chocolate chip pancakes with fruits"): "Kids Chocolate Chip Pancakes with Fruit",
    ("Kids' Menu", "Crêpe banana and cocoa hazelnut"): "Kids Crêpe with Banana and Cocoa-Hazelnut",
    ("Kids' Menu", "Crêpe fruits and custard"): "Kids Crêpe with Fruit and Custard",
    ("Kids' Menu", '"Crêpe filled with strawberries'): "Kids Crêpe Filled with Strawberries",
    ("Kids' Menu", "Nicky's panini bacon"): "Kids Nicky's Panini with Bacon",
    ("Kids' Menu", "Nicky's panini ham"): "Kids Nicky's Panini with Ham",
}
BURGERS = {"beef patty": "Beef Patty", "chicken breast": "Chicken Breast", "black bean patty": "Black Bean Patty"}
KIDS_DRINKS = {"Orange juice", "Apple juice", "Chocolate milk", "Hot chocolate", "Milk"}

TOAST = "Served with 2 slices of toast, which the values don't include; bread is listed separately."
# Dishes the menu serves with toast, though the guide has no asterisk there.
UNMARKED_TOAST = "Served with toast, but the values are too low in sodium to include it; bread is listed separately."
OMELETTE = ("Includes potatoes but not the toast, going by the values of the omelettes alone in the Feast to Share; "
            "bread is listed separately.")
MEAT_CHOICE = "Without the choice of meat or patty, which is listed separately."
FEAST = "One portion as the guide gives it; it doesn't say how many people that is for."
KIDS_EGGS = "Includes potatoes but not the toast, going by the values of each part; bread is listed separately."
NOTES = {
    "Large Bowl of Fresh Fruit (without toast)": UNMARKED_TOAST,
    "Ode to Oatmeal (without toast)": UNMARKED_TOAST,
    "Gigi Omelette": "Includes the fresh fruit it's served with, going by the values of the Feast to Share's.",
    "Poutine Style (topping)": "The topping only: 5 g of carbs is too little to include potatoes.",
    "2 Eggs with Potatoes (without toast)": MEAT_CHOICE,
}
ROUNDED = ([], "The guide rounds carbs, fibre and sugars to 5 or 10 g, so they don't quite add up.")
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Peach, Mango and Pineapple Cora Cocktail": ROUNDED,
    "Sweet Peach Smoothie": ROUNDED,
    "Cappuccino Bowl": ROUNDED,
    "Kids Milk": ROUNDED,
}
# Rows whose calories can't be trusted: why.
LEFT_OUT = {
    "Mimosa (mocktail)": "prints 130 Calories, but its fat, carbs and protein add up to about 41",
    "Lunch Burger, Chicken Breast, with Potatoes and Salad":
        "repeats every value of the beef burger with poutine, and prints more Calories than the chicken burger with "
        "poutine",
}


def title(text):
    words = text.split()
    return " ".join(word if index and word in SMALL_WORDS else
                    re.sub(r"(^|[-(])([a-zà-ÿ])", lambda match: match[1] + match[2].upper(), word)
                    for index, word in enumerate(words))


def item_name(category, template, printed):
    """(name in the app, category, notes) for a printed name."""
    toast = "*" in printed
    plain = re.sub(r" \((?:GS|SG)\)", "", printed.replace("*", "")).replace("potaotes", "potatoes")
    notes = [TOAST] if toast else []
    choice = re.fullmatch(r"Choice(?: - | of )(.+)", plain)
    meat = choice[1] if choice else plain if category == "Extras" else ""
    if choice and meat.lower() not in MEATS:
        raise SystemExit(f"error: unknown choice {printed!r}")
    if plain == "Sweet'n savoury potatoes":
        return "Sweet'n Savoury Potatoes (side)", "Extras", notes
    if meat.lower() in MEATS:
        return f"{MEATS[meat.lower()]} (side)", "Extras", notes
    farmer = re.fullmatch(r"Farmer's breakfast (.+)", plain)
    burger = re.fullmatch(r"Lunch burger (beef patty|chicken breast|black bean patty) (?:with )?(.+)", plain)
    skillet = re.fullmatch(r"(Chicken and asparagus skillet) (potatoes and salad)", plain)
    egg = re.fullmatch(r"([12]) eggs? (.+?)( chocolate chip pancake)?", plain) if category == "Kids' Menu" else None
    if (category, plain) in NAMES:
        name = NAMES[category, plain]
    elif farmer:
        name = f"Farmer's Breakfast with {title(farmer[1])}"
    elif burger:
        name = f"Lunch Burger, {BURGERS[burger[1]]}, with {title(burger[2])}"
    elif skillet:
        name = f"{title(skillet[1])} with {title(skillet[2])}"
    elif egg:
        pancake = ", Chocolate Chip Pancake" if egg[3] else ""
        name = f"Kids {egg[1]} Egg{'s' * (egg[1] == '2')} with {title(egg[2])}{pancake} and Potatoes (without toast)"
        notes.append(KIDS_EGGS)
    elif category == "Bread" or re.search(r"bread \(1 slice\)", plain):
        name = title(plain).replace("Slice", "slice")
        if "(1 slice)" in name:
            name = name.replace("(1 slice)", "(1 slice, kids' menu)")
    else:
        plain = re.sub(r" - ?(?=Custard|Cocoa)", ", ", plain)
        rest = REST.search(plain)
        base = title(plain[:rest.start()] if rest else plain)
        rest = rest[1] if rest else ""
        rest = rest.replace("egg white option", "egg whites").replace("Cocoa-hazelnut", "Cocoa-Hazelnut")
        rest = re.sub(r" with (.*)", lambda match: f" with {title(match[1])}", rest)
        name = template.format(base, rest=rest)
    if toast:
        name += " (without the toast)" if name.endswith("Toast") else " (without toast)"
    if category == "Omelettes" and name != "Gigi Omelette":
        notes.append(OMELETTE)
    if category == "Feast to Share":
        notes.append(FEAST)
    if category == "Sweet'n Salty":
        notes.append(MEAT_CHOICE)
    if category == "Kids' Menu" and plain not in KIDS_DRINKS and "bread" not in plain:
        notes.append("The guide lists drinks separately.")
    if name in NOTES:
        notes.append(NOTES[name])
    return name, category, notes


def read_row(name, lines, shift):
    """The row's 13 cells as text, left to right."""
    cells, between = [None] * len(VALUES), []

    def place(text, middle):
        column = min(range(len(VALUES)), key=lambda index: abs(MIDDLES[index] + shift - middle))
        if abs(MIDDLES[column] + shift - middle) > 8 or cells[column] is not None:
            raise SystemExit(f"error: {name}: can't place {text!r} at {middle:.0f} of {lines}")
        cells[column] = text
        return column

    for line in lines:
        words = line.text.split()
        if len(words) == 1:
            place(words[0], line.center)
            continue
        first = place(words[0], line.x + len(words[0]) * DIGIT / 2)
        last = place(words[-1], line.x + line.width - len(words[-1]) * DIGIT / 2)
        between.append((first, last, words[1:-1]))
    for first, last, words in between:
        empty = [index for index in range(first + 1, last) if cells[index] is None]
        if words and len(empty) != len(words):
            raise SystemExit(f"error: {name}: {words} fit {len(empty)} columns: {lines}")
        for index, word in zip(empty, words):
            cells[index] = word
    if None in cells:
        raise SystemExit(f"error: {name}: a column is empty: {cells}")
    return cells


def split_name(line, shift):
    """[name line, values line]: PDFKit merges the first values into some
    names ("Strawberry Waffle 260"). The first of them is the calories."""
    match = re.fullmatch(r"(.+?) ([\d.]+(?: [\d.]+)*)", line.text)
    end = line.x + line.width
    if not match or end < NAMES_END:
        return [line]
    first = match[2].split()[0]
    start = MIDDLES[0] + shift - len(first) * DIGIT / 2
    if match[2] == first:
        start = end - len(first) * DIGIT
    return [Line(line.page, line.x, line.y, start - line.x, line.height, match[1]),
            Line(line.page, start, line.y, end - start, line.height, match[2])]


def read_rows(pdf_path):
    """[(heading, printed name, 13 texts)]"""
    everything = pdf_positioned_lines(pdf_path)
    rows, heading = [], None
    for page in PAGES:
        on_page = [line for line in everything if line.page == page]
        if not any(line.text.startswith(EDITION) for line in on_page):
            raise SystemExit(f"error: page {page} isn't from the edition {EDITION}")
        end = min((line.y for line in on_page if line.text == FOOTER), default=1000)
        lines = [line for line in on_page if HEADER_END < line.y < end and line.x < MARGIN]
        shift = min(line.x for line in lines) - 41
        lines = [part for line in lines for part in (split_name(line, shift) if line.x < NAMES_END else [line])]
        numbers = [line for line in lines if line.x > NAMES_END and re.fullmatch(r"[\d.]+(?: [\d.]+)*", line.text)]
        names = [line for line in lines if line.x < NAMES_END]
        used = set()
        for line in names:
            text = " ".join(line.text.replace("’", "'").split())
            if text == "and salad":
                continue
            wrapped = text == "Lunch burger black bean patty potaotes"
            if wrapped:
                text += " and salad"
            middle = line.y + line.height / 2 + (5 if wrapped else 0)
            beside = [number for number in numbers if abs(number.y + number.height / 2 - middle) < 4]
            if not beside:
                if text not in SECTIONS:
                    raise SystemExit(f"error: page {page}: {text!r} has no values and isn't a known heading")
                heading = text
                continue
            if used & {id(number) for number in beside}:
                raise SystemExit(f"error: page {page}: {text!r} shares its values with another row")
            used |= {id(number) for number in beside}
            rows.append((heading, text, read_row(text, beside, shift)))
        if len(used) != len(numbers):
            raise SystemExit(f"error: page {page}: values without a name")
    if len(rows) != ROWS:
        raise SystemExit(f"error: read {len(rows)} rows, expected {ROWS}")
    return rows


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped, printed_names, names = [], [], set(), set()
    for heading, printed, cells in read_rows(argv[1]):
        category, template = SECTIONS[heading]
        if printed in ("Orange juice", "Hot chocolate") and heading == "Refreshing beverages":
            category, template = SECTIONS["Beverages"]
        name, category, notes = item_name(category, template, printed)
        names.add(name)
        if name in LEFT_OUT:
            skipped.append(f"{name}: {LEFT_OUT[name]}")
            continue
        values = {column: exact_number(cell) for column, cell in zip(VALUES, cells)}
        warning = energy_warning(values)
        note = check_values(name, values, SOURCE_ERRORS)
        if warning and name not in SOURCE_ERRORS:
            raise SystemExit(f"error: {name}: {warning} Check the page and add it to SOURCE_ERRORS or LEFT_OUT")
        items.append(dict(category=category, item=name, note=" ".join(filter(None, [*notes, note])), **values))
    unknown = sorted((set(LEFT_OUT) | set(NOTES)) - names)
    if unknown:
        raise SystemExit(f"error: LEFT_OUT or NOTES lists rows the guide doesn't have: {unknown}")
    finish(items, skipped, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
