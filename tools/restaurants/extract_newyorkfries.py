#!/usr/bin/env python3
"""Writes data/newyorkfries.csv from New York Fries' "Nutritional
Information" (last updated Aug. 20, 2026), saved as sources/newyorkfries.pdf.

Usage:
    python3 tools/restaurants/extract_newyorkfries.py \
        tools/restaurants/sources/newyorkfries.pdf tools/restaurants/data/newyorkfries.csv

The PDF has no text: every letter is a drawn shape. TABLES was typed from the
pages, and pdfocr.swift reads the same pages, so the script can compare the
two. It stops when text that was recognized in a row isn't in the typed row,
in the same order, or when a typed value other than a single digit wasn't
recognized (recognition skips many single digits, mostly zeros). CONFIRMED
lists what was recognized wrong and checked on the page.

The site refuses scripts, so save the PDF from a browser.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

# After the name, serving and serving size: the values, in the page's order.
COLUMNS = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "carbs_g", "fiber_g", "sugars_g", "protein_g",
           "cholesterol_mg", "sodium_mg", "potassium_mg", "calcium_mg", "iron_mg"]

# category → rows: name | serving | serving size | values | allergens
TABLES = {
    "Fries": """
Fries, Snack | 1 each | 170 g | 490 25 2 0.1 61 5 1 6 0 50 1400 50 1.75 |
Fries, Regular | 1 each | 312 g | 900 46 4 0.1 111 10 1 11 0 85 2550 100 3 |
Fries, Large | 1 each | 397 g | 1150 58 5 0.2 142 13 2 15 0 110 3200 125 4 |
""",
    "Poutine": """
Classic Poutine, Snack | 1 each | 395 g | 890 52 20 0.1 77 5 3 27 85 1160 1500 850 2 | Milk, Soy, Sulphites
Classic Poutine, Regular | 1 each | 600 g | 1420 81 28 0.2 132 10 4 39 115 1510 2650 1150 3.5 | Milk, Soy, Sulphites
Classic Poutine, Large | 1 each | 811 g | 1920 111 42 0.2 171 13 6 56 170 2160 3450 1650 4.5 | Milk, Soy, Sulphites
Nacho Fries, Snack | 1 each | 318 g | 600 29 4.5 0.2 76 6 7 9 10 770 1700 125 2.25 | Milk
Nacho Fries, Regular | 1 each | 523 g | 1040 50 7 0.3 133 12 11 15 10 1160 3000 200 4 | Milk
Nacho Fries, Large | 1 each | 685 g | 1340 65 9 0.4 171 15 14 20 20 1540 3850 300 5 | Milk
Butter Chicken Poutine, Snack | 1 each | 381 g | 900 50 18 0.2 75 7 5 35 70 980 1700 600 2.25 | Milk
Butter Chicken Poutine, Regular | 1 each | 589 g | 1470 81 26 0.3 130 12 7 51 105 1320 2950 900 4 | Milk
Butter Chicken Poutine, Large | 1 each | 769 g | 1990 112 40 0.4 167 15 9 71 165 1790 3750 1400 5 | Milk
Bacon Double Cheese Poutine, Snack | 1 each | 294 g | 790 44 15 0.1 73 5 4 22 65 740 1600 600 1.75 | Milk
Bacon Double Cheese Poutine, Regular | 1 each | 498 g | 1340 75 23 0.2 130 10 6 36 95 1120 2900 900 3.5 | Milk
Bacon Double Cheese Poutine, Large | 1 each | 703 g | 1870 105 36 0.2 173 13 9 54 155 1790 3800 1450 4.5 | Milk
Chili Cheese Fries, Snack | 1 each | 286 g | 620 32 6 0.3 72 6 5 11 25 430 1600 125 2.5 | Milk, Soy
Chili Cheese Fries, Regular | 1 each | 486 g | 1080 55 8 0.4 129 11 8 19 30 720 2850 175 4.5 | Milk, Soy
Chili Cheese Fries, Large | 1 each | 672 g | 1420 72 11 0.5 169 15 12 27 45 1090 3700 250 6.5 | Milk, Soy
Chili Fries, Snack | 1 each | 295 g | 640 34 6 0.4 71 7 5 14 30 420 1600 100 3.5 | Milk, Soy
Chili Fries, Regular | 1 each | 469 g | 1080 56 9 0.5 124 12 7 21 35 580 2800 150 5.5 | Milk, Soy
Chili Fries, Large | 1 each | 611 g | 1390 73 12 0.5 159 16 9 28 50 770 3550 200 7 | Milk, Soy
Chili Poutine, Snack | 1 each | 325 g | 900 54 21 0.2 72 7 3 31 95 710 1600 800 3 | Milk, Soy
Chili Poutine, Regular | 1 each | 534 g | 1460 85 29 0.3 128 12 5 45 130 1010 2800 1100 5 | Milk, Soy
Chili Poutine, Large | 1 each | 716 g | 1890 109 37 0.5 166 16 8 59 170 1410 3650 1400 7 | Milk, Soy
The Works, Snack | 1 each | 269 g | 620 33 6 0.3 70 6 4 12 25 440 1600 100 2.5 | Milk, Soy
The Works, Regular | 1 each | 477 g | 1090 56 9 0.4 128 11 8 21 35 810 2900 175 4.5 | Milk, Soy
The Works, Large | 1 each | 642 g | 1430 74 12 0.5 166 15 11 28 50 1160 3750 250 6 | Milk, Soy
Veggie Fries, Snack | 1 each | 268 g | 580 30 4.5 0.2 71 6 5 8 15 370 1600 125 1.75 | Milk
Veggie Fries, Regular | 1 each | 445 g | 1010 51 7 0.3 126 10 7 13 15 560 2850 175 3.5 | Milk
Veggie Fries, Large | 1 each | 580 g | 1300 65 9 0.4 162 13 9 17 25 750 3650 225 4 | Milk
Flamin' Bacon Fries, Snack | 1 each | 228 g | 720 48 6 0.1 65 6 3 9 20 720 1450 75 1.75 | Egg, Mustard, Soy
Flamin' Bacon Fries, Regular | 1 each | 420 g | 1350 91 12 0.3 119 11 6 16 40 1320 2650 125 3.5 | Egg, Mustard, Soy
Flamin' Bacon Fries, Large | 1 each | 556 g | 1820 126 17 0.4 153 14 9 20 60 1890 3350 150 4.5 | Egg, Mustard, Soy
Truffle Fries, Snack | 1 each | 207 g | 670 43 6 0.4 62 6 1 9 20 330 1400 125 1.75 | Egg, Milk, Mustard
Truffle Fries, Regular | 1 each | 384 g | 1250 82 12 1 114 11 3 16 35 650 2550 225 3.5 | Egg, Milk, Mustard
Truffle Fries, Large | 1 each | 534 g | 1750 116 17 1.5 155 15 4 23 55 960 3500 300 4.5 | Egg, Milk, Mustard
Triple Cheese Poutine, Snack | 1 each | 292 g | 740 43 14 0.5 71 6 3 21 60 700 1600 550 1.75 | Milk
Triple Cheese Poutine, Regular | 1 each | 498 g | 1280 73 22 0.5 127 10 5 34 90 1070 2850 850 3.5 | Milk
Triple Cheese Poutine, Large | 1 each | 676 g | 1760 103 35 1 164 13 7 51 150 1600 3700 1300 4.5 | Milk
Triple Cheese Poutine with Queso, Snack | 1 each | 292 g | 740 43 14 0.5 71 6 4 21 60 700 1600 550 2 | Milk
Triple Cheese Poutine with Queso, Regular | 1 each | 498 g | 1290 73 22 0.5 128 10 6 34 90 1070 2850 850 3.5 | Milk
Triple Cheese Poutine with Queso, Large | 1 each | 676 g | 1770 103 35 1 164 13 8 52 145 1600 3700 1300 4.5 | Milk
""",
    "Sauces & Dips": """
Gravy | 1 each | 105 g | 45 1 0.5 0 8 0 2 1 0 520 30 30 0.1 | Milk, Soy, Sulphites
Cheese Sauce | 1 each | 89 g | 60 1 0.3 0 13 0 4 1 5 450 225 50 0.1 | Milk
Chipotle Aioli | 1 each | 40 g | 270 29 4.5 0.1 2 0 1 0.5 20 290 20 0 0.1 | Egg, Mustard
Sour Cream | 1 each | 89 g | 140 12 7 0.4 5 0 3 2 40 65 100 75 0 | Milk
Queso | 1 each | 89 g | 60 0.5 0.4 0 13 0 4 1 0 450 225 50 0.1 | Milk
Truffle Aioli | 1 each | 42 g | 220 24 4 0.4 1 0 1 0.4 15 310 20 0 0.1 | Egg, Mustard
""",
    "Hot Dog": """
Hot Dog with Bun | 1 each | 184 g | 420 20 7 0.3 39 2 2 22 90 1370 300 150 4.5 | Soy, Wheat
Hot Dog without Bun | 1 each | 113 g | 230 16 6 0.3 6 1 0 16 90 1090 200 100 1.75 |
""",
    "Extras": """
Chili | 1 ladle | 28 g | 30 1.5 0.5 0 2 0 1 2 5 105 50 10 0.5 | Soy
Butter Chicken | 1 ladle | 38 g | 45 2 1 0 3 0 1 4 5 160 75 10 0.2 | Milk
Cheese Curds | 1/2 scoop | 28 g | 100 9 6 0.2 1 0 0 7 30 170 30 225 0 | Milk
Gravy | 1 pump | 35 g | 15 0.3 0.2 0 3 0 1 0.2 0 170 10 10 0 | Milk, Soy, Sulphites
Salsa | 1 ladle | 28 g | 10 0 0 0 2 0 1 0.4 0 210 75 10 0.2 |
Sour Cream | 1 ounce | 28 g | 45 4 2 0.1 2 0 1 1 10 20 30 20 0 | Milk
Tomatoes | 1 tbsp | 7 g | 1 0 0 0 0 0 0 0.1 0 0 20 0 0 |
Green Onions | 1 tbsp | 6 g | 2 0 0 0 0 0 0 0.1 0 1 20 0 0.1 |
Bacon Pieces | 1 tsp | 3 g | 15 1 0.3 0 0 0 0 1 0 55 10 0 0 |
Chipotle Aioli | 1 ounce | 28 g | 190 20 3.5 0.1 1 0 1 0.3 15 200 10 0 0.1 | Egg, Mustard
Cheese Sauce | 1 pump | 30 g | 20 0.3 0.1 0 4 0 1 0.4 0 150 75 20 0 | Milk
Queso | 1 ounce | 30 g | 20 0.2 0.1 0 4 0 1 0.5 0 150 75 20 0 | Milk
Truffle Aioli | 1 ounce | 28 g | 140 16 2.5 0.3 1 0 1 0.3 10 210 10 0 0.1 | Egg, Mustard
Parmesan Cheese | 1 tbsp | 5.6 g | 20 1.5 1 0.1 0 0 0 2 5 60 10 50 0 | Milk
""",
    "Loaded Dogs": """
Poutine Dog | 1 each | 241 g | 550 28 13 0.3 43 2 3 29 120 1660 250 400 4 | Milk, Soy, Sulphites, Wheat
Bacon Double Cheese Dog | 1 each | 236 g | 560 29 13 0.3 44 2 3 30 120 1650 350 400 4 | Milk, Soy, Wheat
Chili Cheese Dog | 1 each | 226 g | 460 21 7 0.4 43 3 4 24 95 1530 350 150 4.5 | Milk, Soy, Wheat
Nacho Dog | 1 each | 240 g | 460 22 8 0.4 44 3 4 23 95 1620 350 175 4.5 | Milk, Soy, Wheat
Flamin' Bacon Dog | 1 each | 220 g | 580 36 10 0.4 41 2 3 23 105 1760 250 150 4 | Egg, Mustard, Soy, Wheat
Butter Chicken Dog | 1 each | 241 g | 570 29 13 0.3 43 2 3 31 120 1640 300 400 4 | Milk, Soy, Wheat
Triple Cheese Dog | 1 each | 235 g | 550 29 13 0.5 43 2 3 29 120 1640 300 400 4 | Milk, Soy, Wheat
Triple Cheese Dog with Queso | 1 each | 235 g | 550 29 13 0.5 43 2 3 29 120 1640 300 400 4 | Milk, Soy, Wheat
""",
    "Beverages": """
Pepsi | 20 oz cup | 396 mL | 180 0 0 0 49 0 49 0 0 40 10 0 0 |
Diet Pepsi | 20 oz cup | 396 mL | 0 0 0 0 0 0 0 0 0 60 0 0 0 |
Pepsi Zero Sugar | 20 oz cup | 396 mL | 0 0 0 0 0 0 0 0.1 0 70 30 0 0.1 |
7-Up | 20 oz cup | 396 mL | 170 0 0 0 43 0 43 0 0 110 0 0 0 |
Mug Root Beer | 20 oz cup | 396 mL | 180 0 0 0 46 0 46 0 0 55 10 0 0 |
Mountain Dew | 20 oz cup | 396 mL | 210 0 0 0 62 0 62 0 0 60 10 0 0 |
Dr. Pepper | 20 oz cup | 396 mL | 160 0 0 0 44 0 44 0 0 60 0 0 0 |
Brisk Iced Tea | 20 oz cup | 396 mL | 90 0 0 0 21 0 21 0 0 60 0 0 0 |
""",
    "Condiments": """
Cajun Seasoning | 1 package | 5 g | 10 0.2 0 0 2 0 1 0.4 0 630 30 10 0.3 | Soy
California Seasoning | 1 package | 5 g | 15 0.1 0 0 3 0 2 0.2 0 590 40 0 0.2 |
Ketchup | 1 tbsp | 15 mL | 20 0 0 0 5 0 4 0.3 0 140 50 0 0.1 |
Mayo | 1 tbsp | 15 mL | 90 10 1.5 0.2 1 0 1 0.2 5 120 0 0 0 | Egg
Dijon Mustard (French) | 1 tbsp | 15 mL | 15 1 0.1 0 1 0 0 1 0 330 20 10 0.3 | Mustard
Yellow Mustard (Heinz) | 1 tbsp | 15 mL | 10 0.4 0 0 1 0 0 0.5 0 180 10 10 0.2 | Mustard
Spanish Onion, Chopped | 2 tbsp | 20 g | 10 0 0 0 2 0 1 0.2 0 1 30 0 0 |
Hot Pepper Rings (Sysco) | 1 tbsp | 15 g | 10 0 0 0 2 1 0 0 0 300 10 10 0 | Sulphites
Hot Pepper Rings (Bicks) | 1 tbsp | 15 g | 2 0 0 0 0 0 0 0.1 0 230 20 10 0 |
Hot Pepper Rings | 1 tbsp | 15 g | 3 0 0 0 1 0 0 0.2 0 200 20 10 0 |
Hamburger Pickles, Sliced | 1 tbsp | 15 mL | 1 0 0 0 0 0 0 0.2 0 140 20 10 0 |
Bread and Butter Pickles (Bick's) | 1 tbsp | 15 mL | 15 0 0 0 4 0 4 0 0 75 10 20 0 |
Relish, Sweet Green | 1 tbsp | 15 mL | 15 0 0 0 4 0 3 0.2 0 160 0 20 0 |
Relish, Sweet Corn (Bick's) | 1 tbsp | 15 mL | 20 0.1 0 0 5 0 3 0.2 0 95 20 0 0.1 | Mustard
Relish, Sweet Homestyle (Heinz) | 1 tbsp | 15 mL | 10 0 0 0 3 0 3 0 0 60 0 0 0 |
Sauerkraut (Bick's) | 2 tbsp | 30 g | 5 0 0 0 2 1 0 0.3 0 200 20 10 0.1 | Sulphites
Tomatoes, Medium Slices | 2 slices | 40 g | 10 0.1 0 0 2 0 1 0.4 0 2 100 0 0.1 |
Hot Wing Sauce | 2 tbsp | 30 mL | 40 2.5 0.4 0 5 0 4 0.3 0 520 50 0 0 | Soy, Sulphites, Mustard
Malt Vinegar | 1 package | 9 mL | 2 0 0 0 0 0 0 0 0 0 0 0 0 | Barley
White Vinegar | 1 package | 7 mL | 0 0 0 0 0 0 0 0 0 0 0 0 0 |
""",
}

NAMES = {
    ("Condiments", "Hot Pepper Rings (Bicks)"): "Hot Pepper Rings (Bick's)",
    ("Condiments", "Spanish Onion, Chopped"): "Chopped Spanish Onion",
    ("Condiments", "Relish, Sweet Green"): "Sweet Green Relish",
    ("Condiments", "Relish, Sweet Corn (Bick's)"): "Sweet Corn Relish (Bick's)",
    ("Condiments", "Relish, Sweet Homestyle (Heinz)"): "Sweet Homestyle Relish (Heinz)",
}
EXTRAS_NOTE = "The amount added to a snack-size poutine. A regular gets 2 times as much, and a large 3 times."
DRINK_NOTE = "396 mL of drink; ice fills the rest of the cup."

# Rows where recognition misread the page: what compare() says of them. Their
# typed values were checked on the enlarged page.
CONFIRMED = {
    ("Poutine", "Nacho Fries, Snack"): ["recognized 'l'"],
    ("Poutine", "Butter Chicken Poutine, Regular"): ["recognized 'l'"],
    ("Poutine", "Bacon Double Cheese Poutine, Snack"): ["recognized 'snack'"],
    ("Poutine", "Bacon Double Cheese Poutine, Regular"): ["recognized 'regular'"],
    ("Poutine", "Bacon Double Cheese Poutine, Large"): [
        "'36' wasn't recognized", "'0.2' wasn't recognized", "'13' wasn't recognized", "recognized 'zo'",
        "recognized 'el'"],
    ("Poutine", "Chili Cheese Fries, Snack"): ["'0.3' wasn't recognized"],
    ("Poutine", "Chili Cheese Fries, Regular"): [
        "'0.4' wasn't recognized", "'11' wasn't recognized", "recognized 'll'"],
    ("Extras", "Gravy"): ["'0.3' wasn't recognized"],
    ("Extras", "Green Onions"): ["'0.1' wasn't recognized"],
    ("Extras", "Parmesan Cheese"): ["recognized 'o'"],
}
SOURCE_ERRORS = {}


def typed_rows():
    """(category, name, serving, size, [13 values], allergens) for each row."""
    for category, table in TABLES.items():
        for line in table.strip().splitlines():
            name, serving, size, values, allergens = [cell.strip() for cell in line.split("|")]
            values = values.split()
            if len(values) != len(COLUMNS):
                raise SystemExit(f"error: {name} has {len(values)} values")
            yield category, name, serving, size, values, allergens


def plain(text):
    """The text without spaces and punctuation, which recognition varies."""
    return re.sub(r"[^a-z0-9.]", "", text.lower()).strip(".")


def recognized_rows(pdf_path):
    """[[pieces, left to right]], one for each line of the tables. A cell can
    have several pieces, because the tiles overlap."""
    pieces = [piece for piece in pdf_positioned_lines(pdf_path, "pdfocr.swift") if piece.x > 212]
    names = []
    for piece in sorted(pieces, key=lambda piece: -piece.width * piece.height):
        if piece.x < 224 and not any(same_line(piece, other) for other in names):
            names.append(piece)
    names.sort(key=lambda piece: (piece.page, piece.y))
    return [[name] + sorted((piece for piece in pieces if piece.x >= 224 and same_line(piece, name)),
                            key=lambda piece: piece.x) for name in names]


def same_line(piece, other):
    return piece.page == other.page and abs(piece.y + piece.height / 2 - other.y - other.height / 2) < 4


def split_cells(piece):
    """[(plain text, left, right)] for the cells a piece spans."""
    cells, end = [], 0
    for text in re.split(r"(?<=\d) (?=Contains)|(?<=each) (?=\d)", piece.text):
        start = piece.text.index(text, end)
        end = start + len(text)
        share = piece.width / len(piece.text)
        cells.append((plain(text), piece.x + start * share, piece.x + end * share))
    return cells


def group_cells(readings):
    """[{texts}], left to right: the readings of each cell, together."""
    cells = []
    for text, left, right in sorted(readings, key=lambda reading: reading[1] + reading[2]):
        if text:
            if cells and left < cells[-1][1] - 1:
                cells[-1] = (cells[-1][0] | {text}, max(right, cells[-1][1]))
            else:
                cells.append(({text}, right))
    return [texts for texts, _ in cells]


def compare(typed, pieces):
    """What differs between a typed row and the cells recognized in it: the
    longest run of cells that are in both, in order, and what it leaves."""
    _, name, serving, size, values, allergens = typed
    expected = [plain(text) for text in [serving, size, *values, *(["Contains: " + allergens] if allergens else [])]]
    found = group_cells(cell for piece in pieces[1:] for cell in split_cells(piece))
    best = [[[] for _ in range(len(found) + 1)] for _ in range(len(expected) + 1)]
    for i in reversed(range(len(expected))):
        for j in reversed(range(len(found))):
            best[i][j] = max(best[i + 1][j], best[i][j + 1], key=len)
            if expected[i] in found[j] and len(best[i + 1][j + 1]) + 1 > len(best[i][j]):
                best[i][j] = [(i, j)] + best[i + 1][j + 1]
    typed_found, cells_found = [{pair[side] for pair in best[0][0]} for side in (0, 1)]
    return ([f"{text!r} wasn't recognized" for i, text in enumerate(expected) if len(text) > 1 and i not in typed_found]
            + [f"recognized {' or '.join(sorted(texts))!r}" for j, texts in enumerate(found) if j not in cells_found])


def check_against_page(rows, pdf_path):
    remaining = [row for row in recognized_rows(pdf_path) if plain(row[0].text) != "product"]
    failed = []
    for typed in rows:
        match = next((row for row in remaining if plain(row[0].text).startswith(plain(typed[1]))), None)
        if match is None:
            failed.append(f"{typed[0]}, {typed[1]}: the row wasn't found")
            continue
        remaining.remove(match)
        problems = compare(typed, match)
        if problems != CONFIRMED.get((typed[0], typed[1]), []):
            failed.append(f"{typed[0]}, {typed[1]}: {problems}")
    failed += [f"not typed: {row}" for row in remaining if len(row) > 5]
    if failed:
        raise SystemExit("error: the typed tables and the page differ:\n" + "\n".join(failed))
    print(f"All {len(rows)} typed rows match the text recognized on the pages.")


def item_name(category, name, serving):
    name = NAMES.get((category, name), name)
    if category == "Beverages":
        return f"{name} ({serving}, 396 mL)"
    if category == "Extras":
        return f"{name} (extra, {serving})"
    if category == "Condiments":
        return f"{name[:-1]}, {serving})" if name.endswith(")") else f"{name} ({serving})"
    if category == "Sauces & Dips":
        return f"{name} (side)"
    return name


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows = list(typed_rows())
    check_against_page(rows, argv[1])
    items = []
    for category, name, serving, size, values, allergens in rows:
        item = item_name(category, name, serving)
        row = dict(zip(COLUMNS, map(exact_number, values)))
        amount, unit = size.split()
        if unit == "g":
            row["serving_g"] = exact_number(amount)
        note = check_values(item, row, SOURCE_ERRORS)
        warning = energy_warning({"kcal": None, **row})
        if warning and item not in SOURCE_ERRORS:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        extra = {"Extras": EXTRAS_NOTE, "Beverages": DRINK_NOTE}.get(category, "")
        items.append(dict(category=category, item=item, allergens=allergens,
                          note=" ".join(filter(None, [extra, note])), **row))
    finish(items, [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
