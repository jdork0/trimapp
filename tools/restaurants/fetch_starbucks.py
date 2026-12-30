#!/usr/bin/env python3
"""Saves the menu and nutrition data that starbucks.ca loads, for
extract_starbucks.py.

Usage:
    python3 tools/restaurants/fetch_starbucks.py tools/restaurants/sources/starbucks

It writes two files, only once everything has been read:

* menu.json, as https://www.starbucks.ca/apiproxy/v1/ordering/menu sends it:
  the categories and their products.
* products.json, {uri: product}, from
  https://www.starbucks.ca/apiproxy/v1/ordering/407/hot and so on. The
  customization options are dropped: they are most of the data, and have no
  nutrition values.

Products are read one at a time with a pause, which takes about 5 minutes.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://www.starbucks.ca/apiproxy/v1/ordering/"
PAUSE = 0.7
TRIES = 4


def get(path):
    """The JSON at the path. The site sometimes answers 500 or 502, so it's
    asked again a few times."""
    request = urllib.request.Request(API + path, headers={"Accept": "application/json"})
    for attempt in range(1, TRIES + 1):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code < 500 or attempt == TRIES:
                raise SystemExit(f"error: {path}: {error}")
        except OSError as error:
            if attempt == TRIES:
                raise SystemExit(f"error: {path}: {error}")
        time.sleep(2 * attempt)


def uris(category):
    """The uri of every product in the category and those under it."""
    for product in category["products"]:
        yield product["uri"]
    for child in category["children"]:
        yield from uris(child)


def without_options(answer, uri):
    """The answer's only product, without its customization options."""
    if len(answer["products"]) != 1:
        raise SystemExit(f"error: {uri} has {len(answer['products'])} products, not 1")
    product = dict(answer["products"][0])
    del product["productOptions"]
    product["sizes"] = [{key: value for key, value in size.items() if key != "defaultOptionValues"}
                        for size in product["sizes"]]
    return product


def write(value, path):
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(value, handle, ensure_ascii=False, indent=1)
        handle.write("\n")


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    menu = get("menu")
    products = {}
    for uri in dict.fromkeys(uri for category in menu["menus"] for uri in uris(category)):
        time.sleep(PAUSE)
        products[uri] = without_options(get(uri.removeprefix("/product/")), uri)
    os.makedirs(argv[1], exist_ok=True)
    write(menu, os.path.join(argv[1], "menu.json"))
    write(products, os.path.join(argv[1], "products.json"))
    print(f"Saved {len(products)} products.")


if __name__ == "__main__":
    main(sys.argv)
