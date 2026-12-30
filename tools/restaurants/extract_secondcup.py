#!/usr/bin/env python3
"""Extracts data/secondcup.csv from sources/secondcup.pdf, Second Cup's
"Beverage Menu - Nutritional Values". It has no printed date; the file was
made on March 10, 2022, and secondcup.com's product pages still link to it.

Usage:
    python3 tools/restaurants/extract_secondcup.py \
        tools/restaurants/sources/secondcup.pdf tools/restaurants/data/secondcup.csv

One long table: each row is a milk, a size and the values, on one text line.
The drink's name is printed once, sideways, beside all of its rows, so BLOCKS
lists the drinks in order with the milks and sizes each must have.

The cells cut some names short, and two are blank. BLOCKS gives those the
name on secondcup.com, with a note. The table also gives potassium for some
drinks, but only as a percent of the daily value, which has no column. It
gives no serving weights and no food.

The script stops when the printed names, milks or sizes differ from BLOCKS,
on a row without its 12 or 13 values, and on the problems common.check_values
and common.finish look for.
"""

import re
import sys

from common import check_values, exact_number, finish, pdf_positioned_lines

HEADERS = ["Product Name", "Type", "Size / taille", "Calories /", "Fat / ipides (g) (g)", "Saturated Fat /",
           "Trans Fat /Gras", "Carbohydrate/", "Fibre/ Fibres (g)", "Sugars/ Sucres (g)", "Protein/",
           "Cholesterol/", "Sodium/ Sodium", "Potassium", "Calcium/ Calcium", "Iron/Fer (%*)"]
VALUES = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "carbs_g", "fiber_g", "sugars_g", "protein_g",
          "cholesterol_mg", "sodium_mg"]  # then potassium (not always), calcium and iron, in percent
SECTIONS = ["ESPRESSO BAR / BAR À ESPRESSO", "BREW BAR / BAR À INFUSIONS", "COLD BAR / MÉLANGES GLACÉS"]
TABLE_Y = 280    # the rows start below this
SECTION_X = 100  # the section names are left of this
NAME_X = 305     # the drinks' names are left of this, and the rows right of it

FIRST = "Flat White "

ROW = re.compile(r"(\S.*?) (\d+ oz|Single|Double) ([\d.% ]+)")
MILKS = {"2%": "2% Milk", "skim/écrémé": "Skim Milk", "soy/soya": "Soy Milk", "almond/amande": "Almond Milk",
         "coconut/lait de coco": "Coconut Milk", "oat/lait d’avoine": "Oat Milk", "none/aucun": ""}
FIVE = ["2%", "skim/écrémé", "soy/soya", "almond/amande", "coconut/lait de coco"]
SIX = [*FIVE, "oat/lait d’avoine"]
NONE = ["none/aucun"]
HOT = ["12 oz", "16 oz", "20 oz"]
COLD = ["12 oz", "16 oz", "22 oz"]
SHOTS = ["Single", "Double"]

FLAT_WHITE_NOTE = ("The guide's lines put this row under Caffè Latte, but it follows Flat White's first row "
                   "and has Flat White's only size.")
BLANK_NOTE = ("The guide leaves the name blank here and on the next drink, with the same values. They are taken to be "
              "Americano and Espresso, which secondcup.com lists in this place.")


def cut(printed):
    return f"The guide cuts the name short (\"{printed}\"); this is the drink on secondcup.com that fits."


# Each drink, in order: section, name, the pieces of its printed name from
# top to bottom, milks, sizes and note.
BLOCKS = [
    ("Espresso Bar", "Flat White", ["Flat White"], FIVE, ["8 oz"], ""),
    ("Espresso Bar", "Caffè Latte", ["Caffé Latte"], FIVE, HOT, ""),
    ("Espresso Bar", "Vanilla Bean Latte", ["Vanilla Bean Latte / Vanillatte"], FIVE, HOT, ""),
    ("Espresso Bar", "Caramel Corretto", ["Corretto® / Corretto® caramel", "Caramel"], SIX, HOT, ""),
    ("Espresso Bar", "Moccaccino", ["Moccaccino*"], FIVE, HOT, ""),
    ("Espresso Bar", "Cappuccino", ["Cappuccino"], FIVE, HOT, ""),
    ("Espresso Bar", "Americano", [], NONE, SHOTS, BLANK_NOTE),
    ("Espresso Bar", "Espresso", [], NONE, SHOTS, BLANK_NOTE.replace("next", "previous")),
    ("Espresso Bar", "Con Panna", ["Con"], NONE, SHOTS, ""),
    ("Espresso Bar", "Espresso Macchiato", ["Espresso Macchiato"], FIVE, SHOTS, ""),
    ("Espresso Bar", "Classic Hot Chocolate", ["Classic Hot Chocolate* / Chocolat chaud classique"],
     FIVE, ["8 oz", *HOT], ""),
    ("Espresso Bar", "White Hot Chocolate", ["White Hot Chocolate* / Chocolat chaud blanc*"],
     FIVE, ["8 oz", *HOT], ""),
    ("Espresso Bar", "Vanilla Bean Hot Chocolate", ["Chocolate* / Chocolat chaud à la vanille*", "Vanilla Bean", "Hot"],
     FIVE, ["8 oz", *HOT], ""),
    ("Brew Bar", "Brewed Coffee", ["Coffee /", "Café"], NONE, HOT, ""),
    ("Brew Bar", "Brewed Tea", ["Tea /", "Thé"], NONE, HOT, ""),
    ("Brew Bar", "London Fog", ["London Fog"], FIVE, HOT, ""),
    ("Brew Bar", "Chai Latte", ["Chai Latte / Latte au thé chai"], FIVE, HOT, ""),
    ("Brew Bar", "Honey Vanilla Tea Latte", ["Honey Vanilla Tea Latte / Thé latte miel et", "vanille"], FIVE, HOT, ""),
    ("Brew Bar", "Matcha Tea Latte", ["Matcha Tea Latte / Latte au thé vert matcha"], SIX, HOT, ""),
    ("Cold Bar", "Espresso Frappé", ["Espresso Frappé / Frappé Espresso"], SIX, COLD, ""),
    ("Cold Bar", "Mocca Frappé", ["Mocca Frappé / Frappé Moka"], SIX, COLD, ""),
    ("Cold Bar", "Caramel Frappé", ["Caramel Frappé / Frappé Caramel"], SIX, COLD, ""),
    ("Cold Bar", "Vanilla Bean Frappé", ["Vanilla Bean Frappé / Frappé Vanille"], SIX, COLD, ""),
    ("Cold Bar", "Flash Cold Brew, Unsweetened", ["Brew,", "Flash", "Cold"], NONE, COLD,
     "The guide cuts the name short (\"Flash Cold Brew,\"); it's unsweetened because it has no sugars."),
    ("Cold Bar", "Flash Cold Brew, Sweetened", ["Brew,", "Flash", "Cold"], NONE, COLD,
     "The guide cuts the name short (\"Flash Cold Brew,\"); it's sweetened because it has sugars."),
    ("Cold Bar", "Vanilla Bean Flash Cold Brew",
     ["Vanilla", "Flash,", "/ Café", "Brew,", "glacé", "Flash", "Bean", "Cold"], NONE, COLD, ""),
    ("Cold Bar", "Mocca Flash Cold Brew",
     ["Mocca", "Moka,", "/ Café", "Brew,", "glacé", "Flash", "Flash", "Cold"], NONE, COLD, ""),
    ("Cold Bar", "Oatmilk Mocca Flash Cold Brew", ["Oat/lait", "Brew,", "Flash", "Cold"], NONE, COLD,
     cut("Flash Cold Brew, Oat/lait")),
    ("Cold Bar", "Iced Americano", ["Iced"], NONE, COLD, cut("Iced")),
    ("Cold Bar", "Iced Caffè Latte", ["Iced Caffè Latte / Caffè Latte glacé"], FIVE, COLD, ""),
    ("Cold Bar", "Iced Vanilla Bean Latte", ["Iced Vanilla Bean Latte / Vanillatte glacé"], FIVE, COLD, ""),
    ("Cold Bar", "Iced Moccaccino", ["Iced Moccaccino* / Moccaccino*", "glacé"], FIVE, COLD, ""),
    ("Cold Bar", "Iced Caramel Corretto", ["Iced Caramel Corretto® / Corretto® caramel", "glacé"], FIVE, COLD, ""),
    ("Cold Bar", "Chai Frappé", ["Chai Frappé"], FIVE, COLD, ""),
    ("Cold Bar", "Matcha Tea Frappé", ["Matcha Tea Frappé / Thé vert matcha frappé"], FIVE, COLD, ""),
    ("Cold Bar", "Brewed Iced Tea, Unsweetened", ["Brewed", "Tea,", "Iced"], NONE, COLD,
     "The guide cuts the name short (\"Brewed Iced Tea,\"); it's unsweetened because it has no sugars."),
    ("Cold Bar", "Brewed Iced Tea, Sweetened", ["Iced Tea,", "Brewed"], NONE, COLD,
     "The guide cuts the name short (\"Brewed Iced Tea,\"); it's sweetened because it has sugars."),
    ("Cold Bar", "FroCho", ["FroCho®* / Choc’frette®*"], FIVE, COLD, ""),
    ("Cold Bar", "Italian Soda", ["Italian Soda / Soda", "à l’italienne"], NONE, COLD, ""),
    ("Smoothies", "Strawberry Banana Glow Smoothie",
     ["Stawberry Banana", "Glow Smoothie", "/ Coup d’éclat", "banane et fraise"], ["2%"], ["16 oz"], ""),
    ("Smoothies", "Green Mango Boost Smoothie",
     ["Green Mango", "Boost Smoothie", "/ Boost vert à la", "mangue"], NONE, ["16 oz"], ""),
    ("Smoothies", "Almond Date Smoothie",
     ["Almond/amande", "Date Smoothie", "/ Smoothie", "amandes et", "dattes"], NONE, ["16 oz"], ""),
    ("Smoothies", "Chocolate Banana Power Smoothie",
     ["Chocolate Banana", "Power Smoothie", "/ Smoothie", "énergisant choco-", "banane"],
     ["oat/lait d’avoine"], ["16 oz"], ""),
]

CON_PANNA_NOTE = ("The guide cuts the name short (\"Con\"). It prints 16 g of fat, far more than 70 calories allow, "
                  "so one of the two is wrong.")
LONDON_FOG_NOTE = "The guide prints about half the sugars it does with skim milk, so they may be too low."


def fibre_note(grams):
    return f"The guide prints {grams} g of fibre, but 0 g for the drink's other sizes; it's left empty."


# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Vanilla Bean Latte with Soy Milk (12 oz)": (
        ["sat_fat_g"], "The guide prints 0 g of saturated fat, but 3.5 g and 5 g for the larger sizes; "
                       "it's left empty."),
    "Caramel Corretto with Oat Milk (20 oz)": (["fiber_g"], fibre_note(6)),
    "Mocca Frappé with Coconut Milk (22 oz)": (["fiber_g"], fibre_note(3)),
    "Vanilla Bean Frappé with Soy Milk (12 oz)": (["fiber_g"], fibre_note(5)),
    # Either value could be the wrong one, so these are kept.
    "Con Panna (Single)": ([], CON_PANNA_NOTE),
    "Con Panna (Double)": ([], CON_PANNA_NOTE),
    "London Fog with 2% Milk (12 oz)": ([], LONDON_FOG_NOTE),
    "London Fog with 2% Milk (16 oz)": ([], LONDON_FOG_NOTE),
    "London Fog with 2% Milk (20 oz)": ([], LONDON_FOG_NOTE),
}


def read_rows(lines):
    """The table's rows as (milk, size, values), after checking everything
    else on the page: the headers, the sections and the drinks' names."""
    if {line.page for line in lines} != {1}:
        raise SystemExit("error: the guide should be one page")
    headers = [line for line in lines if line.y < TABLE_Y]
    found = [next((line.center for line in headers if line.text == text), None) for text in HEADERS]
    if None in found or found != sorted(found):
        raise SystemExit(f"error: the columns are {[line.text for line in headers]}")
    table = [line for line in lines if line.y >= TABLE_Y]
    sections = [line.text for line in table if line.x < SECTION_X]
    if sections != SECTIONS:
        raise SystemExit(f"error: the sections are {sections}")
    names, texts = [], []
    for line in table:
        if line.x >= NAME_X:
            texts.append(line.text)
        elif line.text.startswith(FIRST):  # the only name on the same line as a row
            names.append(FIRST.strip())
            texts.append(line.text.removeprefix(FIRST))
        elif line.x >= SECTION_X:
            names.append(line.text)
    expected = [piece for block in BLOCKS for piece in block[2]]
    if names != expected:
        wrong = next(((a, b) for a, b in zip(names, expected) if a != b), (len(names), len(expected)))
        raise SystemExit(f"error: the drinks' names differ from BLOCKS: {wrong}")
    rows = []
    for text in texts:
        match = ROW.fullmatch(text)
        if not match:
            raise SystemExit(f"error: can't read the row {text!r}")
        rows.append((match.group(1).lower(), match.group(2), match.group(3).split()))
    return rows


def read_values(cells):
    plain, percents = cells[:len(VALUES)], cells[len(VALUES):]
    if len(percents) not in (2, 3) or not all(cell.endswith("%") for cell in percents):
        raise SystemExit(f"error: can't read the values {cells}")
    values = dict(zip(VALUES, map(exact_number, plain)))
    values["calcium_dv"], values["iron_dv"] = (exact_number(cell[:-1]) for cell in percents[-2:])
    return values


def extract(rows):
    expected = [(block, milk, size) for block in BLOCKS for milk in block[3] for size in block[4]]
    if len(rows) != len(expected):
        raise SystemExit(f"error: the guide has {len(rows)} rows, not {len(expected)}")
    items = []
    for (block, milk, size), (row_milk, row_size, cells) in zip(expected, rows):
        category, name, _, _, _, note = block
        if (milk, size) != (row_milk, row_size):
            raise SystemExit(f"error: {name}: the row is {row_milk}, {row_size}, not {milk}, {size}")
        if name == "Flat White" and milk != "2%":
            note = FLAT_WHITE_NOTE
        item = f"{name} with {MILKS[milk]} ({size})" if MILKS[milk] else f"{name} ({size})"
        values = read_values(cells)
        if name.endswith("etened") and name.endswith("Unsweetened") != (values["sugars_g"] == 0):
            raise SystemExit(f"error: {item} has {values['sugars_g']} g of sugars")
        notes = [note, check_values(item, values, SOURCE_ERRORS)]
        items.append(dict(category=category, item=item, note=" ".join(filter(None, notes)), **values))
    return items


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows = read_rows(pdf_positioned_lines(argv[1]))
    finish(extract(rows), [], SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
