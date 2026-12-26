#!/usr/bin/env python3
"""Extracts data/dominos.csv from sources/dominos.pdf, Domino's Canada
Nutrition Guide (August 2026), English and French.

Usage:
    python3 tools/restaurants/extract_dominos.py \
        tools/restaurants/sources/dominos.pdf tools/restaurants/data/dominos.csv

Pages 1–14 give each crust and size by ingredient (crust, sauce, cheese,
each topping) per fraction of the pizza; pages 15–18 the feast pizzas by
crust and size; pages 19–20 breads, chicken, pastas, desserts, fries and
poutine. Pages 21–31 are ingredient lists and an allergen grid, not read.

The text's reading order doesn't follow the rows, so everything is placed
by position (pdflines.swift):

* A row is a run of numbers at one height, right of the "Weight" column.
  A line can merge cells ("1 27 4"), so each number is placed by its share
  of the line's width, and a cell can be blank, so each goes to the
  nearest column. A page's columns are the median positions of the numbers
  in its complete rows, in the header's order; "Calories from Fat" is read
  but not kept.
* On most pages an item's English name is the topmost name line not yet
  used within 16 points above its numbers; the French one is below it.
* On the feast pizza pages a pizza's name is centred beside its size rows:
  each row goes to the nearest name, and its size label ("M (1/3 of pizza)
  2 slices") to the row.

Page 15 repeats page 16 (both are headed "info for New York Style Crust"),
and page 18 repeats page 16's New York Style rows; identical repeats are
dropped and conflicting ones stop the script. The
dipping cups row gives ranges for eight sauces and is left out.
"""

import re
import statistics
import sys

from common import pdf_positioned_lines, write_csv

FIELDS = ["serving_g", "kcal", "calories_from_fat", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg",
          "sodium_mg", "carbs_g", "fiber_g", "sugars_g", "protein_g"]
NUMBER = re.compile(r"\d+(?:\.\d+)?")
NAME_X = 70  # name lines start left of this
INGREDIENT_PAGES = range(1, 15)
FEAST_PAGES = range(15, 19)
SIDES_PAGES = (19, 20)
# How far apart two feast pizzas' name lines are, at least; an English
# name and its French one are closer.
FEAST_NAME_GAP = {18: 15}
SELECT_MARKETS = "Only available in select markets."

# English section headers → (category or None for the ingredient pages,
# item name pattern, or None to leave the rows out).
SECTIONS = [
    (r"CRUST", None, "{crust} crust"),
    (r"CHEESE ONLY PIZZA", None, "{name}, cheese-only pizza"),
    (r"CHEESE PIZZA ALONG WITH OTHER TOPPINGS", None, "{name}, with other toppings"),
    (r"SAUCE", None, "{name}"),
    (r"1 TOPPING PIZZA.*", None, "{name} topping"),
    (r"POST BAKE", None, "{name}"),
    (r"BREADS", "Breads", "{name} ({serving})"),
    (r"CHICKEN", "Chicken", "{name} ({serving})"),
    (r"PASTAS", "Pastas", "{name} ({serving})"),
    (r"BYO PASTAS", "Build Your Own Pasta", "BYO Pasta: {name} ({serving})"),
    (r"TOPPINGS \(5 max.*", "Build Your Own Pasta", "BYO Pasta Topping: {name} ({serving})"),
    (r"DIPPING CUPS", "Dipping Cups", None),
    (r"DESSERTS", "Desserts", "{name} ({serving})"),
    (r"OTHER", "Other", "{name} ({serving})"),
    (r"FRIES / FRITES", "Fries", "{name} ({serving})"),
    (r"REGULAR POUTINE.*", "Poutine", "{name}, Regular ({serving})"),
    (r"LARGE POUTINE.*", "Poutine", "{name}, Large ({serving})"),
]
SIZE_LABEL = re.compile(r"(S|M|L|XL)\s*\((\d+/\d+) of pizza\)\s*(\d+ slices?)?", re.I)
SIZES = {"S": "Small", "M": "Medium", "L": "Large", "XL": "Extra Large"}
# Cells the guide prints wrong, checked against the page: item → (columns
# left empty, note). Each has cells like "03" and more fat, carbs and
# protein than the serving weighs; `check` stops on any new one.
SOURCE_ERRORS = {
    '6" Personal Hand Tossed: Shredded Parmesan-Asiago topping (1/2 pizza)': (
        ["carbs_g", "fiber_g", "sugars_g", "protein_g"],
        "The guide prints 12, 03, 04 and 26 g of carbs, fiber, sugars and protein for 7 g of cheese; "
        "they're left empty."),
    '12" Medium New York Style: Bacon Strip Crumble topping (1/6 pizza)': (
        ["carbs_g", "fiber_g", "sugars_g"],
        "The guide prints 12, 03 and 04 g of carbs, fiber and sugars for 9 g of bacon; they're left empty."),
    '12" Medium Parmesan Stuffed Crust: Pizza Sauce (1/8 pizza)': (
        ["fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "fiber_g", "sugars_g", "protein_g"],
        "The guide prints 02, 03, 04, 05, 06, 17 and 08 for fat through protein; they're left empty."),
}


def check(page, row, item, values):
    """Stops on a cell like "03" or on more fat, carbs and protein than the
    serving weighs, unless SOURCE_ERRORS lists the item."""
    if item in SOURCE_ERRORS:
        return
    odd = [word for word, _ in row["words"] if re.fullmatch(r"0\d+", word)]
    weight = values.get("serving_g")
    mass = sum(values.get(field, 0) for field in ("fat_g", "carbs_g", "protein_g"))
    if odd or (weight and mass > weight * 1.05):
        raise SystemExit(f"error: page {page.number}: {item}: impossible values {[w for w, _ in row['words']]}; "
                         "check the page and add it to SOURCE_ERRORS")


class Page:
    """One page's lines, column positions and rows of numbers."""

    def __init__(self, number, lines):
        self.number = number
        self.lines = lines
        headers = sorted((line for line in lines if line.height > line.width * 1.5 and line.y < 200),
                         key=lambda line: line.x)
        weight = next((line for line in headers if line.text.startswith("Weight")), None)
        if weight is None:
            raise SystemExit(f"error: page {number} has no Weight column")
        self.number_x = weight.x - 12
        self.fields = [field for field in FIELDS if field != "calories_from_fat"
                       or any(line.text.startswith("Calories from") for line in headers)]
        self.rows = self._rows()
        full = [row for row in self.rows
                if row["words"] and not row["mixed"] and len(row["words"]) == len(self.fields)]
        if len(full) < 2:
            raise SystemExit(f"error: page {number} has {len(full)} complete rows; can't place its columns")
        self.columns = [statistics.median(row["words"][index][1] for row in full)
                        for index in range(len(self.fields))]

    def _rows(self):
        """Numbers right of the Weight column, grouped by height."""
        rows = []
        for line in self.lines:
            # (No test for rotated header text here: "35" in a big font is
            # taller than it is wide, and headers have no numbers.)
            # A name line can run on into the numbers ("…de la 56 150 20 …").
            words = [(word, x) for word, x in line.words() if x >= self.number_x]
            mixed = line.x < self.number_x
            if not any(NUMBER.fullmatch(word) for word, _ in words):
                continue
            if rows and abs(rows[-1]["y"] - line.y) < 1.5:
                rows[-1]["parts"].extend(words)
                rows[-1]["mixed"] = rows[-1]["mixed"] or mixed
            else:
                rows.append({"y": line.y, "parts": list(words), "mixed": mixed})
        result = []
        for row in rows:
            parts = sorted(row["parts"], key=lambda part: part[1])
            if sum(1 for word, _ in parts if NUMBER.fullmatch(word)) < 6:
                continue
            row["parts"] = parts
            row["range"] = any("-" in word for word, _ in parts)
            row["unit_ml"] = any(word.lower() == "ml" for word, _ in parts)
            words = [part for part in parts if NUMBER.fullmatch(part[0])]
            if row["unit_ml"]:  # "8 ml": the weight is a volume
                words = words[1:]
            row["words"] = None if row["range"] else words
            result.append(row)
        return result

    def values(self, row):
        """{field: number} for a row: in order when it has every column,
        else each number in its nearest column."""
        spacing = min(b - a for a, b in zip(self.columns, self.columns[1:]))
        in_order = None
        if len(row["words"]) == len(self.fields):
            in_order = dict(zip(self.fields, (float(word) for word, _ in row["words"])))
            if row["mixed"]:  # positions estimated across a text line: trust the order
                return self._kept(in_order, row)
        placed = {}
        for word, x in row["words"]:
            index = min(range(len(self.columns)), key=lambda i: abs(self.columns[i] - x))
            if abs(self.columns[index] - x) > spacing / 2 or self.fields[index] in placed:
                raise SystemExit(f"error: page {self.number}, row at y {row['y']}: can't place {word!r} "
                                 f"(row {[w for w, _ in row['words']]})")
            placed[self.fields[index]] = float(word)
        if in_order is not None and in_order != placed:
            raise SystemExit(f"error: page {self.number}, row at y {row['y']}: placing by position "
                             f"disagrees with the row's order")
        return self._kept(placed, row)

    def _kept(self, values, row):
        values = dict(values)
        values.pop("calories_from_fat", None)
        if "kcal" not in values:
            raise SystemExit(f"error: page {self.number}, row at y {row['y']}: no calories")
        return {field: int(value) if value == int(value) else value for field, value in values.items()}


def title(name):
    """"BBQ CHICKEN BACON" → "BBQ Chicken Bacon"; mixed case is kept."""
    if not name.isupper():
        return name
    return re.sub(r"[A-ZÀ-Ý]+", lambda m: m.group() if m.group() in ("BBQ", "BYO") else m.group().capitalize(), name)


def english(text):
    """The English part of "Pizza Sauce / Sauce à pizza", without quotes or
    footnote stars; and whether it had a star."""
    text = text.split(" / ")[0].strip().strip('"').strip()
    return re.sub(r"\s*\*\s*", " ", text).strip(), "*" in text


def page_title(page):
    """'12" Medium Hand Tossed Pizza', joined when it wraps."""
    tops = [line for line in page.lines if line.y < 130 and line.x < 200 and line.height < line.width]
    for index, line in enumerate(tops):
        if re.match(r'\d+" |The Domino', line.text):
            text = line.text
            if not text.endswith("Pizza") and index + 1 < len(tops):
                text += " " + tops[index + 1].text
            return text
    raise SystemExit(f"error: page {page.number} has no title")


def section_of(line):
    for pattern, category, name_pattern in SECTIONS:
        if re.fullmatch(pattern, line.text):
            return pattern, category, name_pattern
    return None


def table_items(page, skipped):
    """Pages with one name per row: the ingredient pages and the sides."""
    ingredient = page.number in INGREDIENT_PAGES
    prefix = page_title(page).removesuffix(" Pizza") if ingredient else None
    fraction = None
    # Section headers are centred over the numbers; names and servings are left of them.
    events = [(line.y, 0, line) for line in page.lines
              if line.x < page.number_x or section_of(line)]
    events += [(row["y"] + 2.01, 1, row) for row in page.rows]
    section, pending, items = None, [], []
    for _, kind, event in sorted(events, key=lambda e: (e[0], e[1])):
        if kind == 0:
            found = section_of(event) if event.x >= NAME_X else None
            if found:
                section, pending = found, []
            elif event.height <= event.width * 1.5:
                pending.append(event)
            continue
        row = event
        window = [line for line in pending if row["y"] - 16 <= line.y <= row["y"] + 2]
        pending = [line for line in pending if line.y > row["y"] + 2]
        names = [line for line in window if line.x < NAME_X]
        servings = [line for line in window if line.x >= NAME_X]
        if section is None or not names:
            raise SystemExit(f"error: page {page.number}, row at y {row['y']}: no section or name")
        # "English / French" on one line: the nearest. Otherwise English is
        # on top and French below it.
        paired = [line for line in names if " / " in line.text]
        chosen = min(paired, key=lambda line: abs(line.y - row["y"])) if paired else names[0]
        for line in paired:
            if line.y < chosen.y:
                skipped.append(f"page {page.number}: {english(line.text)[0]} (no values)")
        name, starred = english(chosen.text)
        pattern, category, name_pattern = section
        if name_pattern is None or row["range"]:
            skipped.append(f"page {page.number}: {name} (values given as ranges)")
            continue
        notes = [SELECT_MARKETS] if starred else []
        values = page.values(row)
        if ingredient:
            crust = re.match(r"(.+?) [-–] serving size is (\d+/\d+)", name, re.I)
            if pattern == "CRUST":
                if not crust:
                    raise SystemExit(f"error: page {page.number}: can't read the crust row {name!r}")
                if fraction and fraction != crust.group(2):
                    raise SystemExit(f"error: page {page.number}: crusts with different serving sizes")
                fraction = crust.group(2)
            if fraction is None:
                raise SystemExit(f"error: page {page.number}: an ingredient before the crust row")
            component = name_pattern.format(name=name, crust=crust.group(1) if crust else "")
            item = f"{prefix}: {component} ({fraction} pizza)"
            category = f"{prefix} Pizza, by Ingredient"
            notes.insert(0, f"Values are for {fraction} of the pizza. A serving is the crust plus its sauce, "
                            "cheese and each topping.")
        else:
            serving = " ".join(line.text for line in servings).split(" /")[0].strip().lower()
            if not serving:
                raise SystemExit(f"error: page {page.number}: {name} has no serving size")
            item = name_pattern.format(name=name, serving=serving)
        if row["unit_ml"]:
            notes.append("The serving is measured in mL, not grams.")
        check(page, row, item, values)
        if item in SOURCE_ERRORS:
            columns, note = SOURCE_ERRORS[item]
            for column in columns:
                values.pop(column, None)
            notes.append(note)
            skipped.append(f"page {page.number}: {item}: {note}")
        items.append(dict(category=category, item=item, note=" ".join(notes), **values))
    return items


def feast_items(page):
    """The feast pizza pages: names centred beside their size rows."""
    header = next((line for line in page.lines if line.text.startswith("FEAST PIZZAS")), None)
    if header is None:
        raise SystemExit(f"error: page {page.number} has no FEAST PIZZAS header")
    crust_match = re.search(r"info for (.+?)\)", header.text)
    # "New York Style Crust" → "New York Style", as page 18 names it; a
    # stuffed crust keeps the word.
    page_crust = re.sub(r"(?<!Stuffed) Crust$", "", crust_match.group(1)) if crust_match else None
    labels = [line for line in page.lines if line.y > header.y and SIZE_LABEL.fullmatch(line.text)]
    label_x = min(line.x for line in labels)
    name_lines = [line for line in page.lines
                  if line.y > header.y + 5 and line.x < label_x - 2 and line.height <= line.width]
    blocks = []
    for line in name_lines:
        if blocks and line.y - blocks[-1][-1].y < FEAST_NAME_GAP.get(page.number, 10):
            blocks[-1].append(line)
        else:
            blocks.append([line])

    def distance(block, y):
        return max(block[0].y - y, 0, y - block[-1].y)

    items = []
    for row in page.rows:
        block = min(blocks, key=lambda block: distance(block, row["y"]))
        label = min(labels, key=lambda line: abs(line.y - row["y"]))
        if abs(label.y - row["y"]) > 4:
            raise SystemExit(f"error: page {page.number}, row at y {row['y']}: no size label")
        size, fraction, slices = SIZE_LABEL.fullmatch(label.text).groups()
        name, starred = english(title(block[0].text))
        crust = page_crust
        in_name = re.fullmatch(r"(.+?) \((.+)\)", name)
        if in_name:
            name, crust = in_name.groups()
        if crust is None:
            raise SystemExit(f"error: page {page.number}: no crust for {name}")
        pizza = name if name.endswith("Pizza") else f"{name} Pizza"
        portion = f"{fraction} pizza" + (f", {slices}" if slices else "")
        notes = [f"Values are for {fraction} of the pizza" + (f" ({slices})." if slices else ".")]
        if starred:
            notes.append(SELECT_MARKETS)
        item = f"{pizza}, {SIZES[size.upper()]} {crust} ({portion})"
        values = page.values(row)
        check(page, row, item, values)
        items.append(dict(category=f"Feast Pizzas, {crust}", item=item, note=" ".join(notes), **values))
    return items


def extract(lines):
    items, skipped = [], []
    for number in [*INGREDIENT_PAGES, *FEAST_PAGES, *SIDES_PAGES]:
        page = Page(number, [line for line in lines if line.page == number])
        items.extend(feast_items(page) if number in FEAST_PAGES else table_items(page, skipped))
    unique, repeats = {}, 0
    for item in items:
        if item["item"] in unique:
            if unique[item["item"]] != item:
                raise SystemExit(f"error: {item['item']!r} appears twice with different values")
            repeats += 1
        else:
            unique[item["item"]] = item
    return list(unique.values()), skipped, repeats


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped, repeats = extract(pdf_positioned_lines(argv[1]))
    write_csv(items, argv[2])
    print(f"Wrote {argv[2]}: {len(items)} items; dropped {repeats} identical repeats "
          "(page 15 repeats page 16, and page 18 its New York Style rows).")
    for line in skipped:
        print("Note:", line)


if __name__ == "__main__":
    main(sys.argv)
