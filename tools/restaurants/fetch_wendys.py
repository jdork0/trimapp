#!/usr/bin/env python3
"""Saves the data that Wendy's Canadian menu
(https://order.wendys.com/ca/en/national/menu) loads, for extract_wendys.py.

Usage:
    python3 tools/restaurants/fetch_wendys.py tools/restaurants/sources/wendys

The pages are drawn by a script, from two answers of the site's own service:

* menu.json: the Canadian menu, with every item, size, sauce and dressing. Its
  own nutrition values have no carbohydrates, and give all cholesterol as 0.
* nutrition.json: the values an item's page displays, asked for one product
  (or one packet of a sauce or dressing) at a time, as the page does. The
  answers are saved unchanged, by product or component id.

The site number decides the country: the site's script uses 99000 for the
national menu of Canada, and 0 for the United States. Asking for site 0 with
the country set to Canada still gives the US menu, so this checks the menu's
own country and site number. The files are written only once every answer has
been checked for errors.
"""

import json
import os
import sys
import time
import urllib.parse
import urllib.request

API = "https://api.app.prd.wendys.digital/web-client-gateway"
SITE = "99000"  # Canada's national menu
COMMON = {"lang": "en", "cntry": "CA", "sourceCode": "ORDER.WENDYS", "version": "2.27.3", "channel": "WEB"}
PAUSE = 0.4  # seconds between requests


def ask(path, **parameters):
    url = f"{API}/{path}?{urllib.parse.urlencode({**COMMON, **parameters})}"
    with urllib.request.urlopen(url, timeout=60) as response:
        return json.load(response)


def ask_nutrition(product, components):
    data = {"siteNum": SITE, "products": [{"id": product, "components": components}]}
    answer = ask("NutritionServices/rest/nutritionalData", data=json.dumps(data, separators=(",", ":")))
    if answer.get("serviceStatus") != "SUCCESS" or not answer.get("data"):
        raise SystemExit(f"error: product {product} {components}: the site answered {json.dumps(answer)[:500]}")
    time.sleep(PAUSE)
    return answer


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    menu = ask("menu/getSiteMenu", siteNum=SITE, freeStyleMenu="true", menuChannel="WEB_GUEST")
    lists = menu["menuLists"]
    if (lists["country"], lists["siteNumber"], lists["language"]) != ("CA", SITE, "en"):
        raise SystemExit(f"error: this isn't the Canadian menu: {lists['country']}, site {lists['siteNumber']}")

    products = {}
    for entry in lists["salesItems"]:
        if entry["productId"] not in products:
            products[entry["productId"]] = ask_nutrition(entry["productId"], [])

    # One packet of each sauce and dressing that an item gives a choice of.
    # The page asks for it as the only component of that item.
    groups = {group["modifierGroupId"]: group for group in lists["modifierGroups"]}
    modifiers = {modifier["modifierId"]: modifier for modifier in lists["modifiers"]}
    components = {}
    for entry in lists["salesItems"]:
        for group in (groups[key] for key in entry["modifierGroups"]):
            if group.get("displayCode") != "SELECTION":
                continue
            for key in group["modifiers"]:
                component = modifiers[key]["componentId"]
                if component not in components:
                    components[component] = ask_nutrition(entry["productId"], [{"id": component, "quantity": 1}])

    os.makedirs(argv[1], exist_ok=True)
    for name, content in (("menu", menu), ("nutrition", {"products": products, "components": components})):
        with open(os.path.join(argv[1], f"{name}.json"), "w", encoding="utf-8") as handle:
            json.dump(content, handle, ensure_ascii=False, indent=1)
            handle.write("\n")
    print(f"Saved {argv[1]}: {len(products)} products, {len(components)} sauces and dressings.")


if __name__ == "__main__":
    main(sys.argv)
