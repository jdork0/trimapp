#!/usr/bin/env python3
"""Extracts data/originaljoes.csv from sources/originaljoes.html, the
nutrition page of originaljoes.ca as a browser received it.

Usage:
    python3 tools/restaurants/extract_originaljoes.py \
        tools/restaurants/sources/originaljoes.html tools/restaurants/data/originaljoes.csv

The page is built like East Side Mario's; recipe_pages.py reads it and says
what SECTIONS, NAMES and SOURCE_ERRORS hold. The same dish often has another
size as a side or at happy hour, or another recipe on the plant-based menu, so
those say so. Dishes repeated with the same values get the same name, so they
are kept once.
"""

import sys

from recipe_pages import run

SECTIONS = {
    ("SNACK & SHARE", None): ("Snack & Share", None, ""),
    ("BURGERS & HANDHELDS", None): ("Burgers & Handhelds", None, "The page lists sides separately."),
    ("SOUPS & SALADS", None): ("Soups & Salads", None, ""),
    ("CASUAL", None): ("Casual", None, ""),
    ("MAINS", None): ("Mains", None, ""),
    ("THE SWEET SPOT", None): ("The Sweet Spot", None, ""),
    ("SIDES", None): ("Sides", "side", ""),
    ("SAUCES & ADD-ONS", None): ("Sauces & Add-Ons", None, ""),
    ("KIDS", None): ("Kids", "kids", ""),
    ("BRUNCH (SELECT LOCATIONS)", None): ("Brunch", None, "Select locations only."),
    ("HAPPY HOUR", None): ("Happy Hour", None, ""),
    ("PLANT-BASED MENU", None): ("Plant-Based Menu", "plant-based", ""),
    ("MEET YOUR WINTER FAVOURITES", None): ("Winter Favourites", None, ""),
}

NAMES = {
    "OAPPS-011": ("Indiviual Nachos", "Individual Nachos"),
    "OBURG-004": ("Whiskey BBQ Bacon Cheese", "Whiskey BBQ Bacon Cheese Burger"),
    "OBURG-014": ("Carolina BBQ Pulled Pork", "Carolina BBQ Pulled Pork Sandwich"),
    "OSIDE-013": ("Tomato Bacon Soup Cup", "Tomato Bacon Soup (cup)"),
    "OSIDE-019": ("Trufle Parm Crinkle Cut Fries Side", "Truffle Parm Crinkle Cut Fries (side)"),
    "OSIDE-022": ("French Onion Soup", "French Onion Soup"),  # the same bowl as under Soups & Salads
    "OADDON-015": ("Jack Daniel’s BBQ Sauce", "Jack Daniel's BBQ Sauce"),
    "OBRUNCH-009": ("Side - 2 Egg", "2 Eggs (side)"),
    "OHAPPY-004": ("Dynamite Tempura Shrimp", "Dynamite Tempura Shrimp (happy hour)"),
    "OHAPPY-006": ("Sweet Potato Fries (excludes dip)", "Sweet Potato Fries (happy hour)"),
    # The plant-based menu's proteins are also add-ons.
    "OADDON-034": ("Substitute Gluten-Free Bun", "Gluten-Free Bun"),
    "OADDON-035": ("Substitute Soy Chick'n Breast", "Soy Chick'n Breast"),
    "OADDON-036": ("Cajun Soy Chick'n", "Cajun Soy Chick'n Portion"),
    "OADDON-037": ("Substitute Impossible Burger Patty", "Impossible Burger Patty"),
    "OPLANT-011": ("Soy Chick'n Breast", "Soy Chick'n Breast"),
    "OPLANT-012": ("Soy Chick'n Portion", "Soy Chick'n Portion"),
    "OPLANT-013": ("Cajun Soy Chick'n Breast", "Cajun Soy Chick'n Breast"),
    "OPLANT-014": ("Cajun Soy Chick'n Portion", "Cajun Soy Chick'n Portion"),
    "OPLANT-015": ("Impossible Burger Patty", "Impossible Burger Patty"),
}

# Items the page prints wrong or doubtfully: (columns left empty, note).
WINGS = "The page prints {} g of trans fat, which is unlikely for chicken wings."
SOURCE_ERRORS = {
    "Dirt Pie": (["trans_fat_g"], "The page prints 23 g of trans fat, more than its saturated fat, which can't be "
                                  "right; it's left empty."),
    "Chicken Wings with Celery & Carrot Sticks & Ranch Sauce": ([], WINGS.format(6)),
    "Chicken Wings with Celery & Carrot Sticks & Bleu Cheese Dressing": ([], WINGS.format(7)),
}

if __name__ == "__main__":
    run(sys.argv, __doc__, SECTIONS, NAMES, SOURCE_ERRORS, {})
