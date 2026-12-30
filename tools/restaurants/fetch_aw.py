#!/usr/bin/env python3
"""Saves the menu and nutrition data that A&W Canada's site
(https://web.aw.ca/en/our-menu) loads, for extract_aw.py.

Usage:
    python3 tools/restaurants/fetch_aw.py tools/restaurants/sources/aw

The pages are drawn by a script, so their HTML has no values. This asks for
the same data and writes two files, only once everything has been read:

* menu.json, as https://web.aw.ca/api/menu/ sends it: the categories and
  their items.
* items.json, {slug: item}, from https://web.aw.ca/api/menu/<slug>/default
  for each item on the menu (the size its page opens with), and
  https://web.aw.ca/api/menu/<slug> for its other sizes and versions.

Items are read one at a time with a pause, which takes a few minutes.
"""

import json
import os
import sys
import time
import urllib.request

API = "https://web.aw.ca/api/menu/"
PAUSE = 0.4


def get(path):
    """The JSON at the path. For a slug it doesn't know, the site answers
    200 with PHP notices, which isn't JSON."""
    time.sleep(PAUSE)
    try:
        with urllib.request.urlopen(API + path, timeout=40) as response:
            return json.load(response)
    except (OSError, ValueError) as error:
        raise SystemExit(f"error: {API}{path}: {error}")


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    menu = get("")
    items, versions = {}, []
    listed = dict.fromkeys(entry["slug"] for category in menu.values() for entry in category["items"])
    for slug in listed:
        item = get(f"{slug}/default")
        items[item["slug"]] = item
        versions += [option["slug"] for option in item["options"]]
    for slug in versions:
        if slug not in items:
            item = get(slug)
            if item["slug"] != slug:
                raise SystemExit(f"error: {slug} answers with {item['slug']}")
            items[slug] = item
    os.makedirs(argv[1], exist_ok=True)
    for name, data in (("menu.json", menu), ("items.json", items)):
        with open(os.path.join(argv[1], name), "w", encoding="utf-8") as handle:
            json.dump(data, handle, ensure_ascii=False, indent=1)
            handle.write("\n")
    print(f"Saved {len(listed)} menu items in {len(items)} sizes and versions to {argv[1]}.")


if __name__ == "__main__":
    main(sys.argv)
