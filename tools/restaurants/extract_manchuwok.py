#!/usr/bin/env python3
"""Writes data/manchuwok.csv from Manchu Wok's "Nutritional Information"
(no printed date; PDF created March 7, 2024), saved as sources/manchuwok.pdf.

Usage:
    python3 tools/restaurants/extract_manchuwok.py \
        tools/restaurants/sources/manchuwok.pdf tools/restaurants/data/manchuwok.csv

The PDF's tables have no text. TABLES was typed from the pages, and
pdfocr.swift reads the same pages, so the script can compare the two, cell by
cell. It stops when no reading of a cell is the typed value, or when a value
other than a single digit wasn't recognized at all. CONFIRMED lists the cells
that were recognized wrong and checked on the page. Recognition doesn't see
the allergens' check marks, so the script can't check those.

The tables also have vitamins A and C, which the CSV has no column for.
"""

import re
import sys

from build_restaurants import energy_warning
from common import check_values, exact_number, finish, pdf_positioned_lines

# The values typed for each row, in the page's order.
COLUMNS = ["kcal", "fat_g", "sat_fat_g", "trans_fat_g", "cholesterol_mg", "sodium_mg", "carbs_g", "fiber_g",
           "sugars_g", "protein_g", "calcium_dv", "iron_dv"]
# The middle of the serving column, and of each value's, in points. The gap
# before calcium is the vitamins.
SERVING_X, COLUMN_STEP = 94, 26.5
CENTERS = [SERVING_X + COLUMN_STEP * place for place in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13, 14]]

# category → rows: name | serving | values | allergens
TABLES = {
    "Entrees": """
Sweet & Sour Pork | 5oz | 280 17 4.5 0.1 45 110 18 0 17 14 2 6 | Eggs, Soy, Wheat, Sesame Seeds
Sweet & Sour Pork | 6oz | 340 20 5 0.1 55 130 21 0 21 16 2 6 | Eggs, Soy, Wheat, Sesame Seeds
Sweet & Sour Pork | 7oz | 390 24 6 0.1 65 150 25 0 24 19 2 8 | Eggs, Soy, Wheat, Sesame Seeds
Sweet & Sour Pork | 16oz | 900 54 14 0.3 150 350 56 1 55 44 4 15 | Eggs, Soy, Wheat, Sesame Seeds
Honey Garlic Chicken | 5oz | 300 11 1.5 0.2 65 560 35 0 30 15 2 6 | Eggs, Wheat, Sesame Seeds
Honey Garlic Chicken | 6oz | 360 14 2 0.2 80 680 42 0 36 18 2 8 | Eggs, Wheat, Sesame Seeds
Honey Garlic Chicken | 7oz | 420 16 2 0.2 90 790 48 0 42 20 2 10 | Eggs, Wheat, Sesame Seeds
Honey Garlic Chicken | 16oz | 960 36 5 0.5 210 1800 111 1 95 47 4 20 | Eggs, Wheat, Sesame Seeds
Mixed Vegetables | 5oz | 120 9 1 0.1 0 490 8 2 4 3 4 4 | Soy, Sesame Seeds
Mixed Vegetables | 6oz | 150 11 1 0.2 0 580 10 2 5 3 4 4 | Soy, Sesame Seeds
Mixed Vegetables | 7oz | 170 13 1.5 0.2 0 680 11 3 5 4 4 6 | Soy, Sesame Seeds
Mixed Vegetables | 16oz | 390 29 3 0.4 0 1560 26 6 12 9 10 15 | Soy, Sesame Seeds
Orange Chicken | 5oz | 320 12 2 0.1 65 420 27 0 21 15 2 6 | Eggs, Wheat, Sesame Seeds
Orange Chicken | 6oz | 380 15 2 0.2 80 500 32 0 25 17 2 8 | Eggs, Wheat, Sesame Seeds
Orange Chicken | 7oz | 440 17 2.5 0.2 90 590 38 1 29 20 2 10 | Eggs, Wheat, Sesame Seeds
Orange Chicken | 16oz | 1010 40 6 0.4 205 1360 87 1 67 46 4 20 | Eggs, Wheat, Sesame Seeds
Lemon Chicken | 5oz | 230 12 1.5 0 65 200 15 0 9 14 0 6 | Tree Nuts, Eggs, Soy, Wheat
Lemon Chicken | 6oz | 280 15 2 0 80 240 18 0 10 17 2 8 | Tree Nuts, Eggs, Soy, Wheat
Lemon Chicken | 7oz | 320 17 2.5 0 90 280 21 0 12 20 2 10 | Tree Nuts, Eggs, Soy, Wheat
Lemon Chicken | 16 oz | 740 39 6 0 210 640 48 0 28 46 5 30 | Tree Nuts, Eggs, Soy, Wheat
Hunan Beef | 5oz | 210 16 2 0 15 370 7 1 3 9 2 10 | Tree Nuts, Soy
Hunan Beef | 6oz | 250 20 2.5 0 15 440 8 1 3 11 2 15 | Tree Nuts, Soy
Hunan Beef | 7oz | 290 23 3 0 20 510 9 1 4 13 4 15 | Tree Nuts, Soy
Hunan Beef | 16oz | 670 53 7 0 50 1170 21 10 10 30 10 40 | Tree Nuts, Soy
Honey Lemon Chicken | 5oz | 300 12 1 0 0 140 51 1 46 0.4 0 0 | Tree Nuts, Eggs, Soy, Wheat
Honey Lemon Chicken | 6oz | 360 14 1.5 0 0 145 61 1 55 0.4 0 0 | Tree Nuts, Eggs, Soy, Wheat
Honey Lemon Chicken | 7oz | 420 17 1.5 0 0 150 71 1 64 1 0 0 | Tree Nuts, Eggs, Soy, Wheat
Honey Lemon Chicken | 16oz | 960 39 4 0 0 350 163 10 147 3 0 0 | Tree Nuts, Eggs, Soy, Wheat
Black Mushroom Tofu | 5oz | 170 11 1 0 0 300 9 2 5 10 25 35 | Tree Nuts, Soy
Black Mushroom Tofu | 6oz | 200 13 1.5 0 0 360 11 2 6 12 30 40 | Tree Nuts, Soy
Black Mushroom Tofu | 7oz | 230 15 1.5 0 0 420 12 3 7 14 35 45 | Tree Nuts, Soy
Black Mushroom Tofu | 16oz | 530 35 4 0 0 960 28 10 16 32 80 110 | Tree Nuts, Soy
Monogolian Beef | 5oz | 290 23 3 0.5 15 440 11 1 6 8 2 6 | Fish / Shellfish, Soy, Sesame Seeds
Monogolian Beef | 6oz | 350 28 3.5 0.5 15 520 13 2 8 10 2 8 | Fish / Shellfish, Soy, Sesame Seeds
Monogolian Beef | 7oz | 410 33 4 0.5 20 610 16 2 9 11 2 8 | Fish / Shellfish, Soy, Sesame Seeds
Monogolian Beef | 16oz | 940 75 9 1.5 45 1400 36 5 20 26 6 20 | Fish / Shellfish, Soy, Sesame Seeds
Garlic Green Beans | 5oz | 120 7 0.5 0 0 890 12 3 6 3 2 6 | Tree Nuts, Soy, Wheat
Garlic Green Beans | 6oz | 140 8 1 0 0 1060 15 3 7 4 4 6 | Tree Nuts, Soy, Wheat
Garlic Green Beans | 7oz | 160 9 1 0 0 1240 17 4 8 4 4 8 | Tree Nuts, Soy, Wheat
Garlic Green Beans | 16oz | 370 21 3 0 0 2840 39 10 19 10 10 20 | Tree Nuts, Soy, Wheat
Honey Garlic Ribs | 5oz | 380 20 7 0 65 530 36 0 36 13 2 6 | Soy
Honey Garlic Ribs | 6oz | 450 24 8 0 75 630 44 0 43 15 4 6 | Soy
Honey Garlic Ribs | 7oz | 530 28 10 0 90 730 51 0 50 18 4 8 | Soy
Honey Garlic Ribs | 16oz | 1220 64 23 0 210 1670 117 0 115 42 10 20 | Soy
Green Bean Chicken | 5oz | 260 22 2 0.4 20 310 6 2 3 11 2 6 | Soy, Sesame Seeds
Green Bean Chicken | 6oz | 310 26 2.5 0.5 25 380 7 2 4 13 2 6 | Soy, Sesame Seeds
Green Bean Chicken | 7oz | 360 31 2.5 0.5 30 440 8 2 4 15 4 8 | Soy, Sesame Seeds
Green Bean Chicken | 16oz | 830 70 6 1.5 70 1000 19 6 10 34 8 20 | Soy, Sesame Seeds
Breaded Butterfly Shrimp | 5oz | 50 5 0.3 0 25 0 3 0 0 2 0 2 | Fish / Shellfish, Wheat
Breaded Butterfly Shrimp | 6oz | 70 7 0.5 0 35 0 4 0 0 3 0 4 | Fish / Shellfish, Wheat
Breaded Butterfly Shrimp | 7oz | 90 9 0.5 0 45 0 5 0 0 4 0 4 | Fish / Shellfish, Wheat
Breaded Butterfly Shrimp | 16oz | 210 21 2 0 110 0 12 0 0 10 0 10 | Fish / Shellfish, Wheat
General Tso Chicken | 5oz | 380 22 3 0.3 30 840 34 0 12 12 2 6 | Eggs, Soy, Wheat, Sesame Seeds
General Tso Chicken | 6oz | 460 26 4 0.4 35 1005 40 0 14 14 2 8 | Eggs, Soy, Wheat, Sesame Seeds
General Tso Chicken | 7oz | 530 30 4 0.4 40 1170 47 0 16 15 2 10 | Eggs, Soy, Wheat, Sesame Seeds
General Tso Chicken | 16oz | 1430 83 11 1 110 3165 128 0 45 45 4 20 | Eggs, Soy, Wheat, Sesame Seeds
Ginger Beef | 5oz | 350 22 2.5 0.2 40 670 28 0 7 13 2 6 | Eggs, Soy, Wheat, Sesame Seeds
Ginger Beef | 6oz | 420 26 3 0.2 50 800 33 0 8 15 2 8 | Eggs, Soy, Wheat, Sesame Seeds
Ginger Beef | 7oz | 490 30 3.5 0.3 60 930 39 0 10 18 2 8 | Eggs, Soy, Wheat, Sesame Seeds
Ginger Beef | 16oz | 1320 82 9 0.7 150 2530 105 0 26 48 8 20 | Eggs, Soy, Wheat, Sesame Seeds
Kung Pao Chicken | 5oz | 390 23 3 0.4 30 920 34 0 13 12 2 6 | Eggs, Soy, Wheat, Sesame Seeds
Kung Pao Chicken | 6oz | 470 27 3.5 0.5 40 1100 41 0 15 14 2 8 | Eggs, Soy, Wheat, Sesame Seeds
Kung Pao Chicken | 7oz | 540 32 4 0.6 40 1280 47 0 18 16 2 8 | Eggs, Soy, Wheat, Sesame Seeds
Kung Pao Chicken | 16oz | 1470 86 11 1.5 110 3460 128 0 48 45 8 20 | Eggs, Soy, Wheat, Sesame Seeds
Black Pepper Chicken | 5oz | 160 10 1.5 0 25 640 8 1 4 8 2 10 | Soy, Wheat, Sesame Seeds
Black Pepper Chicken | 6oz | 190 13 1.5 0 30 760 10 1 5 10 2 10 | Soy, Wheat, Sesame Seeds
Black Pepper Chicken | 7oz | 220 14 2 0 35 890 11 1 6 11 2 10 | Soy, Wheat, Sesame Seeds
Black Pepper Chicken | 16oz | 600 37 5.5 0 95 2410 30 3 15 30 10 40 | Soy, Wheat, Sesame Seeds
Chicken and Broccoli | 5oz | 160 9 1 0 30 560 8 5 3 3 4 4 | Soy, Wheat, Sesame Seeds
Chicken and Broccoli | 6oz | 190 11 1 0 35 670 10 6 3 4 4 4 | Soy, Wheat, Sesame Seeds
Chicken and Broccoli | 7oz | 220 13 1.5 0 40 780 11 7 4 5 6 8 | Soy, Wheat, Sesame Seeds
Chicken and Broccoli | 16oz | 600 34 4 0 110 2110 30 18 11 11 10 10 | Soy, Wheat, Sesame Seeds
Chicken and Green Beans | 5oz | 150 9 1 0 25 560 10 2 3 8 4 4 | Soy, Wheat, Sesame Seeds
Chicken and Green Beans | 6oz | 180 11 1 0 30 670 11 2 3 10 4 4 | Soy, Wheat, Sesame Seeds
Chicken and Green Beans | 7oz | 210 13 1.5 0 35 780 14 3 4 11 6 6 | Soy, Wheat, Sesame Seeds
Chicken and Green Beans | 16oz | 570 34 4 0 90 2110 38 8 11 30 10 10 | Soy, Wheat, Sesame Seeds
Chicken with Mushrooms | 5oz | 150 10 1 0 25 730 8 1 4 8 4 4 | Soy, Wheat, Sesame Seeds
Chicken with Mushrooms | 6oz | 180 12 1 0 30 870 10 1 5 10 4 4 | Soy, Wheat, Sesame Seeds
Chicken with Mushrooms | 7oz | 210 14 1.5 0 35 1000 11 1.5 6 10 6 6 | Soy, Wheat, Sesame Seeds
Chicken with Mushrooms | 16oz | 570 38 4 0 90 2750 30 4 15 30 20 20 | Soy, Wheat, Sesame Seeds
Black Pepper Beef | 5oz | 180 13 1.5 0 15 590 9 1 4 8 2 6 | Soy, Wheat, Sesame Seeds
Black Pepper Beef | 6oz | 220 15 1.5 0 15 710 10 1 5 10 2 8 | Soy, Wheat, Sesame Seeds
Black Pepper Beef | 7oz | 250 18 2 0 20 820 12 1.5 6 10 4 10 | Soy, Wheat, Sesame Seeds
Black Pepper Beef | 16oz | 680 48 5 0 50 2200 33 4 15 30 8 20 | Soy, Wheat, Sesame Seeds
Beef and Broccoli | 5oz | 190 12 1.5 0 15 560 10 1 4 8 4 4 | Soy, Wheat, Sesame Seeds
Beef and Broccoli | 6oz | 230 14 1.5 0 15 670 12 1 5 10 4 4 | Soy, Wheat, Sesame Seeds
Beef and Broccoli | 7oz | 270 17 2 0 20 780 14 1.5 6 10 6 6 | Soy, Wheat, Sesame Seeds
Beef and Broccoli | 16oz | 720 45 6 0 60 2110 38 4 15 30 20 20 | Soy, Wheat, Sesame Seeds
Beef and Green Beans | 5oz | 180 13 1.5 0 15 560 10 1 4 8 4 4 | Soy, Wheat, Sesame Seeds
Beef and Green Beans | 6oz | 220 16 1.5 0 15 670 12 1 5 10 4 4 | Soy, Wheat, Sesame Seeds
Beef and Green Beans | 7oz | 250 18 2 0 20 780 14 1.5 6 11 6 5 | Soy, Wheat, Sesame Seeds
Beef and Green Beans | 16oz | 680 49 6 0 60 2110 38 4 15 30 20 20 | Soy, Wheat, Sesame Seeds
Salt and Pepper Fish | 5oz | 150 7 1 0.1 125 830 10 0 0 13 4 4 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Salt and Pepper Fish | 6oz | 180 8 1 0.1 150 990 12 1 1 15 6 4 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Salt and Pepper Fish | 7oz | 210 9 1 0.2 175 1160 14 1 1 18 6 4 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Salt and Pepper Fish | 16oz | 570 26 4 0.3 470 3130 37 0 0 50 20 20 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Chop Suey | 5oz | 140 10 1 0 0 510 11 3 3 2 4 4 | Soy, Sesame Seeds
Chop Suey | 6oz | 170 12 1 0 0 610 13 4 4 2 4 4 | Soy, Sesame Seeds
Chop Suey | 7oz | 200 14 1.5 0 0 710 15 4 4 4 6 6 | Soy, Sesame Seeds
Chop Suey | 16oz | 530 38 3.5 0 0 1920 41 11 11 8 20 20 | Soy, Sesame Seeds
""",
    "Starches": """
Shanghai Noodles | 8oz | 380 22 3 0.3 60 1300 31 2 7 13 4 15 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Shanghai Noodles | 9oz | 430 25 3 0.4 65 1460 35 2 8 15 4 15 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Shanghai Noodles | 10oz | 470 28 3.5 0.4 75 1630 39 3 9 17 4 20 | Eggs, Fish / Shellfish, Soy, Wheat, Sesame Seeds
Shanghai Noodles | 16oz | 760 45 6 0.5 1115 2600 62 4 14 26 8 30 | Eggs, Soy, Wheat, Sesame Seeds
Lo Mein Noodles | 8oz | 270 14 1.5 0.2 25 670 30 3 7 6 6 15 | Eggs, Soy, Wheat, Sesame Seeds
Lo Mein Noodles | 9oz | 300 16 1.5 0.2 25 750 34 4 8 7 6 15 | Eggs, Soy, Wheat, Sesame Seeds
Lo Mein Noodles | 10oz | 330 17 2 0.3 30 840 38 4 8 8 6 15 | Eggs, Soy, Wheat, Sesame Seeds
Lo Mein Noodles | 16oz | 530 28 3 0.4 45 1340 61 6 14 13 10 25 | Eggs, Soy, Wheat, Sesame Seeds
Fried Rice | 8oz | 390 13 1.5 0.2 70 1100 59 2 2 9 2 6 | Eggs, Soy, Sesame Seeds
Fried Rice | 9oz | 440 15 1.5 0.3 80 1240 67 2 2 10 2 6 | Eggs, Soy, Sesame Seeds
Fried Rice | 10oz | 490 16 1.5 0.3 90 1380 74 3 2 12 2 8 | Eggs, Soy, Sesame Seeds
Fried Rice | 16oz | 790 26 2.5 0.5 145 2210 118 4 3 19 2 10 | Eggs, Soy, Sesame Seeds
""",
    "Sides": """
Chicken Balls – 3 pcs | 75g | 220 14 2 0.3 15 520 14 1 3 8 2 10 | Soy, Wheat
Chicken Balls – 4 pcs | 100g | 290 19 2.5 0.4 20 690 18 1 4 11 2 10 | Soy, Wheat
Chicken Wings – 3 pcs | | 290 14 4 0.2 95 70 27 1 0 17 2 15 | Eggs, Soy, Wheat
Chicken Wings – 4 pcs | | 380 18 5 0.2 125 95 36 1 0 23 2 15 | Eggs, Soy, Wheat
Egg Roll | 100g | 180 4 0.5 0 10 590 31 0 4 7 2 15 | Eggs, Wheat
Spring Roll | 50g | 70 1 0 0 0 290 36 1 0 23 2 15 | Eggs, Wheat
""",
    "Soups": """
Egg Drop Soup | 375g | 70 3.5 0.5 0 60 850 7 1 4 3 2 4 | Tree Nuts, Eggs, Soy
Hot & Sour Soup | 375g | 130 4.5 1 0 35 940 16 2 6 8 15 50 | Tree Nuts, Soy, Wheat
Wonton Soup | 375g | 190 11 3.5 0 30 1140 14 0 2 9 2 7 | Tree Nuts, Soy, Wheat
Beef Noodle Soup | 740g | 400 12 4 0 45 1340 44 2 6 27 4 20 | Tree Nuts, Soy, Wheat
Chicken Dumpling Soup | 740g | 380 7 0.4 0 15 1590 64 2 10 11 4 4 | Tree Nuts, Eggs, Soy, Wheat
Chicken Noodle Soup | 740g | 340 5 1 0 65 1330 44 2 6 28 4 8 | Tree Nuts, Soy, Wheat
Pork Dumpling Noodle Soup | 740g | 400 11 2.5 0 105 1450 45 3 7 28 6 15 | Tree Nuts, Eggs, Soy, Wheat
Seafood Noodle Soup | 740g | 370 6 1 0 85 1680 50 2 6 26 8 80 | Tree Nuts, Fish / Shellfish, Soy, Wheat
Shrimp Dumpling Noodle Soup | 740g | 390 7 3 0 85 1750 65 2 8 15 4 4 | Tree Nuts, Eggs, Fish / Shellfish, Soy, Wheat
Vegetable Noodle Soup | 715g | 240 3.5 0.5 0 0 1310 49 4 8 5 6 10 | Tree Nuts, Soy, Wheat
Pork Ramen Noodle Soup | 640g | 760 27 10 0 145 1800 81 6 6 36 10 8 | Tree Nuts, Eggs, Fish / Shellfish, Soy, Wheat
Beef Noodle Soup | 740g | 400 12 4 0 45 1340 44 2 6 27 4 20 | Tree Nuts, Soy, Wheat
Pork Dumpling Noodle Soup | 740g | 400 11 2.5 0 105 1450 45 3 7 28 6 15 | Tree Nuts, Eggs, Soy, Wheat
Chicken Noodle Soup | 740g | 340 5 1 0 65 1330 44 2 6 28 4 8 | Tree Nuts, Soy, Wheat
""",
}

NAMES = {"Monogolian Beef": "Mongolian Beef"}
LEFT_OUT = {
    "Honey Lemon Chicken": "the values have no cholesterol and almost no protein, so they can't include the chicken",
    "Breaded Butterfly Shrimp": "the values are far too low for the serving's weight, with no sodium",
}

BROCCOLI = (["fiber_g", "protein_g"],
            "The guide prints far less protein than for the other chicken dishes, and far more fibre than for "
            "Beef and Broccoli; both are left empty.")
SOURCE_ERRORS = {
    "Chicken and Broccoli (5 oz)": BROCCOLI,
    "Chicken and Broccoli (6 oz)": BROCCOLI,
    "Chicken and Broccoli (7 oz)": BROCCOLI,
    "Chicken and Broccoli (16 oz)": BROCCOLI,
    "Hunan Beef (16 oz)": (
        ["fiber_g"], "The guide prints 10 g of fibre, but 1 g for 7 oz; it's left empty."),
    "Salt and Pepper Fish (16 oz)": (
        ["fiber_g", "sugars_g"], "The guide prints 0 g of fibre and sugars, but 1 g for 7 oz; both are left empty."),
    "Shanghai Noodles (16 oz)": (
        ["cholesterol_mg"], "The guide prints 1115 mg of cholesterol, but 75 mg for 10 oz; it's left empty. It marks "
        "Fish / Shellfish for the smaller sizes, but not for this one."),
    "Spring Roll": (
        ["carbs_g", "fiber_g", "sugars_g", "protein_g", "calcium_dv", "iron_dv"],
        "From carbs on, the guide repeats the values of 4 chicken wings; they are left empty."),
}

# (page, name, serving, column): what was recognized instead of the typed
# value, which was checked on the enlarged page.
CONFIRMED = {
    (1, "Sweet & Sour Pork", "5oz", "kcal"): ["08z"],
    (1, "Sweet & Sour Pork", "5oz", "fat_g"): [],
    (1, "Sweet & Sour Pork", "5oz", "sat_fat_g"): [],
    (1, "Sweet & Sour Pork", "5oz", "trans_fat_g"): ["lo"],
    (1, "Sweet & Sour Pork", "5oz", "carbs_g"): [],
    (1, "Lemon Chicken", "16oz", "serving"): ["16", "oz"],
    (2, "Garlic Green Beans", "5oz", "protein_g"): ["co"],
    (2, "Garlic Green Beans", "7oz", "carbs_g"): [],
    (2, "Ginger Beef", "16oz", "carbs_g"): ["901"],
    (2, "Kung Pao Chicken", "5oz", "sodium_mg"): ["oz6"],
    (3, "Black Pepper Beef", "5oz", "trans_fat_g"): ["o"],
    (3, "Black Pepper Beef", "5oz", "fiber_g"): ["l"],
    (3, "Fried Rice", "10oz", "cholesterol_mg"): ["06"],
    (4, "Chicken Balls – 3 pcs", "75g", "trans_fat_g"): ["o"],
    (4, "Chicken Balls – 3 pcs", "75g", "iron_dv"): [],
    (4, "Shrimp Dumpling Noodle Soup", "740g", "name"): ["shrimpdumplingnoodlesour"],
}


def typed_rows():
    """(category, name, serving, [12 values], allergens) for each row."""
    for category, table in TABLES.items():
        for line in table.strip().splitlines():
            name, serving, values, allergens = [cell.strip() for cell in line.split("|")]
            values = values.split()
            if len(values) != len(COLUMNS):
                raise SystemExit(f"error: {name} has {len(values)} values")
            yield category, name, serving.replace(" ", ""), values, allergens


def plain(text):
    """The text without spaces and punctuation, which recognition varies."""
    return re.sub(r"[^a-z0-9.]", "", text.lower()).strip(".")


def middle(piece):
    return piece.y + piece.height / 2


def recognized_rows(pdf_path):
    """[(page, names, [readings of each cell])], one for each row of the tables,
    top to bottom. The tiles overlap, so most cells have several readings."""
    pieces = [piece for piece in pdf_positioned_lines(pdf_path, "pdfocr.swift") if 98 < middle(piece) < 590]
    rows = []
    for piece in sorted((piece for piece in pieces if piece.x < 30), key=lambda piece: (piece.page, middle(piece))):
        if rows and rows[-1][0].page == piece.page and middle(piece) - middle(rows[-1][0]) < 5:
            rows[-1].append(piece)
        else:
            rows.append([piece])
    result = []
    for names in rows:
        cells = [set() for _ in CENTERS]
        for piece in pieces:
            if piece.page == names[0].page and piece.x > 82 and abs(middle(piece) - middle(names[0])) < 5:
                for word, x in piece.words():
                    for cell, center in zip(cells, CENTERS):
                        if abs(x - center) < 9 and plain(word):
                            cell.add(plain(word))
        if any(cells[1:]):
            cells[0] = {re.sub(r"0z$", "oz", text) for text in cells[0]}  # "60z"
            result.append((names[0].page, {plain(name.text) for name in names}, cells))
    return result


def check_against_page(rows, pdf_path):
    found = recognized_rows(pdf_path)
    if len(found) != len(rows):
        raise SystemExit(f"error: {len(rows)} rows typed, but {len(found)} recognized")
    problems, unseen = {}, 0
    for (_, name, serving, values, _), (page, names, cells) in zip(rows, found):
        if plain(name) not in names:
            problems[page, name, serving, "name"] = sorted(names)
        for column, typed, readings in zip(["serving", *COLUMNS], [serving, *values], cells):
            if not readings and len(typed) < 2:
                unseen += bool(typed)
            elif typed not in readings:
                problems[page, name, serving, column] = sorted(readings)
    if problems != CONFIRMED:
        different = [f"{key}: {problems.get(key)}, confirmed {CONFIRMED.get(key)}"
                     for key in {**problems, **CONFIRMED} if problems.get(key) != CONFIRMED.get(key)]
        raise SystemExit("error: the typed tables and the page differ:\n" + "\n".join(different))
    print(f"All {len(rows)} typed rows match the page ({len(CONFIRMED)} cells confirmed by eye, "
          f"{unseen} single digits not recognized).")


def item_name(name, serving):
    name = re.sub(r" – (\d+) pcs$", r" (\1 pieces)", NAMES.get(name, name))
    return f"{name} ({serving[:-2]} oz)" if serving.endswith("oz") else name


def main(argv):
    if len(argv) != 3:
        raise SystemExit(__doc__)
    rows = list(typed_rows())
    check_against_page(rows, argv[1])
    calories = {(name, serving): exact_number(values[0]) for _, name, serving, values, _ in rows}
    items, left_out = [], []
    for category, name, serving, values, allergens in rows:
        item = item_name(name, serving)
        if name in LEFT_OUT:
            left_out.append(f"{item}: {LEFT_OUT[name]}")
            continue
        row = dict(zip(COLUMNS, map(exact_number, values)))
        if serving.endswith("g"):
            row["serving_g"] = exact_number(serving[:-1])
        notes = [check_values(item, row, SOURCE_ERRORS)]
        warning = energy_warning({**dict.fromkeys(COLUMNS), **row})
        if warning:
            raise SystemExit(f"error: {item}: {warning} Check the page and add it to SOURCE_ERRORS")
        # 16 oz is 2.3 times 7 oz, but many dishes print 2.7 times the values.
        if serving == "16oz" and calories.get((name, "7oz"), row["kcal"]) * 2.5 < row["kcal"]:
            notes.append("The guide's values are about 2.7 times those for 7 oz, more than the weights suggest.")
        items.append(dict(category=category, item=item, allergens=allergens, note=" ".join(filter(None, notes)), **row))
    finish(items, left_out, SOURCE_ERRORS, argv[2])


if __name__ == "__main__":
    main(sys.argv)
