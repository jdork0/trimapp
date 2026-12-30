#!/usr/bin/env python3
"""Extracts data/edojapan.csv from sources/edojapan.pdf, Edo Japan's
"Nutritional Information" (last updated 2026-12-14).

Usage:
    python3 tools/restaurants/extract_edojapan.py \
        tools/restaurants/sources/edojapan.pdf tools/restaurants/data/edojapan.csv

One text line per item: the name, then 11 numbers. Sushi is measured in
pieces, bubble tea in mL and side sauces in several units, so those go in the
name. The substitutions table is left out: its values are differences, many
of them negative. The guide says which tables leave out the sauce.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_lines

VALUES = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g",
          "sugars_g", "protein_g"]
NO_TERIYAKI = "Without teriyaki top sauce, which is listed separately."
NO_SAUCE = "Without sauce; sauces are listed separately."
# heading → (category, unit of the serving size, note)
SECTIONS = {
    "RICE MEALS": ("Rice Meals", "g", NO_TERIYAKI),
    "YAKISOBA MEALS": ("Yakisoba Meals", "g", NO_TERIYAKI),
    "BENTO CHOICES": ("Bento Choices", "g", NO_SAUCE),
    "POKE BOWLS": ("Poke Bowls", "g", NO_SAUCE),
    "SUSHI": ("Sushi", "pieces", NO_SAUCE),
    "SUSHI MEALS": ("Sushi Meals", "pieces", NO_SAUCE),
    "KIDS MEALS (Inc. Juice & Pocky)": ("Kids Meals", "g", NO_TERIYAKI),
    "KIDS MEALS (NO Juice & Pocky)": ("Kids Meals", "g", NO_TERIYAKI),
    "SIDES & SNACKS": ("Sides & Snacks", "g", NO_SAUCE),
    "RAMEN Serving Size": ("Ramen", "g", ""),
    "UPGRADES & EXTRAS": ("Upgrades & Extras", "g", NO_SAUCE),
    "COMMON SUBSTITUTIONS": (None, None, ""),
    "SIDE SAUCES Serving Size Calories": ("Side Sauces", "text", ""),
    "BUBBLE TEA Serving Size": ("Bubble Tea", "mL", ""),
}
ROWS = 103  # items in the guide, without the substitutions

NAMES = {
    "Teriyaki Chicken": "Teriyaki Chicken Rice Meal",
    "Sukiyaki Beef": "Sukiyaki Beef Rice Meal",
    "Fresh Grilled Vegetables": "Fresh Grilled Vegetables Rice Meal",
    "Sizzling Shrimp": "Sizzling Shrimp Rice Meal",
    "Hawaiian Chicken": "Hawaiian Chicken Rice Meal",
    "Tofu Teriyaki": "Tofu Teriyaki Rice Meal",
    "Chicken & Beef": "Chicken & Beef Rice Meal",
    "Chicken & Shrimp": "Chicken & Shrimp Rice Meal",
    "Beef & Shrimp": "Beef & Shrimp Rice Meal",
    "Orange Chicken": "Orange Chicken Rice Meal",
    "Add 6 Shrimp": "6 Shrimp (add-on)",
    "Add Asian Veg": "Asian Veg (add-on)",
    "Add Mushroom": "Mushroom (add-on)",
    "Add Tofu": "Tofu (add-on)",
    "Double Beef": "Double Beef (add-on)",
    "Double Chicken": "Double Chicken (add-on)",
    "Teriyaki Top Sauce (per 1 Scoop)": "Teriyaki Top Sauce (1 scoop, 2 fl oz)",
    "Citrus & Soy Poke Dressing Sauce": "Citrus & Soy Poke Dressing (1.75 oz)",
}
# A side sauce's serving: the printed text → grams, when that's what it is.
GRAMS = {"1.75 oz (50 gr)": 50, "111 g": 111}

BOWL_ERROR = "The guide prints {} Calories, but its fat, carbs and protein add up to about {}."
# Two fifths of the five gyoza in Sides & Snacks plus the gyoza sauce give
# exactly this row's calories and sodium, whatever its heading says.
GYOZA = "2 Gyoza (bento choice)"
GYOZA_NOTE = "Includes the gyoza sauce, going by its calories and sodium."
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Tofu Teriyaki Rice Meal": (
        ["fat_g"], "The guide prints 0.6 g of fat, less than the 2.1 g of saturated fat; it's left empty."),
    "Tofu (add-on)": (
        ["fat_g"], "The guide prints 0 g of fat, but 2 g of saturated fat and 198.4 Calories; the fat is left empty."),
    "Brown Sugar Milk Tea (700 mL)": (
        ["fat_g"], "The guide prints 0 g of fat, but 12 g of saturated fat; the fat is left empty."),
    "Classic Milk Tea (700 mL)": (
        ["fat_g"], "The guide prints 0 g of fat, but 12 g of saturated fat; the fat is left empty."),
    "Taro Bubble Tea (700 mL)": (
        ["fat_g"], "The guide prints 5.4 g of fat, less than the 11.6 g of saturated fat; it's left empty."),
    "Kids Sushi Meal (without juice & Pocky, 10 pieces)": (
        ["cholesterol_mg"], "The guide prints a negative cholesterol; it's left empty."),
    "Citrus & Soy Poke Dressing (1.75 oz)": (
        ["carbs_g"], "The guide prints 35 g of carbs, too much for 60 Calories; it's left empty."),
    "Plum Sauce": (
        ["serving_g"], "The guide says 111 g, too much for 20 Calories and 5 g of carbs, so the weight is left empty."),
    GYOZA: ([], GYOZA_NOTE),
    "Chicken & Beef Ramen": (
        [], "The guide prints 570 mg of sodium; the other ramens have 2,476 to 3,206 mg."),
    "Spicy Dynamite Poke Bowl": ([], BOWL_ERROR.format(590, 724)),
    "Tropical Tuna Poke Bowl": ([], BOWL_ERROR.format(500, 626)),
    "Spicy Tuna Poke Bowl": ([], BOWL_ERROR.format(590, 713)),
    "Saucy Chicken Poke Bowl": ([], BOWL_ERROR.format(570, 694)),
    "Dynamite Poke Bowl": ([], BOWL_ERROR.format(580, 715)),
    "Chili Garlic Sauce (1 fl oz)": ([], "The guide prints 0 for every value."),
}
# Rows whose calories can't be trusted: why.
LEFT_OUT = {
    "Noodles, Yakisoba (meal size 7oz)":
        "prints 569.5 Calories for 198 g, but the 396 g side has 800.3, and swapping them for rice adds up to 400",
}


def item_name(name, section, unit, serving):
    name = NAMES.get(name, name)
    if unit == "pieces":
        name = re.sub(r" - \d+$", "", name)
    if section.startswith("KIDS"):
        juice = "without" if "(NO" in section else "with"
        return f"{name} ({juice} juice & Pocky{f', {serving} pieces' if 'Sushi' in name else ''})"
    if section == "POKE BOWLS":
        return f"{name} Poke Bowl"
    if unit in ("pieces", "mL"):
        return f"{name} ({serving} {unit})"
    if section == "SIDES & SNACKS":
        return re.sub(r" - (\d+)$", lambda match: f" ({match[1]} piece{'s' * (match[1] != '1')})", name)
    if unit == "text" and serving not in GRAMS and "(" not in name:
        return f"{name} ({serving.replace('floz', 'fl oz')})"
    return name


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped, section, count = [], [], None, 0
    number = r"(-?[\d,]+\.\d+)"
    for line in pdf_lines(argv[1]):
        if line in SECTIONS:
            section = line
            continue
        match = re.fullmatch(rf"(.+?) {' '.join([number] * len(VALUES))}", line)
        if not match:
            if len(re.findall(r"\d\.\d", line)) > 3:
                raise SystemExit(f"error: can't read {line!r}")
            continue
        category, unit, section_note = SECTIONS[section]
        if category is None:
            continue
        count += 1
        serving_pattern = r"(.+?) ([\d.]+ ?(?:fl ?oz|g|mL|oz \(50 gr\)))" if unit == "text" else r"(.+) ([\d.]+)"
        name, serving = re.fullmatch(serving_pattern, match[1]).groups()
        if unit != "text":
            serving = exact_number(serving)
        elif serving == "0.5 floz":
            serving = "0.5 fl oz"
        if name in LEFT_OUT:
            skipped.append(f"{name}: {LEFT_OUT[name]}")
            continue
        item = item_name(name, section, unit, serving)
        texts = dict(zip(VALUES, match.groups()[1:]))
        negative = [column for column, text in texts.items() if text.startswith("-")]
        if any(column not in SOURCE_ERRORS.get(item, ([],))[0] for column in negative):
            raise SystemExit(f"error: {item}: negative {negative}")
        values = {column: None if column in negative else exact_number(text) for column, text in texts.items()}
        if unit == "g" and "Sushi" not in name:
            values["serving_g"] = serving
        elif serving in GRAMS:
            values["serving_g"] = GRAMS[serving]
        note = check_values(item, values, SOURCE_ERRORS)
        warning = energy_warning({**dict.fromkeys(("protein_g", "carbs_g", "fat_g")), **values})
        if warning and item not in SOURCE_ERRORS:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        if item == GYOZA:
            section_note = ""
        items.append(dict(category=category, item=item, note=" ".join(filter(None, [section_note, note])), **values))
    if count != ROWS:
        raise SystemExit(f"error: read {count} rows, expected {ROWS}")
    finish(items, skipped, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
