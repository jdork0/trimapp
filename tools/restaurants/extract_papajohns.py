#!/usr/bin/env python3
"""Extracts data/papajohns.csv from sources/papajohns.pdf, a browser "print
to PDF" of the Pizzas tab of Papa Johns' nutrition page. The page is
headed "US – Nutritional information for Papa Johns specialty pizzas".

Usage:
    python3 tools/restaurants/extract_papajohns.py \
        tools/restaurants/sources/papajohns.pdf tools/restaurants/data/papajohns.csv

Each pizza is a name in capitals, a description, a Serving Size table and
a Nutritional Information table. In both tables a "Crust Type" row spans
the size columns below it, and each nutrient is one row of cells. The
script reads them by position: the Total Calories cells define the
columns, each crust label takes the run of columns centred under it, and
each nutrient cell goes to the nearest column. The serving table's columns
are laid out differently, so they're matched to the nutrition columns by
order. Pizzas marked "(NO LONGER AVAILABLE)" are left out.
"""

import itertools
import re
import sys
import unicodedata

from common import number, pdf_positioned_lines, write_csv

NAME_X = (590, 600)  # pizza names start here; descriptions too, but in mixed case
LABEL_X = (436, 446)  # table row labels
NUTRIENTS = {  # row label → (column, unit)
    "Total Calories": ("kcal", ""),
    "Total Fat": ("fat_g", "g"),
    "Saturated Fat": ("sat_fat_g", "g"),
    "Trans Fat": ("trans_fat_g", "g"),
    "Cholesterol": ("cholesterol_mg", "mg"),
    "Sodium": ("sodium_mg", "mg"),
    "Total Carbohydrate": ("carbs_g", "g"),
    "Dietary Fiber": ("fiber_g", "g"),
    "Sugars": ("sugars_g", "g"),
    "Protein": ("protein_g", "g"),
}
NOTE = "Papa Johns' US nutrition information."


def rows_of(lines):
    """Lines grouped into rows: same page, tops within 3 points."""
    rows = []
    for line in lines:
        if rows and rows[-1][0].page == line.page and abs(rows[-1][0].y - line.y) < 3:
            rows[-1].append(line)
        else:
            rows.append([line])
    return rows


def title(name):
    """"SHAQ-A-RONI" → "Shaq-A-Roni"; BBQ and NY stay in capitals; text
    already in mixed case is kept."""
    if not name.isupper():
        return name
    return re.sub(r"[A-Z]+", lambda m: m.group() if m.group() in ("BBQ", "NY") else m.group().capitalize(), name)


def split_columns(centers, crusts):
    """Gives each crust label (x center, text) the contiguous run of
    columns whose middle is closest to the label's center."""
    if len(crusts) > len(centers):
        raise SystemExit(f"error: {len(crusts)} crust labels over {len(centers)} columns")
    best = None
    for cuts in itertools.combinations(range(1, len(centers)), len(crusts) - 1):
        bounds = (0, *cuts, len(centers))
        groups = [centers[a:b] for a, b in zip(bounds, bounds[1:])]
        cost = sum(abs((group[0] + group[-1]) / 2 - crust[0]) for group, crust in zip(groups, crusts))
        if best is None or cost < best[0]:
            best = (cost, groups)
    return [crust[1] for group, crust in zip(best[1], crusts) for _ in group]


def nearest(cells, center, tolerance):
    found = [cell for cell in cells if abs(cell.center - center) <= tolerance]
    return min(found, key=lambda cell: abs(cell.center - center)) if found else None


def pizza_items(pizza):
    name, serving_cells, crust_cells, size_cells, values = pizza
    if "kcal" not in values:
        raise SystemExit(f"error: {name} has no Total Calories row")
    # The size row defines the columns; a pizza without one (Heart Shaped)
    # has one column per calorie cell. A column without calories (Gluten
    # Free for some pizzas) is reported and left out.
    columns = sorted(cell.center for cell in (size_cells or values["kcal"]))
    crusts = split_columns(columns, sorted((cell.center, cell.text) for cell in crust_cells))

    # The serving table: one stack of cells per column ("1 slice", "4 slices",
    # "per pizza"), in the same order as the nutrition columns.
    stacks = []
    for cell in sorted(serving_cells, key=lambda cell: cell.center):
        if stacks and abs(stacks[-1][-1].center - cell.center) < 30:
            stacks[-1].append(cell)
        else:
            stacks.append([cell])
    if len(stacks) != len(columns):
        raise SystemExit(f"error: {name} has {len(stacks)} serving columns but {len(columns)} nutrition columns")

    pizza_name = title(name)
    if "pizza" not in pizza_name.lower():
        pizza_name += " Pizza"
    items = []
    for column, crust, stack in zip(columns, crusts, stacks):
        size = nearest(size_cells, column, 40)
        size = None if size is None or size.text == "N/A" else size.text
        crust = title(crust)
        variant = " ".join(part for part in (size, None if crust.lower() in pizza_name.lower() else crust) if part)
        serving_text = " ".join(cell.text for cell in sorted(stack, key=lambda cell: cell.y))
        grams = re.search(r"\((\d+(?:\.\d+)?)\s*g\)", serving_text)
        per = re.search(r"(\d+) (slices|servings)", serving_text)
        unit = "serving" if re.search(r"servings?", serving_text, re.I) else "slice"
        serving = f"1 {unit} of {per.group(1)}" if per else f"1 {unit}"
        if nearest(values["kcal"], column, 30) is None:
            WARNINGS.append(f"{pizza_name}, {variant}: no values in the source; left out")
            continue
        row = {"category": "Pizzas", "item": f"{pizza_name}, {variant} ({serving})" if variant else
               f"{pizza_name} ({serving})", "serving_g": number(grams.group(1)) if grams else "", "note": NOTE}
        for field, cells in values.items():
            cell = nearest(cells, column, 30)
            if cell is not None:
                row[field] = cell_value(cell.text, field, name)
        items.append(row)
    return items


WARNINGS = []


def cell_value(text, field, name):
    """The cell's number. A missing unit is taken as the row's; a wrong one
    ("40mg" of carbohydrate) is a typo in the source: the number is kept
    and a warning printed, and the build's calorie check backs it up."""
    unit = next(unit for column, unit in NUTRIENTS.values() if column == field)
    match = re.fullmatch(r"(\d+(?:\.\d+)?)\s*(g|mg)?", text)
    if not match:
        raise SystemExit(f"error: {name}, {field}: can't read {text!r} as a number")
    if (match.group(2) or unit) != unit:
        WARNINGS.append(f"{title(name)}, {field}: {text!r} in the source; kept {match.group(1)}")
    return number(match.group(1))


def extract(lines):
    items, skipped = [], []
    pizza, block = None, None
    # The page's menu runs down the left (x < 420); "ﬀ" ligatures become "ff".
    lines = [line for line in lines if line.x >= 420]
    for line in lines:
        line.text = unicodedata.normalize("NFKC", line.text)
    for row in rows_of(lines):
        first = row[0]
        label = next((line for line in row if LABEL_X[0] <= line.x <= LABEL_X[1]), None)
        cells = [line for line in row if line.x > 600]
        if NAME_X[0] <= first.x <= NAME_X[1] and first.text.isupper() and len(row) == 1:
            if pizza:
                items.extend(pizza_items(pizza))
            if "NO LONGER AVAILABLE" in first.text:
                skipped.append(first.text)
                pizza = None
            else:
                pizza = (first.text, [], [], [], {})
            block = None
        elif pizza is None:
            continue
        elif first.text == "Serving Size" and first.x < LABEL_X[0]:
            block = "serving"
        elif first.text == "Nutritional Information":
            block = "nutrition"
        elif label and block == "serving" and label.text == "Serving Size":
            pizza[1].extend(cells)
        elif block == "serving" and label is None and cells:
            pizza[1].extend(cells)  # the "per pizza" line under a serving cell
        elif label and block == "nutrition" and label.text == "Crust Type":
            pizza[2].extend(cells)
        elif label and block == "nutrition" and label.text in ("Pizza Size", "Crust Size"):
            pizza[3].extend(cells)
        elif label and block == "nutrition":
            field = next((column for prefix, (column, _) in NUTRIENTS.items() if label.text.startswith(prefix)), None)
            if field:
                pizza[4][field] = cells
    if pizza:
        items.extend(pizza_items(pizza))
    return items, skipped


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    items, skipped = extract(pdf_positioned_lines(argv[1]))
    names = [item["item"] for item in items]
    repeated = sorted({name for name in names if names.count(name) > 1})
    if repeated:
        raise SystemExit(f"error: repeated names {repeated}")
    write_csv(items, argv[2])
    print(f"Wrote {argv[2]}: {len(items)} items.")
    print("Left out:", "; ".join(title(name) for name in skipped))
    for warning in WARNINGS:
        print("warning:", warning)


if __name__ == "__main__":
    main(sys.argv)
