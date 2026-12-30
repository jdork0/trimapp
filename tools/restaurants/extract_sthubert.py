#!/usr/bin/env python3
"""Extracts data/sthubert.csv from sources/sthubert.html, the English
nutrition page of st-hubert.com as a browser received it.

Usage:
    python3 tools/restaurants/extract_sthubert.py \
        tools/restaurants/sources/sthubert.html tools/restaurants/data/sthubert.csv

The page is built like East Side Mario's; recipe_pages.py reads it and says
what SECTIONS, NAMES, SOURCE_ERRORS and LEFT_OUT hold. Its values differ:

- Some items lack a value, which stays empty.
- Calcium and iron have a percent sign. Items whose weight is printed with
  its unit twice ("198 g g") do give a percent of the daily value. The others
  mix percents with milligrams (a wrap with "233%" of calcium) and nothing
  says which is which, so theirs are left out, as are MILLIGRAMS'.
- Potassium is left out: it is 0 mg for fries and 8 mg for half a chicken.

Some English names are wrong or repeat. NAMES corrects them from the French
page (https://www.st-hubert.com/fr/nutritional.html), which has the same ids
and values: it names each sundae topping, and says 10 pieces for the larger
crispy ribs. The French page has the same misprints as SOURCE_ERRORS.
"""

import re
import sys

from common import exact_number
from extract_eastsidemarios import VALUES
from recipe_pages import run

NO_SIDE = "Without a side."
NO_PROTEIN = "Without the added protein, which is listed separately."
NO_MEAT = "Without meat, which is listed separately."

SECTIONS = {
    ("Sides", None): ("Sides", "side", ""),
    ("Soups without (saltine soup crackers)", None): ("Soups", None, "Without saltine crackers."),
    ("Autumn Menu", None): ("Autumn Menu", None, ""),
    ("Burgers, Sandwichs & Wraps (without side)", None): ("Burgers, Sandwiches & Wraps", None, NO_SIDE),
    ("Classics (without sides)", None): ("Classics", None, NO_SIDE),
    ("Condiments, Sauces and Dressings", None): ("Condiments, Sauces and Dressings", None, ""),
    ("Desserts", None): ("Desserts", None, ""),
    ("Appetizers", None): ("Appetizers", None, ""),
    ("Vegetarian (without side)", None): ("Vegetarian", None, NO_SIDE),
    ("Kid's Menu (without side)", None): ("Kid's Menu", "kids", NO_SIDE),
    ("Kid's Menu, Desserts", None): ("Kid's Menu, Desserts", "kids", ""),
    ("Holiday Feast (Without side)", None): ("Holiday Feast", None, NO_SIDE),
    ("Chicken (without side)", None): ("Chicken", None, NO_SIDE),
    ("Salads", None): ("Salads", None, NO_PROTEIN),
    ("ST-HUBERT BOWLS (PROTÉIN TO CHOICE)", None): ("St-Hubert Bowls", None, NO_PROTEIN),
    ("PROTÉIN TO CHOICE - SALADS & BOWLS", None):
        ("Protein for Salads & Bowls", "for a salad or bowl", ""),
    ("Ribs, Sausages & Steak (without side)", None): ("Ribs, Sausages & Steak", None, NO_SIDE),
    ("Nashville spicy fillets (without side)", None): ("Nashville Spicy Fillets", None, NO_SIDE),
    ("Fish & Seafood (without side)", None): ("Fish & Seafood", None, NO_SIDE),
    ("Econo Meal (without side)", None): ("Econo Meal", None, NO_SIDE),
    ("NEW LUNCH EXCLUSIVE MENU (WITHOUT SIDE)", None): ("Lunch Exclusive Menu", None, NO_SIDE),
    ("Charlevoix Casino (without side)", None): ("Charlevoix Casino", None, NO_SIDE),
    ("Breakfast Gaspé (without side)", None): ("Breakfast Gaspé", None, NO_SIDE),
    ("Breakfast Gaspé - Small Extras", None): ("Breakfast Gaspé - Small Extras", "breakfast extra", ""),
    ("Breakfast Madrid (without side)", None): ("Breakfast Madrid", None, NO_SIDE),
}

SUNDAE = "Build your own sundae - Vanilla ice cream"
ONE_EGG, TWO_EGGS = "1 Egg (poached or sunny-side up)", "2 Eggs (poached or sunny-side up)"
NAMES = {
    "SOUPES-1": ("Saltine soup crackers", "Saltine crackers"),
    "SOUPES-2": ("Cream of chicken", "Cream of chicken soup"),
    "SOUPES-3": ("Chicken noodle", "Chicken noodle soup"),
    "CONDSAUCEVIN-28": ("Soja sauce Kikkoman", "Kikkoman soy sauce"),
    "ENTREE-11": ("Crispy ribs (5 pcs)", "Crispy ribs (10 pcs)"),
    "ENTREE-14": ("St-Hubert Caesar salad", "St-Hubert Caesar salad (appetizer)"),
    "ENTREE-16": ("House salad", "House salad (appetizer)"),
    "ENFANT_DESS-8": (SUNDAE, "Vanilla ice cream (kids sundae)"),
    "ENFANT_DESS-9": (SUNDAE, "Strawberry coulis (kids sundae topping)"),
    "ENFANT_DESS-10": (SUNDAE, "Chocolate fudge sauce (kids sundae topping)"),
    "ENFANT_DESS-11": (SUNDAE, "Sugar cream sauce (kids sundae topping)"),
    "ENFANT_DESS-12": (SUNDAE, "Chocolate pearls (kids sundae topping)"),
    "ENFANT_DESS-13": (SUNDAE, "Mini M&M's (kids sundae topping)"),
    "ENFANT_DESS-14": (SUNDAE, "Rainbow sprinkles (kids sundae topping)"),
    "POULET-20": ("Spicy asian rotisseire chicken - Double leg", "Spicy Asian rotisserie chicken – Double leg"),
    "POULET-21": ("Spicy asian rotisseire chicken - Leg", "Spicy Asian rotisserie chicken – Leg"),
    "POULET-22": ("Spicy asian rotisseire chicken - Half chicken", "Spicy Asian rotisserie chicken – Half chicken"),
    "POULET-23": ("Spicy asian rotisseire chicken Breast", "Spicy Asian rotisserie chicken – Breast"),
    "SALADES-4": ("St-Hubert Caesar (Protein to choice)", "St-Hubert Caesar salad (main size)"),
    "SALADES-18": ("House salad (Protein to choice)", "House salad (main size)"),
    "SALADES-20": ("Bangkok (Protein to choice)", "Bangkok salad"),
    "POISFDM-5": ("(2 un) Shrimp brochette (Original)", "Shrimp brochettes – Original (2)"),
    "POISFDM-6": ("(2 un) Shrimp brochette (Tikka Masala)", "Shrimp brochettes – Tikka masala (2)"),
    "POISFDM-7": ("(2 un) Shrimp brochette (Piri-Piri)", "Shrimp brochettes – Piri-piri (2)"),
    "DéjeunerMadrid-6": ("Breakfast taters potatoes (portion)", "Breakfast potatoes (Madrid)"),
    "DéjeunerGaspé-20": ("Wrap Lunch", "Breakfast wrap (Gaspé)"),
    "DéjeunerGaspé-9": ("Classic (2) Egg Poached/Mirror (without meats - see Small Extras)", TWO_EGGS),
    "DéjeunerGaspé-10": ("Brunch Plate (2) Egg Poached/Mirror (without meats - see Small Extras)", TWO_EGGS),
    "DéjeunerGaspé-petits-extras6": ("Spread 2 units ( Strawberries, Rasberries, orange marmelade)",
                                     "Strawberry, raspberry or marmalade spread (2)"),
}
# Two breakfast ids are used twice.
for printed in ("Classic (1) Egg Poached/Mirror (without meats - see Small Extras)", "(1) Egg"):
    NAMES[f"DéjeunerGaspé-8: {printed}"] = (printed, ONE_EGG)

# Spelling and leftovers in other names.
TIDY = [(" (Protein to choice)", ""), (" - NEW", ""), ("mapple", "maple"), ("Mapple", "Maple"), ("brest", "breast"),
        ("chocolat sauce", "chocolate sauce"), ("’", "'"),
        ("spicy asian", "spicy Asian")]
REMARKS = [(re.compile(r" \(without choice of meat - see Small Extras\)"), lambda match: NO_MEAT)]

# "198 g g" items that give calcium and iron in milligrams all the same: the
# coleslaw's 37%, the sauce's 10% with 0.26%, and the meat pie's 14% with 2.3%.
MILLIGRAMS = {"Creamy coleslaw", "Classic sauce", "Mini meat pie"}

# Items the page prints wrong or doubtfully: (columns left empty, note).
FAT = "The page prints {} g of fat, more than the serving weighs; it's left empty."
SOURCE_ERRORS = {
    "Rotisserie chicken quesadillas": (["fat_g"], FAT.format(502)),
    "Spicy Asian rotisserie chicken – Double leg": (["fat_g"], FAT.format(405)),
    "Spicy Asian rotisserie chicken – Half chicken": (["fat_g"], FAT.format(419)),
    "Spicy Asian rotisserie chicken – Breast":
        (["sat_fat_g"], "The page prints 45 g of saturated fat but 19 g of fat; the saturated fat is left empty."),
    "Loaded nachos (1/4 serving)":
        (["trans_fat_g"], "The page prints 5 g of trans fat, but 0.5 g for the same nachos with chicken; it's left "
                          "empty."),
    "Crispy ribs (10 pcs)":
        ([], "The page prints 6474 mg of sodium, almost 7 times that of 5 pieces, so this may include a sauce."),
    "Grilled Cheese":
        (["carbs_g"], "The page prints 4 g of carbs, too few for its bread and its Calories; it's left empty."),
    "Pure Maple Syrup (breakfast extra)":
        (["carbs_g"], "The page prints 0 g of carbs but 26 g of sugars; the carbs are left empty."),
    "BBQ Sandwich": ([], "The page prints 7.4 g of carbs, so its values may not count the bread."),
    "Butter chicken & Pinsa bread":
        ([], "The page prints 16 g of carbs, which is little for a dish with bread; the Calories are about 90 more "
             "than its fat, carbs and protein add up to."),
    "Belgian Waffle with caramelized apples":
        ([], "The page prints 65 mg of sodium, but 634 mg for the waffle with berries."),
}
# Small servings whose rounded values add up to slightly more than their weight.
SOURCE_ERRORS.update(dict.fromkeys(["Saltine crackers", "Honey sauce, cup", "Rainbow sprinkles (kids sundae topping)",
                                    "Mini M&M's (kids sundae topping)"], ([], "")))

LEFT_OUT = {
    "10012A-4": "it prints 155 Calories with 25 g of fat; its fat, carbs and protein add up to about 400",
}


def values_of(entry):
    """{column: number}, without the values the page lacks, potassium, and
    calcium and iron that may be in milligrams."""
    columns = {name: (column, unit) for name, column, unit in VALUES}
    order = [name for name, _, _ in VALUES]
    labels = [name for name, _ in entry["values"]]
    if labels != [name for name in order if name in labels] or not {"Calories", "Fat", "Protein"} <= set(labels):
        raise SystemExit(f"error: {entry['name']} has the values {entry['values']}")
    printed = dict(entry["values"])
    percents = printed.get("Serving Size", "").endswith(" g g") and entry["name"] not in MILLIGRAMS
    values = {}
    for name, text in printed.items():
        column, unit = columns[name]
        if name in ("Calcium", "Iron"):
            match, column = re.fullmatch(r"([\d.]+)%{1,2}", text), column.replace("_mg", "_dv")
        elif name == "Serving Size":
            match = re.fullmatch(r"([\d.]+) ?g(?: g)?", text)
        else:
            match = re.fullmatch(rf"([\d.]+) {unit}", text)
        if not match:
            raise SystemExit(f"error: {entry['name']}: can't read {name} {text!r}")
        if name == "Potassium" or (name in ("Calcium", "Iron") and not percents):
            continue
        values[column] = exact_number(re.sub(r"^\.", "0.", match[1]))
    return values


def allergens_of(text):
    """"ALLERGENS: Contains Milk, Soy." → "Milk, Soy". Some lack "Contains"
    or the period, and "None" is left empty, like items without a statement."""
    match = re.fullmatch(r"(?:ALLERGENS: (?:Contains )?(.+?)\.?)?", text)
    if not match:
        raise SystemExit(f"error: can't read the allergens {text!r}")
    return "" if match[1] in (None, "None") else match[1]


def tidy(name):
    for old, new in TIDY:
        name = name.replace(old, new)
    return re.sub(r" ?\((\d) ?un\)", r" (\1)", name).rstrip("*").strip()


if __name__ == "__main__":
    run(sys.argv, __doc__, SECTIONS, NAMES, SOURCE_ERRORS, LEFT_OUT,
        values_of=values_of, allergens_of=allergens_of, tidy=tidy, remarks=REMARKS)
