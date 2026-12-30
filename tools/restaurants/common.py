"""What the restaurant extractors share: the CSV columns every
`data/<id>.csv` uses, the PDF text reader, and the CSV writer.

A value is written as the source reports it. A column the source doesn't
report is left empty, never 0. Calcium and iron appear either in mg
(`calcium_mg`, `iron_mg`) or as a percent of the daily value
(`calcium_dv`, `iron_dv`), whichever the source gives.
"""

import csv
import os
import re
import subprocess

COLUMNS = [
    "category",        # the source's menu section
    "item",            # the name shown in the app; unique within the restaurant
    "serving_g",       # one serving, in grams; empty when not given
    "kcal",            # required
    "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg",
    "carbs_g", "fiber_g", "sugars_g", "protein_g",
    "calcium_mg", "potassium_mg", "iron_mg",
    "calcium_dv", "iron_dv",  # percent of the daily value
    "allergens",       # the source's allergen statement, e.g. "Milk, Soy, Wheat"
    "note",            # what the values include, how to count a larger size
]

PRIVATE_USE = re.compile("[\ue000-\uf8ff]")
HERE = os.path.dirname(os.path.abspath(__file__))


def pdf_lines(pdf_path):
    """The PDF's text lines through pdftext.swift (macOS), without icon-font
    characters (Unicode private use area) and stripped."""
    result = subprocess.run(
        ["swift", os.path.join(HERE, "pdftext.swift"), pdf_path],
        check=True, capture_output=True, text=True)
    return [PRIVATE_USE.sub("", line).strip() for line in result.stdout.splitlines()]


class Line:
    """A text line with its page and position in points (top-left origin)."""

    __slots__ = ("page", "x", "y", "width", "height", "text")

    def __init__(self, page, x, y, width, height, text):
        self.page, self.x, self.y, self.width, self.height, self.text = page, x, y, width, height, text

    @property
    def center(self):
        return self.x + self.width / 2

    def words(self):
        """(word, x center) for each space-separated word, each placed by
        its share of the line's width: PDFKit merges neighbouring table
        cells into one line ("1 27 4"), and its per-character positions
        aren't reliable."""
        result, offset = [], 0
        for word in self.text.split(" "):
            if word:
                middle = (offset + len(word) / 2) / len(self.text)
                result.append((word, self.x + self.width * middle))
            offset += len(word) + 1
        return result

    def __repr__(self):
        return f"Line(p{self.page} x{self.x:.0f} y{self.y:.1f} {self.text!r})"


def pdf_positioned_lines(pdf_path, reader="pdflines.swift"):
    """Every text line with its position, through pdflines.swift (macOS),
    sorted by page, then top to bottom, then left to right. For a PDF whose
    text is only drawn, reader can be pdfocr.swift."""
    result = subprocess.run(
        ["swift", os.path.join(HERE, reader), pdf_path],
        check=True, capture_output=True, text=True)
    lines = []
    for row in result.stdout.splitlines():
        page, x, y, width, height, text = row.split("\t")
        text = PRIVATE_USE.sub("", text).strip()
        if text:
            lines.append(Line(int(page), float(x), float(y), float(width), float(height), text))
    lines.sort(key=lambda line: (line.page, line.y, line.x))
    return lines


def number(text):
    """"157 g", "3.5", "410 Cals" → 157, 3.5, 410 (int when whole)."""
    value = float(re.match(r"[\d.]+", text.strip()).group())
    return int(value) if value == int(value) else value


def exact_number(text):
    """Like number(), but only for a cell that is nothing but a number:
    "1,230" → 1230. Anything else ("<1", "20-25", "N/A") stops the script,
    so a new kind of cell gets a decision instead of a wrong value."""
    plain = re.sub(r"(?<=\d),(?=\d{3}(?!\d))", "", text)
    if not re.fullmatch(r"\d+(?:\.\d+)?", plain):
        raise SystemExit(f"error: can't read {text!r} as a number")
    return number(plain)


def check_values(item, values, source_errors):
    """The item's note, after removing the values its source prints wrong.
    source_errors is {item: (columns to leave empty, note)}. An item it
    doesn't list must not contradict itself by more than rounding, or the
    script stops."""
    if item in source_errors:
        columns, note = source_errors[item]
        for column in columns:
            del values[column]
        return note
    weight = values.get("serving_g")
    mass = values["fat_g"] + values["carbs_g"] + values["protein_g"]
    if (values["sat_fat_g"] + values["trans_fat_g"] > values["fat_g"] + 1
            or values["fiber_g"] + values["sugars_g"] > values["carbs_g"] + 1
            or (weight and mass > weight * 1.05)):
        raise SystemExit(f"error: {item}: impossible values {values}; check the page and add it to SOURCE_ERRORS")
    return ""


def finish(rows, left_out, source_errors, out_path):
    """Writes the CSV and prints what was left out. An item printed twice
    with the same values is kept once, with its fuller allergen statement.
    Stops when a name repeats with different values, or when source_errors
    lists an item the source doesn't have (a misspelling, or a new edition)."""
    kept = {}
    for row in rows:
        first = kept.setdefault(row["item"], row)
        if any(first.get(column) != row.get(column) for column in COLUMNS[2:18]):
            raise SystemExit(f"error: {row['item']!r} repeats with different values")
        first["allergens"] = max(first.get("allergens", ""), row.get("allergens", ""), key=len)
    unknown = sorted(set(source_errors) - set(kept))
    if unknown:
        raise SystemExit(f"error: SOURCE_ERRORS lists items the source doesn't have: {unknown}")
    write_csv(kept.values(), out_path)
    print(f"Wrote {out_path}: {len(kept)} items ({len(rows) - len(kept)} repeats dropped).")
    for text in left_out:
        print("Left out:", text)


def write_csv(rows, out_path):
    """Writes dict rows with the shared columns, in the given order."""
    with open(out_path, "w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS, extrasaction="raise")
        writer.writeheader()
        for row in rows:
            writer.writerow({column: row.get(column, "") for column in COLUMNS})
