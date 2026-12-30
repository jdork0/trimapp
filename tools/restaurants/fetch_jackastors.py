#!/usr/bin/env python3
"""Saves the menu of jackastors.com and the nutrition of each of its items,
for extract_jackastors.py.

Usage:
    python3 tools/restaurants/fetch_jackastors.py tools/restaurants/sources/jackastors

It writes two files, only once everything has been read:

* menu.html, as https://jackastors.com/menu/?locationId=921 sends it: every
  section, food and drinks, with the items' allergens. 921 is Mississauga
  (City Centre), whose menu the site shows until a restaurant is chosen.
* items.json, {address: page}, with the page that opens when an item is
  clicked. Only its main part is kept, as sent but for the pictures, which
  are written into the page and are most of its size.

Pages are read one at a time with a pause, which takes a few minutes.
"""

import json
import os
import re
import sys
import time
import urllib.request

LOCATION = "921"
MENU = f"https://jackastors.com/menu/?locationId={LOCATION}"
ITEM = re.compile(r"href='(https://jackastors\.com/items?/[^']+)'")
MAIN = re.compile(r"<main.*?</main>", re.S)
PICTURE = re.compile(r'src="data:image/[^"]*"')
PAUSE = 1


def get(address):
    with urllib.request.urlopen(address, timeout=60) as response:
        return response.read().decode("utf-8")


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    menu = get(MENU)
    addresses = list(dict.fromkeys(ITEM.findall(menu)))
    if not addresses or not all(address.endswith(f"/{LOCATION}/") for address in addresses):
        raise SystemExit(f"error: the menu isn't the one for location {LOCATION}")
    items = {}
    for address in addresses:
        time.sleep(PAUSE)
        found = MAIN.findall(get(address))
        if len(found) != 1 or "let Nutrition_" not in found[0]:
            raise SystemExit(f"error: {address} has no nutrition values")
        items[address] = PICTURE.sub('src=""', found[0])
    os.makedirs(argv[1], exist_ok=True)
    with open(os.path.join(argv[1], "menu.html"), "w", encoding="utf-8", newline="") as handle:
        handle.write(menu)
    with open(os.path.join(argv[1], "items.json"), "w", encoding="utf-8") as handle:
        json.dump(items, handle, ensure_ascii=False, indent=1)
        handle.write("\n")
    print(f"Saved the menu and {len(items)} items in {argv[1]}.")


if __name__ == "__main__":
    main(sys.argv)
