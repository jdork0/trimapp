# Trim

**Track what matters to you. Trim the rest.**

Trim is a free, simple calorie tracker for iPhone. Scan, search or quick-add
your food, and see only what matters to you. No ads, no account, no subscription.

<p align="center">
  <img src="docs/screenshots/day.png" width="32%" alt="The Day screen: a line drawing of a plate with 1,078 calories remaining, the day's totals, and breakfast">
  <img src="docs/screenshots/add-food.png" width="32%" alt="Adding to lunch: search, scan a barcode, quick add calories, and recent foods">
  <img src="docs/screenshots/week.png" width="32%" alt="The Week screen: average calories and a chart of each day against the goal">
</p>

**[Download Trim: Food Diary on the App Store](https://apps.apple.com/ca/app/trim-food-diary/id6847638453)**,
available in Canada. Anywhere else, you can [build it yourself](#building).

[Help and feedback](https://github.com/jdork0/trimapp/issues) ·
[Privacy policy](PRIVACY.md) ·
[Licences](#licences)

## What it does

### Log food quickly

* **Scan a barcode**, search by name, or just enter the calories.
* **Search offline**: about 6,000 foods from Health Canada's Canadian Nutrient
  File, over 100,000 packaged products sold in Canada from Open Food Facts,
  and menus from popular restaurant chains. If a product isn't there, Trim can
  look it up online.
* **Log it again in a tap or two**: recent foods come first, and you can save
  foods and whole meals.
* **Save recipes** and log them by the serving.
* **Everyday meals**: pick the foods you have every day, and Trim adds them for
  you.
* **Name and arrange your meals** to match how you eat.

### See only what you care about

Calories, protein, carbs and fat are always there. Everything else is optional,
and you can change your mind at any time:

* **Nutrients**, such as fibre, sodium and vitamin D, next to Health Canada's
  daily amounts for your age and sex. Hide the ones you don't need.
* **Macro goals** that split your calories between protein, carbs and fat.
* **Exercise and steps**, typed in or read from Apple Health. You choose
  whether exercise adds to your calories for the day.
* **Alcohol**, with its calories and standard drinks.
* **Weight and body fat**, typed in or read from Apple Health.

<p align="center">
  <img src="docs/screenshots/nutrients.png" width="32%" alt="A day's nutrients, with amounts next to daily targets, such as 11 of 25 g of fibre">
  <img src="docs/screenshots/weight.png" width="32%" alt="The Weight screen: the latest weight, the change since the start and a one-month chart">
  <img src="docs/screenshots/dark.png" width="32%" alt="The Day screen in dark mode">
</p>

### See how it adds up

* The **week view** shows each day against your goal, with your averages.
* The **weight chart** follows your progress from a week to all time.
* With a **goal weight**, Trim can suggest a daily calorie goal at the pace you
  pick.

### Make it yours

Use the line-art look or the standard iPhone one, pick an accent colour, and
switch between light and dark with your phone.

### Share and keep your data

* **Share a food, meal or recipe** with someone else who uses Trim, by AirDrop
  or Messages. They see what's in it before adding it.
* **Your diary stays on your phone.** Trim goes online only to look up a product
  in Open Food Facts, and sends only the barcode or search text. The
  [privacy policy](PRIVACY.md) has the details.
* **Export a copy** whenever you like, and import it on a new phone.

Trim needs iOS 17 or later. The packaged products and nutrient targets are
Canadian. Trim isn't medical advice: talk to a doctor or dietitian before
changing your diet or exercise.

*The screenshots show made-up sample data.*

## Help and feedback

[Open an issue](https://github.com/jdork0/trimapp/issues) to ask a question,
report a problem or suggest something. Issues are public, so leave out personal
and health details.

---

The rest of this page is for people who want to build Trim or work on it. The
designs are in [`docs/designs/calorie-tracker.md`](docs/designs/calorie-tracker.md)
and [`docs/designs/weight-tracking.md`](docs/designs/weight-tracking.md).

## Building

1. Open `Trim.xcodeproj` in Xcode 16 or later.
2. To run on an iPhone, choose your own team in Signing & Capabilities for
   the `Trim` and `TrimPreview` targets, and change their bundle IDs to ones
   of your own. The preview's must start with the app's. The Simulator needs
   neither.
3. Choose a run destination and press Run.

## Running tests

```sh
xcodebuild -project Trim.xcodeproj -scheme Trim \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' test
```

Replace `iPhone 17` and `27.2` with any iPhone simulator and its iOS version
from `xcrun simctl list devices available`. Without `OS`, Xcode looks only at
the newest iOS installed, which may have no simulators.

## Rules that protect the data

* Never change `Migrations.applicationID` ("CALT"). Every backup carries it,
  including those CalTrack made, and import rejects any file without it.
* Never edit or remove a migration once its export fixture
  (`TrimTests/Fixtures/exports/vN.sqlite`) exists: v1 since 2026-12-08,
  v2 and v3 since 2026-12-09, v4 since 2026-12-10, v5, v6 and v7 since
  2026-12-13, v8 and v9 since 2026-12-14, v10 and v11 since 2026-12-17,
  v12 since 2026-12-19, v13 since 2026-12-21, v14 since 2026-12-22, v15
  since 2026-12-25, v16 since 2026-12-26, v17 since 2026-12-30. Before its
  fixture exists, delete the app from the phone before installing a build
  with an edited migration, and save the fixture before any build with a new
  migration goes on the phone. Once a build with a migration is uploaded to
  TestFlight or the App Store, deleting the app is no longer a way out: other
  people have it too.
* Add an export fixture to `TrimTests/Fixtures/exports/` for every new
  schema version.
* Never change or remove what version 1 of the shared file (`.trimfood`)
  holds: files already sent stay on other people's phones.
  `TrimTests/Fixtures/shared/v1.trimfood` must always open. A change that
  older builds would misread needs a new version number in
  `SharedItem.swift`.

## Rebuilding `cnf.sqlite`

`Trim/Resources/cnf.sqlite` is built from Health Canada's Canadian
Nutrient File 2026 and committed. Rebuild it only when the script, the alias
list or the CNF edition changes.

1. Download `cnf_fcen_all-files-data_2026.zip` ("all files", CSV) from the
   Canadian Nutrient File dataset on open.canada.ca, in a browser (the site
   refuses scripted downloads). Unzip it into `tools/cnf-csv/`, which git
   ignores. Only `Food_Name.csv`, `Nutrient_Name.csv`, `Nutrient_Amount.csv`,
   `Measure_Name.csv` and `Measure_Weight_Conversion.csv` are read.
2. Run:

   ```sh
   python3 tools/build_cnf.py --csv-dir tools/cnf-csv \
     --aliases tools/cnf_aliases.csv --out Trim/Resources/cnf.sqlite
   ```

   The files are read as UTF-8; pass `--encoding` to change that. The script
   stops without touching the output if a file, column or nutrient is
   missing, an alias points to a missing food, or fewer than 5,000 foods are
   written.
3. Run the app tests; `CNFDatabaseTests` checks the bundled file.

`tools/cnf_aliases.csv` maps everyday words (`egg`, `banana`) to the CNF
food they should find first. Add a row whenever a search misses a food you
expected. The script's own tests run with `python3 tools/test_build_cnf.py`.

## Rebuilding `off.sqlite`

`Trim/Resources/off.sqlite` is the offline copy of the Open Food
Facts products sold in Canada, committed like `cnf.sqlite`. Open Food Facts
changes daily, so rebuild it now and then, for example before reinstalling
when the signing expires.

1. Download the CSV export (about 1.6 GB) somewhere outside the repository:

   ```sh
   curl -L -o ~/Downloads/off-products.csv.gz \
     https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz
   ```

2. Run (about 2–3 minutes):

   ```sh
   python3 tools/build_off.py --csv ~/Downloads/off-products.csv.gz \
     --out Trim/Resources/off.sqlite
   ```

   It prints how many products it kept and why the rest were left out. It
   stops without touching the output if a column is missing or fewer than
   20,000 products are written.
3. Run the app tests; `OFFDatabaseTests` checks the bundled file. Delete
   the download afterwards.

Besides calories and macros, each product keeps the other Nutrition Facts
nutrients and vitamins A, D, C, folate and B12 per 100 g or 100 mL, in g
as in the export (`NUTRIENT_COLUMNS` in the script). The app converts them
to mg and µg. The 2026-12-30 build has 104,320 products and is 20.6 MB.

The script's own tests run with `python3 tools/test_build_off.py`.

## Restaurant menus (`restaurants.sqlite`)

`Trim/Resources/restaurants.sqlite` holds the nutrition values
restaurants publish, one serving per item, and is committed like the other
two databases. Nothing about it runs in an Xcode build. Everything that
makes it is in `tools/restaurants/`:

* `sources/`: each restaurant's original document (a PDF, a saved web page,
  or a folder with a page and its data), kept for checking. The documents
  belong to the restaurants, so they aren't in the public repository.
  `restaurants.csv` says where each one came from.
* `data/<id>.csv`: the reviewed values, one file per restaurant, in the
  columns `common.py` lists. This is the source of truth: fix a value here.
  Every value the restaurant reports is kept, including the allergen
  statement, which the app doesn't show; a value it doesn't report is left
  empty, never 0.
* `restaurants.csv`: one row per restaurant: `id` (the CSV's name), the
  name shown as the brand, the source and its edition.
* `extract_<id>.py`: the one-off script that turned that restaurant's
  document into its CSV. Each restaurant lays its table out differently.
  They read PDFs through two PDFKit helpers: `pdftext.swift` (text in
  reading order) and `pdflines.swift` (each line with its position, for
  tables whose reading order doesn't follow their rows). `pdfocr.swift`
  prints the same as `pdflines.swift` for a PDF without readable text; it
  makes mistakes, so check its result against the pages.

### Adding a restaurant, or a new edition of one

1. Save the restaurant's nutrition document to
   `tools/restaurants/sources/<id>.pdf`. Many sites refuse scripted
   downloads; print the web page to PDF from a browser instead, or save it
   as `<id>.html` ("HTML only") when its text keeps each name with its
   values. If the page loads its values separately, save the page and those
   responses in a folder, `<id>/`.
2. Write `tools/restaurants/data/<id>.csv`, either by hand or with an
   extractor modelled on the closest existing one:

   * `extract_subway.py`: one text line per item.
   * `extract_harveys.py`: names and values in separate blocks, paired in
     order.
   * `extract_papajohns.py`: a web page with one table per item, columns
     by size and crust, read by position.
   * `extract_dominos.py`: bilingual tables read by position, including
     cells the guide prints wrong (`SOURCE_ERRORS`: left empty, with a
     note).
   * `extract_timhortons.py`: one plain table over many pages, with names
     and numbers paired by position.
   * `extract_kfc.py`: a plain table with sizes as rows, and ranges (left
     out).
   * `extract_arbys.py`: one text line per item, with its allergens.
   * `extract_marybrowns.py`: one text line per cell, and values per serving
     of a shared item.
   * `extract_eastsidemarios.py`: a saved web page, with the size or menu
     added to names that repeat.
   * `extract_mcdonalds.py`: a folder with a saved page, which lists the
     items and sizes, and the JSON data it loads, with drinks in mL. Its
     potassium is left out: the totals skip ingredients without a figure.
   * `extract_landmark.py`: one row of cells per item, with servings in g, mL
     or oz, and bags of candy whose values are for one serving.
   * `extract_starbucks.py`: the JSON data the menu's pages load, saved by
     `fetch_starbucks.py`, with every size of a drink in mL. The site also
     gives caffeine, which the CSV has no column for.
   * `extract_pizzapizza.py`: one table of every product in a saved web page,
     with servings as slices, pieces, ounces or grams. The site's copies of
     the table drop different decimal points, so it says which one to save.
   * `extract_muchoburrito.py`: the published spreadsheet a calculator page
     loads, with one row per ingredient and size. Values the sheet leaves out
     are taken from the same portion elsewhere in it, with a note.
   * `extract_burgerking.py`: the JSON data a page drawn by a script loads,
     saved by `fetch_burgerking.py`. The data has two sets of values and a
     weight; only the set the page displays is used.
   * `extract_popeyes.py`: a plain table with one line per cell, or a few
     cells merged, and portions ("1 Pc", "Lg") that go in the name.
   * `extract_boosterjuice.py`: a plain table whose cells PDFKit merges in
     different ways, so each row is read as one text. Volumes go in the name,
     and "(S)" is Snack or Small depending on the section.
   * `extract_dairyqueen.py`: a web page saved from a browser, with one table
     per section and allergens as codes. One row is a cell short, so `MISSING`
     says which value it lacks.
   * `extract_kelseys.py`: a saved web page built like East Side Mario's,
     read with that extractor's page reader. Headings that exclude sides
     become notes, and wing sauces say how many wings they are for.
   * `extract_whitespot.py`: a table whose names are centred beside one or
     more rows of numbers, so both are split into groups by the space between
     them and paired. Extras printed in several sections are kept once.
   * `extract_beavertails.py`: a folder with a saved page, which lists the
     products, and the panel it opens for each one, saved by
     `fetch_beavertails.py`. Products with calorie ranges are left out, and
     nutrients a panel doesn't list stay empty.
   * `extract_bostonpizza.py`: a saved web page with a list of values per
     size, and pizzas per slice. Versions the page doesn't label have their
     calories in the name, with a note.
   * `extract_aw.py`: the JSON data A&W Canada's menu pages load, saved by
     `fetch_aw.py`, with one entry per size or version. The pages print
     drinks' mL as grams, so those go in the name.
   * `extract_jackastors.py`: a folder with a saved menu and the page of each
     of its items, saved by `fetch_jackastors.py`. Values are for one of 2
     servings when the page says "Serving For 2", and for one gram when it
     gives grams, so those are multiplied. Some items have only calories,
     from the menu's text.
   * `extract_lonestar.py`: one table over several pages, with names and
     numbers paired by position and every row listed with its name in the
     app. Many calories count a side the other values don't, so they get a
     note.
   * `extract_swisschalet.py`: a saved web page built like East Side Mario's,
     read with that extractor's page reader. The page doesn't say what a
     dinner includes, so a note gives what its weight and carbs match. Two
     packs that print less than their wings alone would weigh are left out.
   * `extract_wendys.py`: the JSON data a menu's pages load, saved by
     `fetch_wendys.py`: the menu, and one answer per product. The site number
     decides the country, so both scripts check that it's Canada's. Salads
     include their dressing, and each packet of sauce is its own row.
   * `extract_secondcup.py`: one long table with a row per milk and size, and
     each drink's name printed once, sideways, beside its rows. The script
     lists the drinks in order, because some names are cut short or blank.
   * `extract_teriyakiexperience.py`: a folder with the menu's category pages
     and the site's data for every item. Other proteins are worked out as the
     page does, without cholesterol, and items with placeholder values are
     left out. The site refuses repeated scripted requests, so save the pages
     from a browser.
   * `extract_montanas.py`, `extract_originaljoes.py`,
     `extract_burgerspriest.py`: saved web pages built like East Side
     Mario's. `recipe_pages.py` holds what they share, so each one is only its
     sections, the names to change and the values to doubt. The sites refuse
     scripts, so save the pages from a browser.
   * `extract_sthubert.py`: the same kind of page, but calcium and iron have a
     percent sign even when they are milligrams, so they are kept only for the
     items where it's clear. Potassium is left out. Some names come from the
     French page, where the English one repeats a name or a size.
   * `extract_panago.py`: a folder with the site's list of products and its
     allergen chart, both saved from a browser because scripts draw them, and
     one panel per product, saved by `fetch_panago.py`. The panels don't say
     what a serving is, so the names say what other listings of the same
     values call it.
   * `extract_edojapan.py`: one text line per item, with servings in grams,
     pieces, mL or ounces. The substitutions are left out, because they are
     differences.
   * `extract_thekeg.py`: one table row per item, where PDFKit merges cells
     that aren't neighbours, so values are placed by both ends of a line. The
     lunch menu's repeats get the dinner menu's names, so they are kept once.
   * `extract_newyorkfries.py`: a PDF whose letters are drawn shapes. The
     tables are typed into the script, which checks them against what
     `pdfocr.swift` recognizes on the pages. The site refuses scripts, so save
     the PDF from a browser.
   * `extract_thaiexpress.py`: one table row per item, with values placed by
     column. The guide gives a meal's parts (sauce, protein, rice or noodles),
     so the names and notes say what to add. Gluten-friendly and vegan versions
     differ only by an icon, so the script lists them in order. Many rows have
     sugars and fibre swapped; the script swaps them back.
   * `extract_manchuwok.py`: tables without text, typed into the script and
     checked cell by cell, by position, against what `pdfocr.swift`
     recognizes. Servings in ounces go in the name. Dishes whose values can't
     include the meat, or are far too low for their weight, are left out.
   * `extract_cactusclub.py`: one table row per item, where PDFKit merges
     neighbouring cells but none is empty, so each row is read left to right.
     Dips, dressings and sides are rows of their own; repeats are kept once,
     and the name says which portion it is when they differ.
   * `extract_cora.py`: one table row per item, where PDFKit merges cells, and
     sometimes a name with its calories, so values are placed by both ends of a
     line. Plates with an asterisk don't count their toast, so their names say
     so. Sides printed in several sections are kept once.

   The last thirty-six use the checks in `common.py` (`exact_number`,
   `check_values`, `finish`), which stop on values that contradict each
   other. Prefer them for a new one.

   For example:

   ```sh
   python3 tools/restaurants/extract_subway.py \
     tools/restaurants/sources/subway.pdf tools/restaurants/data/subway.csv
   ```

   Item names must be unique within the restaurant and should say what the
   item is on its own (`Turkey Breast Wrap`, not `Turkey Breast`). Check a
   few rows against the document.
3. Add or update the restaurant's row in `tools/restaurants/restaurants.csv`.
4. Run:

   ```sh
   python3 tools/restaurants/build_restaurants.py
   ```

   It stops without touching the output if a CSV is missing or unlisted, a
   header or value is wrong, or a name repeats. It warns about items whose
   calories are far from their protein, carbs and fat: usually a row paired
   with another item's values.
5. Run the app tests; `RestaurantDatabaseTests` checks the bundled file.

The script's own tests run with
`python3 tools/restaurants/test_build_restaurants.py`.

A saved restaurant item is a per-serving food with the restaurant as its
brand and source `manual` (the schema has no restaurant source). The search
recognizes it as saved by its name and brand.

## Licences

The code is under the [MIT License](LICENSE). It doesn't cover the data, which
has its own terms:

* **`Trim/Resources/off.sqlite`** is a modified extract of the
  [Open Food Facts](https://world.openfoodfacts.org) database, made with
  `tools/build_off.py` and available under the
  [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
  Its individual contents are under the
  [Database Contents License](https://opendatacommons.org/licenses/dbcl/1-0/).
  The sample responses in `docs/research/off-v3/` and
  `TrimTests/Fixtures/off/` are based on Open Food Facts data too.
* **`Trim/Resources/cnf.sqlite`** is made from Health Canada's
  [Canadian Nutrient File](https://open.canada.ca/data/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109).
  Contains information licensed under the
  [Open Government Licence – Canada](https://open.canada.ca/en/open-government-licence-canada).
* **Nutrient targets** in the app are reproduced from Health Canada's pages
  on Canada.ca, which the app's About screen lists. They follow Canada.ca's
  terms for non-commercial reproduction.
* **Restaurant menus** (`Trim/Resources/restaurants.sqlite` and
  `tools/restaurants/data/`) are nutrition values the restaurants publish.
  Restaurant and product names are trademarks of their owners, who aren't
  affiliated with Trim and don't endorse it.

The app uses [GRDB](https://github.com/groue/GRDB.swift) and
[GRDBQuery](https://github.com/groue/GRDBQuery) by Gwendal Roué, both under the
MIT License. Their notices are in About > Licences in the app.

The Trim name and app icon aren't covered by the MIT License. Please use your
own if you publish an app based on this code.
