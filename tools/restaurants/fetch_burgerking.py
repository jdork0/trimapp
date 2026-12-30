#!/usr/bin/env python3
"""Saves the nutrition data that burgerking.ca's Nutrition Explorer
(https://www.burgerking.ca/nutrition-explorer) loads, for
extract_burgerking.py.

Usage:
    python3 tools/restaurants/fetch_burgerking.py tools/restaurants/sources/burgerking.json

The page is drawn by a script, so its HTML has no values. They come from one
query to the site's content service. This asks the same query for the names,
nutrition values and allergens only, without pictures, ingredients or filters.
The file is written only once the answer has been checked for errors.
"""

import json
import sys
import urllib.parse
import urllib.request

API = "https://kjfd81ul.apicdn.sanity.io/v2026-04-24/graphql/prod_bk_ca/default"
PAGE = "56ed3383-9c4c-41ae-a125-49cb2f2e6188"  # the Nutrition Explorer
QUERY = """
query staticNutritionPage($id: ID!) {
  StaticPage(id: $id) {
    widgets { ... on NutritionExplorerWidget { menu { options {
      __typename
      ... on Section { name { locale: en } options { __typename ...ItemFragment } }
    } } } }
  }
}
fragment ItemFragment on Item {
  _id
  name { locale: en }
  nutritionWithModifiers {
    calories fat saturatedFat transFat cholesterol sodium carbohydrates fiber sugar proteins weight
  }
  allergens {
    milk eggs fish peanuts shellfish treeNuts soy wheat mustard sesame celery lupin gluten sulphurDioxide
  }
}
"""


def main(argv):
    if len(argv) != 2:
        raise SystemExit(__doc__)
    parameters = {"operationName": "staticNutritionPage", "variables": json.dumps({"id": PAGE}), "query": QUERY}
    with urllib.request.urlopen(f"{API}?{urllib.parse.urlencode(parameters)}", timeout=40) as response:
        answer = json.load(response)
    if answer.get("errors") or not (answer.get("data") or {}).get("StaticPage"):
        raise SystemExit(f"error: the site answered {json.dumps(answer)[:500]}")
    with open(argv[1], "w", encoding="utf-8") as handle:
        json.dump(answer, handle, ensure_ascii=False, indent=1)
        handle.write("\n")
    print(f"Saved {argv[1]}.")


if __name__ == "__main__":
    main(sys.argv)
