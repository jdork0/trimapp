#!/usr/bin/env python3
"""Saves the panel panago.com/nutrition opens for each product, for
extract_panago.py.

Usage:
    python3 tools/restaurants/fetch_panago.py tools/restaurants/sources/panago

The page draws its list with a script, so the list is saved by hand first,
from a browser, as products.tsv in the folder: one line per product with its
sections ("Pizzas > Meat Pizzas"), its name and the number of its panel. Each
panel is a plain page, requested here four at a time and saved as <number>.html
without its scripts, which are only the site's analytics.
"""

import os
import re
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

PANEL = "https://assets.panagopos.com/nutrition/"


def save(folder, name, number):
    """Saves one panel and says whether it has values. The site answers
    "Missing Data" for the products it has none for; those are saved too, so
    the extractor can tell them from a panel that wasn't fetched."""
    request = urllib.request.Request(PANEL + number, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=40) as response:
        panel = response.read().decode("utf-8")
    panel = re.sub(r"<script.*?</script>\s*", "", panel, flags=re.DOTALL)
    has_values = "nutrition-container" in panel
    if not has_values and "missing-data-container" not in panel:
        raise SystemExit(f"error: {name}: the panel is neither a table nor \"Missing Data\"")
    with open(os.path.join(folder, f"{number}.html"), "w", encoding="utf-8") as handle:
        handle.write(panel)
    return has_values


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    with open(os.path.join(argv[1], "products.tsv"), encoding="utf-8") as handle:
        products = [line.rstrip("\n").split("\t") for line in handle]
    with ThreadPoolExecutor(max_workers=4) as pool:
        saved = list(pool.map(lambda product: save(argv[1], product[1], product[2]), products))
    print(f"Saved {argv[1]}: {len(saved)} products, {saved.count(False)} without values.")


if __name__ == "__main__":
    main(sys.argv)
