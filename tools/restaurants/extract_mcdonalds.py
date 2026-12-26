#!/usr/bin/env python3
"""Extracts data/mcdonalds.csv from sources/mcdonalds/, the data of the
nutrition calculator on mcdonalds.com (Canada), saved from a browser.

Usage:
    python3 tools/restaurants/extract_mcdonalds.py \
        tools/restaurants/sources/mcdonalds tools/restaurants/data/mcdonalds.csv

The folder has two kinds of file:

* calculator.html, the calculator page ("HTML only"). Its data-product-data
  attribute lists the categories, their items' ids and each item's sizes.
* items-1.json and so on, the values. The page asks for them, at most 55 ids
  at a time, at
  https://www.mcdonalds.com/dnaapp/itemList?country=CA&language=en&showLiveData=true&nutrient_req=Y&item=200169()-200170()

Only each nutrient's "value" is read, when the page displays it. The files
also have unrounded values, values per 100 g, and a "collective_nutrition"
that is the total of the whole request; none of them belong in the CSV.

Potassium is left empty for every item. The data's totals leave out any
ingredient whose potassium isn't known, such as milk, coffee and some chicken,
and nothing says which: 20 McNuggets have 0 mg, and a McChicken has 125 when
the smaller Junior Chicken has 400.

Every size is an item. A serving in mL goes in the name, since the CSV's
serving is in grams. Two items with the same name must have the same values.

The script stops when the page and the data don't have the same ids, on an
item without a serving, on a unit, value, size or allergen statement it
doesn't know, on a name that says the item is shared, and on the problems
common.check_values and common.finish look for. It lists the items to review:
0 calories, and one-size items whose size isn't in the name.
"""

import glob
import json
import os
import re
import sys
import unicodedata
from html.parser import HTMLParser

from common import check_values, exact_number, finish

# Each nutrient's id: its name, CSV column and unit. The serving is apart,
# since it can be in g or mL.
SERVING = "1"
VALUES = {
    "2": ("Calories", "kcal", "Cals"),
    "3": ("Fat", "fat_g", "g"),
    "4": ("Saturated Fat", "sat_fat_g", "g"),
    "5": ("Trans Fat", "trans_fat_g", "g"),
    "7": ("Cholesterol", "cholesterol_mg", "mg"),
    "8": ("Sodium", "sodium_mg", "mg"),
    "9": ("Carbohydrates", "carbs_g", "g"),
    "10": ("Fibre", "fiber_g", "g"),
    "11": ("Sugar", "sugars_g", "g"),
    "12": ("Protein", "protein_g", "g"),
    "15": ("Calcium", "calcium_mg", "mg"),
    "16": ("Iron", "iron_mg", "mg"),
}
# What common.check_values needs.
CHECKED = ("fat_g", "sat_fat_g", "trans_fat_g", "carbs_g", "fiber_g", "sugars_g", "protein_g")

# Names to change, as the data has them. The 20-piece boxes weigh twice the
# 10-piece ones, and the page says "(Serves 2)" of the first. The Happy Meal
# items are the wrap, without the side and drink. The smoothies are sold with or
# without yogurt, and their short_name says "with". The others are mistakes.
RENAMED = {
    "20 Chicken McNuggets": "20 Chicken McNuggets (whole box, serves 2)",
    "20 Garlic & Black Pepper Chicken McNuggets": "20 Garlic & Black Pepper Chicken McNuggets (whole box)",
    "Chicken Snack Wrap Happy Meal with Crispy Chicken": "Chicken Snack Wrap with Crispy Chicken (Happy Meal, wrap only)",
    "Chicken Snack Wrap Happy Meal with Grilled Chicken": "Chicken Snack Wrap with Grilled Chicken (Happy Meal, wrap only)",
    "Ranch Chicken Snack Wrap with Grilled Chicken 2023": "Ranch Chicken Snack Wrap with Grilled Chicken",
    "Banana chocolate chunk muffin": "Banana Chocolate Chunk Muffin",
    **{f"{fruit} Real Fruit Smoothie - {size}": f"{fruit} Real Fruit Smoothie with Yogurt - {size}"
       for fruit in ("Strawberry & Banana", "Blueberry Pomegranate", "Mango Pineapple")
       for size in ("Small", "Medium", "Large")},
}
SHARED = re.compile(r"\b(serves|servings|shar(e|es|ed|ing|eable)|family)\b", re.IGNORECASE)

# The sizes a name can have, the longer ones first.
SIZE = re.compile(r"\b(Extra Large|Regular Size|Snack Size|Large|Medium|Small|Child|Mini)\b")
# Items the page gives another size than their name does: the page's size.
# The McFlurry has the 237 mL of the other Snack Sizes.
OTHER_SIZE = {"Oreo McFlurry - Snack Size": "Small"}
# Volumes the data has wrong, left out of the name: the note.
WRONG_VOLUME = {
    "Premium Tea - Extra Large": "The page gives 540 mL, the same as a Large, so the volume is left out.",
}

# Items the data has wrong or incomplete: (columns left empty, note). A column
# the data doesn't have is empty already, so it isn't listed.
SOURCE_ERRORS = {}
# Items whose calories can't be trusted, by id, since names can repeat: why.
POUTINE = "it has more carbs than the same weight of fries, though it's also cheese and gravy"
BUFFALO_POUTINE = "it's the plain poutine, whose values can't be trusted, with chicken"
LEFT_OUT = {"200180": POUTINE, "201021": POUTINE, "200961": BUFFALO_POUTINE, "201022": BUFFALO_POUTINE}


class Page(HTMLParser):
    """Finds the calculator's list of categories and products."""

    def __init__(self):
        super().__init__()
        self.lists = []

    def handle_starttag(self, tag, attributes):
        self.lists += [value for name, value in attributes if name == "data-product-data"]


def clean(text):
    """The text without invisible characters, footnote asterisks and extra
    spaces, and with one kind of dash: "Fries – Small " → "Fries - Small"."""
    text = "".join(c for c in text if unicodedata.category(c) != "Cf").replace("*", "").replace("–", "-")
    return re.sub(r"(?<=\w)- ", " - ", " ".join(text.split()))


def allergens(entry):
    """(allergens, note): "Contains Egg, Milk." → "Egg, Milk"."""
    text = entry["item_allergen"]
    if text == {}:
        return "", ""
    match = re.fullmatch(r"contains ([^.|]+)\.(?:\|May also contain ([^.|]+)\.)?", text, re.IGNORECASE)
    if not match:
        raise SystemExit(f"error: can't read the allergens {text!r}")
    contains, may_contain = match.groups()
    if contains.isupper():
        contains = contains.title()
    if may_contain:
        return contains, f"May also contain {', '.join(dict.fromkeys(may_contain.split(', ')))}."
    return contains, ""


def nutrients(entry):
    """{id: (value, unit)} of the nutrients the page displays."""
    result = {}
    for nutrient in entry["nutrient_facts"]["nutrient"]:
        key, value = str(nutrient["id"]), nutrient["value"]
        if key in result:
            raise SystemExit(f"error: {entry['item_name']} has nutrient {key} twice")
        if key in VALUES and nutrient["name"] != VALUES[key][0]:
            raise SystemExit(f"error: nutrient {key} is {nutrient['name']!r}, not {VALUES[key][0]!r}")
        if nutrient["is_display"] == "Yes" and value != {}:
            result[key] = (value, nutrient["uom"])
    return result


def with_volume(item, printed):
    """The item's name with its serving when that's in mL, unless the name
    has it already."""
    amount, unit = printed.get(SERVING, (None, None))
    if unit != "ml" or item in WRONG_VOLUME or re.search(r"\d ?ml\b", item, re.IGNORECASE):
        return item
    return f"{item} ({exact_number(amount)} mL)"


def read_values(item, printed):
    """The CSV's values. SOURCE_ERRORS has the item's full name."""
    values = {}
    if SERVING not in printed:
        raise SystemExit(f"error: {item} has no serving")
    amount, unit = printed[SERVING]
    if unit == "g":
        values["serving_g"] = exact_number(amount)
    elif unit != "ml":
        raise SystemExit(f"error: {item}: the serving is in {unit!r}")
    for key, (name, column, expected) in VALUES.items():
        if key in printed:
            amount, unit = printed[key]
            if unit != expected:
                raise SystemExit(f"error: {item}: {name} is in {unit!r}, not {expected!r}")
            values[column] = exact_number(amount)
    missing = [column for column in CHECKED if column not in values]
    if missing and item not in SOURCE_ERRORS:
        raise SystemExit(f"error: {item} has no {missing}; check the page and add it to SOURCE_ERRORS "
                         "with a note and no columns")
    return values


def sized(item, label, has_sizes):
    """The item's name with its size. The label is the page's size, or None."""
    match = SIZE.search(item)
    if not label or (match and match.group() == label) or OTHER_SIZE.get(item) == label:
        return item
    if not has_sizes:
        print(f"Review: one size, {label}, not in the name: {item}")
        return item
    if match:
        raise SystemExit(f"error: {item} is {label!r} on the page")
    return f"{item} - {label}"


def placed(listing):
    """(id, category, size label or None, whether it has other sizes) for each
    item, in the page's order. An item takes the first category that lists it,
    or that lists another of its sizes."""
    result = {}
    for category in listing["categoryList"]:
        for listed in map(str, category["productId"]):
            sizes = {str(size["itemId"]): clean(size["label"]) for size in listing["products"][listed].get("sizes") or []}
            for key in dict.fromkeys([listed, *sizes]):
                result.setdefault(key, (key, clean(category["title"]), sizes.get(key), len(sizes) > 1))
    return list(result.values())


def extract(listing, entries):
    places = placed(listing)
    ids = {key for key, _, _, _ in places}
    unmatched = (ids ^ set(entries)) | (ids ^ set(listing["products"]))
    if unmatched:
        raise SystemExit(f"error: ids not in the page's categories, its products and the data: {sorted(unmatched)}")
    if not set(LEFT_OUT) <= ids:
        raise SystemExit(f"error: LEFT_OUT lists ids the page doesn't have: {sorted(set(LEFT_OUT) - ids)}")

    rows, left_out, names = [], [], set()
    for key, category, label, has_sizes in places:
        entry = entries[key]
        source_name = clean(entry["item_name"])
        item = RENAMED.get(source_name, source_name)
        names.add(source_name)
        if item == source_name and SHARED.search(f"{item} {listing['products'][key]['title']}"):
            raise SystemExit(f"error: {item} looks shared; check what its values cover and add it to RENAMED")
        item = sized(item, label, has_sizes)
        names.add(item)
        if key in LEFT_OUT:
            left_out.append(f"{item}: {LEFT_OUT[key]}")
            continue
        printed = nutrients(entry)
        if "2" not in printed:
            left_out.append(f"{item}: it has no calories")
            continue
        item = with_volume(item, printed)
        values = read_values(item, printed)
        contains, may_contain = allergens(entry)
        notes = [check_values(item, values, SOURCE_ERRORS), may_contain]
        if values["kcal"] == 0:
            print(f"Review: 0 calories: {item}")
        if item in WRONG_VOLUME:
            notes.append(WRONG_VOLUME[item])
        rows.append(dict(category=category, item=item, allergens=contains,
                         note=" ".join(note for note in notes if note), **values))

    unknown = sorted({*RENAMED, *OTHER_SIZE, *WRONG_VOLUME} - names)
    if unknown:
        raise SystemExit(f"error: RENAMED, OTHER_SIZE or WRONG_VOLUME lists items the data doesn't have: {unknown}")
    return rows, left_out


def read_folder(folder):
    """The page's list, and {id: entry} from the data files."""
    page = Page()
    with open(os.path.join(folder, "calculator.html"), encoding="utf-8") as handle:
        page.feed(handle.read())
    if len(page.lists) != 1:
        raise SystemExit(f"error: calculator.html has {len(page.lists)} product lists, not 1")
    entries = {}
    for path in sorted(glob.glob(os.path.join(folder, "items-*.json"))):
        with open(path, encoding="utf-8") as handle:
            for entry in json.load(handle)["items"]["item"]:
                if entries.setdefault(str(entry["item_id"]), entry) is not entry:
                    raise SystemExit(f"error: the data has the id {entry['item_id']} twice")
    return json.loads(page.lists[0]), entries


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    listing, entries = read_folder(argv[1])
    print(f"Read {len(entries)} items.")
    rows, left_out = extract(listing, entries)
    finish(rows, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
