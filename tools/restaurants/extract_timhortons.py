#!/usr/bin/env python3
"""Extracts data/timhortons.csv from sources/timhortons.pdf, Tim Hortons'
Canadian "Nutrition Information" table (July 2026 edition).

Usage:
    python3 tools/restaurants/extract_timhortons.py \
        tools/restaurants/sources/timhortons.pdf tools/restaurants/data/timhortons.csv

Each item is a table row: a name, on one or two lines, and 10 numbers. The
PDF's reading order keeps names and numbers apart, so they are paired by
height on the page. Red bars (sections) and grey bars (subsections) are told
from names by their larger text; they set the category. The guide gives no
serving weights.

The script stops on a page whose columns differ, a row without exactly 10
numbers or without a name, values that contradict each other (more saturated
than total fat) unless SOURCE_ERRORS lists the item, and a name that repeats
with different values. A row printed twice is kept once.
"""

import re
import sys

from common import number, pdf_positioned_lines, write_csv

# The header of each column, left to right, and its CSV column.
COLUMNS = [("Calories (kcal)", "kcal"), ("Fat (g)", "fat_g"), ("Saturated Fat (g)", "sat_fat_g"),
           ("Trans Fat (g)", "trans_fat_g"), ("Cholesterol (mg)", "cholesterol_mg"), ("Sodium (mg)", "sodium_mg"),
           ("Carbohydrates (g)", "carbs_g"), ("Fibre (g)", "fiber_g"), ("Total Sugars (g)", "sugars_g"),
           ("Protein (g)", "protein_g")]
NUMBERS = r"\d+(?:\.\d+)?(?: \d+(?:\.\d+)?)*"
# PDFKit can merge a name with its row: "Light Iced Capp - Medium 210 2 1 …".
MERGED = re.compile(r"(.*[^\d.\s]) ((?:\d+(?:\.\d+)? ){9}\d+(?:\.\d+)?)")

# Text heights in points: names are 11.1, subsections 12.3, sections 13.4.
SUBSECTION_HEIGHT, SECTION_HEIGHT = 11.7, 12.9
# A two-line name's lines are up to 7.4 points from their numbers (centre to
# centre), a one-line name's about 1; rows are at least 13.8 apart.
NAME_DISTANCE = 8

# The three kinds of Quencher repeat the same names.
NAMES = {
    "Sparkling Quenchers": lambda name: f"Sparkling {name}",
    "Lemonade Quenchers": lambda name: name.replace("Quencher", "Lemonade Quencher"),
    "Frozen Quenchers": lambda name: f"Frozen {name}",
}
SINGLE = "Values are for a single (one cream, milk or sugar) in a drink of this size. A double is 2 servings."
NOTES = {
    "Dairy": SINGLE,
    "Sugar": SINGLE,
    "Flavoured Syrups": "Values are for one pump.",
    "Omelette Bites": "A serving is 2 bites.",
}
# Items the guide prints wrong: (columns left empty, note).
SOURCE_ERRORS = {
    "Snow Ball Timbit": (
        ["sat_fat_g"], "The guide prints 15 g of saturated fat, more than the 3.5 g of fat; it's left empty."),
    # Any of the four values could be the wrong one, so all are kept.
    "Bacon & Cheese Omelette Bites": (
        [], "The guide prints 210 kcal, but its fat, carbs and protein add up to about 290."),
}


def middle(line):
    return line.y + line.height / 2


def table_rows(lines):
    """One page's [(y, kind, text, numbers)], top to bottom; kind is
    "section", "subsection" or "item"."""
    page = lines[0].page
    menu_item = next((line for line in lines if line.text == "Menu Item"), None)
    if menu_item is None:
        return []
    headers = sorted((line for line in lines if line.height > line.width * 1.5), key=lambda line: line.x)
    if [line.text for line in headers] != [header for header, _ in COLUMNS]:
        raise SystemExit(f"error: page {page} has columns {[line.text for line in headers]}")
    top = max(line.y + line.height for line in headers)

    result, names, values = [], [], []  # names: (y, text); values: [y, [words], [names]]
    for line in lines:
        if line.y < top or line.text.startswith("©"):
            continue
        y, merged = middle(line), MERGED.fullmatch(line.text)
        if merged:
            names.append((y, merged.group(1)))
            values.append([y, merged.group(2).split(), []])
        elif re.fullmatch(NUMBERS, line.text):
            if values and abs(values[-1][0] - y) < 2:  # one row split in two, left part first
                values[-1][1].extend(line.text.split())
            else:
                values.append([y, line.text.split(), []])
        elif line.height > SUBSECTION_HEIGHT:
            result.append((y, "section" if line.height > SECTION_HEIGHT else "subsection", line.text, None))
        else:
            names.append((y, line.text))

    for y, text in names:
        row = min(values, key=lambda value: abs(value[0] - y))
        if abs(row[0] - y) > NAME_DISTANCE:
            raise SystemExit(f"error: page {page}: {text!r} has no numbers beside it")
        row[2].append(text)
    for y, words, parts in values:
        if len(words) != len(COLUMNS) or not parts:
            raise SystemExit(f"error: page {page}: {parts} has {len(words)} numbers: {words}")
        result.append((y, "item", " ".join(parts), [number(word) for word in words]))
    return sorted(result, key=lambda row: row[0])


def check(item, values):
    """Stops on values that contradict each other by more than rounding."""
    if (values["sat_fat_g"] + values["trans_fat_g"] > values["fat_g"] + 1
            or values["fiber_g"] + values["sugars_g"] > values["carbs_g"] + 1):
        raise SystemExit(f"error: {item}: impossible values {values}; check the page and add it to SOURCE_ERRORS")


def extract(lines):
    items, repeated = {}, []
    section = category = None
    for page in sorted({line.page for line in lines}):
        for _, kind, text, numbers in table_rows([line for line in lines if line.page == page]):
            if kind == "section":
                section = category = text
                continue
            if kind == "subsection":
                # "Omelette Bites (2 per serving)": NOTES says it. "Other"
                # means nothing outside its section.
                name = re.sub(r"\s*\(.*\)$", "", text)
                category = section if name == "Other" else name
                continue
            if category is None:
                raise SystemExit(f"error: {text!r} comes before any section")
            item = NAMES.get(category, str)(text)
            values = {field: value for (_, field), value in zip(COLUMNS, numbers)}
            notes = [NOTES[category]] if category in NOTES else []
            if item in SOURCE_ERRORS:
                columns, note = SOURCE_ERRORS[item]
                for column in columns:
                    del values[column]
                notes.append(note)
            else:
                check(item, values)
            row = dict(category=category, item=item, note=" ".join(notes), **values)
            if item in items:
                if items[item] != row:
                    raise SystemExit(f"error: {item!r} repeats with different values: {items[item]} and {row}")
                repeated.append(item)
            items[item] = row
    unused = sorted(set(SOURCE_ERRORS) - set(items))
    if unused:
        raise SystemExit(f"error: SOURCE_ERRORS lists items that aren't in the PDF: {unused}")
    return list(items.values()), repeated


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows, repeated = extract(pdf_positioned_lines(argv[1]))
    write_csv(rows, argv[2])
    print(f"Wrote {argv[2]}: {len(rows)} items.")
    for item in repeated:
        print(f"Printed twice with the same values, kept once: {item}")


if __name__ == "__main__":
    main(sys.argv)
