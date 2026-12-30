#!/usr/bin/env python3
"""Extracts data/montanas.csv from sources/montanas.html, the nutrition page
of montanas.ca as a browser received it.

Usage:
    python3 tools/restaurants/extract_montanas.py \
        tools/restaurants/sources/montanas.html tools/restaurants/data/montanas.csv

The page is built like East Side Mario's; recipe_pages.py reads it and says
what SECTIONS, NAMES and SOURCE_ERRORS hold. Dishes the page prints in several
sections with the same values get the same name, so they are kept once.
"""

import sys

from recipe_pages import run

SIDES_APART = "The page lists sides separately."

SECTIONS = {
    ("CLASSIC KICK-STARTERS", None): ("Classic Kick-Starters", None, ""),
    ("FALL-OF-THE-BONES-RIBS", None): ("Fall-Off-The-Bone Ribs", None, SIDES_APART),
    ("STEAKS", None): ("Steaks", None, SIDES_APART),
    ("DIG IN DISHES", None): ("Dig In Dishes", None, ""),
    ("HAND-HELDS", None): ("Hand-Helds", None, SIDES_APART),
    ("FOR THE LUNCHTIME RUSH", None): ("For the Lunchtime Rush", None, ""),
    ("KIDS", None): ("Kids", "kids", "Sides, desserts and drinks are listed separately."),
    ("KIDS", "SIDES"): ("Kids", "kids side", ""),
    ("KIDS", "DESSERTS"): ("Kids", "kids", ""),
    ("KIDS", "BEVERAGES"): ("Kids", "kids", ""),
    ("THE SWEET STUFF", None): ("The Sweet Stuff", None, ""),
    ("SIDES", None): ("Sides", None, ""),
    ("ADD-ONS", None): ("Add-Ons", "add-on", ""),
    ("SAUCES & DRESSINGS", None): ("Sauces & Dressings", None, ""),
    ("DAILY DEALS", None): ("Daily Deals", None, "The page doesn't say how many tacos this is."),
    ("SURF & TURF 2026", None): ("Surf & Turf 2026", None, ""),
}

NAMES = {
    "MMAIN-008": ("Creamy Mac N' Cheese - Add Crispy Bacon", "Creamy Mac N' Cheese with Crispy Bacon"),
    "MMAIN-009": ("Creamy Mac N' Cheese - Add Buffalo Chicken", "Creamy Mac N' Cheese with Buffalo Chicken"),
    "MMAIN-010": ("Creamy Mac N' Cheese - Add Brisket Burnt Ends", "Creamy Mac N' Cheese with Brisket Burnt Ends"),
    "MMAIN-014": ("Caesar Salad", "Caesar Salad (main size)"),
    "MLUNCH-015": ("Lunch Trio - ½ BBQ Brisket Sandwich", "Lunch Trio - 1/2 BBQ Brisket Sandwich"),
    "MLUNCH-019": ("Chicken Club Salad (Without Chicken)", "Club Salad"),
    "MSIDE-009": ("House Salad (no dressing)", "House Salad (no dressing, side)"),
    "MSIDE-010": ("Caesar Salad", "Caesar Salad (side)"),
    "MDDEAL-001": ("$5 Tacos on Tuesday - Chicken", "Tacos on Tuesday - Chicken"),
    "MDDEAL-002": ("$5 Tacos on Tuesday: Beef", "Tacos on Tuesday - Beef"),
    "MDDEAL-003": ("$5 Tacos on Tuesday: Shrimp", "Tacos on Tuesday - Shrimp"),
    "MDDEAL-004": ("$5 Tacos on Tuesday: Veggie", "Tacos on Tuesday - Veggie"),
    "MDDEAL-005": ('$5 Tacos on Tuesday: BBQ Brisket "Burnt Ends"', 'Tacos on Tuesday - BBQ Brisket "Burnt Ends"'),
}

# Items the page prints doubtfully: (columns left empty, note).
SOURCE_ERRORS = {
    "Chicken Burrito Bowl": ([], "The page prints 1290 Calories, but its fat, carbs and protein add up to about 900."),
    "Buffalo Chicken Tenders (add-on)": ([], "The page prints 320 Calories, but its fat, carbs and protein add up to "
                                             "about 230, which is also what they add to the mac n' cheese."),
}

if __name__ == "__main__":
    run(sys.argv, __doc__, SECTIONS, NAMES, SOURCE_ERRORS, {})
