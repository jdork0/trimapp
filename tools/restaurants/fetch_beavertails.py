#!/usr/bin/env python3
"""Saves beavertails.com's products page (https://beavertails.com/products)
and the panel it opens for each product, for extract_beavertails.py.

Usage:
    python3 tools/restaurants/fetch_beavertails.py tools/restaurants/sources/beavertails

The page lists the products, but each one's values are only in its panel,
which the page requests when a product is clicked. This makes the same
requests, one at a time. The folder gets products.html and one <id>.html per
product.
"""

import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

PAGE = "https://beavertails.com/products"
PANEL = "https://beavertails.com/index.php"


def get(url, headers={}):
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", **headers})
    with urllib.request.urlopen(request, timeout=40) as response:
        return response.read().decode("utf-8")


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    page = get(PAGE)
    ids = re.findall(r'data-product-id="(\d+)"', page)
    if not ids or len(set(ids)) != len(ids):
        raise SystemExit(f"error: the page lists the products {ids}")
    settings = re.search(r'<div id="sprig-product-overlay-content"[^>]*? data-hx-vals="([^"]*)"', page)
    if not settings:
        raise SystemExit("error: the page has no product panel")
    config = json.loads(html.unescape(settings.group(1)))["sprig:config"]

    os.makedirs(argv[1], exist_ok=True)
    with open(os.path.join(argv[1], "products.html"), "w", encoding="utf-8") as handle:
        handle.write(page)
    for product in ids:
        time.sleep(1)
        query = {"p": "actions/sprig-core/components/render", "productId": product, "sprig:config": config}
        panel = get(f"{PANEL}?{urllib.parse.urlencode(query)}", {"HX-Request": "true"})
        with open(os.path.join(argv[1], f"{product}.html"), "w", encoding="utf-8") as handle:
            handle.write(panel)
    print(f"Saved {argv[1]}: the page and {len(ids)} products.")


if __name__ == "__main__":
    main(sys.argv)
