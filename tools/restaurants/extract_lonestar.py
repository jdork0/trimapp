#!/usr/bin/env python3
"""Extracts data/lonestar.csv from sources/lonestar.pdf, Lone Star Texas
Grill's 2026 nutritional guide (the Canadian chain, all in Ontario), dated
March 23, 2026 in its file name. The site's FAQ page links it.

Usage:
    python3 tools/restaurants/extract_lonestar.py \
        tools/restaurants/sources/lonestar.pdf tools/restaurants/data/lonestar.csv

One table over 5 pages: a name, a portion in grams (one is in mL) and 10
numbers per row, paired by their height on the page. ITEMS lists every row
under its heading, with the name the app shows, so a row that is added,
renamed or missing stops the script.

Many rows' calories don't match their fat, carbs and protein. For the main
dishes checked, they're the ones the online menu gives for the meal as served,
so the other values seem to be for less food (no side, no bun). It's rarely
certain which is wrong, so all are kept, with a note.
"""

import re
import sys
from collections import Counter

from common import check_values, exact_number, finish, pdf_positioned_lines

# The column headers and how often each piece is printed. Only the first
# table's are complete; the others' second lines are cut off.
UNITS = "(g) (Cal) (g) (g) (g) (mg) (mg) (g) (g) (g) (g)"
HEADERS = Counter({
    "Portion": 1, "Energ": 1, "Tot": 1, "Sat": 1, "Tran": 1, "Size": 1, "y": 1, "Fat": 2,
    "s Fat Chol Sodium Carbs Fiber": 1, "s Protein": 1, "Sugar": 12, UNITS: 12,
    "Portion Energ Tot Sat Tran": 11, "Chol Sodium Carbs Fiber Protein": 11,
})
FIELDS = ["serving_g", "kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg",
          "carbs_g", "fiber_g", "sugars_g", "protein_g"]
NUMBERS_X = 100  # names are left of this, numbers right of it

FAJITA_NOTE = "Tortillas, toppings and rice are listed separately."
STEAK_NOTE = ("The guide says this includes onion rings and broccoli but not the choice of side, yet the online menu "
              "gives the same calories with garlic mashed potatoes, so they may be counted in the calories.")
TEX_MEX_NOTE = "Includes southwest rice and saddle beans."
SIDE_NOTE = "The guide says this includes the choice of side, but {}, so only the calories may count it."
RIBS_NOTE = SIDE_NOTE.format("nearly all its carbs are sugar")
BURGER_NOTE = "The guide says this includes the choice of side, but its carbs are too low even for the bun, " \
              "so only the calories may count them."
WRAP_NOTE = "The guide says this includes the choice of side, but its carbs look too low for that."
KIDS_NOTE = "Doesn't include the choice of side."
TACOS_NOTE = ("Except for the calories, the values are about those of two single tacos. The calories are about three "
              "times one's, so they may count the side the menu serves with them.")

# Heading → (category, note on its items). The lines under a heading that
# explain it are in EXPLANATIONS.
HEADINGS = {
    "STARTERS": ("Starters", ""),
    "Salads & Bowls": ("Salads & Bowls", ""),
    "FAJITA BOWL": ("Salads & Bowls", ""),
    "Fajitas-": ("Fajitas", ""),
    "CLASSIC FAJITAS": ("Fajitas", FAJITA_NOTE),
    "CLASSIC FAJITA COMBOS": ("Fajitas", FAJITA_NOTE),
    "SPECIALTY FAJITAS": ("Fajitas", ""),
    "Tex-Mex": ("Tex-Mex", TEX_MEX_NOTE),
    "Tacos": ("Tacos", ""),
    "Southern Fried Chicken": ("Southern Fried Chicken", ""),
    "SIGNATURE SAUCES": ("Signature Sauces", ""),
    "STEAKS": ("Steaks", STEAK_NOTE),
    "Extras for Steaks": ("Steaks", ""),
    "CHOOSE YOUR SIDE": ("Sides", ""),
    "RIBS": ("Ribs", RIBS_NOTE),
    "BURGERS AND WRAPS": ("Burgers & Wraps", ""),
    "GRILLED BURGERS": ("Burgers & Wraps", BURGER_NOTE),
    "SOUTHERN SANDWICHES & WRAPS": ("Burgers & Wraps", WRAP_NOTE),
    "Kids": ("Kids", KIDS_NOTE),
    "Desserts": ("Desserts", ""),
}
EXPLANATIONS = [
    "(Una Fajitas include Peppers & Onions", "and Protein only)",
    "Includes southwest rice and saddle", "beans as side",
    "(Includes: onion rings/brocolli) **Does", "not include side choice",
    "(Includes: Choice of side and Ribs with", "sauce)",
    "(Include side choice)", "**Does not Include side choice",
]

UNA = "Una, peppers, onions and protein only"
DOS = "Dos, whole order, serves 2"
GRANDE = "Grande, whole order, serves 3"
RICE_AND_BEANS = "with southwest rice and saddle beans"
WITH_STEAK = "with onion rings and broccoli"

# Heading → {printed name: name in the app}, in the guide's order. The menu
# says an order of tacos is 2, which the guide's weights fit. The guide
# says "Serves 2" for Dos and "Serves 3" for Grande on the classic fajitas
# only; the combos and trios use the same two sizes.
ITEMS = {
    "STARTERS": {
        "ALLIGATOR BITES (Serves 2)": "Alligator Bites (whole order, serves 2)",
        "BANG BANG SHRIMP": "Bang Bang Shrimp (starter)",
        "CALAMARI-CRISPY-(Serves 2)": "Crispy Calamari (whole order, serves 2)",
        "CLASSIC QUESO & CHIPS (Serves 2-3)": "Classic Queso & Chips (whole order, serves 2-3)",
        "CRISPY MOZZERELLA-Buffalo (Serves 2)": "Crispy Mozzarella - Buffalo (whole order, serves 2)",
        "CRISPY MOZZERELLA-Nashville (Serves 2)": "Crispy Mozzarella - Nashville (whole order, serves 2)",
        "LONE STAR NACHOS (Serves 2-3)": "Lone Star Nachos (whole order, serves 2-3)",
        "ADD - GUACAMOLE": "Guacamole (starter add-on)",
        "TABLESIDE SMASHED GUACAMOLE (Serves 2)": "Tableside Smashed Guacamole (whole order, serves 2)",
        "CHIPS AND SALSA": "Chips and Salsa",
    },
    "Salads & Bowls": {
        "AVOCADO SALAD": "Avocado Salad",
        "AVOCADO LIME DRESSING": "Avocado Lime Dressing",
        "GRILLED CHICKEN CAESAR SALAD": "Grilled Chicken Caesar Salad",
        "TACO BEEF SALAD": "Taco Beef Salad",
        "ADD - GRILLED CHICKEN": "Grilled Chicken (salad add-on)",
        "ADD - SEASONED GROUND BEEF": "Seasoned Ground Beef (salad add-on)",
        "ADD - GRILLED STEAK": "Grilled Steak (salad add-on)",
        "ADD - CRISPY CHICKEN": "Crispy Chicken (salad add-on)",
    },
    "FAJITA BOWL": {
        "GRILLED CHICKEN": "Fajita Bowl - Grilled Chicken",
        "CRISPY CHICKEN": "Fajita Bowl - Crispy Chicken",
        "STEAK BOWL": "Fajita Bowl - Steak",
        "POBLANO CREMA": "Poblano Crema",
        "CITRUS CREMA": "Citrus Crema",
    },
    "Fajitas-": {},
    "CLASSIC FAJITAS": {
        "UNA - GRILLED CHICKEN": f"Grilled Chicken Fajitas ({UNA})",
        "UNA - BUFFALO CHICKEN": f"Buffalo Chicken Fajitas ({UNA})",
        "UNA - GRILLED STEAK": f"Grilled Steak Fajitas ({UNA})",
        "DOS - GRILLED CHICKEN (Serves 2)": f"Grilled Chicken Fajitas ({DOS})",
        "DOS - BUFFALO CHICKEN (Serve 2)": f"Buffalo Chicken Fajitas ({DOS})",
        "DOS - GRILLED STEAK (Serves 2)": f"Grilled Steak Fajitas ({DOS})",
        "GRANDE- GRILLED CHICKEN (Serves 3)": f"Grilled Chicken Fajitas ({GRANDE})",
        "GRANDE - BUFFALO CHICKEN (Serves 3)": f"Buffalo Chicken Fajitas ({GRANDE})",
        "GRANDE- GRILLED STEAK (Serves 3)": f"Grilled Steak Fajitas ({GRANDE})",
    },
    "CLASSIC FAJITA COMBOS": {
        "DOS - GRILLED CHICKEN & BUFFALO CHICKEN": f"Grilled Chicken & Buffalo Chicken Fajitas ({DOS})",
        "DOS - GRILLED STEAK & GRILLED CHICKEN": f"Grilled Steak & Grilled Chicken Fajitas ({DOS})",
        "DOS - GRILLED STEAK & BUFFALO CHICKEN": f"Grilled Steak & Buffalo Chicken Fajitas ({DOS})",
        "GRANDE- GRILLED CHICKEN & BUFFALO CHICKEN": f"Grilled Chicken & Buffalo Chicken Fajitas ({GRANDE})",
        "GRANDE - GRILLED STEAK & GRILLED CHICKEN": f"Grilled Steak & Grilled Chicken Fajitas ({GRANDE})",
        "GRANDE - GRILLED STEAK & BUFFALO CHICKEN": f"Grilled Steak & Buffalo Chicken Fajitas ({GRANDE})",
        "FAJITA TRIO- DOS": f"Fajita Trio ({DOS})",
        "FAJITA TRIO-GRANDE": f"Fajita Trio ({GRANDE})",
    },
    "SPECIALTY FAJITAS": {
        "GARLIC SHRIMP": "Garlic Shrimp Fajitas",
        "PORTOBELLO & HALLOUMI": "Portobello & Halloumi Fajitas",
        "TORTILLA FLOUR": "Flour Tortilla (with fajitas)",
        "LETTUCE WRAPS LEAF FILLET": "Lettuce Wraps, Leaf Fillet (with fajitas)",
        "PICO DE GALLO": "Pico de Gallo (with fajitas)",
        "SHREDDED CHEDDAR": "Shredded Cheddar (with fajitas)",
        "SHREDDED LETTUCE": "Shredded Lettuce (with fajitas)",
        "ADD ON RIBS": "Ribs (fajita add-on)",
        "CHIMICHURRI": "Chimichurri (with fajitas)",
        "GUACAMOLE": "Guacamole (with fajitas)",
        "JALAPENO RELISH": "Jalapeño Relish (with fajitas)",
        "PEPITA MOLE": "Pepita Mole (with fajitas)",
        "TEXAS RED SAUCE": "Texas Red Sauce (with fajitas)",
        "SOUR CREAM": "Sour Cream (with fajitas)",
        "SOUTHWEST RICE": "Southwest Rice (with fajitas)",
    },
    "Tex-Mex": {
        "BIG RIG BURRITO": f"Big Rig Burrito ({RICE_AND_BEANS})",
        "CHICKEN CHIMICHANGA": f"Chicken Chimichanga ({RICE_AND_BEANS})",
        "ENCHILADAS-TEXICAN CHICKEN": f"Enchiladas - Texican Chicken ({RICE_AND_BEANS})",
        "ENCHILADAS-BIRRIA BEEF": f"Enchiladas - Birria Beef ({RICE_AND_BEANS})",
    },
    "Tacos": {
        "BANG BANG SHRIMP TACOS": "Bang Bang Shrimp Tacos (order of 2)",
        "SINGLE- BANG BANG SHRIMP TACO": "Bang Bang Shrimp Taco (single)",
        "BIRRIA TACOS": "Birria Tacos (order of 2)",
        "SINGLE- BIRRIA TACO": "Birria Taco (single)",
        "CRISPY FISH TACOS": "Crispy Fish Tacos (order of 2)",
        "SINGLE- CRISPY FISH TACO": "Crispy Fish Taco (single)",
        "PORTOBELLO TACOS": "Portobello Tacos (order of 2)",
        "SINGLE-PORTOBELLO TACOS": "Portobello Taco (single)",
        "TEXICAN CHICKEN TACOS": "Texican Chicken Tacos (order of 2)",
        "SINGLE- TEXICAN CHICKEN TACO": "Texican Chicken Taco (single)",
        "BLACK BEAN AND CORN QUESADILLA": "Black Bean and Corn Quesadilla",
        "CHICKEN QUESADILLA": "Chicken Quesadilla",
        "STEAK QUESADILLA": "Steak Quesadilla",
        "BIRRIA-DILLA": "Birria-Dilla",
    },
    "Southern Fried Chicken": {
        "CRISPY CHICKEN FINGERS": "Crispy Chicken Fingers",
        "8 PC CHICKEN WINGS (Breaded)": "Breaded Chicken Wings (8 pieces)",
        "16PC CHICKEN WINGS (Breaded)": "Breaded Chicken Wings (16 pieces)",
    },
    "SIGNATURE SAUCES": {
        "HABANERO HOT": "Habanero Hot Sauce",
        "BUFFALO": "Buffalo Sauce",
        "HONEY HOT": "Honey Hot Sauce",
        "HONEY GARLIC": "Honey Garlic Sauce",
        "TEXAS BBQ": "Texas BBQ Sauce",
        "TEQUILA LIME BBQ": "Tequila Lime BBQ Sauce",
        "TEXAS SWEET AND SPICY": "Texas Sweet and Spicy Sauce",
        "NASHVILLE HOT AND MILD": "Nashville Hot and Mild Sauce",
        "DRY CAJUN": "Dry Cajun Seasoning",
        "PLUM SAUCE": "Plum Sauce",
        "RANCH DIP": "Ranch Dip",
    },
    "STEAKS": {
        "7OZ TOP SIRLOIN STEAK": f"7 oz Top Sirloin Steak ({WITH_STEAK})",
        "11OZ NEW YORK STRIP": f"11 oz New York Strip Steak ({WITH_STEAK})",
        "14OZ BONELESS BEEF RIB STEAK": f"14 oz Boneless Beef Rib Steak ({WITH_STEAK})",
    },
    "Extras for Steaks": {
        "SAUTEED GARLIC SHRIMP": "Sautéed Garlic Shrimp (steak add-on)",
        "SAUTEED GARLIC MUSHROOMS": "Sautéed Garlic Mushrooms (steak add-on)",
    },
    "CHOOSE YOUR SIDE": {
        "CAESAR SALAD": "Caesar Salad (side)",
        "FRIES": "Fries (side)",
        "GARLIC MASHED POTATO": "Garlic Mashed Potato (side)",
        "LOADED GARLIC MASHED POTATO": "Loaded Garlic Mashed Potato (side)",
        "CAESAR SALAD": "Caesar Salad (side)",
        "HOUSE SALAD": "House Salad (side)",
        "SEASONAL VEGETABLES": "Seasonal Vegetables (side)",
        "PICKLE SLAW": "Pickle Slaw (side)",
        "SADDLE BEANS": "Saddle Beans (side)",
        "SOUTHWEST RICE": "Southwest Rice (side)",
        "CURLY FRIES": "Curly Fries (side)",
        "SWEET POTATO FRIES": "Sweet Potato Fries (side)",
        "ONION RINGS": "Onion Rings (side)",
    },
    "RIBS": {
        "2/3 BBQ PORK BACK RIBS": "BBQ Pork Back Ribs (2/3 rack, with side)",
        "FULL RACK RIBS": "BBQ Pork Back Ribs (full rack, with side)",
        "RIBS & CHICKEN WINGS (Breaded)": "Ribs & Breaded Chicken Wings (with side)",
    },
    "BURGERS AND WRAPS": {},
    "GRILLED BURGERS": {
        "BIG SMASH": "Big Smash Burger (with side)",
        "CHEESE LOUISE": "Cheese Louise Burger (with side)",
        "BACON ME CRAZY": "Bacon Me Crazy Burger (with side)",
        "COWBOY BACON": "Cowboy Bacon Burger (with side)",
    },
    "SOUTHERN SANDWICHES & WRAPS": {
        "EL PASO WRAP": "El Paso Wrap (with side)",
        "NASHVILLE CHICKEN SANDWICH": "Nashville Chicken Sandwich (with side)",
    },
    "Kids": {
        "KIDS CHEESE QUESADILLA": "Kids Cheese Quesadilla (no side)",
        "KIDS CHICKEN QUESADILLA": "Kids Chicken Quesadilla (no side)",
        "KIDS CHICKEN FINGERS": "Kids Chicken Fingers (no side)",
        "KIDS-CHEESEBURGER": "Kids Cheeseburger (no side)",
        "KIDS FAJITAS-CHICKEN": "Kids Chicken Fajitas (no side)",
        "KIDS FAJITAS-STEAK": "Kids Steak Fajitas (no side)",
        "KIDS CHURROS": "Kids Churros",
        "KIDS FRUIT LOLLY": "Kids Fruit Lolly (50 mL)",
        "KIDS ICE CREAM": "Kids Ice Cream",
    },
    "Desserts": {
        "APPLE SIZZLER": "Apple Sizzler",
        "SENOR BROWNIE": "Señor Brownie",
        "CHURROS (4 pieces)": "Churros (4 pieces)",
        "CHURROS (8 pieces)": "Churros (8 pieces)",
        "DEEP FRIED ICE CREAM": "Deep Fried Ice Cream",
        "GUAVA CHEESECAKE": "Guava Cheesecake",
        "CHOCOLATE AND CARAMEL CHEESECAKE": "Chocolate and Caramel Cheesecake",
        "VANILLA ICE CREAM": "Vanilla Ice Cream",
    },
}
# Notes on single items, in place of their heading's.
NOTES = {
    "Garlic Shrimp Fajitas": f"The guide doesn't give the size. {FAJITA_NOTE}",
    "Portobello & Halloumi Fajitas": f"The guide doesn't give the size. {FAJITA_NOTE}",
    f"Chicken Chimichanga ({RICE_AND_BEANS})":
        "The guide says this includes southwest rice and saddle beans, but it has fewer carbs than those two sides "
        "alone, so only the calories may count them.",
    **{f"{name} Tacos (order of 2)": TACOS_NOTE for name in (
        "Bang Bang Shrimp", "Birria", "Crispy Fish", "Portobello", "Texican Chicken")},
    "Crispy Chicken Fingers": "The guide doesn't say if a side is included. The online menu gives the same calories "
                              "with a dip and a side.",
    "Ribs & Breaded Chicken Wings (with side)": SIDE_NOTE.format(
        "its carbs are no more than those of ribs and breaded wings"),
    "Kids Churros": "", "Kids Fruit Lolly (50 mL)": "", "Kids Ice Cream": "",
}
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Crispy Mozzarella - Nashville (whole order, serves 2)": (
        ["carbs_g"], "The guide prints 140 g of carbs, too many for its calories, and the Buffalo one has 43 g; "
                     "it's left empty."),
    f"Buffalo Chicken Fajitas ({GRANDE})": (
        ["sat_fat_g"], "The guide prints 2 g of saturated fat, less than the Dos size's 3 g; it's left empty."),
    "Bang Bang Shrimp Tacos (order of 2)": (
        ["fat_g", "sat_fat_g", "fiber_g"],
        "The guide prints 5 g of fat with 15 g of saturated fat, and 50 g of fibre against 3 g for one taco; "
        "they're left empty."),
    "Kids Churros": (
        ["sat_fat_g"], "The guide prints 11 g of saturated fat, more than its 10 g of fat; it's left empty."),
    "Churros (8 pieces)": (
        ["sat_fat_g"], "The guide prints 2 g of saturated fat, less than 4 pieces' 4 g; it's left empty."),
    "Deep Fried Ice Cream": (
        ["sugars_g", "protein_g"], "The guide prints 11 g of sugars and 60 g of protein, which look swapped; "
                                   "both are left empty."),
    # Any of the values could be the wrong one, so all are kept.
    "Birria Tacos (order of 2)": ([], "The guide prints 48 g of fat, three times a single taco's."),
    "Chocolate and Caramel Cheesecake": (
        [], "Except for the weight and calories, the guide prints the Guava Cheesecake's values, "
            "which may be a mistake."),
    "Loaded Garlic Mashed Potato (side)": (
        [], "The guide prints only 36 g more than for the plain one, but 37 g more fat and 32 g more protein, "
            "so some of them may be wrong."),
    f"Grilled Steak Fajitas ({UNA})": (
        [], "The guide prints the same calories as for grilled chicken, though the steak has far more fat, "
            "so they may be too low."),
}
MISMATCHES = 57  # how many items energy_note finds; a new edition changes it


def table_rows(lines):
    """(heading, printed name, cells) of every row, after checking and
    removing the column headers and the headings' explanations."""
    headers = Counter(line.text for line in lines if line.text in HEADERS)
    if headers != HEADERS:
        raise SystemExit(f"error: the column headers have changed: {headers}")
    explanations = [line.text for line in lines if line.text in EXPLANATIONS]
    if sorted(explanations) != sorted(EXPLANATIONS):
        raise SystemExit(f"error: the headings' explanations have changed: {explanations}")

    rows, heading, seen = [], None, []
    for line in lines:
        if line.text in HEADERS or line.text in EXPLANATIONS:
            continue
        if line.text in HEADINGS:
            heading = line.text
            seen.append(heading)
        # Rows are at least 14 points apart; the lines of one, at most 7.
        elif rows and rows[-1][0] == heading and rows[-1][1][0].page == line.page \
                and line.y - rows[-1][1][0].y < 8:
            rows[-1][1].append(line)
        else:
            rows.append((heading, [line]))
    if seen != list(HEADINGS):
        raise SystemExit(f"error: the headings are {seen}")

    for heading, row in rows:
        words = [line.text for line in row if line.x < NUMBERS_X]
        cells = " ".join(line.text for line in sorted(row, key=lambda line: line.x) if line.x >= NUMBERS_X).split()
        text = " ".join(" ".join(words).split())
        # A long name is one line with its numbers, sometimes all but the portion.
        match = re.fullmatch(r"(.+?)((?: \d+){%d})" % (len(FIELDS) - len(cells)), text) if len(cells) < 2 else None
        if match:
            text, cells = match.group(1), cells + match.group(2).split()
        yield heading, text, cells


def energy_note(values):
    """A note when the calories are far from 4 × (carbs + protein) + 9 × fat,
    by the same rule as build_restaurants.py's warning."""
    if "protein_g" not in values and "carbs_g" in values and "fat_g" in values:
        least = 4 * values["carbs_g"] + 9 * values["fat_g"]
        return (f"The guide prints {values['kcal']} Calories, but its fat and carbs alone add up to about {least}."
                if least > values["kcal"] + max(40, 0.2 * values["kcal"]) else "")
    if not {"fat_g", "carbs_g", "protein_g"} <= set(values):
        return ""
    total = 4 * (values["carbs_g"] + values["protein_g"]) + 9 * values["fat_g"]
    if abs(total - values["kcal"]) <= max(40, 0.2 * values["kcal"]):
        return ""
    return f"The guide prints {values['kcal']} Calories, but its fat, carbs and protein add up to about {total}."


def extract(lines):
    items, found, mismatches = [], [], 0
    for heading, text, cells in table_rows(lines):
        if text not in ITEMS.get(heading, {}):
            raise SystemExit(f"error: unknown item {text!r} under {heading!r}")
        found.append((heading, text))
        item = ITEMS[heading][text]
        category, note = HEADINGS[heading]
        if len(cells) != len(FIELDS):
            raise SystemExit(f"error: {item} has {len(cells)} cells: {cells}")
        volume = re.fullmatch(r"(\d+)ml", cells[0])
        values = dict(zip(FIELDS[1:], map(exact_number, cells[1:])))
        if volume:
            if not item.endswith(f"({volume.group(1)} mL)"):
                raise SystemExit(f"error: {item}: the portion is {cells[0]}")
        else:
            values["serving_g"] = exact_number(cells[0])
        problem = check_values(item, values, SOURCE_ERRORS)
        mismatch = energy_note(values)
        mismatches += bool(mismatch)
        notes = [NOTES.get(item, note), problem, mismatch]
        items.append(dict(category=category, item=item, note=" ".join(filter(None, notes)), **values))
    expected = [(heading, text) for heading, names in ITEMS.items() for text in names]
    if found != expected:
        raise SystemExit(f"error: missing or out of order: {sorted(set(expected) - set(found))}")
    names = {item["item"] for item in items}
    if not names >= set(NOTES):
        raise SystemExit(f"error: NOTES lists items the guide doesn't have: {sorted(set(NOTES) - names)}")
    if mismatches != MISMATCHES:
        raise SystemExit(f"error: {mismatches} items' calories don't match their other values, not {MISMATCHES}")
    return items


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    finish(extract(pdf_positioned_lines(argv[1])), [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
