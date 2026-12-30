"""What the extractors for Montana's, Original Joe's, The Burger's Priest and
St-Hubert share. Their nutrition pages are built like East Side Mario's, so
the page reader and the 14 expected values come from
extract_eastsidemarios.py; this adds the names, notes and corrections.

An extractor describes its page with:
    SECTIONS       (section, sub-section) → (category, what to add to the names or None, note)
    NAMES          page id → (the page's name, the name to use)
    SOURCE_ERRORS  item → (columns to leave empty, note); see common.check_values
    LEFT_OUT       page id → why its calories can't be trusted
An id the page uses for several items is written "id: the page's name".
"""

import re
from collections import Counter

from common import check_values, exact_number, finish
from extract_eastsidemarios import VALUES, Page, allergens

COMPARED = ("fat_g", "sat_fat_g", "trans_fat_g", "carbs_g", "fiber_g", "sugars_g", "protein_g")

# Remarks inside a name that become a note instead.
REMARKS = [(re.compile(r" ?\(excludes (.+?)\)", re.IGNORECASE), lambda match: f"Without {match[1].lower()}."),
           (re.compile(r" ?\(select locations(?: only)?\)", re.IGNORECASE), lambda match: "Select locations only.")]


def read_page(path):
    """The page's items, checked against the number of lists of values."""
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    page = Page()
    page.feed(text)
    lists = text.count('class="nutrition-info"')
    if len(page.items) != lists:
        raise SystemExit(f"error: read {len(page.items)} items, but the page has {lists} lists of values")
    print(f"Read {len(page.items)} items.")
    ids = Counter(entry["id"] for entry in page.items)
    for entry in page.items:
        entry["key"] = entry["id"] if ids[entry["id"]] == 1 else f"{entry['id']}: {entry['name']}"
    return page.items


def read_values(entry):
    """{column: number} for an item with exactly the expected values and units."""
    if [name for name, _ in entry["values"]] != [name for name, _, _ in VALUES]:
        raise SystemExit(f"error: {entry['name']} has the values {entry['values']}")
    values = {}
    for (_, text), (_, column, unit) in zip(entry["values"], VALUES):
        amount, _, printed_unit = text.partition(" ")
        if printed_unit != unit:
            raise SystemExit(f"error: {entry['name']}: expected {unit}, got {text!r}")
        values[column] = exact_number(amount)
    return values


def split_remarks(name, remarks):
    """(name without its remarks, the remarks as notes)."""
    notes = []
    for pattern, note in remarks:
        match = pattern.search(name)
        if match:
            notes.append(note(match))
            name = name.replace(match[0], "")
    return name.strip(), notes


def add_label(name, label):
    """"Coleslaw" and "kids side" → "Coleslaw (kids side)". "Add X" is an
    add-on, "Side - X" and "X - Side" are sides, and "Kids X" is already
    clear."""
    side = re.fullmatch(r"Side - (.+)|(.+?)(?: -)? Side", name)
    if side:
        name, label = side[1] or side[2], "side"
    elif name.startswith("Add "):
        name, label = name[len("Add "):], "add-on"
    if not label or name.lower().startswith(label + " "):
        return name
    return f"{name[:-1]}, {label})" if name.endswith(")") else f"{name} ({label})"


def extract(printed, sections, names, source_errors, left_out,
            values_of=read_values, allergens_of=allergens, tidy=lambda name: name, remarks=()):
    items, skipped = [], []
    for entry in printed:
        place = (entry["section"], entry["subsection"])
        if place not in sections:
            raise SystemExit(f"error: unknown section {place}")
        category, label, section_note = sections[place]
        name, notes = split_remarks(entry["name"], [*REMARKS, *remarks])
        if entry["key"] in names:
            printed_name, item = names[entry["key"]]
            if entry["name"] != printed_name:
                raise SystemExit(f"error: {entry['key']} is now {entry['name']!r}; check NAMES")
        else:
            item = add_label(tidy(name), label)
        if entry["key"] in left_out:
            skipped.append(f"{item}: {left_out[entry['key']]}")
            continue
        values = values_of(entry)
        # check_values compares these, so one the page lacks counts as 0 there.
        checked = {**dict.fromkeys(COMPARED, 0), **values}
        notes = [section_note, *notes, check_values(item, checked, source_errors)]
        values = {column: value for column, value in checked.items() if column in values}
        items.append(dict(category=category, item=item, allergens=allergens_of(entry["allergens"]),
                          note=" ".join(filter(None, notes)), **values))
    missing = sorted((set(left_out) | set(names)) - {entry["key"] for entry in printed})
    if missing:
        raise SystemExit(f"error: LEFT_OUT or NAMES lists ids the page doesn't have: {missing}")
    return items, skipped


def run(argv, usage, sections, names, source_errors, left_out, **options):
    if len(argv) != 3:
        raise SystemExit(usage)
    items, skipped = extract(read_page(argv[1]), sections, names, source_errors, left_out, **options)
    finish(items, skipped, source_errors, argv[2])
