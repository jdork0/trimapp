#!/usr/bin/env python3
"""Extracts data/burgerspriest.csv from sources/burgerspriest.html, the
nutrition page of theburgerspriest.com as a browser received it.

Usage:
    python3 tools/restaurants/extract_burgerspriest.py \
        tools/restaurants/sources/burgerspriest.html tools/restaurants/data/burgerspriest.csv

The page is built like East Side Mario's; recipe_pages.py reads it and says
what SECTIONS and SOURCE_ERRORS hold. "The Option" is both a burger and its
patty as a topping, and each sauce is both a topping and a larger side, so
toppings and side sauces say so.
"""

import sys

from recipe_pages import run

SECTIONS = {
    ("BURGERS", None): ("Burgers", None, ""),
    ("CHICKEN", None): ("Chicken", None, ""),
    ("VEGETARIAN", None): ("Vegetarian", None, ""),
    ("HOT DOGS", None): ("Hot Dogs", None, ""),
    ("FRIES", None): ("Fries", None, ""),
    ("SHAKES AND TREATS", None): ("Shakes and Treats", None, ""),
    ("TOPPINGS", None): ("Toppings", "topping", ""),
    ("SIDE SAUCES", None): ("Side Sauces", "side sauce", ""),
    ("SECRET MENU", None): ("Secret Menu", None, ""),
    ("BUN TYPES", None): ("Bun Types", None, "On its own, without anything in it."),
}

# Items the page prints doubtfully: (columns left empty, note).
FRIES = "The page prints 0 g of fibre, which is unlikely for fries."
SOURCE_ERRORS = {
    "Large Fresh Cut Fries": ([], FRIES),
    "Medium Fresh Cut Fries": ([], FRIES),
    "Poutine": ([], FRIES),
}

if __name__ == "__main__":
    run(sys.argv, __doc__, SECTIONS, {}, SOURCE_ERRORS, {})
