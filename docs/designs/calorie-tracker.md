# Personal iOS Calorie Tracker

*   **Author:** Jason Kelly
*   **Status:** Proposed
*   **Date:** 2026-12-07

--------------------------------------------------------------------------------

## Overview

A native iOS app, for the author and a few friends, to log food and track
calories, protein, fat and carbohydrate against one daily calorie goal. All
data stays on the phone: there are no accounts, no sync and no server. The
only network call is a barcode lookup against Open Food Facts.

Each day has the user's meal slots: Breakfast, Lunch, Dinner and Snacks by
default, which can be renamed, reordered, added to and removed (G15). Any day
can be opened and edited, past or future. There are three ways to add a food:
scan a barcode, search a bundled copy of Health Canada's Canadian Nutrient File
(CNF), or type the values from a Nutrition Facts table. Each logged food is
saved so it can be logged again. Exercise is logged as a description plus a
calorie number. A 7-day summary, the 7 days ending today or a calendar week
starting on a chosen weekday, shows daily totals and averages. An optional tab
tracks weight and body fat (see [weight-tracking.md](weight-tracking.md)).

All personal data lives in one SQLite file managed by GRDB. The user exports
that file to iCloud Drive by hand and can restore it later, which replaces the
current data. The app is installed from Xcode under a paid Apple Developer
account, and goes to a few friends through TestFlight. Since 2026-12-29 it is
also on the [App Store in Canada](https://apps.apple.com/ca/app/trim-food-diary/id6847638453).

**How to read this document.**
*   This design builds on an ideation brief,
    `concepts_brief.md` (not in the public repository), called "the brief" below.
    "Brief decision N" refers to the brief's numbered decisions. Where the
    design depends on one, the text restates it.
*   Milestones M0–M5 are defined in the Work order, "file N" refers to the
    numbered file entries, and "Manual check N" refers to the numbered manual
    checks in the Verification Plan. All three are in the Detailed
    Implementation Plan.
*   "Fixed values" is the table of constants at the start of the Detailed
    Implementation Plan. "The README rules" are the data-protection rules
    listed in file 2.

## The Problem

The author wants to log food and exercise and compare the result with a daily
calorie goal. Commercial apps such as MyFitnessPal do this, but they have
added features the author doesn't use, which get in the way of logging:
streaks, fasting timers, GLP-1 sections, water tracking and step counts. They
also hold the user's data on their own servers and charge a yearly
subscription. This app does only logging and the goal. It keeps the data in a
file the author owns, and it has no subscription.

It still has one recurring cost: the US$99 Apple Developer Program
membership, which lets a build run on the author's phone for up to a year
instead of 7 days. This is an accepted cost, and it differs from an app
subscription in two ways. It pays for signing apps, not for access to a
feature set, and exported files stay with the author whether or not the
membership is renewed. What signing expiry means for data that hasn't been
exported is covered under Rollout.

A small personal logger still has four problems that the design has to
solve:

1.  **The phone holds the only copy of the data.** Deleting the app deletes its
    data. Changing the bundle ID or signing team installs a second, empty copy
    of the app. It is not yet known whether a developer-installed app gets its
    data back when a new phone is restored from iCloud. The exported file is
    the only backup the design can rely on.
2.  **Outside nutrition data can be wrong in known ways, and wrong values
    look plausible.** Open Food Facts entries can contain per-100 g values in
    the per-serving field, kilojoules entered as calories, and misplaced
    decimal points. A missed lookup is obvious. A wrong value puts plausible
    but wrong totals into every day it is logged on.
3.  **Past days must not change by accident.** If log entries only point at a
    saved food, editing or deleting that food changes every day it was eaten
    on. Changing a past entry's amount would also re-read a food that may have
    changed since.
4.  **Days must stay where they were logged.** If entries are grouped into
    days from timestamps when the data is read, they move to another day after
    a time-zone change and on daylight-saving days.

The aim is that the user identifies a food once, the first time it is
eaten. After that, every later log of that food comes from the user's saved
copy. Open Food Facts values are checked by the user in a form before they are
saved. CNF values are trusted as Health Canada publishes them.

## Goals

Each goal ends with the check that shows it has been met.

*   **G1. Log a known food quickly.** Once a food is saved, logging it again
    needs only a search or scan, then a confirm. The amount and unit are filled
    in from the last time that food was logged.

    *Check:* re-logging a saved food never requires retyping nutrient values,
    the amount or the unit.
*   **G2. Every add starts from a meal slot.** The user opens a day, picks
    one of its meal slots (Breakfast, Lunch, Dinner or Snacks by default,
    G15), and only then sees the add options.
    Scanning and searching cannot start without a slot, so the app never has
    to guess one. From a slot there are three ways to add a food, plus two
    shortcuts:
    *   Barcode scan: saved foods are checked first, then Open Food Facts, then
        the manual form opens with the barcode attached. A network error
        offers Retry before the manual form. This is a deliberate change from
        brief decision 21, which opened the manual form straight away. A
        dropped signal should not force a manual entry whose values stay
        unchecked until the user remembers to refresh it.
    *   Search: one box lists saved foods first, then results from the bundled
        CNF file, then a "Create '<query>' manually" row. A CNF match that the
        user has already saved is shown as the saved food, never dropped.
    *   Manual form: only name and calories are required.
    *   Quick add: a single calorie number. See G10.
    *   Copy from another day: see G11.

    *Check:* the user can log a food with no network, using search or the
    manual form.
*   **G3. Check Open Food Facts data once, then trust the saved copy.**
    *   The first time a product is scanned, its values open in the editable
        form and are saved only after the user confirms them.
    *   The form warns, but does not block, when the stated calories differ
        from 4 × protein + 4 × carbs + 9 × fat by more than 20% of the stated
        calories.
    *   Per-serving values are calculated from the per-100 g values and the
        serving weight, not read from the per-serving fields.

    *Check:* no value from Open Food Facts reaches the log before the user has
    seen it in the form.
*   **G4. Past entries keep their own values.** Each log entry copies the
    food's name, brand, source, nutrient values, the basis flag (per 100 g/mL
    or per serving) and the portion it used. Editing or deleting a saved food
    never changes a past entry automatically. Editing a past entry's amount
    recalculates from the entry's own copy. A saved food's edit form lists
    the past entries whose nutrient values differ from the food's, and the
    user can copy the current values into one of them or into all of them
    (OlderEntriesSheet).

    *Check:* if a saved food is edited or deleted, every past day that used it
    keeps its totals unchanged until the user applies the current values to
    its entries, one at a time or all at once.
*   **G5. Unknown is stored, and adds 0.** Protein, fat and carbs left blank
    are stored as empty values, not 0, so a food still shows what its label
    didn't give. Until 2026-12-14, totals that included an empty value were
    marked partial with "+". Since then (G17, schema v8) an empty value adds
    0 to every total.

    *Check:* a day with a food whose protein is unknown and a food with
    10 g protein shows "Protein 10 g", with no "+".
*   **G6. Entries stay on the day they were logged.** Each food and exercise
    entry stores a plain calendar date and its meal slot, taken from the day
    open on screen, or from the pickers when logging from Foods
    (LogItemSheet). Future days can be opened and meals pre-logged on them.

    *Check:* no entry changes day after a time-zone change or a daylight-saving
    change.
*   **G7. Weekly averages count only days with food or drinks logged.**
    *   The summary covers 7 days, and the user can page back to earlier
        periods. A setting, **Week starts**, chooses which 7: "7 days ago"
        (the default) shows the 7 days ending on the day shown, and a
        weekday (Sunday to Saturday) shows the calendar week starting on
        that weekday, today's week included in full. Added by the author on
        2026-12-13.
    *   Averages count only days with more than 0 food calories, drinks
        included (G13), and the screen shows how many days counted ("5 of 7
        days logged").
    *   A day counts once it has food or drinks logged, whether it's past,
        today or a future day with pre-logged meals. Future days are drawn
        grey. Changed by the author on 2026-12-13: future days were never
        counted before.
    *   "Average with exercise" is the average of (food calories − exercise
        calories) over the same counted days. It is shown whatever the exercise
        setting is, except when exercise is off (G9), when it is hidden.
    *   Tapping a day's bar shows its food calories. When exercise adds to
        the budget (G9), it also shows the day's net: food − exercise, which
        can be negative. Added by the author on 2026-12-10.
    *   A **Total | Net** switch above the chart picks what its bars and
        average line show. It appears only when exercise adds to the budget
        (G9), and the chart shows total otherwise. Net is food − all
        exercise, without the percentage and maximum. A day or average below
        0 has no bar or line, only its number. The choice is remembered on
        the phone, not in backups. Added by the author on 2026-12-26.

    *Check:* in the CUJ 7 case (5 days with food, 1 day with only exercise,
    1 empty day), the screen shows "5 of 7 days logged", and both averages
    are the sums over those 5 days divided by 5.
*   **G8. One file is the data, the backup and the restore format.**
    *   Export writes one SQLite file that the user saves to iCloud Drive.
    *   Import accepts files from the same or any older version of the app,
        migrating older files with the same migrations the app runs at launch.
    *   Import refuses a file that is from a newer version, isn't this app's
        database, or is damaged.
    *   Before replacing anything, import shows when the last entry was added,
        typed weigh-ins included, and the food count, for both the backup and
        the current data. It warns when the backup is older.
    *   Import keeps a snapshot of the current data and offers "Undo last
        import". It replaces everything: foods, meals, log entries, drinks,
        exercise, weight readings, and the goal, exercise, alcohol and weight
        settings. This is a deliberate change from brief decision 18, which
        kept the current settings. Keeping them meant a restore on a new phone
        brought back history but not the goal (A16).

    *Check:* a file exported from each schema version imports without errors
    into the current build.
*   **G9. Exercise and the calorie budget.** Exercise entries have a
    description and a calorie number. The form also offers Run and Walk: the
    user enters a distance in km, and the app fills in an editable estimate
    and a description such as "Run (5km)". The estimate (changed 2026-12-21)
    is active calories, without those burned at rest: 1 kcal (run) or
    0.5 kcal (walk) per kg of body weight per km, from the ACSM equations for
    level ground. It uses the weight reading closest to the entry's day, or
    70 kg when weight isn't tracked or has no reading. Saved entries keep
    their calories. Only the description and calories are
    stored, so editing such an entry shows those two fields, not the
    distance. One setting decides whether exercise
    calories add to the day's budget, are only tracked, or are off. Off
    (added 2026-12-13) hides exercise everywhere and leaves it out of every
    total. Its entries are kept, stay in exports, and come back when
    tracking is turned on again, which sets "adds to budget". One daily calorie
    goal is entered directly. The exercise settings are single current
    values that apply to every day, past days included, and Settings says so
    in one line. Since v11 (2026-12-18) the goal has a history instead
    (`goal_change`, A14): a changed goal applies from today, and past days
    keep the goal they had.

    *Check:* the CUJ 10 outcome. Also, without a tracked weight, Run 42.2 km
    fills in 2954 kcal (no thousands separator) and saves "Run (42.2km)";
    reopening that entry shows Other with that description and kcal. With a
    weight of 82.4 kg, Run 5 km fills in 412 kcal and Walk 5 km 206 kcal.
*   **G19. Steps from Apple Health** (added 2026-12-26, off by default). Each
    day can show one Steps row under Exercise. Its calories are part of the
    day's exercise, so the exercise mode, percentage and maximum apply to them:
    `max(0, max(0, everyday − baseline) × kcal per step − typed exercise)`, as
    a whole number. So that nothing counts twice:
    *   `everyday` leaves out the steps during every workout Trim has, whose
        calories include them, also ones that don't count or were deleted in
        Trim;
    *   the baseline, 5,000 unless changed, is the walking that the daily goal
        already assumes;
    *   typed exercise has no times, so all of it is taken off. A typed swim
        lowers the steps' calories too, but a typed walk never counts twice.

    Turning steps on asks for an optional daily step goal, 1 to 100,000. The row
    shows it, "Steps (8,412 of 10,000)", for all of the day's steps, workouts
    included. It never changes the calories. Below the calorie chart, Week shows
    a **Daily steps** chart of the same totals, with the goal as a dashed line,
    in a week that has any.

    A step is worth the Walk rate over 0.414 × height, or 0.7 m without a
    height, at the weight G9 uses.

    *Check:* 9,000 steps outside workouts, 70 kg and no height add 98 kcal. With
    a typed 40 kcal walk the steps add 58 kcal and exercise is still 98.
*   **G10. Quick add.** From a slot, the user enters only a calorie number. The
    app logs it as an entry labelled "Quick add" with 0 g protein, fat and
    carbs. No saved food is created, so this is a deliberate exception to the
    rule that every logged food is saved (brief decision 5). Quick-add calories
    count as food calories in day totals and weekly averages. Quick-add macros
    are 0 g, and it adds nothing to the other nutrients.
    Editing a quick-add entry opens the same one-field calorie sheet. The
    brief left quick add open; the author adopted it in review (2026-12-07).
    **Accepted risk:** a large quick-add, such as a 900 kcal restaurant meal,
    leaves that day's macro totals understated, and can lower the weekly macro
    averages, without any warning.

    *Check:* a quick-add creates no row in saved foods and doesn't appear in
    search or recent foods.
*   **G11. Copy a meal slot from another day.** From a slot on the open day,
    the user picks another day and one of its slots. Every entry in that slot is
    copied into the current slot with the open day's date, except any the user
    unticks first (since 2026-12-29). Each copy carries the
    source entry's own stored values (G4), not the saved food's current values,
    and keeps its link to the saved food when there is one. Quick-add entries
    are copied as well, and so are the slot's drinks (G13), with their stored
    kcal and carbs (since 2026-12-14). It was first adopted as the substitute for saved
    meals. The brief left this open; the author adopted it in review
    (2026-12-07). Saved meals were added later (G12), and both remain.

    *Check:* copying Monday's Breakfast into today's Breakfast gives today the
    same totals Monday's Breakfast had, even if one of those saved foods has
    been edited since Monday. With one of its foods unticked, today gets the
    others only.
*   **G12. Saved meals.** A meal is a named group of saved foods, each with
    an amount, logged into a slot in one step. The user saves a meal from a
    logged slot ("Save as meal…") or builds one in the Foods tab with the
    same food picker the Add sheet uses. Meals are templates, like saved
    foods. An item links to its saved food, so logging copies the food's
    current values (G4), and each logged item becomes an ordinary entry.
    Quick adds can't be in a meal. Added by the author on 2026-12-09
    (A6).

    *Check:* a meal of oatmeal 40 g and milk 250 mL, logged into today's
    Breakfast, adds two entries whose totals match the meal's preview. After
    oatmeal's values are edited, logging the meal again uses the new
    values.
*   **G13. Alcohol.** An Alcohol section on the Day screen, turned on in
    Settings (off by default), logs drinks: a type (beer, wine, spirit,
    cider, cooler, seltzer, custom), a sub-type, the ABV, the volume in mL
    and a count. The app estimates kcal and carbs and counts Canadian
    standard drinks (17.05 mL, or 13.45 g, of pure alcohol). Drinks count as
    food in the day's kcal, carbs and remaining, and in the Week averages.
    The section's header shows its standard drinks, and the Week summary
    shows the 7-day total. With the setting off, the section still shows on
    a day that has drinks. Added by the author on 2026-12-09.

    Since 2026-12-22 (schema v14) there are two more types. *Seltzer* is
    estimated like the others, with 0.6 g of carbs per 100 mL: about 21 kcal
    per 1% of alcohol in a 355 mL can (sources in `Drink.swift`). *Custom* is
    for a drink whose volume, ABV and calories are known: the user types all
    three, with the calories for one drink. Its carbs are the calories the
    alcohol doesn't explain, divided by 4, and never below 0.

    Since 2026-12-23 cider and cooler are separate entries in the Type menu,
    with no sub-type to choose. Both are still stored as type `cider`, with
    the sub-type `hard_cider` or `cooler`, so the schema is unchanged.

    Since 2026-12-14 (schema v9) a drink may be put in a meal slot, from the
    drink form's **Meal** picker or the slot's "Add drink…". It is then
    listed in that slot, after its foods, and counted in the slot's kcal,
    macros and Nutrients. A drink with no slot (*None*) is listed in the
    Alcohol section. The Alcohol header's kcal and carbs are for the drinks
    it lists; its standard drinks are for every drink of the day, slots
    included. A drink counts as use of its slot (G15): removing the slot
    hides it, deleting the removed slot deletes the drink, and copying the
    slot copies it (G11). "Save as meal…" skips drinks.

    *Check:* 2 × 341 mL regular beer at 5% shows "2.0 standard drinks" and
    about 287 kcal, and the day's Food figure includes them. Put in Dinner,
    the same beer is listed there and Dinner's kcal grows by about 287,
    while the Alcohol header still shows "2.0 standard drinks".
*   **G14. Recipes.** A recipe is made of saved foods, each with an amount,
    and a number of servings. It is logged by the serving, as one entry,
    and the amount can be a fraction. The user builds one in the Foods tab,
    creates it from a saved meal or duplicates a recipe; the source stays
    as it was. A recipe follows its ingredients: editing a saved food
    changes the recipes that use it, but not entries already logged (G4). A
    recipe can be in a saved meal, but not in another recipe. Added by the
    author on 2026-12-10 (A6); duplicating added by the author on
    2026-12-17.

    *Check:* a recipe of beans 800 g at 120 kcal per 100 g and tomato 800 g
    at 20 kcal per 100 g, in 4 servings, shows 280 kcal per serving.
    Logging 1.5 servings adds one entry of 420 kcal.

    *Check:* duplicating that recipe as "Chili copy" gives a second recipe
    of 4 servings at 280 kcal per serving. Changing the copy's servings
    leaves the original at 280.
*   **G15. Meal slots.** The user names, orders, adds and removes the day's
    meal slots, in any number, in Settings → Meal slots. Breakfast, Lunch,
    Dinner and Snacks are the defaults. A removed slot that has entries
    (or, since schema v9, drinks) is hidden, not deleted: it still shows on
    the days that have entries or drinks in it, and can be restored. The time-of-day default for logging from the
    Foods tab uses the built-in slots' usual hours while they're visible,
    and otherwise the first visible slot. Added by the author on
    2026-12-13 (schema v5).

    *Check:* adding "Morning snack" and moving it between Breakfast and
    Lunch shows it there on every day. Removing Snacks on a day with a
    snack keeps that day's Snacks section and total, and hides Snacks on
    days without one.
*   **G16. Listed foods.** The Foods tab lists the foods the user made or
    chose to keep. Every food saved from a search, scan or restaurant
    result goes under **Logged foods**, newest use first. Only foods typed
    into the form are listed; adding a food to a meal or recipe doesn't
    move it. A swipe moves a food either way. Add Food's search and Recent
    list still cover every saved food. The first check of a search or scan
    result says to check the values and add portions. Added by the author
    on 2026-12-13 (schema v7). On 2026-12-17 (schema v10), meals and
    recipes stopped listing their foods, and v10 moved every CNF, Open
    Food Facts and restaurant food to Logged foods.

    *Check:* logging a CNF apple from search leaves the Foods tab's list
    unchanged and adds it to Logged foods; "Move to Foods" lists it;
    its diary entries are untouched either way.
*   **G17. Nutrients.** The food form also takes the other nutrients on a
    Canadian Nutrition Facts table (saturated and trans fat, fibre, sugars,
    cholesterol, sodium, potassium, calcium, iron) and vitamins A, D, C, folate
    and B12. A food that isn't saved yet always shows them all, so its values
    can be checked (added 2026-12-15). A saved food shows them with **Track
    nutrients** on in Settings, and each day and each meal slot then has a
    **Nutrients** screen with the totals, and each week one with the average
    per day over the days that count (G7; added 2026-12-18). Calories, fat,
    carbohydrate and protein are always shown; any other nutrient can be
    hidden from a saved food's form and the Nutrients screens, and a hidden
    value is still saved. An unknown value counts as 0, for these and for the
    macros. Past CNF and Open Food Facts foods and entries are filled in from
    the bundled files, and recipes saved with an unknown macro are worked out
    again. Added by the author on 2026-12-14 (schema v8).

    Since 2026-12-25, **Show daily targets** (off by default; named **Show
    Health Canada targets** until 2026-12-26) puts a
    daily amount beside 10 nutrients on the day and week screens, for the sex
    and birth year also used by Goal weight, from age 19. This reverses the
    earlier decision to show no recommended amounts. They are the recommended
    or adequate intakes in Health Canada's dietary reference intake tables,
    except sodium, a limit of 2,300 mg (`NutrientTarget`). Saturated and trans
    fat, cholesterol and sugars have none, because the tables have no amount
    for them by age and sex, and label Daily Values aren't used. Age is the
    year shown minus the birth year, so it can be a year high. A row
    with a target reads "20 / 25 g", or "1,800 / 2,300 mg limit" for sodium.
    Until 2026-12-26 a total with a missing value said "At least", and the
    footer explained targets and gave folic acid advice; the author removed
    both to keep the screen simple. One meal's screen has no targets. The values are used under Canada.ca's terms for
    non-commercial reproduction; charging for Trim would need permission.

    *Check:* a typed bar with sodium 150 mg and 100 g of a CNF apple
    (sodium 1 mg per 100 g) logged on one day show sodium 151 mg on that
    day's Nutrients screen, and a quick add on the same day leaves it at
    151 mg; hiding Iron removes it from a saved food's form and the screen
    and keeps its stored values. With tracking off, a new food still shows
    every nutrient. With the same bar and apple on a second day of the week,
    and only a 0-kcal coffee on a third, the Week's Nutrients screen shows
    sodium 151 mg, not 101 mg (3 days) or 43 mg (7 days), and its Fat,
    Carbohydrate and Protein match the Week averages to the whole gram.

*   **G18. Macro goals.** Settings can split the daily calorie goal into
    whole percentages of protein, fat and carbs that add up to 100 (off by
    default). Day then shows each macro with its target in grams, at 4 kcal/g
    for protein and carbs and 9 for fat. Exercise doesn't change the targets,
    and a day with no calorie goal has none. A change applies from today and
    past days keep their split, as for the calorie goal (A14). Quick adds and
    alcohol have calories that count as no macro, so a day can reach its goal
    with macros left. Added by the author on 2026-12-25 (schema v15).

    *Check:* 30% protein, 30% fat and 40% carbs of 2,000 kcal show 150, 67 and
    200 g. After a change the next day, the first day still shows 150 g.

*   **G20. Everyday meals.** Each meal slot can have a list of foods and
    recipes, with amounts, that Trim logs there every day as ordinary
    entries. The user saves one from a logged slot ("Save as everyday meal"),
    which replaces the slot's list after asking, or edits it in Settings →
    Everyday meals. A list starts the day after it is made or changed. Added
    by the author on 2026-12-30 (schema v17).
    *   iOS doesn't run Trim in the background, so a day is filled in when Trim
        is opened, when the day changes while it is open, and after an import,
        undo or reset. Each list handles a day once, so a deleted entry stays
        deleted. Days after tomorrow that were handled while the phone's clock
        was set ahead are forgotten, and handled again when they come.
    *   Days Trim wasn't opened stay empty, unless the list's "Add on days Trim
        isn't opened" is on (off by default). It then fills in up to 31 missed
        days, with the foods and values of that moment. Those days count in the
        week's averages, which the switch says.
    *   A food already logged in that slot that day isn't added again. An item
        that no longer fits its food is left out and marked in Settings, and
        the others are added.
    *   A removed slot adds nothing. It keeps its list, which is back when the
        slot is restored, until the removed slot is deleted.

    *Check:* oatmeal saved from today's Breakfast isn't added again today and is
    there tomorrow. Deleted tomorrow, it doesn't come back that day. After 3
    days without opening Trim, those days are empty with the switch off, and
    have oatmeal with it on.

## Non-Goals

*   Accounts, sync, a server, a web app, or more than one user per
    install.
*   Features unrelated to food, exercise or weight: streaks, badges, fasting
    timers, GLP-1 or medication sections, and water tracking. (Step counts
    were a non-goal until 2026-12-26, G19.)
*   Any subscription or in-app purchase. The only recurring cost is the Apple
    Developer Program membership described in The Problem.
*   An App Store release outside Canada *for now*. (Any public release was a
    non-goal until 2026-12-29.) If that changes, the privacy label, the ODbL
    share-alike terms (the About screen offers the offline copy through GitHub
    Issues), the CNF attribution, the Open Food Facts terms and the
    restaurants' terms all need another look.
*   Reading the nutrition label with the camera.
*   Logging a recipe by its cooked weight, and recipes inside recipes (G14).
*   Changing the daily goal automatically. Trim can suggest one from a goal
    weight, but only the user sets it. (A goal calculator was a non-goal
    until 2026-12-21, A8.)
*   Label Daily Values next to nutrient totals. (Recommended amounts by age
    and sex were a non-goal until 2026-12-25, G17.)
*   Writing to Apple Health, or reading anything but workouts, their distance
    and their active calories, steps, weight and body fat. (Reading workouts
    was a non-goal until 2026-12-19, weight and body fat until 2026-12-21, A8,
    and steps until 2026-12-26, G19.)
*   Merging an import with existing data. Import only replaces.
*   Automatic backups and export reminders. **Accepted risk:** anything logged
    since the last export is lost if the phone is lost or the app is deleted.
    The one exception is the signing-expiry warning (Rollout, A24). It
    exists because an expired build can't export at all.
*   History for the exercise settings. Past days are shown with the current
    exercise mode, percentage and maximum. (The goal has had a history since
    v11, A14.)
*   Searching CNF by French names.
*   A late-night cutoff that moves entries logged after midnight to the
    previous day.

## Open Questions

*   **Open Question 1: Does app data survive a reinstall from Xcode?** This
    is tested at the end of M1, the first build with logging screens, before
    real data is logged (Manual check 1).
    *   Whether data survives a new-phone restore from an iCloud device backup
        is not tested. The design assumes it does not, so a manual export is
        the only way to carry history to a new phone. The accepted backup risk
        in the Non-Goals assumes this.
    *   This is a deliberate change from the brief's "Still to do" item 1,
        which put a reinstall and new-phone test early in M0. M0 has no screens
        for logging data. The author dropped the new-phone case in review
        (2026-12-07).
*   **Open Question 2: How many pantry barcodes have complete values on Open
    Food Facts?** The plan is to look up about 30 of the author's own products
    through the Open Food Facts API (file 33's URL, opened in a browser). The
    JSON responses are saved, because they become the test fixtures in
    file 65. The lookup uses the v3 endpoint and also saves one reply for a
    barcode that doesn't exist.
    *   **v3 check:** the saved replies show the energy and macro key names
        inside `nutriments`. If those keys are missing, or differ between
        products, `OFFClient` moves to the v2 endpoint before M3 (A23).
    *   **Decision rule:** if 16 or more of the 30 have kcal and all three
        macros, M3 (scanning) moves ahead of M2 (CNF). Otherwise the order
        stays as planned.
    *   **Result (2026-12-07):** 3 products checked, not 30: Nature's Path
        oatmeal (`0058449450139`), Kraft peanut butter (`0068100084245`) and
        POM bread (`0061077771217`). All 3 have kcal and all three macros, and
        all 3 use the same v3 keys: `energy-kcal_100g`, `proteins_100g`,
        `carbohydrates_100g`, `fat_100g` and their `_serving` forms, so v3
        stays. Three products are too few for the decision rule, so the order
        stays as planned (M2 before M3). The raw replies, and one not-found
        reply, are in `docs/research/off-v3/`.

## Critical User Journeys (CUJs)

### CUJ 1: First scan of a new product

*   **Given:** the phone has a network connection, and the product's barcode
    is not among the saved foods.
*   **When:** the user opens a meal slot on the day open on screen and scans
    the barcode.
*   **Then:**
    *   The app turns the barcode into its standard form, finds no saved food,
        and asks Open Food Facts, waiting at most 4 seconds.
    *   The values found open in the editable form, with a warning if the
        calorie check fails.
    *   After the user confirms, the food is saved with its barcode as its key
        and logged to the slot on that day's date.

### CUJ 2: Scan with no network, or a product Open Food Facts doesn't have

*   **Given:** there is no signal, or Open Food Facts has no record of the
    product.
*   **When:** the user scans the barcode.
*   **Then:**
    *   Within 4 seconds the app shows either "Network error" or "Not found".
    *   After "Network error" the user can tap **Retry** to ask Open Food Facts
        again, or **Enter manually**. After "Not found" the manual form opens
        directly.
    *   The manual form opens with the barcode attached.
    *   Scanning the same product later finds the saved food without a network
        call.
    *   Later, with a connection, "Refresh from Open Food Facts" in the saved
        food's form fills in the values from Open Food Facts for the user to
        check and save (brief decision 21).

### CUJ 3: Scan an in-store price or weight label

*   **Given:** the barcode is a store-printed label for deli meat, cheese or
    produce, so it encodes a price or weight.
*   **When:** the user scans it.
*   **Then:**
    *   The app does not query Open Food Facts.
    *   It does not save the code as a food key.
    *   It sends the user to search or to the manual form.

### CUJ 4: Log a food without a barcode from CNF

*   **Given:** the user has never logged an apple.
*   **When:** the user searches "apple" and picks a CNF result.
*   **Then:**
    *   The app shows that food's household measures, such as "1 medium = 182
        g", as well as grams.
    *   The app copies the CNF values into a new saved food with a short name
        the user can edit, then logs the entry.
    *   A later search for "apple" lists the saved food above the CNF results.
        A search for "apple raw skin" also lists the saved food, because its
        CNF row matches. The CNF row itself is not shown again.

### CUJ 5: Fix a past entry after editing the saved food

*   **Given:** a saved food was logged on 10 past days with a typing error in
    its calories (2500 instead of 250).
*   **When:** the user corrects the saved food's calories. Before applying
    anything, they change one past entry's amount from 1 serving to 1.5.
    Then, in the saved food's edit form, they open "10 past entries use
    older values", pick "Use current values" on one entry, and then "Apply to
    all".
*   **Then:**
    *   The amount change is recalculated from the entry's own copied values
        (2500 × 1.5) until the current values are applied to it.
    *   After "Use current values", that one entry shows 250 kcal per serving
        and the list shows 9 entries.
    *   After "Apply to all" and its confirmation, all 10 entries show 250 kcal
        per serving, the 1.5-serving entry shows 375 kcal, and the list is
        empty.
    *   New logs of the food use the corrected values.

### CUJ 6: Restore an older backup by mistake, then undo

*   **Given:** the current data's last entry is 2026-12-07. The picked backup's
    last entry is 2026-11-30 and it was made by an older database version.
*   **When:** the user imports the backup.
*   **Then:**
    *   The app checks the file. It shows when each copy's last entry was
        added and both food counts, and warns that the backup is older.
    *   If the user confirms, the app saves a snapshot, migrates the backup's
        data and replaces foods, entries, exercise, the goal and the exercise
        setting with the backup's.
    *   "Undo last import" restores the data that was there before.

### CUJ 7: Weekly summary with missed days

*   **Given:** in the 7 days ending today, food was logged on 5 days. One
    other day has only exercise, and one day has nothing.
*   **When:** the user opens the summary.
*   **Then:**
    *   The screen shows "5 of 7 days logged" and each day's totals.
    *   The food average and the "with exercise" average are both computed
        over the same 5 days.
    *   An unknown macro adds 0 to the totals (G5).

### CUJ 8: Quick add, then copy a meal to another day

*   **Given:** the user ate at a restaurant and estimates about 900 kcal.
    Yesterday's Breakfast holds three saved foods.
*   **When:** the user opens today's Dinner and quick-adds 900. Then they open
    tomorrow's Breakfast and copy yesterday's Breakfast into it.
*   **Then:**
    *   Today's Dinner shows a "Quick add" entry of 900 kcal with 0 g macros.
        No saved food is created, and the quick add adds 0 g to today's macro
        totals.
    *   Tomorrow's Breakfast holds three new entries dated tomorrow, with the
        same values as yesterday's.
    *   Tomorrow is a future day with food logged, so it counts in weekly
        averages like any other day with food (G7).

### CUJ 9: Export a backup to iCloud Drive

*   **Given:** the user has logged data since the last export.
*   **When:** the user opens Settings, taps **Export…** and picks an iCloud
    Drive folder.
*   **Then:**
    *   A file named `CalTrack-YYYY-MM-DD-HHmm.sqlite` is saved to that folder.
    *   Settings shows today's date as the last export.
    *   Importing that file later, on this or another phone, brings back the
        same foods, meals, entries, drinks, exercise, and goal, exercise and
        alcohol settings (CUJ 6).

### CUJ 10: Log exercise and see the remaining budget change

*   **Given:** the goal is 2,000 kcal, today has 1,500 kcal of food, and the
    exercise setting is "adds to budget".
*   **When:** the user adds an exercise entry, "Run, 300 kcal", to today.
*   **Then:**
    *   The Day screen's remaining goes from 500 to 800 kcal.
    *   After switching the setting to "tracked only", remaining is 500 kcal
        again. Exercise still shows as 300 kcal, and past days are shown with
        the new setting too (G9).
    *   Back on "adds to budget", with "Count 50% of exercise" and "Add at
        most 300 kcal" set and a 600 kcal run instead, remaining is 800 kcal
        and the summary shows 300 kcal of exercise. The Exercise header says
        "600 kcal logged · 300 kcal added to budget". With a 400 kcal run,
        remaining is 700 kcal and the summary shows 200 kcal.

## Technical Plan (Architecture)

### Choices this plan rests on

| Area | Choice | Decided by | Alternative |
| --- | --- | --- | --- |
| UI | SwiftUI, deployment target iOS 17 | Drafting (needed for `@Observable`) | None weighed |
| Project layout | One app target (`CalTrack`) and one unit-test target (`CalTrackTests`). Non-UI code lives in a `Core/` folder | Author, in review (2026-12-07) | A22 |
| Storage | GRDB 7. A `DatabasePool` for personal data, plus a separate read-only `DatabaseQueue` for the bundled CNF file | Brief, decision 10 | A9 |
| Screen updates | GRDBQuery `@Query`, with every request type defined in `Core/`, never in a view | Author, in review (2026-12-07) | A20 |
| Barcode scanner | VisionKit `DataScannerViewController`, limited to the EAN-13, EAN-8 and UPC-E symbologies, plus a field to type a barcode. UPC-A codes are read through the EAN-13 symbology, with a leading 0. A typed code must include every printed digit, with a hint saying so; missing digits are never guessed | Author, in review (2026-12-07); typed codes 2026-12-08 | A21 |
| Open Food Facts API | v3 product endpoint | Author, in review (2026-12-07) | A23 |
| CNF build | `tools/build_cnf.py`, Python 3 standard library only | Drafting | None weighed |
| Outside dependencies | GRDB.swift and GRDBQuery, through Swift Package Manager. Nothing else | Drafting | A20 |
| Bundle ID | `ca.dotjason.CalTrack` under the author's paid team, never changed | Brief, decision 11 | None |

"Decided by" means: **Author**, decided by the author on the date given;
**Brief**, a numbered decision in the brief; **Drafting**, chosen while
writing this plan and approved by the author. "None weighed" marks a default
with no alternative entry: iOS 17 is the lowest version with `@Observable`
(VisionKit alone would allow iOS 16), and the CNF script needs only what a Mac
already has.

**Keeping the layers apart without a package.** The author chose one app
target, so the compiler won't stop `Core/` code from importing SwiftUI or
UIKit. The boundary is a convention: `Core/` files import only `Foundation`,
plus `GRDB` and `GRDBQuery` in the folders that need them. The three
exceptions are in `Core/Health/`: `HealthKitWorkoutSource.swift`,
`HealthKitStepSource.swift` and `HealthKitWeightSource.swift` import
`HealthKit`, behind the `WorkoutSource`, `StepSource` and `WeightSource`
protocols. No test checks it.
Some rule functions take record types from `Core/Model/`, such as `LogEntry`
and `Food`. Those are plain structs that tests can build in memory without
opening a database, so the rules stay unit-testable without importing GRDB.

### Components and data flow

```text
┌────────────────────────────────────────── App/ ──────────────────────────────────────────┐
│ CalTrackApp   RootView (TabView keyed on dataGeneration)                                 │
│ AppState (selectedDate, dataGeneration)                                                  │
│ SigningExpiry (reads the build's embedded.mobileprovision)                               │
└──────────┬───────────────────────────────────────────────────────────────────────────────┘
           │ hosts the tabs; puts AppDatabase, BackupService, ScanLookup and
           │ CNFDatabase in the environment
           ▼
┌────────────────────────────────── Features/ (SwiftUI) ───────────────────────────────────┐
│ DayView  AddFoodSheet  ScannerView  FoodFormView  AmountSheet  QuickAddSheet             │
│ WeekView  SavedFoodsView  OlderEntriesSheet  CopySlotSheet  SettingsView                 │
│ ImportReviewSheet  AboutView  WeightView  WeightFormSheet  WeightStartSheet              │
│ WeightReadingsView  DeletedReadingsView                                                  │
└─────┬───────────────────────────┬───────────────────────────────┬────────────────────────┘
      │ reads: @Query             │ writes and lookups:           │ pure calls
      │                           │ async calls                   │
      ▼                           ▼                               ▼
┌───────────────────────────────── Core/ (no UI imports) ──────────────────────────────────┐
│ Requests/ ──────reads──────► Database/AppDatabase           Rules/                       │
│ (DayRequest, WeekRequest,     (DatabasePool, migrator,       (DayTotals, WeekSummary,    │
│  OlderEntriesRequest, …)       write methods)                 AmountMath, CalorieCheck,  │
│                                      │                         FoodRanking, LocalDate)   │
│                                      ▼                                                   │
│                                personal.sqlite (Application Support)                     │
│                                      ▲                                                   │
│                                Database/BackupService (export, import, undo)             │
│                                                                                          │
│ Scan/ScanLookup ─┬─► Barcode/BarcodeNormalizer                                           │
│                  ├─► Database/AppDatabase (saved food by barcode)                        │
│                  └─► OpenFoodFacts/OFFClient ──► HTTPS ──► Open Food Facts API v3        │
│                      OpenFoodFacts/OFFMapper (product → FoodDraft)                       │
│ CNF/CNFDatabase ──► cnf.sqlite (app bundle, read-only)                                   │
│ Health/HealthSync, StepSync, WeightSync ──► Apple Health (read-only)                     │
└──────────────────────────────────────────────────────────────────────────────────────────┘
```

Every outside source passes through a mapper that produces the same
`FoodDraft` value before anything is saved:

```text
 barcode ──► BarcodeNormalizer ──► .inStore ──────────────────────────► search / manual form
                     ├─► .invalid ──► keep scanning
                     │
                     └─► .product(key) ──► food WHERE barcode = key ──► found: AmountSheet
                                                    │
                                                    └─► not found ──► OFFClient (4 s)
                                                                          │
                                ┌─────────── found ◄──────────────────────┤
                                │                                         ├─► notFound ──► manual form (barcode attached)
                                ▼                                         └─► networkError ──► Retry, or manual form
                          OFFMapper ──► FoodDraft ──► FoodFormView (check) ──► save food ──► AmountSheet ──► log_entry
 CNF row ──► CNFMapper ──► FoodDraft ──► AmountSheet (short name + amount) ──────────────────► save food + log_entry
 manual  ─────────────────► FoodDraft ──► FoodFormView ──────────────────────► save food ──► AmountSheet ──► log_entry
 quick add ─────────────────────────────────────────────────────────────────────────────────────────────► log_entry
```

### Personal database (`personal.sqlite`, schema v3)

The file is `Application Support/CalTrack/personal.sqlite`, opened as a
`DatabasePool` (WAL mode). The first migration sets `PRAGMA application_id` to
the fixed constant `0x43414C54` (the ASCII codes for "CALT"). Import uses that
number to recognize the app's own files.

**`food`**: saved foods, used as templates.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `name` | TEXT NOT NULL | For CNF foods, the short name the user can edit |
| `brand` | TEXT | |
| `source` | TEXT NOT NULL | `off`, `cnf` or `manual` |
| `barcode` | TEXT UNIQUE | Normalized 13-digit key. Any source can have one. For example, a manual food created after a failed scan keeps its barcode |
| `cnf_id` | INTEGER UNIQUE | CNF `Food_Code` when `source = 'cnf'` |
| `basis` | TEXT NOT NULL | `g` (values per 100 g), `ml` (per 100 mL) or `serving` (per 1 serving) |
| `serving_label` | TEXT | Only when `basis = 'serving'`, for example "1 bar" |
| `kcal` | REAL NOT NULL | |
| `protein`, `fat`, `carbs` | REAL, nullable | NULL means unknown; totals add it as 0 (G17) |
| `saturated_fat`, `trans_fat`, `fibre`, `sugars`, `cholesterol`, `sodium`, `potassium`, `calcium`, `iron`, `vitamin_a`, `vitamin_d`, `vitamin_c`, `folate`, `vitamin_b12` | REAL, nullable, `>= 0` | (schema v8, G17) Same basis as `kcal`. In g for saturated and trans fat, fibre and sugars; µg for vitamin A (RAE), vitamin D, folate (DFE) and B12; mg for the rest. NULL means unknown. Saved even when hidden |
| `created_at`, `updated_at` | REAL NOT NULL | Unix seconds |
| `listed` | INTEGER NOT NULL, default 0 | (schema v7, G16) 1 when the Foods tab lists the food, 0 for Logged foods. Set on insert by the blank form (1) or by saving a search, scan or restaurant result (0); changed only by the swipe actions. v7 set it to 1 for `manual` foods and foods in a meal or recipe; v10 sets it to 0 for `cnf` and `off` foods and for `manual` foods whose brand is a bundled restaurant's name. Moving a food doesn't change `updated_at` |

**How nutrient values are stored.** The user types values per serving, as
printed on the label.
*   When the serving has a weight or volume, the values are converted and
    stored per 100 g or mL (`basis = 'g'` or `'ml'`), and the serving becomes
    the food's first portion. The form shows them per that first portion
    when the food is edited.
*   Without a weight, they are stored per serving (`basis = 'serving'`).
*   Open Food Facts and CNF values arrive per 100 and are stored as they
    arrive.

**`portion`**: named portions, only for foods whose basis is `g` or `ml`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `food_id` | INTEGER NOT NULL | Foreign key to `food`, `ON DELETE CASCADE` |
| `label` | TEXT NOT NULL | "1 medium", "1 can" |
| `amount` | REAL NOT NULL | In the food's base unit: 182 (g), 355 (mL) |
| `sort_order` | INTEGER NOT NULL | |

**`log_entry`**: one row per logged food or quick add. It holds a full copy
of the food's values (brief decision 13).

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `date` | TEXT NOT NULL | `YYYY-MM-DD`, the day open on screen, or the day picked in LogItemSheet |
| `slot` | TEXT NOT NULL | The slot's key. Since v5, a foreign key to `meal_slot(key)`; before v5, a CHECK allowed only `breakfast`, `lunch`, `dinner` or `snacks` |
| `created_at` | REAL NOT NULL | Used, with `id` as the tie-breaker, to order entries within a slot, and to find the most recent log |
| `kind` | TEXT NOT NULL | `food` or `quick` |
| `food_id` | INTEGER | Foreign key to `food`, `ON DELETE SET NULL`. Always NULL for `quick` |
| `name` | TEXT NOT NULL | Copied. The quick-add name is "Quick add" |
| `brand` | TEXT | Copied |
| `source` | TEXT | Copied. NULL only for `quick` |
| `barcode` | TEXT | Copied. Not unique here |
| `cnf_id` | INTEGER | Copied. Not unique here |
| `basis` | TEXT NOT NULL | Copied. `serving` for quick add |
| `serving_label` | TEXT | Copied |
| `kcal` | REAL NOT NULL | Copied |
| `protein`, `fat`, `carbs` | REAL, nullable | Copied. NULL means unknown; `0` for quick add |
| The 14 nutrient columns of `food` | REAL, nullable, `>= 0` | (schema v8) Copied. NULL for quick add |
| `portion_label`, `portion_amount` | TEXT, REAL | The portion chosen, copied. NULL when the amount is in the base unit |
| `quantity` | REAL NOT NULL | The number the user entered |
| `unit` | TEXT NOT NULL | `base` (g/mL), `portion` or `serving` |

**`exercise_entry`**: one row per exercise.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `date` | TEXT NOT NULL | `YYYY-MM-DD`, the day open on screen |
| `description` | TEXT NOT NULL | |
| `kcal` | REAL NOT NULL | |
| `created_at` | REAL NOT NULL | Unix seconds. For a synced workout, its start |
| `health_uuid` | TEXT | (schema v12, as are the rows below) The workout's ID in Apple Health. NULL for typed-in exercise. Unique where it isn't NULL |
| `source_id`, `source_name` | TEXT | The app that recorded it: bundle ID and name |
| `start_at`, `end_at` | REAL | Unix seconds |
| `kcal_edited` | INTEGER NOT NULL, default 0 | 1 once the user changes a synced workout's calories, so a sync never overwrites them |
| `preferred` | INTEGER NOT NULL, default 0 | 1 when the user chose to count this one of an overlapping pair |

**`health_deleted`** (schema v12): synced workouts deleted in Trim, so a sync
doesn't add them back and their day can offer to restore them. Calories
aren't kept: a restore reads the workout again from Health.

| Column | Type | Notes |
| --- | --- | --- |
| `health_uuid` | TEXT PK | |
| `date` | TEXT NOT NULL | The day it was on, indexed. A restore puts it back there |
| `description`, `source_name` | TEXT NOT NULL | Shown in the restore menu |
| `start_at`, `end_at` | REAL NOT NULL | |

**Workouts from Apple Health** (off by default, added 2026-12-19). `HealthSync`
copies workouts into `exercise_entry` each time the app comes to the
foreground:

1.  Only workouts that start on or after the day it was turned on.
2.  The calories are the workout's active calories, as a whole number. With
    none, the row shows 0 and can be filled in by hand. For 7 days, a sync
    fills in calories that arrive late.
3.  A workout belongs to the day it started, in its own time zone when Health
    gives one, otherwise the phone's. It never moves afterwards.
4.  A row is removed only when the user deletes it or Health reports the
    workout as deleted, never because a query didn't return it: removing
    access looks exactly like having no workouts.
5.  A sync never brings back a workout deleted in Trim. The day's **Restore
    deleted workouts** menu does, with Health's calories.
6.  Two synced workouts from different apps that overlap for at least half of
    the shorter one count once (`WorkoutOverlap`). The one with fewer
    calories counts, ignoring any with 0, until the user picks **Count this
    one**. This is worked out when a day is read, never stored.
7.  A run, walk, hike or ride is named with its distance in km and its time
    without pauses: "Indoor Run (5.01km / 35:00)" (`WorkoutTitle`). "Indoor"
    or "Outdoor" shows only when Health says which, and never for a hike. A
    missing distance is left out. Other workouts get their type's name, such
    as "HIIT". The name is saved as the row's description when the workout is
    added or restored, and a sync never changes it.

**`day_steps`** (schema v16): one row per day of steps from Apple Health (G19).

| Column | Type | Notes |
| --- | --- | --- |
| `date` | TEXT PK | In the phone's time zone at the last sync |
| `steps` | INTEGER NOT NULL | Every step of the day |
| `everyday_steps` | INTEGER NOT NULL | Those outside workouts, 0 to `steps` |
| `kcal_per_step` | REAL NOT NULL | From the weight and height at the last sync. The baseline and typed exercise are applied when read |

**Steps from Apple Health.** `StepSync` runs the workout sync and then its own,
also when the workout sync fails, so a workout that arrives late is left out in
the same pass:

1.  Health gives each day's total twice, with and without the workouts' times.
    It counts steps that a phone and a watch both recorded once. A sample that
    overlaps a workout at all is left out whole.
2.  It asks from 6 days ago, further back when the latest stored day is older,
    and from the day steps were turned on when nothing is stored since. After
    turning steps off and on, stored days of the last 6 days are included. A
    workout that arrives later than that doesn't change its day.
3.  A day that Health gives no total for is left as it is. One with a total and
    nothing outside workouts has 0 everyday steps.
4.  The result is dropped when the start day, tracking, the stored days or the
    workout times changed since they were read.
5.  Turning steps off hides them on every day and keeps the rows.

`WeightSync` copies weight and body fat separately (see
[weight-tracking.md](weight-tracking.md)).

**`weight_reading`** and **`weight_deleted`** (schema v13): weight and body fat
readings, and those from Apple Health deleted in Trim. Their columns, checks and
rules are in [weight-tracking.md](weight-tracking.md).

**`setting`**: key–value settings.

| Column | Type | Notes |
| --- | --- | --- |
| `key` | TEXT PK | `goal_kcal` (up to v10; v11 moves it to `goal_change`), `exercise_mode`, `alcohol_enabled` (v3), `week_start` (v6), `nutrients_enabled` or `nutrients_hidden` (v8, no migration needed), `nutrient_targets` (no migration needed), `exercise_percent` or `exercise_max_kcal` (no migration needed), `health_since` or `health_anchor` (no migration needed), `steps_since`, `steps_baseline` or `steps_goal` (no migration needed), and six for weight: `weight_enabled`, `body_fat_enabled`, `weight_health`, `weight_anchor`, `body_fat_anchor` and `weight_start` (no migration needed), and seven for the goal weight: `goal_weight`, `weight_pace`, `sex`, `birth_year`, `height_cm`, `activity_level` and `suggest_with_body_fat` (no migration needed; values in [weight-tracking.md](weight-tracking.md)). From v6 the key isn't checked: writes go through `AppSettings.Key`, and unknown keys are ignored |
| `value` | TEXT NOT NULL | `goal_kcal` was a number as text. `exercise_mode` is `adds_to_budget`, `tracked_only` or `off`. `alcohol_enabled` is `1` or `0`. `week_start` is `rolling` or `sunday` … `saturday`; an unknown value reads as `rolling`. `nutrients_enabled` is `1` or `0`. `nutrients_hidden` lists hidden nutrients by column name, comma-separated (`iron,vitamin_d`); unknown names are ignored. `nutrient_targets` is `1` or `0`. `exercise_percent` and `exercise_max_kcal` are numbers as text: the percentage a whole number from 1 to 99, the maximum above 0 and finite; a value that is unreadable or outside that range reads as no limit. `health_since` is the start of the day Apple Health was turned on, in Unix seconds; no row means off. `health_anchor` is Health's bookmark for the next sync, in base64, after the ID of the phone it came from; one from another phone is ignored. `steps_since` is the day steps were turned on, `YYYY-MM-DD`; no row means off. `steps_baseline` is a whole number from 0 to 100,000; anything else reads as 5,000. `steps_goal` is one from 1 to 100,000; anything else reads as no goal. The values of the weight keys are in [weight-tracking.md](weight-tracking.md). A missing row means the default in "Fixed values" |

**`goal_change`** (schema v11): the daily goal and the date it took effect
(A14). The goal for a date is the row with the latest `effective_date` on or
before it. A date before the first row uses the first row, so a first goal
also covers earlier days. With no rows there is no goal. Example: rows
`2026-12-01 → 2200` and `2026-12-18 → 1900` give 2200 on Nov 20 and Dec 10,
and 1900 from Dec 18. `setGoal` first deletes rows dated after today, which
only a clock moved back can leave. It then writes nothing when the goal is
already the one in effect today (Settings saves whenever the goal field
loses focus, and clearing with no goal on record is the same case);
otherwise it writes a row dated today, and the last edit of the day wins.
Settings saves the goal as its field shows it, to one decimal. v11 moves a valid `goal_kcal` setting to one row dated
the day before the upgrade, so a goal changed on upgrade day doesn't
overwrite it, and deletes the setting.

| Column | Type | Notes |
| --- | --- | --- |
| `effective_date` | TEXT NOT NULL PK | `YYYY-MM-DD`. NOT NULL because SQLite allows NULL in a non-INTEGER primary key |
| `goal_kcal` | REAL, `NULL` or `> 0` | NULL means the goal was cleared from this date |

**`macro_goal_change`** (schema v15): the macro split and the date it took
effect (G18). It follows the same date rule as `goal_change`, and
`setMacroGoals` the same steps as `setGoal`.

| Column | Type | Notes |
| --- | --- | --- |
| `effective_date` | TEXT NOT NULL PK | `YYYY-MM-DD` |
| `protein`, `fat`, `carbs` | INTEGER, nullable | Percentages from 0 to 100 that add up to 100, or all NULL when macro goals were turned off from this date. A CHECK enforces both |

**`meal_slot`** (schema v5): the meal slots (G15). v5 seeds the four
built-in slots and rebuilds `log_entry` (SQLite can't drop a CHECK in place),
copying every row by column name with its id.

| Column | Type | Notes |
| --- | --- | --- |
| `key` | TEXT PK | `breakfast`, `lunch`, `dinner` and `snacks` for the built-in slots, which keep these keys when renamed. A slot the user adds gets a lowercase UUID |
| `name` | TEXT NOT NULL | Trimmed, never empty. Unique across all slots, hidden ones included, ignoring case (enforced by `AppDatabase`) |
| `sort_order` | INTEGER NOT NULL | Display order. Hidden slots always come after the visible ones: hiding a slot moves it to the end, and adding or restoring one puts it after the visible slots |
| `hidden` | INTEGER NOT NULL | `1` for a slot the user removed while it had entries, drinks or, since v17, everyday foods |

**Meal slots.**
1.  Removing a slot with no entries deletes it. Removing one with entries
    hides it: it keeps its name, takes no new entries, and shows only on
    days that have entries in it, so a day's total always matches what is
    listed. Once its last entry is deleted or moved to another slot, the
    hidden slot is deleted. Since schema v9, a drink in the slot counts as
    an entry for all of this, and deleting a removed slot deletes its
    drinks with its entries. Since v17, so does an everyday food (G20): a slot
    with some is hidden, not deleted, and a hidden slot stays until it has
    no entries, drinks or everyday foods. Deleting a removed slot deletes its
    everyday list too.
2.  At least one slot is always visible.
3.  Adding a slot with a hidden slot's name restores that slot instead of
    making a second one. Restore puts a slot after the visible ones.
4.  Renaming a slot renames it on past days too.
5.  Import runs `PRAGMA foreign_key_check` after migrating, so a backup
    with an entry or a drink in a missing slot is rejected as damaged.

**`meal`** (schema v2): saved meals (G12) and, since v4, recipes (G14).

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `name` | TEXT NOT NULL | Trimmed, never empty |
| `created_at`, `updated_at` | REAL NOT NULL | Unix seconds |
| `recipe_food_id` | INTEGER UNIQUE | v4. Set only for a recipe: its linked food, which holds the values of one serving. Foreign key to `food`, `ON DELETE CASCADE` |
| `servings` | REAL | v4. Set only for a recipe |
| `everyday_slot` | TEXT UNIQUE | v17. Set only for a slot's everyday list (G20), which isn't shown as a saved meal. Foreign key to `meal_slot(key)`, `ON DELETE CASCADE` |
| `fills_missed_days` | INTEGER NOT NULL | v17. 1 when the everyday list is also added to days Trim wasn't opened |

**`everyday_day`** (schema v17): the days each everyday list has handled,
whether or not anything was logged, so that a deleted entry isn't added again.
Its first day is when the list was made; earlier days are never filled in.

| Column | Type | Notes |
| --- | --- | --- |
| `meal_id` | INTEGER NOT NULL | Foreign key to `meal`, `ON DELETE CASCADE`. Primary key with `date` |
| `date` | TEXT NOT NULL | `YYYY-MM-DD` |

**`meal_item`** (schema v2): one saved food in a meal or a recipe, with its
amount.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `meal_id` | INTEGER NOT NULL | Foreign key to `meal`, `ON DELETE CASCADE` |
| `food_id` | INTEGER NOT NULL | Foreign key to `food`, `ON DELETE CASCADE` |
| `quantity` | REAL NOT NULL | |
| `unit` | TEXT NOT NULL | `base`, `portion` or `serving`, as in `log_entry` |
| `portion_label`, `portion_amount` | TEXT, REAL | The portion chosen. The label is what logging matches |
| `basis` | TEXT NOT NULL | The food's basis when the amount was chosen |
| `sort_order` | INTEGER NOT NULL | |

**`drink_entry`** (schema v3): one logged drink (G13).

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PK | |
| `date` | TEXT NOT NULL | `YYYY-MM-DD`, the day open on screen |
| `created_at` | REAL NOT NULL | Unix seconds |
| `type` | TEXT NOT NULL | `beer`, `wine`, `spirit` or `cider`, and since schema v14 `seltzer` or `custom` |
| `subtype` | TEXT NOT NULL | A code from the catalog in `Drink.swift`. No CHECK, so a new sub-type needs no migration. A code this build doesn't know is shown as is, and the drink can't be saved again until a known one is chosen |
| `abv` | REAL NOT NULL | Percent |
| `volume_ml` | REAL NOT NULL | One drink |
| `count` | INTEGER NOT NULL | |
| `kcal`, `carbs` | REAL NOT NULL | The entry's totals, count included, worked out when saved: ethanol g × 7 + carbs × 4, where ethanol g = mL × ABV / 100 × 0.789. For `custom`, kcal is typed and carbs are (kcal − ethanol g × 7) / 4, at least 0. Standard drinks are calculated, never stored |
| `slot` | TEXT, nullable, references `meal_slot(key)` | (schema v9) The meal slot the drink is listed in. NULL: no slot, listed in the Alcohol section; every drink from before v9 starts NULL. No index |

Indexes are on `log_entry(date, slot, created_at)`, `log_entry(food_id,
created_at)`, `exercise_entry(date)`, `meal_item(meal_id, sort_order)`,
`meal_item(food_id)`, `drink_entry(date, created_at)`, `health_deleted(date)`,
`weight_reading(kind, taken_at)` and, unique, `meal(recipe_food_id)`, and
`exercise_entry(health_uuid)` and `weight_reading(health_uuid)` where they
aren't NULL. v5 recreates both `log_entry` indexes.

**CHECK constraints.**
*   `food.source IN ('off','cnf','manual')`
*   `food.basis` and `log_entry.basis` are `IN ('g','ml','serving')`
*   `log_entry.slot IN ('breakfast','lunch','dinner','snacks')` until v5;
    from v5, a foreign key to `meal_slot(key)`
*   `meal_slot.name` is not empty after trimming, and `meal_slot.hidden IN (0,1)`
*   `log_entry.kind IN ('food','quick')`
*   `log_entry.source` is NULL or `IN ('off','cnf','manual')`
*   `log_entry.unit IN ('base','portion','serving')`
*   `portion_label` and `portion_amount` are both NULL or both set
*   `log_entry.unit = 'portion'` exactly when `portion_label` is set
*   `log_entry.unit = 'serving'` exactly when `log_entry.basis = 'serving'`
*   `log_entry.kind = 'quick'` exactly when `log_entry.source` is NULL, and a
    quick entry always has `food_id` NULL
*   `log_entry.quantity > 0`, `portion.amount > 0`, and
    `log_entry.portion_amount` NULL or `> 0`
*   `kcal >= 0`, and each macro is NULL or `>= 0`, in `food`, `log_entry`
    and `exercise_entry`
*   `setting.key IN ('goal_kcal','exercise_mode','alcohol_enabled')` from
    v3 to v5 (v3 rebuilds `setting` to widen it, copying its rows). v6
    rebuilds it again with no CHECK on `key`, so later settings need no
    rebuild
*   `goal_change.effective_date` NOT NULL and `goal_change.goal_kcal` NULL
    or `> 0` (v11)
*   `macro_goal_change.effective_date` NOT NULL, and `protein`, `fat` and
    `carbs` all NULL, or all integers from 0 to 100 that add up to 100 (v15)
*   `food.listed IN (0, 1)` (v7)
*   each of the 14 nutrient columns (G17) is NULL or `>= 0`, in `food` and
    `log_entry` (v8)
*   `drink_entry`: `type IN ('beer','wine','spirit','cider')`, to which v14
    adds `'seltzer'` and `'custom'` by rebuilding the table,
    `0 <= abv < 100`, `volume_ml > 0`, `count >= 1`, `kcal >= 0` and
    `carbs >= 0`
*   `meal_item`: `unit` and `basis` are limited to the same values as in
    `log_entry`, `quantity > 0`, `portion_amount` NULL or `> 0`, the
    portion label and amount are both NULL or both set, `unit = 'portion'`
    exactly when the label is set, and `unit = 'serving'` exactly when
    `basis = 'serving'`
*   `meal`: `servings` and `recipe_food_id` are both NULL or both set, and
    `servings > 0`

**Meals.** A meal item stores only an amount and links to its saved food,
so these rules decide what happens when the food changes:
1.  Deleting a food removes its meal items. The delete confirmation says
    how many meals lose it. An ingredient of a recipe can't be deleted
    (Recipes, rule 4).
2.  An item's unit is checked again whenever it is used, by
    `AmountMath.resolve`. The item's `basis` must still be the food's
    basis, so a change from g to mL is caught. `base` and `serving` then
    resolve to themselves. A portion is matched by label to the first of
    the food's current portions with that label, and that portion's
    current amount is used. Otherwise the item is unavailable.
3.  A meal with an unavailable item is still listed, marked, and can't be
    logged until the item is fixed in the meal editor. `logMeal` throws
    and logs nothing. An unavailable item has no totals: it is left out of
    the meal's kcal, which is then shown with "+".
4.  An empty meal is allowed, because a meal built from scratch starts
    empty. It isn't offered for logging.
5.  Logging a meal inserts one ordinary entry per item, in item order,
    with one shared `created_at`. Nothing in the log groups them.
6.  "Save as meal…" skips quick adds, entries whose food was deleted,
    recipes with no ingredients, entries that don't resolve under rule
    2, and the slot's drinks, and says how many it skipped.

**Recipes.** A recipe is a `meal` row with `servings` and a linked food.
The food has basis `serving`, source `manual` and the recipe's name, so a
recipe is logged, shown in Recent and edited in the log like any
per-serving food. Its values are stored, so these rules keep them right:
1.  One serving is the sum of the ingredients' totals divided by
    `servings` (`RecipeMath`). Since 2026-12-14 (G5, G17) an unknown
    ingredient value adds 0, and a value is unknown only when no
    ingredient gives it. Before then any unknown ingredient value made
    the recipe's value unknown; such recipes are worked out again by the
    launch fill-in ("Filling in nutrients").
2.  The values are worked out again in the same transaction as any write
    that can change them: to an ingredient, to the servings, or to a saved
    food that is an ingredient.
3.  With no ingredients, or when one is unavailable (Meals, rule 2), the
    linked food keeps the last values worked out. A recipe with an
    unavailable ingredient is marked and can still be logged. One with no
    ingredients isn't offered, and it is an unavailable item in any meal
    that contains it (Meals, rule 3): its last values are only those of the
    last ingredient removed.
4.  Deleting a food that is an ingredient is refused, and the message names
    the recipes, because removing it would make their calories too low.
5.  Deleting a recipe deletes its linked food, and the foreign keys remove
    the recipe, its ingredients and the recipe from any meal. Renaming a
    recipe renames its linked food. Entries already logged stay as they
    were.
6.  A recipe can't be an ingredient, so recipes never form a loop.
7.  Creating a recipe from a meal copies its items and starts at 1 serving;
    duplicating a recipe copies its ingredients and servings. Both are
    refused, and create nothing, when the source is empty or an item is
    unavailable; creating from a meal is also refused when an item is a
    recipe.
8.  The linked food isn't listed or counted among the saved foods, so the
    food form never edits it.

**How an entry's amount is calculated.** The entry's nutrient values are
multiplied by one factor:

| `unit` | Factor |
| --- | --- |
| `base` | `quantity / 100` |
| `portion` | `quantity × portion_amount / 100` |
| `serving` | `quantity` (only when `basis = 'serving'`) |

A NULL value adds 0 to a total (G5, since v8). Totals are never stored;
they are always calculated from the entry fields.

**Filling in nutrients (v8).** Foods and entries saved before v8 have no
G17 nutrients. `fillNutrients` fills them in at launch and after Replace
data or Undo, in one write transaction and without the network:
*   Only rows whose 14 nutrients are all NULL are touched, and only those
    columns are written, so a typed value is never changed.
*   A row with a CNF code and basis `g` gets that CNF food's values. An
    Open Food Facts row with a barcode and basis `g` or `ml` gets the
    offline product's values, mapped by `OFFMapper`, when the mapped
    basis is the row's. Restaurant and manual rows aren't filled.
*   Recipes that use a filled food are worked out again, and so is every
    recipe with an unknown protein, fat or carbs (stored under the old
    rule). A recipe whose values don't change isn't written.
*   A row with no source values stays NULL and is tried again next time.

**Migration rules.**
*   Each migration is frozen from the day its export fixture is saved.
    After that it is never edited or removed, and later changes add a new
    migration. The v1 fixture was made at the end of M1.
*   Until its fixture exists, a migration may be edited, so a schema
    mistake found before real data doesn't stay in the code forever. GRDB
    doesn't detect an edited migration, so a build with an edited migration
    that isn't frozen yet is installed only after deleting the app. The
    fixture is saved before any build with a new migration goes on the
    phone.
*   Freeze dates: v1 on 2026-12-08, v2 (meals) on 2026-12-09, v3 (alcohol)
    on 2026-12-09, v4 (recipes) on 2026-12-10, v5 (meal slots) on
    2026-12-13, v6 (week start) on 2026-12-13, v7 (listed foods) on
    2026-12-13, v8 (nutrients) on 2026-12-14, v9 (drinks in meal
    slots) on 2026-12-14, v10 (only typed foods listed) on 2026-12-17,
    v11 (goal history) on 2026-12-17, v12 (workouts from Apple Health) on
    2026-12-19, v13 (weight) on 2026-12-21, v14 (seltzer and custom
    drinks) on 2026-12-22, v15 (macro goals) on 2026-12-25, v16 (steps) on
    2026-12-26, and v17 (everyday meals) on 2026-12-30.
*   `eraseDatabaseOnSchemaChange` is never turned on.
*   Each new schema version adds a saved export of that version to
    `CalTrackTests/Fixtures/exports/`. A test imports every fixture.

### Bundled CNF database (`cnf.sqlite`)

`tools/build_cnf.py` reads Health Canada's CNF 2026 CSV files and writes
`CalTrack/Resources/cnf.sqlite`. The script stops with an error if any of
these is true:
*   the Python `sqlite3` module lacks FTS5;
*   one of the nutrients it reads can't be found;
*   the output has fewer than 5,000 foods.

A CNF food with no energy value is skipped, because `kcal` can't be unknown.
The script prints how many it skipped.

| Table | Contents |
| --- | --- |
| `cnf_food(id, name, kcal, protein, fat, carbs, …)` | Values per 100 g, taken from `Nutrient_Amount.csv`. The script finds the nutrient codes by name in `Nutrient_Name.csv`, not by hard-coded numbers. Since 2026-12-14 it also keeps the 14 G17 nutrients under the personal database's column names, in the same units (vitamin A as retinol activity equivalents, folate as dietary folate equivalents); a missing value is NULL |
| `cnf_measure(food_id, label, grams)` | From `Measure_Weight_Conversion.csv` joined to `Measure_Name.csv`, keeping only user-defined measures (type 6), not refuse (3) or yield (9). The weight is already in grams: 182 for "1 medium fruit (7cm dia)" apple |
| `cnf_alias(term, food_id)` | From `tools/cnf_aliases.csv`, a hand-kept list of everyday words, for example `egg → whole raw egg` |
| `cnf_search` | An FTS5 table over each food's name and its alias terms, with a `kind` column (`name` or `alias`) so an exact alias hit can rank first |
| `cnf_meta(key, value)` | CNF edition and build date, for the About screen |

The script finishes by setting `journal_mode = DELETE`, then runs `ANALYZE` and
`VACUUM`. The app opens the file read-only from the bundle. The CSV files are
UTF-8 with a byte-order mark (checked 2026-12-08). The script reads them with
the encoding given by its `--encoding` flag (file 53) rather than the system
default.

**Edition (decided 2026-12-08).** The plan was written for CNF 2015. The
author supplied the 2026 release (`cnf_fcen_all-files-data_2026.zip` from
open.canada.ca), which has different file and column names and gives
measures in grams, so the script reads the 2026 format.

CNF has values only per 100 g, including for liquids such as milk; its mL
measures carry a gram weight. So every CNF food is saved with `basis = 'g'`,
and its measures become `portion` rows.

**Search.** One search box shows three groups, in this order:
1. Saved foods. A saved food is listed when every word of the query appears
   in its name or brand, in any order. It is also listed when its CNF row
   matches the query, even if its own short name doesn't (CUJ 4). The most
   recently used come first, with use count as the tie-breaker.
2. CNF matches that the user has not saved. A match that has been saved
   appears in group 1 as the saved food instead.
3. A "Create '<query>' manually" row.

While the box is empty, a picker shows the recent foods (the default), the
listed foods, the saved meals or the recipes instead (see AddFoodSheet). All
matching, ordering and merging happen in `Core/` (files 19, 26 and 29), never
in the view. The exact rules are in those entries.

### Bundled Open Food Facts database (`off.sqlite`)

Added by the author on 2026-12-08. `tools/build_off.py` reads the Open Food
Facts CSV export (about 1.6 GB, rebuilt daily) and writes
`CalTrack/Resources/off.sqlite` with the products sold in Canada.

*   A product is kept when its `countries_tags` include `en:canada`, its
    barcode normalizes to a product key exactly as `BarcodeNormalizer` does
    for a typed code, it has a name, and it has an energy value per 100 g or
    100 ml. The first row for a key wins.
*   `off_product` keeps the fields `OFFMapper` reads, under the 13-digit key.
    `OFFDatabase` turns a row back into an `OFFProduct`, so a row maps
    exactly as a live reply does. `off_search` is an FTS5 index over name
    and brands, with names weighted twice as much as brands. `off_meta`
    holds `country` and `built_at`.
*   The export has no per-serving nutrient columns or quantity units.
    Products with only per-serving values are left out, and `ml` is read
    from the `quantity` text alone.
*   The 2026-12-08 build kept 103,763 of the 131,766 Canadian products
    (12,143 invalid or in-store barcodes, 12,835 with no energy, 3,000 with
    no name, 25 repeats). It is 15.7 MB, about 8 MB compressed: the product
    table 10.0 MB, the barcode index 2.3 MB and the search index 3.3 MB.
*   Since 2026-12-14, `off_product` also keeps the 14 G17 nutrients per
    100, in g as in the export (`satfat_100` … `vitb12_100`; folate from
    `vitamin-b9_100g`, else `folates_100g`). `OFFMapper` converts them to
    mg and µg as it does for a live reply, and treats a value above 100 g
    per 100 g as unknown (136 products had one, such as sodium 37000 g per
    100 mL). That build kept 103,868
    products in 20.5 MB; 89% have sodium and 72% fibre, but only 5% folate
    or B12.
*   The script stops with an error, leaving the output untouched, if a
    column is missing, FTS5 is unavailable, fewer than 20,000 products are
    written, or "peanut butter" finds nothing.

Uses:
*   **Scan:** a saved food first, then the offline copy, then the live API.
    A product in the copy opens the first-scan check with no network call.
*   **Add food search:** the copy's matches load with the CNF results as the
    user types, under **Open Food Facts**. The live search stays as
    **Search online for more** for products the copy lacks or that are too
    new.
*   **Refresh from Open Food Facts** always asks the live API.

### Barcodes (`Core/Barcode/BarcodeNormalizer`)

The normalizer turns a scanned or typed code into one of three results:
*   a product, with a 13-digit `key`, stored in `food.barcode` and sent to
    Open Food Facts;
*   an in-store price or weight label;
*   an invalid code.

UPC-A, UPC-E, EAN-8 and EAN-13 all become one 13-digit key, so the same product
always matches its saved food however it was read. The same key is sent to
Open Food Facts (brief decision 21). If Manual check 3 shows that Open Food
Facts doesn't find an EAN-8 product by its padded key, the 8-digit form is
sent for EAN-8 only. The conversion table, check-digit rule and in-store rules
are in file 31.

### Open Food Facts (`Core/OpenFoodFacts`)

**`OFFClient`** asks the Open Food Facts API v3 product endpoint about one
barcode and returns found, not found, or a network error. A network error is
temporary: the user can retry, and a food saved after one can later be
refreshed. v3 is the current version; the reasons, and the fallback to v2
after the Open Question 2 check, are in A23. The User-Agent links to
Trim's GitHub page, and the whole call has a 4-second limit. The URL, reply
format and status mapping are in files 32 and 33.

`OFFClient` also searches by name, added by the author on 2026-12-08. Only
the v1 endpoint `/cgi/search.pl` matches on names; the v2 and v3 APIs have
no full-text search. The request filters to products sold in Canada
(`tagtype_0=countries`, `tag_0=en:canada`), asks for 20 products with the
same fields as a lookup, and has an 8-second limit. HTTP 429 and 503 mean
busy. `ScanLookup.search` normalizes each product's barcode as a scan would,
drops products with no name, no energy or a repeated key, and returns a
saved food in place of a product whose barcode is already saved;
`ScanLookup.searchOffline` does the same for the bundled copy. The API
allows 10 searches a minute per IP address, so AddFoodSheet searches online
only when the user taps the search row, never as they type.

**`OFFMapper`** turns a product into a `FoodDraft` using label values only.
It prefers per-100 values, falls back to per-serving values or kJ when it
must, and notes each fallback for the form. A missing macro stays unknown,
never 0. The rules are in file 34.

**`CalorieCheck`** warns when the stated calories differ from 4 × protein
+ 4 × carbs + 9 × fat by more than 20% of the stated calories (file 18).

### Days and the weekly summary

*   **`LocalDate`** is a year-month-day value stored as `YYYY-MM-DD` text.
    *   Only "today" is read from the clock, using `Calendar.current` and the
        current time zone.
    *   **Midnight.** When the calendar day changes, the app checks the open
        day. This happens while the app is open (`NSCalendarDayChanged`) and
        when it comes back to the foreground. If the open day was the old
        "today", it moves to the new today. If the user had opened any other
        day, it stays. A snack logged at 12:30 a.m. therefore lands on the new
        day unless the user has gone back to yesterday on purpose.
    *   Moving forward or back by days uses `Calendar.date(byAdding:)` on a date
        at noon, never 86,400 seconds.
*   **`DayTotals`** (from the entries for one date):
    *   food kcal;
    *   protein, fat and carbs, with an unknown value adding 0;
    *   exercise kcal, the steps' included (`StepMath`, G19);
    *   `counted = min(exercise × percent / 100, max)` with
        `adds_to_budget`, otherwise 0. No `exercise_percent` counts all of
        it; no `exercise_max_kcal` sets no maximum.
    *   `remaining = goal + counted − food`, with the goal for that date
        (`GoalHistory.goal(on:)`). Net stays food − all exercise.
    *   With `exercise_mode = off`, `DayRequest` and `WeekRequest` don't
        fetch exercise or steps, so exercise kcal is 0 and net equals food.
*   **`WeekStart.firstDay(ofWeekContaining:)`** gives the first of the 7
    days: `date − 6` for "7 days ago", otherwise the chosen weekday on or
    before `date`. `LocalDate.weekday` is worked out in UTC, so the phone's
    calendar and time zone can't move it.
*   **`WeekSummary.compute(totals, startingOn:, today:)`**:
    *   It returns 7 rows starting on `startingOn`.
    *   A day counts when food kcal is more than 0, future days included.
        `today` only marks which days are future.
    *   It averages food kcal, (food − exercise) kcal and each macro over the
        counted days.
    *   When no day counts, the averages are nil, and the screen says "No days
        logged".

These three types have no database or UI imports. Their functions are pure,
apart from `LocalDate.today`, which reads the clock.

### Export, import, undo and factory reset (`Core/Database/BackupService`)

**Export** writes a self-contained copy of the live database to a temporary
file named with the date and time. The user then saves it to an iCloud Drive
folder through the system file exporter.

**Import** works on a local copy of the picked file and never touches the live
database until the user confirms:
1. It rejects the copy, with a separate message for each case, if the file
   isn't SQLite, isn't this app's database, is damaged, or was made by a newer
   version (brief decision 18).
2. It migrates the copy with the app's own migrator, then rejects it if its
   schema doesn't match a freshly migrated empty database. The comparison is
   in file 22.
3. It shows the backup and the current data side by side: when the last
   entry was added (the moment it was logged, not the day it was logged
   for; typed weigh-ins count), and the number of saved foods. It warns when
   the backup is older.
4. On confirm, it saves a snapshot of the live database, then replaces the
   whole live database with the copy. The goal, exercise, alcohol and weight
   settings, and the weight readings, come from the backup, like everything
   else.
5. The nutrient fill-in runs on the new data (v8; `BackupService.afterImport`),
   before `commit` returns. **Undo last import** runs it the same way.
6. Every screen is rebuilt (`AppState.dataGeneration`, file 6).

**Undo last import** is offered while the snapshot exists. It runs the same
checks and migration (steps 1 and 2) on the snapshot, because an app update
may have added a migration since the import. It then replaces the live
database with the snapshot in the same way and deletes the snapshot,
so undo works only once. The snapshot has no expiry. An undo days later
therefore also discards everything logged since the import, and the
confirmation says so.

**Factory reset** (added 2026-12-18) leaves the app as a first launch does. It
deletes the undo snapshot, copies a freshly migrated empty database over the
live one, and checkpoints, so the old rows don't stay in `personal.sqlite`
behind the WAL file. It then empties the app's temporary folder, where an
interrupted export or import can leave a copy of the data, clears the app's
`UserDefaults`, and shows the welcome screen (added 2026-12-21), which then opens Day on today. If the snapshot can't be deleted or
the copy fails, the live data is unchanged and an alert says so. There is no
undo: a copy kept for one would mean the data wasn't deleted. The confirmation
says so and points to Export. Files already exported are kept.

The exact steps and calls are in file 22.

### Screens (`Features/`)

A `TabView` with four tabs: **Day**, **Week**, **Foods** and **Settings**. While
**Track weight** is on, a fifth, **Weight**, sits between Foods and Settings (see
[weight-tracking.md](weight-tracking.md)).

*   **Welcome** (added 2026-12-21): shown in place of the tabs on a new install
    and after a factory reset, until **Continue** is tapped. It says that Trim
    can be a basic calorie counter or do more, and that there are no accounts,
    online sync or AI suggestions. It has the optional daily goal, then a
    switch, with a sentence, for Exercise, Weight, Nutrients and Alcohol. The
    goal and the switches are the settings themselves: they start from the
    stored values, save as they change, and follow the same rules as in
    Settings. Every switch starts off: `exercise_mode = off` is saved on a new
    install and after a factory reset, because a missing row means
    `adds_to_budget`. Closing the app before **Continue** brings the screen
    back. People who update from a version without it never see it. In the
    line-art theme, except at accessibility text sizes, the place setting from
    Day has "Welcome to Trim" on its plate, as the title.
*   **Day**:
    *   Date header with previous, next and a date picker.
    *   A line showing goal, food, exercise (unless off, G9) and remaining.
        In the line-art theme with **Show plate** on, a drawing of the app
        icon's place setting is above it, with remaining on the plate instead
        of in the line. At accessibility text sizes there is no plate, and the
        figures are one above the other (added 2026-12-21).
    *   With macro goals on (G18) and a calorie goal, the macros are three
        figures such as "138 / 143 g", one above the other at accessibility
        text sizes. Otherwise they stay one line.
    *   With **Track nutrients** on (G17), a **Nutrients** row under the
        summary opens the Nutrients sheet for the day.
    *   The slot sections: every visible slot in order, plus each hidden slot
        that has entries or drinks that day. Each lists its entries, then
        its drinks (G13), with kcal and macro subtotals that include the
        drinks. Each has an **Add** button and a menu with
        "Copy from another day…", "Add drink…" (when alcohol is on),
        "Save as meal…", "Save as everyday meal" (G20), plus **Nutrients**
        when tracking is on and the slot has entries or drinks. A hidden
        slot's section has no Add, "Copy from another day…", "Add drink…" or
        "Save as everyday meal"; its entries can still
        be edited, moved to a visible slot, deleted and saved as a meal, and
        its drinks edited and deleted.
    *   An Alcohol section (G13), between the slots and exercise, when the
        setting is on or the day has drinks. It lists the drinks with no
        slot. Its header shows their kcal, and "n standard drinks · Carbs
        n g", where the standard drinks are for every drink of the day and
        the carbs for the listed ones. That line shows when the day has
        standard drinks or the section lists drinks: with every drink in a
        slot it shows only the standard drinks, and no line when they are
        0. **Add** and tapping a drink open
        DrinkFormSheet: a type (a menu, as tabs don't fit small phones), a
        sub-type when the type has more than one, ABV, volume, the calories
        in one drink (custom only), a count from 1 to 20, a live estimate,
        and a **Meal** picker (*None*, the visible slots, and the drink's
        own slot if it is hidden). Choosing a type fills in its standard
        volume; choosing a sub-type fills in its usual ABV. Custom starts
        with its three values empty. A new drink starts at *None*, or at the
        slot when opened from "Add drink…".
    *   An exercise section, unless exercise is off (G9). **Add** and
        tapping an entry open ExerciseFormSheet, with an Other / Run / Walk
        picker. Other takes a description. Run and Walk take a distance in
        km and fill in an editable kcal estimate (G9). With steps on, a Steps
        row comes first on a day that has any (G19). It says how many counted,
        and can't be edited or deleted.
    *   Tapping a food entry opens AmountSheet so the amount can be edited.
        Tapping a quick-add entry opens QuickAddSheet with its calories. Swiping
        deletes the entry.
    *   A banner appears when the build's signing expires within 30 days:
        "Trim stops opening on <date>. Export, then install a new build."
*   **NutrientsView** (G17): a sheet titled with the slot's name, the
    date, or the week's first and last day, with **Done**. A week's values
    are the counted days' totals divided by the number of counted days, so
    its calories and macros equal the Week averages.
    *   Rows in label order: Calories, then Fat, Saturated, Trans,
        Carbohydrate, Fibre, Sugars, Protein, Cholesterol, Sodium,
        Potassium, Calcium, Iron, then Vitamin A, D, C, Folate and B12.
        Hidden nutrients are left out. Sub-rows are indented, and values
        use `Format.nutrient`: g and µg get one decimal below 10, mg none.
    *   A week has a footer: "Average per day over the n days with food or
        drinks logged." A day and a slot have none.
    *   Drinks add their calories and carbs.
*   **AddFoodSheet**:
    *   It opens for one date and slot, or, from the meal editor, for one
        meal or recipe. When it opens for either, there's no quick add, no
        Meals list and no Recent slot filter.
    *   Search box. While empty, it shows **Scan a barcode** and **Quick add
        calories** rows, then a segmented picker and the list it picks:
        *   **Recent**, where the sheet always opens: the foods logged last.
        *   **Foods**: the foods the Foods tab lists (G16), by name. Logged
            foods are found through Recent and search.
        *   **Meals**: the saved meals that have items. A meal opens
            LogMealView.
        *   **Recipes**: the recipes that have ingredients. A recipe opens
            AmountSheet, in servings. When the sheet opens for a recipe, no
            recipes are offered.
    *   **Create a food manually** follows Recent and Foods.
    *   A search hides the picker and shows every match, with Meals and
        Recipes sections first. Clearing it returns to the same list.
    *   While searching, an **Open Food Facts** section follows the saved
        and CNF results. It lists matches from the bundled copy, then a
        **Search online for more** row that adds products from the live
        API not already shown. A new product opens the first-scan check in
        FoodFormView; a product already saved opens AmountSheet.
*   **ScannerView**: the DataScanner wrapper plus a "Type barcode" field. A
    code counts only after two matching reads in a row. After a network error
    it offers **Retry** and **Enter manually**.
*   **FoodFormView** is used for manual entry, checking a first scan and editing
    a saved food.
    *   Fields follow the Canadian label: name, brand, serving (label, amount, g
        or mL), calories, fat, carbohydrate, protein.
    *   For a new food, and for a saved one with **Track nutrients** on
        (G17), the other nutrients follow in label order, with their units:
        saturated and trans fat under Fat, fibre and sugars under
        Carbohydrate, then cholesterol, sodium, potassium, calcium, iron and
        the 5 vitamins. Hidden nutrients aren't
        shown for a saved food but keep their stored values, converted when
        the food moves between per serving and per 100.
    *   Filling in a serving for a food shown per 100 g or mL converts the
        values the user hasn't changed (file 43).
    *   The calorie-check warning shows inline.
    *   A "converted from kJ" note or a "per-100 values calculated from
        per-serving values" note appears when it applies.
    *   When a saved food has a barcode, the form offers "Refresh from Open Food
        Facts".
    *   In edit mode, a "N past entries use older values" row appears when N is
        above 0 and opens OlderEntriesSheet.
    *   From the Foods tab, a saved food's form starts with **Log…**, which
        opens LogItemSheet. It is off while there are unsaved changes, because
        logging uses the saved food.
    *   The first check of an Open Food Facts product or a restaurant item
        starts with a hint: check the values against the package or menu,
        and add any portions often used (G16).
*   **LogItemSheet**: logs a food, meal or recipe opened in the Foods tab. It
    shows AmountSheet, or LogMealView for a meal, with **Day** and **Meal**
    pickers added. The day starts at today. The meal starts at Breakfast from
    4:00, Lunch from 11:00, Dinner from 16:00 and Snacks from 21:00, while
    that slot is visible; otherwise at the first visible slot (G15). After
    logging, the item stays open in Foods.
*   **AmountSheet**:
    *   For a CNF result not saved yet, the short name, with the full CNF
        name below and a note that the values can be changed later from
        Foods › Logged foods.
    *   The quantity and a unit picker. The units are g/mL when the basis has
        them, each portion, and "serving" for per-serving foods.
    *   It is filled in with the last quantity and unit used for that food.
    *   It saves a `log_entry` with all the copied fields.
    *   When editing a past entry, the portions offered are the entry's own copied
        portion plus, if the saved food still exists with the same basis, that
        food's current portions. Editing the amount never changes the entry's
        nutrient values. Only OlderEntriesSheet does that.
*   **QuickAddSheet**: one calorie field, used both to add and to edit a quick
    add.
*   **OlderEntriesSheet**: the saved food's past entries whose nutrient values
    differ from the food's, each with **Use current values**, plus **Apply to
    all** behind a confirmation (file 73).
*   **LogMealView**: pushed from a meal in AddFoodSheet, or shown by
    LogItemSheet. It shows the meal's items and totals and a **Log n items**
    button. When an item is unavailable, the button is disabled and the
    footer names the item.
*   **MealEditorView**: opened from the Foods tab. It has the meal's name,
    and its items, which can be tapped to change the amount (AmountSheet),
    swiped to delete and reordered with Edit. It also has **Add item**,
    which opens AddFoodSheet to pick a food for the meal, **Create
    recipe…**, which copies the meal into a recipe and opens it, and
    **Delete meal**. For a recipe, the items are called ingredients, and it
    also has the servings, saved on leaving the field, and the values per
    serving, which follow the servings as they're typed, with a note on
    unknown macros. **Log…** saves the name and servings, then opens
    LogItemSheet. It is off for a meal that can't be logged, for a recipe
    with no ingredients or invalid servings, and while reordering. For a
    recipe, **Duplicate recipe…** saves the name and servings, then copies
    the ingredients and servings into a new recipe and opens it. It is off
    with no ingredients, with invalid servings and while reordering.
*   **CopySlotSheet**: a date picker plus a slot picker. It shows a preview of
    the entries and drinks, all ticked, then copies the ticked ones with new
    `date`, `slot` and `created_at` values.
*   **Week**: 7 day rows, the averages with the "n of 7 days logged" count, and
    previous and next period buttons. The title gives the first and last
    day, and Today shows when the week on screen isn't today's week (for
    "7 days ago", the 7 days ending today).
    Which 7 days follows the Week starts setting (G7). When exercise adds
    to the budget, **Total | Net** switches the chart's calories (G7). Tapping a bar in the chart shows that
    day's total, and its net when exercise adds to the budget (G7). When
    the 7 days have drinks, a row under the averages shows their total
    standard drinks. With **Track nutrients** on (G17) and a day counted, a
    **Nutrients** row follows and opens NutrientsView with the average per
    counted day.
*   **SavedFoodsView**: a searchable list. With no search, a segmented
    picker shows **Foods**, **Meals** or **Recipes**. Foods lists the
    listed foods (G16), then a **Logged foods** row with their count,
    which opens the others, newest use first, each with the day it was
    last logged. A search hides the picker and shows every match, under
    Meals, Recipes and Foods headings; a food match from Logged foods says
    so. A food's row shows its brand and use count, and names its source
    only for CNF and Open Food Facts foods. Each food swipes to **Move to
    Logged** or **Move to Foods**, and to Delete. The form of a food in
    Logged foods says so. Its **+**
    menu offers **New food**, which opens FoodFormView for manual entry,
    **New meal** and **New recipe**; each also switches the picker to its
    segment. Editing a food
    opens FoodFormView. An opened food, meal or recipe has **Log…**.
    Deleting a food confirms first, then entries keep
    their copies and their `food_id` becomes NULL. The food is also
    removed from any meals, which the confirmation counts. A food that is
    an ingredient of a recipe isn't deleted; a message names the recipes.
*   **Settings** (regrouped 2026-12-21). Exercise, Weight and Nutrients each have a
    page, and their rows say On or Off. The groups, in order:
    *   **Goals**: the daily goal, and **Goal weight** (added 2026-12-21), a page
        that suggests a daily goal (see [weight-tracking.md](weight-tracking.md)).
        The footer says a changed daily or macro goal applies from today.
        Between them, **Macro goals** (G18, added 2026-12-25) opens
        a page with a switch, three percentages with their grams, and their
        total. They are saved only once they add up to 100; leaving before that
        keeps the old split, and Settings says so in an alert;
    *   **Tracking**:
        *   **Exercise**: **Track exercise** and, while tracking is on, the
            exercise mode; the footer always has the one-line note that past
            days use the current exercise settings. **Add workouts from Apple
            Health** (added 2026-12-19) shows while exercise is tracked and the
            device has Health. **Allow access to Apple Health** appears below it
            when this phone was never asked, as after an import on a new one, or
            when Trim reads a new type of data. It never says "Connected",
            because Trim can't know. A number that is refused when the page
            closes keeps its old value, and Settings says so in an alert.
            **Add steps from Apple Health** (G19, added 2026-12-26) is below
            it, with **Count steps above**, **Daily step goal** and its own **Allow access to Apple
            Health**;
        *   **Weight** (added 2026-12-21): **Track weight** and, while it is on,
            **Show body fat** and **Add weight from Apple Health**, with its own
            **Allow access to Apple Health** (see
            [weight-tracking.md](weight-tracking.md));
        *   **Nutrients** (G17): **Track nutrients** and, while it is on, one
            switch per nutrient, in label order. "Fat" and "Carbohydrate" rows
            with no switch head the indented nutrients under them. **Show all**
            and **Hide all** above the switches set every one at once, so a few
            can be picked out (added 2026-12-14); each is off when it would
            change nothing. The footer says hidden nutrients are still saved.
            **Show daily targets** (added 2026-12-25) is above them, with
            Sex and Birth year, the same settings as on Goal weight;
        *   **Track alcohol** (G13), with a note on what counts as a standard
            drink. It is one switch, so it has no page;
    *   **Diary**:
        *   **Meal slots** (G15): rename in place, drag to reorder (Edit), swipe
            to remove, + to add, and a Removed section with Restore;
        *   **Everyday meals** (G20, added 2026-12-30): a page per visible slot
            with its foods (tap to change the amount, swipe to delete), **Add
            food** through the food picker, and **Add on days Trim isn't
            opened**;
        *   **Week starts** (G7): "7 days ago", then the weekdays in the phone
            calendar's order;
    *   **Appearance**: **Theme** (added 2026-12-21): Line art, the default, or
        Standard, the system look. With line art, **Accent colour**, which is
        darkened or lightened when it would be hard to read, **Box contrast**
        (added 2026-12-29), a slider for how far boxes stand out from the page,
        from not at all to more than in Standard, whose contrast is about the
        default, and **Show plate**.
        **App icon** was removed on 2026-12-21, with the icons that weren't line
        art. They are in the archive (not in the public repository);
    *   **Data**: Export, Import, Undo last import and the date of the last
        export;
    *   **This build**: the date its signing expires (hidden when the app can't
        read it);
    *   About;
    *   **Factory reset…**, alone in its section, confirmed by an alert with
        **Erase everything** and Cancel.
*   **ImportReviewSheet**: the backup and the current data side by side, the
    "older backup" warning, and the **Replace data** button.
*   **AboutView**: **Health information**, the only place in the app for
    medical advice (added 2026-12-26), with Health Canada's sources and macro
    ranges under **Nutrient targets**, and links to the studies and guideline
    behind **Suggested calories**; the CNF Open Government Licence
    attribution, the Open Food Facts ODbL attribution, with the offer of the
    modified offline copy, and the CNF edition from `cnf_meta`. Restaurants
    aren't listed. **Privacy policy** opens the policy as a sheet, which works
    offline (added 2026-12-19). **Licences** opens `LicencesView`, the
    licence texts of GRDB and GRDBQuery (added 2026-12-26).

## Alternatives Considered

The brief's "Alternatives Weighed" section and the choices made during drafting
are both recorded below. "Rejected by author" with a brief decision number,
or "during ideation", means the brief records the decision. "Rejected by the
author in review (2026-12-07)" marks an idea the brief left open, or a
drafting choice, that the author confirmed during this review. "Not adopted"
and "Not chosen" repeat the brief's own wording.

### Product scope

#### A1. Use an existing app (Cronometer, MyFitnessPal, Lose It, FoodNoms, FatSecret)

*   **Pros:** Nothing to build or maintain. These apps have large food
    databases, sync across devices, and the vendor handles backups. Cronometer's
    free tier already uses CNF data.
*   **Cons:** They add features the author doesn't use (streaks, fasting,
    GLP-1 sections, water, steps), keep the data on their servers, and charge a
    yearly subscription.
*   **Reason for Rejection:** Rejected by author. Only logging against a goal
    is wanted, with data the author owns and no subscription. The US$99 Apple
    Developer fee is accepted as a different kind of cost (see The Problem).

#### A2. A 2-week trial of the habit with an iOS Shortcut first

*   **Pros:** It would test whether the author keeps logging before any app is
    built. It takes hours, not weeks.
*   **Cons:** Shortcuts can't easily give a day view, editing or summaries, so
    the trial would test a different experience from the real app.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    The author already logs
    daily in commercial apps and knows the habit holds. The question is what
    the tool does, not whether it will be used.

#### A3. Read the nutrition label with the camera

*   **Pros:** Fewer fields to type for products Open Food Facts lacks.
*   **Cons:** Reading the text is easy, but matching numbers to nutrients on a
    bilingual Canadian label is hard, and a wrong match produces plausible but
    wrong values.
*   **Reason for Rejection:** Rejected by author. Typing values into the
    manual form is enough.

#### A4. Postpone Open Food Facts to a later version and type in labels at first

*   **Pros:** Smaller first release, and no network code in the first
    milestones.
*   **Cons:** Every packaged food would need typing until the lookup is built.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    Lookup is in scope but
    scheduled for M3, after manual entry and CNF. Open Question 2's decision
    rule moves it ahead of M2 if 16 or more of 30 pantry products have
    complete values.

#### A5. Replace the full CNF file with a hand-picked list of 50–100 common foods

*   **Pros:** A smaller bundle, and no search ranking problem, because there
    would be no "Egg, whole, raw / boiled / fried / poached" choice.
*   **Cons:** Any food not on the list needs a manual entry, and the list has
    to be maintained by hand.
*   **Reason for Rejection:** Rejected by author (brief decision 22). The full
    file is bundled, and the ranking and alias list deal with the choice
    problem.

#### A6. Saved meals and recipes

*   **Pros:** Log a usual breakfast in one step.
*   **Cons:** Needs its own tables, editing screens, and rules for what happens
    when a component food changes.
*   **Reason for Rejection:** Rejected by author. "Copy a meal slot from
    another day" (G11) covers the common case with no new tables.
*   **Reversed (2026-12-09):** the author added saved meals (G12). A usual
    meal isn't always on a recent day to copy from. Recipes stay rejected.
    A meal item links to its saved food rather than copying its values,
    so editing a food fixes every meal that uses it. The rules for a
    component food that changes are in "Meals" under the personal
    database.
*   **Reversed for recipes too (2026-12-10):** the author added recipes
    (G14). A recipe reuses the meal tables and editor, and is logged as a
    per-serving food, so it needs two columns and no tables of its own. The
    rules are in "Recipes" under the personal database.

#### A7. Quick add with optional macros stored as unknown, or as the manual form with "don't save"

*   **Pros:** Macro totals stay honest. A quick add without macros marks the
    day partial instead of counting 0 g.
*   **Cons:** Calorie-only quick adds would make most days partial, which makes
    the partial marker useless. The manual-form version adds a required name
    and a full form to what should be one number.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    Quick add is calories only (G10), and its understated macro totals are an
    accepted risk.

#### A8. Fibre and sodium, a goal calculator, HealthKit, and a weekday-based week start

*   **Pros:** Fibre and sodium are on every Canadian label. A calculator
    would suggest a goal. HealthKit would bring in Apple Watch exercise
    calories. A calendar week matches how some people plan.
*   **Cons:** Each adds columns, screens or a permission to v1. A second week
    mode doubles the date cases to test.
*   **Reason for Rejection:**
    *   Fibre and sodium: deferred by author to keep v1 small. Added by the
        author on 2026-12-14 with the rest of the Nutrition Facts table and
        5 vitamins (G17, schema v8). Unknown values are stored as NULL and
        add 0 to totals.
    *   Goal calculator: rejected by author (the brief: "the user enters the
        goal directly"). A calculator needs age, height, weight and activity
        inputs to produce one number the user can type.
        Added by the author on 2026-12-21, for a goal weight, once Trim
        tracked weight.
    *   HealthKit: not in v1, because nothing in scope needed it. Added by the
        author on 2026-12-19, read-only, for workouts from Fitness+ and
        Garmin Connect (schema v12). Extended on 2026-12-21 to weight and body
        fat, also read-only (schema v13).
    *   Weekday-based week start: rejected for v1 (brief decision 17, rolling
        7-day period only), which halved the date cases to test. Added by
        the author on 2026-12-13 as the **Week starts** setting (G7), with
        tests for every start day and for weeks across a month end, a year
        end and a daylight-saving change.

### Data and storage

#### A9. SwiftData instead of GRDB

*   **Pros:** Apple's own framework, with no outside dependency.
*   **Cons:** It isn't designed for replacing its store file while the app is
    running, and its file format isn't meant to be exported and opened as
    plain SQLite.
*   **Reason for Rejection:** Rejected by author. The design depends on one
    plain SQLite file being the live data, the export and the import format.

#### A10. iCloud sync (CloudKit), or automatic daily copies to an iCloud Drive folder

*   **Pros:** Data survives losing the phone without the user doing anything.
    The daily-copy version doesn't need the iCloud entitlement.
*   **Cons:** Sync needs conflict handling. Automatic copies need scheduling,
    trimming old copies, and a folder bookmark that stays valid.
*   **Reason for Rejection:** Not chosen (the brief's wording for CloudKit
    sync). Manual export only is brief decision 19. Data logged since the
    last export is an accepted risk, which assumes (Open Question 1) that a
    new-phone restore does not bring the data back.

#### A11. Merge imports instead of replacing

*   **Pros:** Data from two devices or two backups could be combined.
*   **Cons:** Matching foods and entries between two databases is where the
    bugs would be: duplicates, conflicting edits, and IDs that differ.
*   **Reason for Rejection:** Rejected by author. Import replaces everything,
    with a snapshot and "Undo last import".

#### A12. Live link from log entries to saved foods, or prompt to update past entries after an edit

*   **Pros:** No duplicated values. With a prompt, fixing a typing error in a
    saved food could reach the old entries too.
*   **Cons:** With a live link, editing or deleting a food rewrites past days.
    The prompt adds a decision to every food edit.
*   **Reason for Rejection:** Rejected by author (brief decision 13). Each
    entry keeps its own full copy, and there's no prompt on food edits.
    Instead, the food's edit form lists past entries with older values
    (G4), added by the author in review (2026-12-07). The fix stays
    deliberate, and edits that don't need it cost nothing extra.

#### A13. Use the log itself as the food library, with no separate `food` table

*   **Pros:** One table less, and saved foods can't drift from what was
    logged.
*   **Cons:** Editing a food, deleting it, and deduplicating by barcode or CNF
    ID all get harder when every "food" is just its most recent log entry.
*   **Reason for Rejection:** Rejected by author (brief decision 20). There's a
    Saved Foods screen and a `food` table.

#### A14. Goal and exercise-setting history

*   **Pros:** Past days show the goal that applied at the time.
*   **Cons:** One more table and a lookup per day, for a value that rarely
    changes.
*   **Reason for Rejection:** Rejected by author (brief decision 14). Past days
    use the current values, and Settings says so.
*   **Update 2026-12-18:** adopted for the goal only, reversing brief
    decision 14 for it: lowering the goal between diet phases made past days
    that were on target look over. Schema v11 adds `goal_change`. The
    rejection still holds for the exercise settings, which rarely change and
    whose `off` mode also hides the Exercise section.

#### A15. Remove the exercise setting and choose one behaviour

*   **Pros:** One fewer setting, and half the "remaining" cases to test.
*   **Cons:** The author wants to switch between counting exercise toward the
    budget and only tracking it.
*   **Reason for Rejection:** Rejected by author (brief decision 8).

#### A16. Store settings outside the database (UserDefaults)

*   **Pros:** An import would leave the current goal and exercise mode
    alone.
*   **Cons:** Exports wouldn't contain the goal or exercise mode, so a
    restore on a new phone brings back history but not settings.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    Settings live in the `setting` table, so exports carry them and an
    import replaces them, a change from brief decision 18 (G8). A restore on
    a new phone therefore brings back the goal and exercise mode too, and
    "Undo last import" brings back the ones that were replaced.
*   **Exception (2026-12-21):** Theme, Accent colour, Box contrast and Show plate are in
    `UserDefaults`. They are how the app looks on this phone, so exports leave them out and an import doesn't change them. So is
    `welcomePending`, whether the welcome screen is waiting to be shown: in
    the `setting` table, importing an older backup would change it.

### Data sources

#### A17. Never use the network, or bundle an offline copy of Open Food Facts

*   **Pros:** No network code, and it works in stores with no signal.
*   **Cons:** Without lookups, every packaged food is typed in. An offline copy
    has to be downloaded and refreshed, and goes out of date between
    refreshes.
*   **Reason for Rejection:** Never using the network was rejected by the
    author during ideation; a barcode lookup at scan time is acceptable.
    The offline copy was first rejected too, then **adopted** by the author
    on 2026-12-08, alongside the live API rather than instead of it: see
    "Bundled Open Food Facts database". It takes 20.5 MB and goes out of
    date between rebuilds, so a scan it misses still asks the live API.

#### A18. USDA FoodData Central branded foods

*   **Pros:** A large, well-structured dataset.
*   **Cons:** It covers US products. Canadian versions often have different
    serving sizes, recipes and barcodes.
*   **Reason for Rejection:** Not adopted (the brief's wording). Canadian
    products would often match the wrong serving sizes and values.

### Implementation choices

#### A19. Free Apple developer account

*   **Pros:** No yearly fee.
*   **Cons:** The app stops launching 7 days after each install from Xcode,
    and there's no iCloud entitlement.
*   **Reason for Rejection:** Rejected by author. A 7-day rebuild is a
    practical blocker for an app opened several times a day. The US$99 yearly
    fee is accepted.

#### A20. SQLiteData, or hand-written `@Observable` stores, for screen updates

*   **Pros:** SQLiteData has type-checked queries generated by macros.
    Hand-written stores add no dependency and give full control over reloads.
*   **Cons:** SQLiteData brings more packages than GRDBQuery and adds Swift
    macro build time. Hand-written stores repeat observation and lifecycle code
    for every screen.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07) in
    favour of GRDBQuery. It gives the same automatic reload as hand-written
    stores without repeating the observation code on every screen. It is also
    one small package from the GRDB author, rather than SQLiteData's dependency
    tree and macro build time.

#### A21. AVFoundation barcode scanning

*   **Pros:** Works on any iPhone and gives exact control over the scan area
    and when a read counts.
*   **Cons:** About 150–250 lines of camera, permission and session code to own.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07) in
    favour of VisionKit `DataScannerViewController`, which removes that camera
    code. Its device limit doesn't matter for one known iPhone, and the typed
    barcode field covers the unsupported case. Accepting a code only after two
    matching reads in a row (ScannerView) gives enough control over when a read
    counts.

#### A22. App target plus a local Swift package for core code

*   **Pros:** The compiler enforces that core code can't import UI, and core
    tests run with `swift test` on the Mac without the Simulator.
*   **Cons:** Public access modifiers everywhere, and a second place to
    configure dependencies.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07)
    in favour of a single app target. Nothing enforces the core/UI boundary;
    it is a convention. That is accepted as cheaper than public access
    modifiers and a second place to configure dependencies.

#### A23. Open Food Facts API v2 product endpoint

*   **Pros:** The API documentation still supports it, and its product
    examples (the API cheatsheet) use it, so its format is well documented.
*   **Cons:** The documentation marks v2 as deprecated and kept for backward
    compatibility, so the app would need moving to v3 later.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    v3 is used from the start. Its ongoing schema changes are an accepted
    risk, limited by keeping the format in files 32–34 and testing against
    real v3 replies. If the Open Question 2 replies show v3's energy and macro
    keys missing or inconsistent, `OFFClient` moves to v2 before M3 (decided
    by the author in review, 2026-12-07).

#### A24. A last-export-age line instead of the signing-expiry warning

*   **Pros:** The last export date is already stored, so no provisioning
    profile has to be read. One line ("Last export: 23 days ago") would cover
    both the signing deadline and the everyday backup risk.
*   **Cons:** It is an export reminder, which brief decision 19 rejected.
    It would be shown all year for a risk the author has accepted.
*   **Reason for Rejection:** Rejected by the author in review (2026-12-07).
    Routine reminders stay out (brief decision 19). Signing expiry is
    different: it is a fixed date after which the app can't export at all,
    so it gets its own warning.

## Non-Functional Requirements

*   **Privacy.**
    *   The only network requests go to Open Food Facts: the product lookup,
        which sends a barcode the bundled copy doesn't have, and the online
        name search, which sends the typed search text. Both send a
        User-Agent with nothing about the user, and the online search runs only
        when the user taps it. Open Food Facts asks apps to
        put a contact in the User-Agent. Trim gives its public GitHub page
        rather than an email address (since 2026-12-26).
    *   There is no analytics, crash reporting or third-party SDK beyond GRDB
        and GRDBQuery.
    *   Camera access is requested on the first scan, with the explanation
        "Scan food barcodes to look up nutrition values."
    *   Read access to workouts, active energy, and walking, running and
        cycling distance in Apple Health is requested when the user turns it
        on (added 2026-12-19), with the explanation "Trim adds your workouts,
        with their distance and active calories, to your exercise. If you turn
        on steps in Trim, it also adds your daily steps and estimates their
        calories. If you turn on weight in Trim, it also adds your weight and
        body fat to the Weight tab, and uses your weight to estimate calories."
        If a later version reads another type, syncing stops until the
        user taps **Allow access to Apple Health**. Steps have a request of
        their own, as do weight and body fat, so this one doesn't change.
        Trim never writes to Health. The policy under About lists what is
        kept.
*   **Data safety.**
    *   The bundle ID `ca.dotjason.CalTrack` and the signing team are set once
        in M0 and never changed.
    *   Migrations are only ever added once the v1 export fixture exists
        (Migration rules).
    *   Each schema version ships with a saved export fixture that a test
        imports.
    *   Import never touches the live database until the file has passed every
        check and the user has confirmed.
*   **Performance.** The data is small. At about 11 entries a day, ten years
    of logging comes to about 40,000 entries. Day and week screens read at
    most 7 days of entries. Saved foods search ranks in Swift over the saved
    foods, expected to stay under 1,000. CNF search uses FTS5 and takes the
    top 100 matches. No caching layer is planned.
*   **Rollout.**
    *   The app is installed from Xcode onto the author's registered iPhone,
        to friends as external TestFlight testers, and since 2026-12-29 to
        anyone in Canada through the App Store. A TestFlight build stops
        opening 90 days after its upload. The steps are in `docs/releasing.md`
        (not in the public repository).
    *   A new build installed over the old one is expected to keep the data,
        as long as the bundle ID and team are unchanged. Manual check 1
        confirms this (Open Question 1).
    *   A build stops launching when its provisioning profile or its signing
        certificate expires, whichever comes first. A profile lasts up to a
        year after Xcode creates it; a development certificate can expire
        sooner (on 2026-12-08 the profile ran to 2027-12-08 but the
        certificate to 2027-05-18). Data that hasn't been exported
        can be reached only while a signed build can launch. Settings shows the
        expiry date, and the Day screen warns 30 days before it.
    *   Before the signing expires: export, then reinstall from Xcode, and check
        in Settings that the date moved forward. If it didn't, Xcode reused the
        old profile: delete that profile and build again **(unverified; Manual
        check 6)**.
    *   If a build has already expired, installing a new build over it is
        expected to open with the data intact **(unverified; not testable in
        advance)**. That needs an active membership, so the README rules
        record the renewal date.

## Risks & Mitigations

| Risk | Impact | Mitigation, or "Accepted" | Where handled |
| --- | --- | --- | --- |
| The phone is lost or the app is deleted | Everything since the last export is lost | **Accepted.** Manual export only (brief decision 19) | Non-Goals, A10, Open Question 1 |
| The bundle ID or signing team changes | A second, empty app is installed; the old data is stranded | Both are in Fixed values and the README rules, and are never changed | Fixed values, Data safety |
| The signing profile expires | The app stops opening until a new build is installed | Settings shows the expiry date and a Day-screen banner warns 30 days before. Export, reinstall, and check that the date moved (Manual check 6). A new build over an expired one is expected to keep the data **(unverified)** | The Problem, Rollout, Screens |
| The membership lapses | No new build can be signed, so data not yet exported is out of reach | The README rules record the renewal date: export and renew before it. **Accepted** that the app can't warn, because the renewal date isn't in the profile | The Problem, Rollout, file 2 |
| Open Food Facts values are wrong | Plausible wrong totals on every day the food is logged | The first-scan form check; CalorieCheck; per-100 values preferred | G3, file 34 |
| A saved food has a typing error | Past entries keep the wrong values | The food's form lists the entries with older values, with "Use current values" per entry or "Apply to all" | G4, A12, CUJ 5 |
| A large quick add | The day's macro totals are understated | **Accepted** | G10, A7 |
| A migration breaks old exports | A backup can't be restored | Migrations are only ever added; one export fixture per schema version | Migration rules, file 68 |
| An imported file is not a real CalTrack export | Extra or changed schema objects enter the live database | After migration, the copy's tables, columns, indexes, triggers and views must match a freshly migrated empty database. **Accepted:** changed CHECK constraints, defaults and trigger bodies are not compared; the expected files are the app's own exports | Import step 2, file 22 |
| An undo days after an import | Everything logged since the import is lost | The confirmation says so | Undo, file 49 |
| The exported file is unencrypted SQLite in iCloud Drive | Dietary data is readable by anyone with access to that iCloud account | **Accepted.** It relies on iCloud Drive's own protection | Privacy |
| Open Food Facts API v3 is still changing: v3.5 made a breaking change to the nutrition-facts structure, and the docs say the schema "may change frequently" | A change to `nutriments` could make lookups return wrong or missing values | Only `OFFClient` and `OFFMapper` (files 33 and 34) know the format. Fixtures are real v3 replies saved during the Open Question 2 pantry lookup, and that lookup decides v3 or v2 (A23). A reply the mapper can't read is treated as "not found", never as zero values. **Accepted** that a future API change needs a code update | Files 33, 34 and 65 |
| The User-Agent has a link to Trim's GitHub page rather than the contact email Open Food Facts asks for | Open Food Facts could throttle or block the app's requests | **Accepted** for privacy. Lookups are rare (one per new product); the API documentation's limits are 15 product reads and 10 searches a minute per IP address. A search runs only on a tap, and busy replies (429, 503) say to try again in a minute | Privacy, file 33 |
| The name search uses the v1 `/cgi/search.pl` endpoint, which the Open Food Facts docs call not recommended for new integrations | It could change or be removed | **Accepted.** It is the only endpoint that matches on names without a second service. A reply it can't read shows a network error, and barcode lookup is unaffected | Open Food Facts section |
| The CNF nutrient IDs, file names or encoding differ from what is expected | The build produces wrong or missing values | The build script finds nutrients by name, checks column headers, and checks food counts and an "apple" search | Bundled CNF database, file 53 |
| `backup(to:)` may not trigger GRDB's change notifications **(unverified)** | Screens could show stale data after an import | Every screen is rebuilt by increasing `AppState.dataGeneration`, which the root view is keyed on | Import step 6, file 22 |
| The core/UI boundary is only a convention | UI code could creep into `Core/` | **Accepted.** Nothing enforces it; a separate package was judged to cost more | A22 |

## Additional Resources

*   `concepts_brief.md` (not in the public repository): the ideation brief, with the
    reviewer analysis and the decisions this design builds on.
*   Health Canada, Canadian Nutrient File 2026, all files (CSV,
    `cnf_fcen_all-files-data_2026.zip`), on [open.canada.ca](https://open.canada.ca/data/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109),
    under the Open Government Licence – Canada.
*   [Open Food Facts API
    documentation](https://openfoodfacts.github.io/openfoodfacts-server/api/).
    This design uses the v3 product endpoint, which that page lists as
    current (v3.6 as of 2026-12). Data is under the ODbL.
*   [GRDB.swift](https://github.com/groue/GRDB.swift): `DatabaseMigrator`,
    `ValueObservation`, `backup(to:)`, `writeWithoutTransaction`.
*   [GRDBQuery](https://github.com/groue/GRDBQuery): `@Query`, and the
    database context in the SwiftUI environment.

## Future Improvements

*   **Automatic dated copies to a user-picked iCloud Drive folder.** These
    would cut the accepted backup risk without the iCloud entitlement.

--------------------------------------------------------------------------------

## Detailed Implementation Plan

### Fixed values

| Item | Value |
| --- | --- |
| App and target name | `CalTrack` |
| Bundle ID | `ca.dotjason.CalTrack`, never changed after the first install with real data |
| Signing team | The author's paid Apple Developer team |
| Deployment target | iOS 17.0, iPhone only, portrait only |
| Xcode | 16 or later (synchronized folders; iOS 17 SDK or later) |
| Test framework | XCTest |
| Swift settings | Swift 5 language mode; `SWIFT_STRICT_CONCURRENCY = complete`; `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated` |
| Swift Package Manager dependencies | `GRDB.swift`, up to next major from the 7.x release current when M0 starts; `GRDBQuery`, up to next major from its first release that supports GRDB 7. The exact versions are committed in `Package.resolved` (file 74), and API names in this plan are checked against them in M0 |
| Personal database path | `Application Support/CalTrack/personal.sqlite` |
| Undo snapshot path | `Application Support/CalTrack/pre-import.sqlite` |
| `application_id` | `0x43414C54` ("CALT") |
| Open Food Facts User-Agent | `Trim/<version> (+https://github.com/jdork0/trimapp)` |
| Open Food Facts timeout | 4 seconds for the whole request |
| Default settings on a new database | No goal; the Day screen shows "Set a daily goal" instead of "remaining". `exercise_mode = adds_to_budget`, but since 2026-12-21 a new install and a factory reset save `off` for the welcome screen. `alcohol_enabled` off. `week_start = rolling` ("7 days ago"). `nutrients_enabled` off, nothing hidden. No exercise percentage or maximum. Weight off, with body fat hidden, weight's Health switch off, and no starting date |

### Work order

Each milestone ends with a build that compiles, passes its tests and
installs on the device. Until a feature's milestone, its place in the app is
filled as the "Placeholders" table below says.

| Milestone | Delivers | Files (by number below) |
| --- | --- | --- |
| M0 | Project and git repo; database v1; export, import and undo; the Settings tab with goal, exercise mode and the signing expiry date | 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 20, 21, 22, 24, 49, 50, 51, 55, 58, 60, 64, 70, 71, 74, 77 |
| M1 | Day view, manual form, saved-food search, amount sheet, quick add, copy slot, exercise; the `CNFDatabase` type (no data yet); v1 export fixture; the reinstall test from Open Question 1. **Daily use starts here** | 16, 18, 19, 23, 26, 28, 29, 30, 36, 37, 38, 39, 40, 41, 42, 43, 44, 57, 59, 66, 68, 75, 76 |
| M2 | CNF build script, bundled CNF file, CNF search results, Saved Foods screen and its older-entries list | 27, 47, 52, 53, 54, 69, 72, 73 |
| M3 | Barcode normalization, scanner, Open Food Facts client and mapper, the scan flow | 31, 32, 33, 34, 35, 48, 61, 62, 63, 65 |
| M4 | Weekly summary | 17, 25, 45, 56 |
| M5 | About screen with attributions | 46 |

**Placeholders.** These keep every milestone buildable without stub types:

| Until | What the build shows instead |
| --- | --- |
| M1 | `RootView` shows only the Settings tab |
| M2 | `cnf.sqlite` isn't bundled, so `CNFDatabase.openBundled()` returns nil. AddFoodSheet hides its CNF section, and Settings says "Canadian Nutrient File unavailable". The Foods tab is absent |
| M3 | No `ScanLookup` exists and nothing calls `OFFLookup`. AddFoodSheet hides its **Scan** button, and FoodFormView has no Refresh button |
| M4 | The Week tab is absent |
| M5 | SettingsView has no About row |

Tabs, buttons and rows are added in the milestone that builds the screen
behind them. If the Open Question 2 rule moves M3 ahead of M2, the same table
applies, with M3's rows lifted before M2's.

Rules for the order:
- Open Question 2 (the pantry barcode check) is done before M2 starts. If 16
  or more of the 30 products have kcal and all three macros on Open Food
  Facts, M3 moves ahead of M2.
- File 68 (the v1 export fixture) is created at the end of M1. It is
  never regenerated.
- File 44 is built in M1 without the "Refresh from Open Food Facts" button.
  The button is added in M3, together with `ScanLookup.refresh` (file 35),
  which it depends on.
- File 44's "N past entries use older values" row, and file 66's
  `OlderEntriesRequest` test, are added in M2 together with files 72 and 73.
- The v1 migration (file 20) may be edited until file 68 is created at the
  end of M1 (Migration rules).
- If Manual check 2 triggers the v2 fallback (A23), files 32–34, 63 and 65
  are revised in this plan, from the saved replies, before M3 starts. No v2
  detail is specified until then.

### Target Files to Create/Modify

Every file is new; the workspace holds only `concepts_brief.md` and this
draft. Paths are relative to the repository root `caltrack/`.

#### Repository and project

##### 1. `.gitignore` (Create)

*   **Type / Scope**: Git configuration.
*   **Proposed Changes**: Ignore `xcuserdata/`, `DerivedData/`, `.DS_Store`,
    `__pycache__/`, and `tools/cnf-csv/`, where the raw Health Canada CSVs go.
    The built `CalTrack/Resources/cnf.sqlite` *is* committed, so a build never
    depends on downloading CNF.

##### 2. `README.md` (Create)

*   **Type / Scope**: Project documentation.
*   **Proposed Changes**: Five sections:
    *   **Install.** Open the project, choose the paid team, then build and
        run to the device.
    *   **Rules that protect the data.** These rules come from this design:
        *   never change the bundle ID or team;
        *   never edit or remove a migration once the v1 export fixture
            exists (end of M1); before that, delete the app before installing
            a build with an edited v1;
        *   add an export fixture for every new schema version;
        *   export, then reinstall, before the signing expires (Settings shows
            the date), and check that the date moved forward; if it didn't,
            delete the old profile from `~/Library/Developer/Xcode/UserData/
            Provisioning Profiles` **(unverified path)** and build again;
        *   export and renew before the Apple Developer membership renewal
            date.
    *   **Membership renewal date.** The date itself, kept here because the
        app can't show it.
    *   **Rebuilding `cnf.sqlite`.** Where to download the CNF 2026 CSVs, and
        the exact `build_cnf.py` command.
    *   **Running tests.** The `xcodebuild test` command from the Verification
        Plan.

##### 3. `CalTrack.xcodeproj/project.pbxproj` (Create)

*   **Type / Scope**: Xcode project, created with Xcode 16's "App" template
    (SwiftUI, Swift, no storage, Testing System: XCTest, UI tests off). The
    `.xcodeproj` bundle also holds Xcode's generated
    `project.xcworkspace/contents.xcworkspacedata`.
*   **Proposed Changes**:
    *   Targets `CalTrack` and `CalTrackTests`. `CalTrackTests` is hosted by
        the app, so tests run in the Simulator.
    *   **Template files.** Move `CalTrackApp.swift` to `CalTrack/App/`
        (file 5) and `Assets.xcassets` to `CalTrack/Resources/` (file 51).
        Delete `ContentView.swift`, `Preview Content/` (and its
        `DEVELOPMENT_ASSET_PATHS` entry) and `CalTrackTests/CalTrackTests.swift`.
    *   Build settings:
        *   `PRODUCT_BUNDLE_IDENTIFIER = ca.dotjason.CalTrack`;
        *   `IPHONEOS_DEPLOYMENT_TARGET = 17.0`;
        *   `TARGETED_DEVICE_FAMILY = 1`;
        *   `INFOPLIST_KEY_NSCameraUsageDescription = "Scan food barcodes to
            look up nutrition values."`;
        *   `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone =
            UIInterfaceOrientationPortrait`, replacing the template's value;
            the template's `_iPad` key is deleted;
        *   `SWIFT_VERSION = 5`, `SWIFT_STRICT_CONCURRENCY = complete` and
            `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`, replacing the
            template's `MainActor` default where the template sets one. The
            isolation rules are in "Concurrency" above file 9.
    *   Package dependencies: GRDB and GRDBQuery, linked to `CalTrack` only.
        Test files that build databases with raw SQL `import GRDB` through
        the host app's build products (confirmed in M0, 2026-12-07).
    *   `CalTrack/` and `CalTrackTests/` are synchronized folders
        (`PBXFileSystemSynchronizedRootGroup`), so new `.swift` files are
        compiled and new resources, such as `cnf.sqlite` in M2, are copied
        without project edits.
    *   `CalTrackTests/Fixtures/` is excluded from that synchronized group
        and added instead as a folder reference (a blue folder), so its
        `exports/` and `off/` subfolders keep their paths in the test bundle.
        Tests load a fixture with `Bundle(for: Self.self).url(forResource:
        withExtension: subdirectory: "Fixtures/off")`.

##### 4. `CalTrack.xcodeproj/xcshareddata/xcschemes/CalTrack.xcscheme` (Create)

*   **Type / Scope**: Shared scheme.
*   **Proposed Changes**: The `CalTrack` scheme with `CalTrackTests` in its
    Test action. It is shared, so `xcodebuild -scheme CalTrack test` works
    from a clean checkout.

#### App shell (`CalTrack/App/`)

##### 5. `CalTrack/App/CalTrackApp.swift` (Create)

*   **Type / Scope**: SwiftUI `@main` entry.
*   **Proposed Changes**:
    *   On launch it first calls `Welcome.checkFirstLaunch()` (added
        2026-12-21), which sets `welcomePending` when `personal.sqlite` doesn't
        exist yet. Opening the database creates that file.
    *   It then calls `AppDatabase.openPersonal()` and creates a
        `BackupService` for it. From M1 it calls `CNFDatabase.openBundled()`,
        which returns nil when `cnf.sqlite` is missing or can't be opened.
        From M3 it creates `ScanLookup(database:lookup: OFFClient.live)`.
    *   Right after opening the database it calls
        `Welcome.startWithExerciseOff(_:)`, which saves `exercise_mode = off`
        while `welcomePending` is set and no mode is saved. A failure is
        ignored and leaves exercise on.
    *   If opening the personal database fails, it shows a full-screen error
        with the message. It never deletes or recreates the file.
    *   It puts the shared objects in the environment and shows `RootView`.

##### 6. `CalTrack/App/AppState.swift` (Create)

*   **Type / Scope**: `@MainActor @Observable final class`.
*   **Proposed Changes**:
    *   `dataGeneration: Int`. Increased after an import, an undo or a factory
        reset. `factoryReset()` (added 2026-12-18) also selects the Day tab
        and sets `selectedDate` and `weekDate` to today. Whether an undo snapshot exists is not stored here: `BackupService` answers
        that (file 22).
    *   `selectedDate: LocalDate`. Shared by the Day and Week tabs, and set to
        today at launch. Paging the week with ‹ › moves `selectedDate` by 7
        days, so the Day tab then opens on the last day of that week.
    *   When the calendar day changes, and `selectedDate` was the old "today",
        `selectedDate` moves to the new today. This is checked in two places:
        on `NSCalendarDayChanged` while the app is open, and when the app
        comes back to the foreground. Any other selected day is left alone.
    *   `today: LocalDate`, updated at the same two moments. `WeekView`
        passes it to `WeekRequest`, so "today" in the summary rolls over at
        midnight too.
    *   `signingExpiry: Date?`, read once at launch from `SigningExpiry`
        (file 70).

##### 7. `CalTrack/App/RootView.swift` (Create)

*   **Type / Scope**: SwiftUI view.
*   **Proposed Changes**:
    *   A `TabView` with four tabs: Day (`DayView`), Week (`WeekView`), Foods
        (`SavedFoodsView`) and Settings (`SettingsView`). Each tab is added in
        its screen's milestone (Placeholders). Since 2026-12-21 the `TabView`
        is in a child view, `RootTabs`, which can read the settings. While
        weight is on, it adds Weight (`WeightView`) between Foods and Settings.
    *   While `welcomePending` is set, `WelcomeView` takes the place of
        `RootTabs` (added 2026-12-21).
    *   `.id(appState.dataGeneration)` is applied to whichever is shown, so every
        screen and `@Query` is rebuilt after an import.
    *   It sets GRDBQuery's database context to read-only access on
        `AppDatabase.reader`.

##### 8. `CalTrack/App/EnvironmentValues+Services.swift` (Create)

*   **Type / Scope**: SwiftUI environment keys.
*   **Proposed Changes**: Environment entries for `AppDatabase`,
    `CNFDatabase?` (from M1), `ScanLookup` (from M3; tests and previews build
    one with a fake `OFFLookup`), `BackupService` and `AppState`.

#### Core: model (`CalTrack/Core/Model/`)

**Imports in `Core/`.** This is a convention that no test enforces.
*   `Database/`, `Requests/`, `CNF/` and `Model/` may import `GRDB` and
    `GRDBQuery` as well as `Foundation`.
*   `Rules/`, `Barcode/`, `OpenFoodFacts/` and `Scan/` import only
    `Foundation`. They may use the record types from `Model/` and `CNFFood`
    (file 30) as plain values, but never call GRDB APIs.

**Concurrency.** These rules keep `Core/` free of strict-concurrency
warnings:
*   `AppDatabase`, `BackupService` and `CNFDatabase` are `final class …:
    Sendable`. They hold only `let` properties, and the GRDB pool or queue
    inside them is `Sendable`.
*   `OFFClient`, `ScanLookup`, `BarcodeNormalizer`, `OFFMapper` and every
    model and rule type are `Sendable` structs or enums.
*   `AppState` and `FoodFormModel` are `@MainActor @Observable final class`.
*   Database writes are synchronous and called from the main actor. Each is
    one small transaction, which is accepted. Network calls and CNF search
    are `async`.

##### 9. `CalTrack/Core/Model/Enums.swift` (Create)

*   **Type / Scope**: Value types.
*   **Proposed Changes**: Each type maps to its database text value.

    ```text
    struct Slot: RawRepresentable { rawValue: String }   // a meal_slot key; .breakfast, .lunch, .dinner, .snacks are the built-ins (v5)
    enum Basis: String { g, ml, serving }
    enum FoodSource: String { off, cnf, manual }
    enum EntryKind: String { food, quick }
    enum ExerciseMode: String { addsToBudget = "adds_to_budget", trackedOnly = "tracked_only", off = "off" }
    enum AmountUnit: Equatable { base, portion(label: String, amount: Double), serving }
    ```

##### 10. `CalTrack/Core/Model/Nutrients.swift` (Create)

*   **Type / Scope**: Value type.
*   **Proposed Changes**:
    *   `struct Nutrients { kcal: Double; protein: Double?; fat: Double?;
        carbs: Double? }`. `nil` means unknown. Since schema v8 (G17) it
        also has the 14 optional values in `NutrientField`.
    *   `scaled(by factor: Double) -> Nutrients` keeps `nil` as `nil`.

##### 11. `CalTrack/Core/Model/Food.swift` (Create)

*   **Type / Scope**: GRDB record (`Codable`, `FetchableRecord`,
    `MutablePersistableRecord`) for the `food` table, plus a `Portion` record
    for `portion`.
*   **Proposed Changes**:
    *   Fields match the Technical Plan schema.
    *   Associations: `food.hasMany(Portion.self)` and
        `food.hasMany(LogEntry.self)`.
    *   `baseUnitLabel` is "g", "mL" or nil.

##### 12. `CalTrack/Core/Model/LogEntry.swift` (Create)

*   **Type / Scope**: GRDB records for `log_entry` and `exercise_entry`.
*   **Proposed Changes**:
    *   All the copied columns from the schema. Records map snake_case
        columns with GRDB's `databaseColumnDecodingStrategy =
        .convertFromSnakeCase` and `databaseColumnEncodingStrategy =
        .convertToSnakeCase`.
    *   The `unit` column is the stored property `unitCode` (with a
        `CodingKeys` entry `unitCode = "unit"`). The computed `amountUnit:
        AmountUnit` is built from `unitCode`, `portionLabel` and
        `portionAmount`.
    *   A computed `nutrients: Nutrients` (the stored values) and `totals:
        Nutrients`, which multiplies by `AmountMath.factor`.

##### 13. `CalTrack/Core/Model/FoodDraft.swift` (Create)

*   **Type / Scope**: Value type.
*   **Proposed Changes**: Every source produces a `FoodDraft` before the form
    or the save step.

    ```text
    struct FoodDraft {
      name, brand: String?; source: FoodSource; barcode: String?; cnfID: Int?
      basis: Basis; servingLabel: String?
      per100OrServing: Nutrients              // per 100 base units, or per 1 serving
      portions: [(label: String, amount: Double)]
      notes: Set<DraftNote>                   // .convertedFromKJ, .perServingDerived
    }
    ```

    *   `refreshed(with fresh: FoodDraft) -> FoodDraft` is used by "Refresh
        from Open Food Facts". It keeps this draft's name, brand and barcode.
        It takes `source = .off`, the basis, serving label, nutrient values,
        portions and notes from `fresh`.

#### Core: rules (`CalTrack/Core/Rules/`), with no GRDB import

##### 14. `CalTrack/Core/Rules/LocalDate.swift` (Create)

*   **Type / Scope**: Value type.
*   **Proposed Changes**:
    *   `struct LocalDate: Comparable, Hashable, Codable { year, month, day }`.
    *   `init?(iso: String)` and `iso: String` (`YYYY-MM-DD`). It is stored in
        GRDB as that text, through `DatabaseValueConvertible`. That
        conformance lives in file 20, so this file stays free of GRDB.
    *   `static func today(calendar: Calendar = .current, now: Date = .now)`.
    *   `adding(days:calendar:)` converts to a `Date` at 12:00 in
        `calendar.timeZone`, calls `calendar.date(byAdding: .day)`, then
        converts back.
    *   `displayString(style:)`.

##### 15. `CalTrack/Core/Rules/AmountMath.swift` (Create)

*   **Type / Scope**: Pure functions.
*   **Proposed Changes**:
    *   `factor(unit: AmountUnit, quantity: Double, basis: Basis) -> Double`,
        using the factor table in the Technical Plan. A unit that isn't in
        `availableUnits` for the basis (`.serving` on `g`/`ml`, or `.base` or
        a portion on `serving`) fails a `precondition`. Callers pass only
        units from `availableUnits` or `editUnits`.
    *   `per100(fromPerServing: Nutrients, servingAmount: Double)` and the
        reverse, used by the form.
    *   `availableUnits(basis:portions:) -> [AmountUnit]`. It lists the base
        unit first when there is one, then each portion in `sort_order`, then
        `.serving` when the basis is `serving`.
    *   `prefill(lastUse:basis:portions:) -> (quantity: Double, unit:
        AmountUnit)` returns `lastUse` when its unit is in `availableUnits`
        (a portion matches by label and amount). Otherwise it returns 1 × the
        first portion, else 100 base units, else 1 serving.

##### 16. `CalTrack/Core/Rules/DayTotals.swift` (Create)

*   **Type / Scope**: Pure function and value type.
*   **Proposed Changes**:
    *   `struct DayTotals { foodKcal; protein, fat, carbs: Double;
        exerciseKcal }`.
    *   `static func compute(entries: [LogEntry], exercise: [ExerciseEntry])`.
        A `nil` macro adds 0 (G5). Until v8 each macro carried a partial
        flag (`MacroTotal`), removed on 2026-12-14.
    *   `remaining(goal: Double?, mode: ExerciseMode) -> Double?` is nil when
        there is no goal.

##### 17. `CalTrack/Core/Rules/WeekSummary.swift` (Create)

*   **Type / Scope**: Pure function and value type.
*   **Proposed Changes**:
    *   `static func compute(totals: [LocalDate: DayTotals], endingOn:
        LocalDate, today: LocalDate) -> WeekSummary`.
    *   It returns 7 `rows` (oldest first; a missing date gives empty totals),
        `countedDays`, `avgFoodKcal?` and `avgNetKcal?`, where net is food
        minus exercise.
    *   It also returns `avgProtein/Fat/Carbs?`, nil when no day counts.
    *   The counting rule is the one in the Technical Plan.

##### 18. `CalTrack/Core/Rules/CalorieCheck.swift` (Create)

*   **Type / Scope**: Pure function.
*   **Proposed Changes**: `static func warning(for: Nutrients) ->
    CalorieWarning?`. It returns `.mismatch(stated:, computed:)` when every
    macro is known, kcal is more than 0, and `|kcal − (4P + 4C + 9F)| / kcal
    > 0.20`. The base is the stated kcal. Otherwise it returns nil.

##### 19. `CalTrack/Core/Rules/FoodRanking.swift` (Create)

*   **Type / Scope**: Pure functions.
*   **Proposed Changes**:
    *   `sortSaved(_ foods: [SavedFoodUse]) -> [SavedFoodUse]`, where
        `SavedFoodUse { food; lastUsed: LocalDate?; useCount: Int }`. It sorts
        by, in order:
        1. later `lastUsed` first;
        2. higher `useCount`;
        3. name.

        Foods never logged (`lastUsed == nil`) come last.
    *   `rankCNF(results: [CNFFood], query: String) -> [CNFFood]` is a stable
        sort, so ties keep the `bm25` order. Words are split on spaces and
        commas and compared case- and diacritic-blind. It sorts by, in order:
        1. matched through an alias whose term equals the whole query
           (`CNFFood.viaAlias`);
        2. the name's first word equal to the first query word;
        3. the name's first word starting with the first query word;
        4. the name containing the whole word "raw";
        5. shorter name length.
    *   `merge(saved: [SavedFoodUse], cnf: [CNFFood], savedByCNFID: [Int:
        SavedFoodUse]) -> (saved: [SavedFoodUse], cnf: [CNFFood])` builds the
        two search groups.
        *   Each CNF result whose `id` is a key in `savedByCNFID` is removed
            from the CNF group, and its saved food is added to the saved
            group if it isn't there already.
        *   The saved group is then sorted with `sortSaved`, and the CNF group
            keeps its order.
    *   `matches(name:brand:query:)` splits the query on whitespace. It is
        true when every word appears in the name or the brand, in any order,
        compared case- and diacritic-blind with `String.range(of:options:)`.
    *   `suggestedShortName(cnfName:)` returns the text before the first comma,
        so "Apple, raw, with skin" gives "Apple".

#### Core: database (`CalTrack/Core/Database/`)

##### 20. `CalTrack/Core/Database/Migrations.swift` (Create)

*   **Type / Scope**: GRDB `DatabaseMigrator`.
*   **Proposed Changes**:
    *   `static var migrator: DatabaseMigrator`, with one migration `"v1"`. It
        runs `PRAGMA application_id = 1128352852` (0x43414C54) and creates the
        five tables and three indexes exactly as in the Technical Plan,
        including CHECK constraints on every enum column.
    *   Foreign keys are on (GRDB's default).
    *   `eraseDatabaseOnSchemaChange` is never set.
    *   A comment at the top quotes the "never edit or remove" rule and the
        date it took effect (the day file 68 was created).
    *   The `LocalDate: DatabaseValueConvertible` extension also lives here.

##### 21. `CalTrack/Core/Database/AppDatabase.swift` (Create)

*   **Type / Scope**: `final class AppDatabase: Sendable` that owns the
    `DatabasePool`.
*   **Proposed Changes**: These are its public operations. Each write is one
    transaction.

    ```text
    static func openPersonal(directory: URL = .personalDataFolder) throws -> AppDatabase  // creates folder, opens pool, migrates; tests pass a temp folder
    static func inMemory() throws -> AppDatabase             // tests: DatabaseQueue, same migrator
    var reader: any DatabaseReader
    var writer: any DatabaseWriter                           // BackupService only

    func saveFood(_ draft: FoodDraft, id: Int64?, listed: Bool = false) throws -> Food   // insert or update; replaces portions; listed applies on insert only (v7)
    func deleteFood(id: Int64) throws                        // entries keep copies; food_id -> NULL by FK
    func setFoodListed(id: Int64, listed: Bool) throws       // (v7, G16) Foods vs Logged foods; leaves updated_at; throws notFound
    func food(barcode: String) throws -> Food?
    func food(cnfID: Int) throws -> Food?
    func lastUse(foodID: Int64) throws -> (quantity: Double, unit: AmountUnit)?

    func logFood(foodID: Int64, date: LocalDate, slot: Slot, quantity: Double, unit: AmountUnit) throws
    func quickAdd(kcal: Double, date: LocalDate, slot: Slot) throws
    func updateQuickAdd(id: Int64, kcal: Double, slot: Slot? = nil) throws   // kind = 'quick' only
    func applyCurrentFoodValues(entryID: Int64) throws               // re-copies name, brand, nutrients
    func applyCurrentFoodValues(entryIDs: [Int64]) throws            // "Apply to all": one transaction
    func editUnits(entryID: Int64) throws -> [AmountUnit]
    func updateEntry(id: Int64, quantity: Double, unit: AmountUnit, slot: Slot? = nil) throws   // unit must come from editUnits
    func moveEntry(id: Int64, to slot: Slot) throws                 // same date; added 2026-12-08
    func deleteEntry(id: Int64) throws
    func copySlot(from: (LocalDate, Slot), to: (LocalDate, Slot), only: Set<SlotItemID>? = nil) throws -> Int   // nil copies all; returns entries + drinks copied (drinks since v9)

    // Meal slots (v5, G15)
    func mealSlots() throws -> MealSlots
    func addSlot(name: String) throws -> MealSlot     // restores a hidden slot with the same name
    func renameSlot(_ slot: Slot, name: String) throws
    func reorderSlots(_ visible: [Slot]) throws        // exactly the visible slots, or slotsChanged
    func removeSlot(_ slot: Slot) throws -> SlotRemoval   // .deleted when unused, else .hidden
    func restoreSlot(_ slot: Slot) throws

    func addExercise(date:description:kcal:), updateExercise(_:description:kcal:), deleteExercise(id:)
    func setGoal(_ kcal: Double?, today: LocalDate = .today()) throws   // from today onward (v11)
    func setExerciseMode(_ mode: ExerciseMode) throws
    func setWeekStart(_ start: WeekStart) throws
    ```

    *   `saveFood` throws `AppDatabaseError.duplicate(existingID:)` when the
        barcode or `cnf_id` already belongs to another food. Screens offer
        "Open saved food" for it (Errors on screens, above file 36).
    *   `logFood` reads the food and its portions inside the same transaction,
        then writes every copied column.
    *   `quickAdd` writes `kind = 'quick'`, `name = 'Quick add'`, `basis =
        'serving'`, `unit = 'serving'`, `quantity = 1`, `serving_label`
        NULL, `kcal`, and 0 for each macro.
    *   `editUnits(entryID:) -> [AmountUnit]` lists the units allowed when
        editing a past entry, in this order:
        1. `.base` when the entry's basis is `g` or `ml`;
        2. the entry's own copied portion;
        3. if `food_id` is not NULL and that food's `basis` equals the entry's
           `basis`, each of the food's current portions, minus any with the
           same label and amount as the copied one;
        4. `.serving` when the basis is `serving`.
    *   `updateEntry` accepts only a unit from `editUnits` and throws on
        anything else. When the unit is a portion, it writes that portion's
        label and amount into `portion_label` and `portion_amount`. It never
        changes the entry's nutrient values. Portions are in the base unit, so
        a matching basis is enough to make another portion's amount
        meaningful. When `slot` is given, it moves the entry in the same
        write (added 2026-12-08), keeping `created_at` as `moveEntry` does.
    *   `updateQuickAdd` changes only `kcal`, and `slot` when given, and
        throws when the entry isn't `kind = 'quick'`.
    *   `applyCurrentFoodValues` reads the entry and its saved food in one
        transaction. It throws when `food_id` is NULL or the bases differ.
        Otherwise it overwrites the entry's `name`, `brand`, `source`,
        `barcode`, `cnf_id`, `serving_label`, `kcal` and macros with the
        food's current values. It keeps `quantity`, `unit`, `portion_label`,
        `portion_amount`, `date`, `slot` and `created_at`.
    *   `applyCurrentFoodValues(entryIDs:)` applies the same rule to every ID
        in one transaction. If any one entry would throw, it throws and
        changes nothing.
    *   `copySlot` throws when the source and target are the same date and
        slot. It copies every column except `id`, `date`, `slot` and
        `created_at`. Every copy gets the same `created_at` (now). The copies
        are inserted in the source order, so ordering by `(created_at, id)`
        keeps that order. With `only`, it copies just those items and
        ignores ids from outside the source slot. A `SlotItemID` says
        whether it is an entry or a drink, since the two can share a row id.
    *   `moveEntry` (added 2026-12-08) changes only `slot`. It keeps
        `created_at`, so the entry sits among the target slot's entries in
        logged order, and `lastUse` and "Recent" don't change. Moving to the
        entry's own slot does nothing.

##### 22. `CalTrack/Core/Database/BackupService.swift` (Create)

*   **Type / Scope**: `final class BackupService: Sendable`, for export,
    import, undo and (added 2026-12-18) factory reset.
*   **Proposed Changes**:

    ```text
    init(database: AppDatabase, snapshotURL: URL)                // live: the Fixed values path; tests: a temp folder
    func export() throws -> URL                                  // temp file via VACUUM INTO in writeWithoutTransaction
    func inspect(pickedURL: URL) async throws -> ImportCandidate // coordinated copy, checks, migrate copy, summaries
    func commit(_ candidate: ImportCandidate) throws             // snapshot, then backup(to:); settings come from the backup
    func discard(_ candidate: ImportCandidate)                   // removes the candidate's temp folder without importing
    func undoLastImport() throws                                 // snapshot as source; deletes snapshot after
    func factoryReset() throws                                   // deletes snapshot, copies an empty database, checkpoints
    static func removeTemporaryFiles(in folder: URL)             // factory reset: leftover export and import copies
    var hasUndoSnapshot: Bool                                    // true while pre-import.sqlite exists; checked on every read

    struct ImportCandidate { tempURL; backup: DataSummary; current: DataSummary; isOlder: Bool }
    struct DataSummary { lastAddedAt: Date?; foodCount: Int; entryCount: Int }   // entryCount = food + exercise + drink entries + typed weigh-ins
    enum ImportError { notADatabase, notThisApp, damaged, newerVersion, unexpectedSchema, couldNotRead(underlying) }
    ```

    *   **Export** (`export`):
        1. Make a new temporary folder. Run `VACUUM INTO ?`, with the path
           `<tmp>/CalTrack-yyyy-MM-dd-HHmm.sqlite` bound as the argument,
           inside `writeWithoutTransaction`. The name uses local time and a
           `DateFormatter` with the `en_US_POSIX` locale. The target file
           must not exist beforehand.
        2. The caller wraps the URL in `ExportFile: FileDocument`
           (`writableContentTypes = [.data]`; it writes a `FileWrapper` of
           the file) and presents it with the iOS 17 `fileExporter(isPresented:
           document:contentType:defaultFilename:onCompletion:onCancellation:)`,
           where the user picks an iCloud Drive folder.
    *   **Inspect** (`inspect`):
        1. `fileImporter` returns a URL. Start security-scoped access and read
           the file through `NSFileCoordinator`, which makes iCloud download
           it first. Copy it to a new temporary folder.
        2. Open the copy as a `DatabaseQueue` and reject it when any of these
           is true. A `DatabaseError` thrown while opening the copy, reading
           `application_id` or running `quick_check` maps to `.notADatabase`
           for `SQLITE_NOTADB` and to `.damaged` for `SQLITE_CORRUPT`; any
           other error maps to `.couldNotRead`.
           - it isn't a SQLite file (GRDB throws `SQLITE_NOTADB` →
             `.notADatabase`);
           - `PRAGMA application_id` isn't `0x43414C54` → `.notThisApp`;
           - `PRAGMA quick_check` isn't `ok` → `.damaged`;
           - `migrator.hasBeenSuperseded(db)` is true → `.newerVersion`.
        3. Migrate the copy with the app's own migrator. Then compare it with
           a fresh `AppDatabase.inMemory()`: the set of `(type, name)` rows in
           `sqlite_master` (ignoring `sqlite_%` names), and, for each table,
           its `PRAGMA table_info` rows (name, type, notnull, pk). Any
           difference → `.unexpectedSchema`. CHECK constraints, defaults and
           trigger bodies are not compared (accepted).
        4. Read `max(created_at)` over food, exercise and drink entries and
           typed weigh-ins, plus the food and entry counts, from both the copy
           and the live database. Synced workouts are counted but left out of
           the `max(created_at)`: one synced on a new phone would make a good
           backup look older. Weight readings from Health are left out of both
           the date and the count.
           `isOlder` is true when both have a `lastAddedAt` and the copy's is
           earlier, or when the copy has none and the current data has one.
           `created_at` is used rather than `date`, so meals pre-logged on
           future days don't make a backup look newer than it is.
    *   **Commit** (`commit`):
        1. Delete any old `pre-import.sqlite`, then `VACUUM INTO` the live
           database to `Application Support/CalTrack/pre-import.sqlite`.
        2. Run `copy.backup(to: livePool)`. This replaces every table,
           including `setting` and (since v11) `goal_change`, so the goal
           history and exercise mode come from the backup.
        3. The caller increases `AppState.dataGeneration`. The root view uses
           it as `.id(...)`, so every screen and every `@Query` is rebuilt,
           and Settings reads `hasUndoSnapshot` again. This avoids relying on
           whether `backup(to:)` triggers GRDB's change notifications.
    *   **Undo** (`undoLastImport`) runs inspect steps 2 and 3 and commit
        steps 2 and 3, with `pre-import.sqlite` as the source. It then
        deletes the snapshot, so undo works only once.
    *   **Factory reset** (`factoryReset`, added 2026-12-18):
        1. Delete the snapshot, if there is one. A failure throws before
           anything live has changed.
        2. Run `AppDatabase.inMemory().backup(to: livePool)`. A failure throws
           and leaves the live data as it was.
        3. Run a `.truncate` checkpoint in `barrierWriteWithoutTransaction`. A
           failure is ignored, because the data is already gone from the app.

        `afterImport` isn't called, as there are no rows to fill in. The
        caller, `SettingsView`, stops if this throws. Otherwise it calls
        `removeTemporaryFiles(in: .temporaryDirectory)`, clears
        `UserDefaults`, calls `Welcome.startAgain(_:)` and
        calls `AppState.factoryReset()`. `startAgain` sets `welcomePending`,
        so it comes after the clearing, which would remove it, and then saves
        `exercise_mode = off`. A failure to save that is ignored.
    *   `hasUndoSnapshot` is the only record of whether a snapshot exists.
        Views read it from here and never keep their own copy.
    *   Every temp folder is created with
        `FileManager.url(for: .itemReplacementDirectory, ...)`. Who removes it
        depends on how long the file is needed:
        *   **Export:** the folder outlives `export()`. `SettingsView`
            removes it in both `onCompletion` and `onCancellation`. The
            last-export date is written only in `onCompletion` on success.
        *   **Inspect:** the folder outlives `inspect()`, because
            `ImportCandidate.tempURL` points into it. `commit` removes it when
            it finishes. If the user dismisses `ImportReviewSheet` without
            committing, the sheet calls `BackupService.discard(_:)`.
        *   **Inside one call:** a folder used only within a single call,
            such as a failed `inspect`, is removed in a `defer`.

#### Core: GRDBQuery requests (`CalTrack/Core/Requests/`)

Each type conforms to GRDBQuery's observation request protocol
(`ValueObservationQueryable`, confirmed in GRDBQuery 0.11.0 with GRDB 7.12.1,
the versions in `Package.resolved`, file 74). When a request's input comes from state, such
as `selectedDate` or search text, the view passes the value to a child view's
initializer, and the child creates `@Query(Request(...))` there. A new value
re-creates the child and its query.

##### 23. `CalTrack/Core/Requests/DayRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Input `date: LocalDate`. Output `DayData { entries
    by slot (ordered by created_at, then id), exercise, totals: DayTotals,
    goal, exerciseMode }`.

##### 24. `CalTrack/Core/Requests/SettingsRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Output `AppSettings { goalKcal: Double?;
    exerciseMode }`, decoded from the `setting` rows, with the defaults from
    "Fixed values". Since v11 `goalKcal` is the current goal, the latest
    `goal_change` row; a given date's goal comes from `GoalHistory`.

##### 25. `CalTrack/Core/Requests/WeekRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Inputs `endingOn`, `today`. It fetches entries and
    exercise for the 7 dates and returns `WeekSummary.compute(...)`.

##### 26. `CalTrack/Core/Requests/SavedFoodSearchRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**:
    *   Input `query: String`.
    *   Output `SavedFoodSearch { foods: [SavedFoodUse]; savedByCNFID: [Int:
        SavedFoodUse] }`. `SavedFoodUse` is defined in file 19.
    *   `foods`: it fetches every food with its use count and its `lastUsed`,
        in one grouped query. `lastUsed` is the local calendar day of the
        newest `created_at` among the food's entries: the day the user last
        added it, not the day it was for. A meal pre-logged on a
        future day therefore doesn't push that food to the top. The query
        filters with `FoodRanking.matches` and sorts with
        `FoodRanking.sortSaved`.
    *   When `query` is empty, `foods` is the recent list instead: the 20 most
        recent distinct `food_id`s by `created_at`, newest first. Quick adds
        have no `food_id`, so they never appear. `AddFoodSheet` shows this list
        as it comes and doesn't call `merge` for it.
    *   `savedByCNFID` maps every non-NULL `food.cnf_id` to that saved food,
        with its use data, whether or not the food matches the query.
        `AddFoodSheet` passes it to `FoodRanking.merge`. Because the request
        is observed, saving a CNF food updates it.

##### 27. `CalTrack/Core/Requests/SavedFoodsListRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Input `query: String`. Every food that
    `FoodRanking.matches` the query (all foods when it is empty), sorted by
    name, with its use count, for the Saved Foods screen.

##### 28. `CalTrack/Core/Requests/SlotPreviewRequest.swift` (Create)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Input `(date, slot)`. Output entries, drinks
    (since schema v9) and their total kcal, for the copy-slot preview.
    `excluding` gives the preview without the unticked items.

#### Core: CNF (`CalTrack/Core/CNF/`)

##### 29. `CalTrack/Core/CNF/CNFDatabase.swift` (Create)

*   **Type / Scope**: `final class CNFDatabase: Sendable`, a read-only
    database wrapper.
*   **Proposed Changes**:
    *   `static func openBundled() -> CNFDatabase?` opens the bundle's
        `cnf.sqlite` as a `DatabaseQueue` with `configuration.readonly =
        true`. It returns nil when the file is missing (before M2) or can't
        be opened.
    *   `search(_ query: String, limit: Int = 100) async throws -> [CNFFood]`
        splits the query on whitespace and drops words with no letter or
        digit. When no word is left, it returns `[]` without running FTS5.
        Each remaining word has any `"` doubled and becomes `"word"*` (a
        prefix match), and the words are joined with spaces (AND). It runs
        `SELECT ... FROM cnf_search JOIN cnf_food ... WHERE cnf_search MATCH ?
        ORDER BY bm25(cnf_search) LIMIT ?` with `limit` bound, and removes
        duplicate food IDs. `CNFFood.viaAlias` is true when one of the food's
        matching rows has `kind = 'alias'` and `text` equal to the whole
        query, compared case-blind. It then calls
        `FoodRanking.rankCNF(results:query:)`. It returns already-saved foods
        too; `FoodRanking.merge` moves those into the saved group.
    *   `measures(foodID:) -> [(label, grams)]`, ordered by `rowid` (the
        order the build script wrote them, which is CSV order).
    *   `meta() -> [String: String]`.
    *   Only raw SQL is used for FTS5, so the app doesn't depend on GRDB's
        FTS5 Swift helpers.

##### 30. `CalTrack/Core/CNF/CNFFood.swift` (Create)

*   **Type / Scope**: Record and mapper.
*   **Proposed Changes**:
    *   `struct CNFFood: Sendable { id, name, per100g: Nutrients; viaAlias:
        Bool }`.
    *   `CNFMapper.draft(food:measures:shortName:) -> FoodDraft` returns
        `source = .cnf`, `cnfID`, `basis = .g`, and the measures as portions in
        CNF order.

#### Core: barcodes and Open Food Facts

##### 31. `CalTrack/Core/Barcode/BarcodeNormalizer.swift` (Create)

*   **Type / Scope**: Pure function.
*   **Proposed Changes**:
    *   `static func normalize(_ raw: String, symbology: Symbology?) ->
        BarcodeResult`.
    *   `enum Symbology { ean13, ean8, upce }` is the app's own enum, so this
        file doesn't import Vision. `ScannerView` maps from VisionKit.
    *   `BarcodeResult` is one of:
        *   `.product(key)`: `key` is the 13-digit form stored in
            `food.barcode` and sent to Open Food Facts;
        *   `.inStore`;
        *   `.invalid`.
    *   Conversion table:

        | Input | Key |
        | --- | --- |
        | EAN-13 (13 digits) | as read |
        | UPC-A (12 digits; iOS usually reports these as EAN-13 with a leading 0) | `0` + 12 digits |
        | UPC-E (6, 7 or 8 digits, from the camera or typed with 6 digits) | expanded to UPC-A by the standard number-system/last-digit rules, then `0` + 12 digits |
        | EAN-8 (8 digits) | padded with five zeros to 13 digits |

    *   The key is also what is sent to Open Food Facts (brief decision 21).
        Whether Open Food Facts finds an EAN-8 product by its padded key is
        **unverified**; Manual check 3 settles it. If it doesn't, `.product`
        gains a second value, `lookupCode`, set to the 8 digits as read for
        EAN-8 and to the key otherwise. Only the request uses it;
        `food.barcode` still stores the key.
    *   When the input carries a check digit (8, 12 or 13 digits), its mod-10
        check digit is verified. A failed check returns `.invalid`, and the
        scanner keeps reading. For 6- and 7-digit UPC-E input, the check digit
        is computed rather than verified.
    *   `.inStore` is returned when the key starts with `02` (UPC-A number
        system 2) or `2` (EAN prefixes 20–29), or when an EAN-8 starts with
        `0` or `2`.
    *   A typed code (no symbology) is read by length:
        *   13 digits: EAN-13; 12 digits: UPC-A;
        *   8 digits: UPC-E when it starts with 0 or 1 and its check digit is
            valid for the expanded UPC-A; otherwise EAN-8. A UPC-E label
            prints all 8 digits, so a typed code then gets the same key as the
            camera read;
        *   7 digits: UPC-E number system and 6 digits, with no check digit;
        *   6 digits: the UPC-E body, with number system 0;
        *   any other length, including 14 digits: `.invalid`.
    *   Missing digits are never filled in. A UPC-A code typed without its
        small outer digits (10 or 11 digits) is `.invalid`, not completed by
        guessing a leading 0 or computing the last digit: the leading digit
        isn't always 0, and a guess could match the wrong product.

##### 32. `CalTrack/Core/OpenFoodFacts/OFFProduct.swift` (Create)

*   **Type / Scope**: `Decodable` types.
*   **Proposed Changes**:
    *   `OFFResponse { status: String?; result: OFFResult?; errors:
        [OFFMessage]?; product: OFFProduct? }`. This matches the v3 reply
        shape seen on 2026-12-07: `code`, `status: "success"`, `result:
        {"id": "product_found", …}`, `errors: []`, `warnings: []` and
        `product`.
    *   `OFFResult { id: String? }` and `OFFMessage { message: { id: String?
        }?; id: String? }` are decoded leniently, so unknown keys are ignored.
        An error's id is read from `message.id`, else `id`. A real not-found
        reply (2026-12-07) has `errors: [{"field": {…}, "impact": {"id":
        "failure", …}, "message": {"id": "product_not_found", …}}]`, so
        `message.id` is the path that is used.
    *   `OFFProduct` has the requested fields. v3 may return extra fields
        even with `fields=` set; they are ignored.
    *   `FlexibleDouble` decodes a JSON number, or a string with `.` or `,` as
        the decimal mark. A missing or empty value, or any other JSON value
        (object, array, boolean, null), decodes to nil. A change to the
        `nutriments` format therefore never fails decoding; at worst the
        mapper finds no energy and the result is "not found", as the Risks
        table says.
    *   `nutriments` is decoded as `[String: FlexibleDouble]`, so unknown keys
        are ignored.

##### 33. `CalTrack/Core/OpenFoodFacts/OFFClient.swift` (Create)

*   **Type / Scope**: Network client.
*   **Proposed Changes**:
    *   `protocol OFFLookup { func product(code: String) async ->
        OFFLookupResult }`.
    *   The request is `GET
        https://world.openfoodfacts.org/api/v3/product/{key}?fields=code,product_name,brands,nutriments,serving_size,serving_quantity,quantity,product_quantity_unit,serving_quantity_unit`,
        with the User-Agent
        `Trim/<version> (+https://github.com/jdork0/trimapp)`.
    *   `struct OFFClient: OFFLookup, Sendable` has a `URLSession` built with
        `timeoutIntervalForRequest = 4` and `timeoutIntervalForResource = 4`,
        plus `waitsForConnectivity = false`. It also races the request
        against `Task.sleep(for: .seconds(4))` and returns `networkError` when
        the sleep wins, so the 4-second limit doesn't depend on `URLSession`
        honouring the resource timeout.
    *   `OFFLookupResult` maps as follows:
        *   `found(OFFProduct)`, for HTTP 200 with a `status` that starts with
            `success` (including `success_with_warnings`) and a `product`;
        *   `notFound`, for HTTP 404, or a `failure` whose `result.id` or an
            error id is `product_not_found`. A missing product returns HTTP
            404 with `status: "failure"`, `result.id: "product_not_found"`
            and the same id in `errors[0].message.id` (seen 2026-12-07);
        *   `networkError`, for anything else: a timeout, no connection, HTTP
            5xx (including 503 when the rate limit is hit), another `failure`,
            or a reply that can't be decoded.
    *   `static let live`. Tests inject a `URLSession` with a stub
        `URLProtocol`.

##### 34. `CalTrack/Core/OpenFoodFacts/OFFMapper.swift` (Create)

*   **Type / Scope**: Pure function.
*   **Proposed Changes**:
    *   `static func draft(from: OFFProduct, barcode: String) -> FoodDraft?`
        applies these rules:
        *   **Numbers.** Every number field is decoded from either a JSON
            number or a string, and a decimal comma is accepted (file 32).
        *   **Base unit.** Unit strings are trimmed and compared
            case-blind. The unit is `ml` when `serving_quantity_unit` or
            `product_quantity_unit` is "ml", or when the `quantity` text ends
            in ml, cl or l. Otherwise it is `g`. Open Food Facts keeps per-100
            mL values in its `_100g` fields **(unverified; covered by a
            per-100 mL fixture)**.
        *   **Calories.** It uses `energy-kcal_100g`. If that is missing, it
            takes `energy-kj_100g` (or `energy_100g`, which is in kJ) ÷ 4.184
            and adds `.convertedFromKJ`.
        *   **Per-100 values.** The choice is made once per product, never
            per field:
            *   When a per-100 energy value exists (`energy-kcal_100g`, else
                `energy-kj_100g` or `energy_100g`), every value comes from the
                `_100g` keys. A missing `_100g` macro stays nil, even when its
                `_serving` value exists.
            *   Otherwise, when a per-serving energy value exists
                (`energy-kcal_serving`, else `energy-kj_serving` or
                `energy_serving` ÷ 4.184 with `.convertedFromKJ`) and
                `serving_quantity` exists, every per-100 value is `_serving ÷
                serving_quantity × 100`, and the draft gets
                `.perServingDerived`.
            *   When there is per-serving energy but no weight, the draft uses
                `basis = 'serving'`, the `_serving` values and `serving_label
                = serving_size`.
        *   **Portion.** When `serving_quantity` exists, it adds the portion
            `serving_size` (or "1 serving") = `serving_quantity`. Per-serving
            nutrient fields are never used when per-100 values exist.
        *   **Missing macros** stay `nil`, never 0.
        *   **Brand.** `brands` is a comma-separated list; the draft keeps the
            first entry, trimmed.
        *   **Source of values.** Only `product.nutriments` is read. The v3
            reply's `nutriments_estimated` holds values computed from the
            ingredients, not label values, and is never used, even when
            `nutriments` lacks a value. The key names above
            (`energy-kcal_100g`, `proteins_100g`, `fat_100g`,
            `carbohydrates_100g`, and their `_serving` forms) are the v2
            names. Three v3 food replies (2026-12-07) use exactly these keys.
            Their `nutriments` also hold string values such as
            `energy-kj_modifier: "~"` and non-nutrient keys such as
            `nova-group`; the mapper reads only the keys it needs, and
            `FlexibleDouble` turns a string like `"~"` into nil.
    *   It returns nil only when no energy value can be found at all. In that
        case `ScanLookup` (file 35) returns `notFound`, carrying the
        product's `product_name` and `brands` read directly from the
        `OFFProduct`. The manual form prefills them.

##### 35. `CalTrack/Core/Scan/ScanLookup.swift` (Create)

*   **Type / Scope**: `struct ScanLookup: Sendable`, the scan flow, with no UI.
*   **Proposed Changes**:
    *   `init(database: AppDatabase, lookup: any OFFLookup & Sendable)`. The
        app builds it in file 5 from M3; tests pass a fake lookup.
    *   `func resolve(raw:symbology:) async -> ScanOutcome` joins the
        normalizer, `AppDatabase.food(barcode:)`, `OFFLookup` and `OFFMapper`.

    ```text
    enum ScanOutcome {
      saved(Food)                                  // local hit, no network
      newProduct(FoodDraft)                        // OFF found -> form to confirm
      notFound(barcode: String, name: String?, brand: String?)   // name/brand only when OFF had the product but no energy
      networkError(barcode: String)
      inStore                                      // -> search / manual, no barcode kept
      invalid                                      // keep scanning
    }
    ```

    *   After `networkError`, Retry calls `resolve` again with the same code.
        Nothing is cached between the two calls.
    *   `func refresh(key: String) async -> RefreshOutcome`, with
        `RefreshOutcome { found(FoodDraft), notFound, networkError }`, backs
        "Refresh from Open Food Facts". It calls `OFFLookup` with the saved
        key, maps the result with `OFFMapper`, and never reads or writes the
        database. A product with no
        energy value counts as `notFound`.

#### Features (`CalTrack/Features/`)

**Errors on screens.**
*   Every view that calls a throwing `AppDatabase` or `BackupService`
    method catches the error and shows one shared alert, "Couldn't save",
    with the error's description. The sheet stays open and keeps its input.
*   `AppDatabaseError.duplicate(existingID:)` shows "This food is already
    saved" with **Open saved food**, which opens that food in AmountSheet.
*   When `CNFDatabase` is nil, AddFoodSheet hides its CNF section and
    Settings shows "Canadian Nutrient File unavailable".
*   `ImportError` keeps its own messages (file 50).

**Navigation in the add flow.**
*   AddFoodSheet is presented as a sheet that holds a `NavigationStack`.
    ScannerView, FoodFormView (create and first-scan modes) and AmountSheet
    are pushed onto that stack with `navigationDestination`.
*   The sheet's `(date, slot)` is passed to each pushed screen's
    initializer.
*   Saving in AmountSheet, or in QuickAddSheet opened from AddFoodSheet,
    dismisses the whole sheet, back to the Day screen.
*   Editing from the Day screen opens AmountSheet or QuickAddSheet as its own
    sheet. FoodFormView in edit mode is pushed from SavedFoodsView.

##### 36. `CalTrack/Features/Day/DayView.swift` (Create)

*   **Type / Scope**: SwiftUI screen.
*   **Proposed Changes**:
    *   A child `DayContent(date: appState.selectedDate)` creates
        `@Query(DayRequest(date:))` (see the request rule above file 23).
    *   A header with ‹ › buttons and a date picker sheet.
    *   A summary line: goal, food, exercise, remaining, or "Set a daily goal"
        when there is none. Since v11 the goal is the one for that date
        (`DayData.goal`), and the prompt shows only when there is no goal
        for the date and none now: on a past day from when the goal was
        cleared, a new goal (which applies from today) couldn't fill it in.
        Exercise shows only what adds to the budget, after the percentage
        and maximum. With exercise tracked only, or no goal for the date, it
        shows everything logged (`DayData.summaryExercise`).
        In the line-art theme, `PlateGauge` shows remaining and fills with
        `DayData.budgetProgress`, unless **Show plate** is off or the text is
        an accessibility size.
    *   Macro totals are plain sums; an unknown value adds 0 (G5). Until
        2026-12-14 they showed a trailing "+" and a footnote.
    *   With **Track nutrients** on, a **Nutrients** row under the summary
        opens `NutrientsView` for the day (G17).
    *   When `appState.signingExpiry` is within 30 days, a banner at the top
        says "Trim stops opening on <date>. Export, then install a new
        build."
    *   One `SlotSection` per slot, then `ExerciseSection`.

##### 37. `CalTrack/Features/Day/SlotSection.swift` (Create)

*   **Type / Scope**: SwiftUI view.
*   **Proposed Changes**:
    *   Rows show the name, the amount ("1.5 × 1 medium", "250 g") and kcal.
        Tapping a food row opens `AmountSheet` in edit mode. Tapping a
        quick-add row opens `QuickAddSheet` in edit mode. Swiping deletes.
    *   Long-pressing a row opens a menu with **Move to** (the other visible
        slots, same date; calls `moveEntry`) and **Delete** (added
        2026-12-08; "other visible slots" since 2026-12-13, G15). A hidden
        slot's section has no Add and no "Copy from another day…".
    *   The slot header shows the kcal subtotal and, under it, the protein,
        fat and carbs subtotals rounded to whole grams, as in the day
        summary (added 2026-12-08; no "+" since 2026-12-14, G5).
    *   An **Add** button opens `AddFoodSheet(date, slot)`.
    *   A "…" menu has "Copy from another day…", which opens `CopySlotSheet`.
    *   Since schema v9 (G13) the slot's drinks follow its entries, as
        `DrinkRow`s: tapping one opens `DrinkFormSheet`; swiping or the
        long-press menu deletes it; there is no **Move to**. The subtotals
        include them. With alcohol on, a visible slot's "…" menu also has
        "Add drink…", which opens `DrinkFormSheet` with the slot chosen.

##### 38. `CalTrack/Features/Day/ExerciseSection.swift` (Create)

*   **Type / Scope**: SwiftUI view and form sheet.
*   **Proposed Changes**:
    *   A list of exercise entries. When a limit counts less than was
        logged, the header has a second line: "200 kcal logged · 100 kcal
        added to budget".
    *   An add/edit sheet with a description (required) and kcal (required,
        more than 0). For a synced workout without calories the field starts
        empty and may stay so, which leaves the stored calories alone.
    *   Swipe to delete.
    *   Synced workouts (added 2026-12-19) show the app that recorded them.
        One that overlaps a counted workout is grey, says so, and has a
        **Count this one** swipe action. **Restore deleted workouts** lists
        the day's deleted ones while Apple Health is on.

##### 39. `CalTrack/Features/Day/CopySlotSheet.swift` (Create)

*   **Type / Scope**: SwiftUI sheet.
*   **Proposed Changes**:
    *   A source date picker (default: the day before the target date) and a
        source slot picker (default: the target slot).
    *   A preview through `@Query(SlotPreviewRequest)`. Every item starts
        ticked, and tapping one unticks it. With two or more items, the
        header has "Deselect all" or "Select all". The kcal total counts
        the ticked items. The sheet keeps what was unticked, so another
        day or slot starts fully ticked.
    *   A "Copy n items" button, which calls `copySlot` with the ticked
        items. It is disabled when none is ticked.

##### 40. `CalTrack/Features/AddFood/AddFoodSheet.swift` (Create)

*   **Type / Scope**: SwiftUI sheet that always opens for one `(date, slot)`.
*   **Proposed Changes**:
    *   The title is "Add to Lunch · Tue Dec 8".
    *   A `.searchable` field drives `@Query(SavedFoodSearchRequest)`. CNF
        results load through a `.task(id: query)` call to `CNFDatabase.search`,
        with a 250 ms debounce. CNF search is skipped when the query is empty
        or `CNFDatabase` is nil.
    *   The view passes the request's `foods` and `savedByCNFID`, plus the CNF
        results, to `FoodRanking.merge`. It displays the two groups that come
        back, and does no filtering or sorting of its own.
    *   Sections: "My foods" (or "Recent" when empty), "Canadian Nutrient
        File", and the row "Create '<query>' manually".
    *   Toolbar buttons are **Scan** (pushes `ScannerView`; shown from M3)
        and **Quick add** (opens `QuickAddSheet`).
    *   Picking a saved food pushes `AmountSheet`.
    *   Picking a CNF food pushes `AmountSheet` in "new CNF food" mode.
    *   "Create manually" pushes `FoodFormView` with the query as the name.
    *   (Added 2026-12-18.) With an empty query, a segmented picker shows
        one list at a time: Recent, Foods, Meals or Recipes.
        `Segment.offered(for:)` leaves out Meals when adding to a meal, and
        Meals and Recipes when adding to a recipe. `AddFoodSegmentTests`
        covers it.

##### 41. `CalTrack/Features/AddFood/AmountSheet.swift` (Create)

*   **Type / Scope**: SwiftUI screen, pushed in the add flow and shown as its
    own sheet for edits. It has three modes: log a saved food, log a new CNF
    food, and edit an existing entry.
*   **Proposed Changes**:
    *   A quantity field, a unit picker from `AmountMath.availableUnits`, and
        a live kcal/macro preview.
    *   The food and its current portions come from
        `@Query(FoodDetailRequest(foodID:))` (file 76).
    *   Prefill: `AmountMath.prefill(lastUse:basis:portions:)` with the food
        as it is now. A refresh can change the basis, and an edit can remove a
        portion, so a stale `lastUse` falls back to the default.
    *   In new-CNF mode a "Name" field is prefilled with
        `FoodRanking.suggestedShortName`. On save it calls `saveFood`, then
        `logFood`.
    *   In edit mode, the unit picker lists `AppDatabase.editUnits(entryID:)`.
        That is the entry's own portion plus, when the saved food still exists
        with the same basis, the food's current portions. The live preview
        uses the entry's own nutrient values. A **Meal** picker (added
        2026-12-08) moves the entry to another slot on the same date when
        saved; the title is "Edit entry".

##### 42. `CalTrack/Features/AddFood/QuickAddSheet.swift` (Create)

*   **Type / Scope**: SwiftUI sheet.
*   **Proposed Changes**:
    *   One kcal field with the number pad, focused on open. Save is enabled
        when the value is more than 0.
    *   It has two modes. In add mode it calls `quickAdd`. In edit mode it
        opens with an existing quick-add entry's kcal and a **Meal** picker
        (added 2026-12-08), and saving calls `updateQuickAdd` with both.
    *   It shows the note "Logged as calories only; protein, fat and carbs
        count as 0".

##### 43. `CalTrack/Features/FoodForm/FoodFormModel.swift` (Create)

*   **Type / Scope**: `@MainActor @Observable final class`, form state and
    validation.
*   **Proposed Changes**:
    *   **Fields, in Canadian label order:** name; brand; serving label
        ("1 bar"); serving amount (optional) with a g/mL picker; calories;
        fat; carbohydrate; protein; extra portions (label and amount).
    *   **The user types values per the stated serving, as printed on the
        label.**
        *   With a serving amount, `basis` is `g`/`ml`. Values are stored per
            100 (`AmountMath.per100`), and the serving becomes the first
            portion.
        *   Without a serving amount, `basis = serving`, with
            `serving_label`.
    *   **Loading a draft or saved food that has a base unit:** the form
        displays it per its first portion. With no portions, it displays it
        per 100 g or mL with the serving fields empty.
    *   **Display precision:** kcal as a whole number; macros and amounts to
        one decimal place.
    *   **Saving without changing values:** each field remembers the value it
        loaded. On save, a field the user didn't change keeps its stored value
        exactly, and only changed fields are converted with
        `AmountMath.per100`. If the serving amount of a food loaded with a
        portion changes, every value is converted again, because the base of
        the conversion changed. A food loaded with no portions keeps none
        unless the user fills in the serving fields, which then become its
        first portion.
    *   **Adding a serving to a food loaded per 100 (added 2026-12-15):** each
        field the user hasn't changed shows its value per the serving amount
        as it is typed, and per 100 again when the amount is cleared. The
        stored values stay exact. A field changed before the amount changes
        counts as edited from then on: it is never converted, and is read as
        per the serving shown.
    *   **Validation:**
        *   name not empty;
        *   serving label not empty when a serving amount is given or the
            basis is `serving`;
        *   kcal ≥ 0;
        *   each macro empty or ≥ 0;
        *   serving amount more than 0 when given.
    *   `warning` comes from `CalorieCheck` on the entered values. A value
        converted for a food loaded per 100 is checked unrounded, so a small
        serving doesn't raise a warning by rounding alone.
    *   `notes` come from the draft.

##### 44. `CalTrack/Features/FoodForm/FoodFormView.swift` (Create)

*   **Type / Scope**: SwiftUI form, used in three places: manual create, first
    scan check, and editing a saved food.
*   **Proposed Changes**:
    *   The fields from file 43.
    *   The calorie warning shows inline in orange and doesn't block saving.
    *   The draft's notes show under the calories field when they apply:
        "Converted from kJ" (`.convertedFromKJ`) and "Per-100 values
        calculated from per-serving values" (`.perServingDerived`).
    *   When a barcode is attached, it shows that barcode (read-only).
    *   **Refresh from Open Food Facts.** In edit mode, when the saved food
        has a barcode, a button calls `ScanLookup.refresh(key:)` with a
        spinner.
        *   `found` loads `currentDraft.refreshed(with:)` into the form. The
            calorie check and notes update. Nothing is saved until the user
            taps Save, and Cancel leaves the food unchanged.
        *   `notFound` / `networkError` show an inline message, and the form
            keeps its values.
        *   Saving changes only the saved food. Past entries keep their copies
            (G4).
    *   **Older entries (added in M2).** In edit mode the form reads
        `@Query(OlderEntriesRequest(foodID:))` (file 72), so the count is
        current whenever the form is open, including right after a save.
        *   When `entries` isn't empty, it shows "N past entries use older
            values", which opens `OlderEntriesSheet` (file 73).
        *   When `differentBasisCount` is above 0, it shows "N entries use a
            different measure and can't be updated", whether or not
            `entries` is empty.
    *   Save calls `saveFood`. In create and first-scan modes it then pushes
        `AmountSheet` for the sheet's `(date, slot)`.

##### 45. `CalTrack/Features/Week/WeekView.swift` (Create)

*   **Type / Scope**: SwiftUI screen.
*   **Proposed Changes**:
    *   A child view creates `@Query(WeekRequest(endingOn:
        appState.selectedDate, today: appState.today))`, with ‹ › buttons
        that move `selectedDate` by 7 days (file 6).
    *   Seven rows: date, kcal, P/F/C, exercise. Future dates are greyed.
        Uncounted days aren't marked (changed by the author on 2026-12-26).
    *   An averages block: "Average 1,840 kcal", "With exercise 1,610 kcal",
        macros, and "5 of 7 days logged" or "No days logged".
    *   (Added 2026-12-08.) A bar chart (`WeekChart`, Swift Charts) below
        the averages: one bar of food kcal per day, grey for future days; a
        solid line at the average food kcal over the counted days; a dashed
        line at the daily goal, when one is set. In the line-art theme
        (added 2026-12-21), `WeekLine` draws the bars as one outline, faint
        for future days. A key above the chart
        names both lines, because they are often close together. Tapping a
        bar shows that day's total under the chart, and since 2026-12-10 its
        net when exercise adds to the budget. Since 2026-12-26 a segmented
        picker above it chooses `WeekCalories` (`total` or `net`), kept in
        `@AppStorage` under `weekCalories`. `WeekRequest` returns
        `WeekData { summary, settings, nutrients }`. Until v11 the settings
        gave the chart its goal; since v11 the rows carry each day's goal and
        the settings give the exercise mode and week start. A week with one
        goal shows the dashed rule across the chart; a week where it changed
        shows a dashed line stepping between days (a point when only one day
        has a goal), and the key reads "Goal 1,900–2,200". The "Set a daily
        goal" footer shows only when no day of the week has a goal and none
        is set now.
    *   (Added in M4.) The title is the date range ("Dec 2 – Dec 8"). A
        **Today** button appears when the period doesn't end today. Macros
        use the same whole-gram line as the meal headers
        (`Format.macroLine`), with no "+" since 2026-12-14 (G5).
    *   (Added 2026-12-18.) Under the averages, in the same section, a row
        with the 7-day standard drinks total, only when the week has
        drinks. Then, with **Track nutrients** on and a day counted, a
        **Nutrients** row opens `NutrientsView` with `WeekData.nutrients`:
        the counted days' entries and drinks divided by `countedDays`, so
        its calories and macros equal the Week averages (G7, G17). Its
        footer is `Format.weekAverageNote`.

##### 46. `CalTrack/Features/Settings/AboutView.swift` (Create)

*   **Type / Scope**: SwiftUI screen.
*   **Proposed Changes**:
    *   **Health information** first (added 2026-12-26): not medical advice,
        talk to a doctor or dietitian, what is an estimate, and not for use
        while pregnant or breastfeeding. Other screens don't repeat it.
    *   The CNF attribution: "Contains information licensed under the Open
        Government Licence – Canada.", with a link to the licence.
    *   "Barcode data from Open Food Facts, available under the Open Database
        License (ODbL)", and the offer of the offline copy, a modified extract
        under the same licence, on request through GitHub Issues.
    *   The CNF edition and build date from `cnf_meta`, and the app version.
    *   A **Privacy policy** button, which opens `PrivacyPolicyView` as a
        sheet (added 2026-12-19).
    *   A **Licences** link, which opens `LicencesView`: the copyright notice
        and MIT License of each library, which must ship with the app (added
        2026-12-26).

##### 47. `CalTrack/Features/Foods/SavedFoodsView.swift` (Create)

*   **Type / Scope**: SwiftUI screen.
*   **Proposed Changes**:
    *   A searchable list. The search text is passed to a child view that
        creates `@Query(SavedFoodsListRequest(query:))`. Each row shows its
        source and use count.
    *   Tapping a food pushes `FoodFormView` in edit mode.
    *   Swipe to delete, after the confirmation "Delete '<name>'? Past entries
        keep their values."

##### 48. `CalTrack/Features/Scan/ScannerView.swift` (Create)

*   **Type / Scope**: SwiftUI screen, pushed in the add flow, with a
    `UIViewControllerRepresentable` wrapping `DataScannerViewController`.
*   **Proposed Changes**:
    *   On first use the screen asks for camera access with
        `AVCaptureDevice.requestAccess(for: .video)`, then checks
        `DataScannerViewController.isSupported` and `.isAvailable`. When
        either is false, only the typed field is shown.
    *   The controller is created with `recognizedDataTypes: [.barcode(
        symbologies: [.ean13, .ean8, .upce])]`, `qualityLevel: .balanced`
        and `isHighlightingEnabled: true`, passed to its initializer.
        `startScanning()` is called when the view appears, and
        `stopScanning()` when a code is accepted or the view disappears.
    *   **A read** is a `didAdd` or `didUpdate` delegate call for a barcode
        item. Its payload string and symbology are compared with the previous
        read. A code is accepted after two equal reads in a row, or after one
        `didAdd` followed by 0.3 s with no `didRemove`, because a steady code
        may produce no update **(unverified; Manual check 3)**. Then
        `ScanLookup.resolve` runs with a spinner.
    *   Each `ScanOutcome` is routed like this:
        *   `saved` → `AmountSheet`.
        *   `newProduct` → `FoodFormView` (first-scan check).
        *   `notFound` → the banner "Not found on Open Food Facts", then
            `FoodFormView` with the barcode attached. Any name and brand found
            are prefilled.
        *   `networkError` → the banner "Network error — couldn't reach Open
            Food Facts", with two buttons. **Retry** runs `ScanLookup.resolve`
            again with the same code and routes its new outcome. **Enter
            manually** opens `FoodFormView` with the barcode attached.
        *   `inStore` → the message "Store label — search or enter manually",
            then back to `AddFoodSheet`.
        *   `invalid` → keep scanning.
    *   **The typed field** uses the number pad and has a **Look up** button.
        Below it is the hint "Type every digit, including the small ones
        outside the bars". A typed code that gives `.invalid` keeps the
        text and shows "Check the barcode: a digit is missing or wrong"
        under the field; nothing is sent to Open Food Facts. Other outcomes
        are routed as above.

##### 49. `CalTrack/Features/Settings/SettingsView.swift` (Create)

*   **Type / Scope**: SwiftUI screen.
*   **Proposed Changes**:
    *   **Goal.** A number field that saves when editing ends. Empty clears
        the goal. A value of 0 or less isn't saved; the field shows "Enter a
        goal above 0" and keeps the old goal. Since 2026-12-26 the footer
        says "A changed daily or macro goal applies from today."
    *   **Exercise.** A picker whose footer says that changes also affect
        past days (shortened 2026-12-26).
    *   **Data.** "Export…" runs `BackupService.export`, then `fileExporter`
        with `ExportFile` (file 22).
        "Import…" runs `fileImporter([.data])`, then `inspect`, then
        `ImportReviewSheet`. "Undo last import" is shown when
        `BackupService.hasUndoSnapshot` is true. It runs after the
        confirmation "Restore the data from before the last import? Anything
        logged since then will be lost."
    *   A "This build" section with a "Signing expires" row showing
        `appState.signingExpiry`. The section is hidden when that is nil, as
        in the Simulator.
    *   A row showing the date of the last export, kept in UserDefaults. It is
        display only, so it isn't part of the data.
    *   **Theme**, **Accent colour**, **Box contrast** and **Show plate**
        (`ThemePicker`), also kept in UserDefaults (see A16). A factory reset clears them.
    *   "Canadian Nutrient File unavailable" when `CNFDatabase` is nil.
    *   **About**, which links to `AboutView` (added in M5).

##### 50. `CalTrack/Features/Settings/ImportReviewSheet.swift` (Create)

*   **Type / Scope**: SwiftUI sheet.
*   **Proposed Changes**:
    *   Two columns, "Backup" and "Current", each showing "Last entry added"
        (`lastAddedAt`, the moment of the newest `created_at`), the food count
        and the entry count. A one-line footnote says this is when an entry
        was added, not which day it was for.
    *   An orange warning when `isOlder`.
    *   The text "Replaces all your data, including your weight readings and
        your goal, exercise, alcohol and weight settings, with the backup's.
        If the backup has no weight readings, yours are removed. You can undo
        this once."
    *   A "Replace data" button, which runs `commit` and increases
        `dataGeneration`. The rebuilt Settings screen then reads
        `hasUndoSnapshot` from `BackupService`.
    *   Each `ImportError` shows its own message.

#### Resources

##### 51. `CalTrack/Resources/Assets.xcassets` (Create)

*   **Type / Scope**: Asset catalog from the template, moved here (file 3),
    with its `Contents.json` files.
*   **Proposed Changes**: An app icon (a single 1024 × 1024 PNG the author
    supplies; until then the slot is left empty) and an accent colour.

##### 52. `CalTrack/Resources/cnf.sqlite` (Create, generated by file 53)

*   **Type / Scope**: Bundled read-only database.
*   **Proposed Changes**: The output of `build_cnf.py`, committed. It is
    rebuilt only when the script, the alias list or the CNF edition changes.

#### Tools

##### 53. `tools/build_cnf.py` (Create)

*   **Type / Scope**: Python 3 script, standard library only.
*   **Proposed Changes**:
    *   Command: `python3 tools/build_cnf.py --csv-dir tools/cnf-csv --aliases
        tools/cnf_aliases.csv --out CalTrack/Resources/cnf.sqlite [--encoding
        utf-8-sig]`.
    *   **Inputs.** It reads these CNF 2026 files, with these columns
        (checked against the files on 2026-12-08). The script checks each
        header and exits with the missing column's name if one is absent:

        | File | Columns used |
        | --- | --- |
        | `Food_Name.csv` | `Food_Code`, `Food_Description_EN` (the food's name) |
        | `Nutrient_Name.csv` | `Nutrient_Code`, `Nutrient_Name_EN` |
        | `Nutrient_Amount.csv` | `Food_Code`, `Nutrient_Code`, `Nutrient_Amount` |
        | `Measure_Name.csv` | `Measure_Code`, `Measure_Description_and_Unit_EN` |
        | `Measure_Weight_Conversion.csv` | `Food_Code`, `Measure_Type_Code`, `Measure_Code`, `Measure_Weight_Conversion` (grams) |

        `CNF_Food_Group.csv`, `Food_Source.csv`, `Nutrient_Source.csv` and
        `Measure_Type.csv` are not used.
    *   `--encoding` defaults to `utf-8-sig`.
    *   **Nutrients.** It finds the nutrient codes by name, not number,
        compared upper-cased: "ENERGY (KILOCALORIES)", "PROTEIN", "FAT
        (TOTAL LIPIDS)" and "CARBOHYDRATE, TOTAL (BY DIFFERENCE)", and since
        G17 the 14 names in `NUTRIENTS`. It exits if one is missing.
    *   **Measures.** Only rows with `Measure_Type_Code` 6 (user-defined)
        become measures; refuse (3) and yield (9) rows are skipped. The
        weight is used as grams, rounded to 0.01 g.
    *   **Output.** It writes the five tables from the Technical Plan:
        *   `cnf_food(id INTEGER PRIMARY KEY, name TEXT NOT NULL, kcal REAL
            NOT NULL, protein REAL, fat REAL, carbs REAL)`, plus since G17
            the 14 nullable nutrient columns, such as `sodium REAL`;
        *   `cnf_measure(food_id INTEGER NOT NULL, label TEXT NOT NULL, grams
            REAL NOT NULL)`, inserted in CSV order;
        *   `cnf_alias(term TEXT NOT NULL, food_id INTEGER NOT NULL)`;
        *   `cnf_search`, with `fts5(food_id UNINDEXED, kind UNINDEXED, text,
            tokenize = 'unicode61 remove_diacritics 2')`. It has one row per
            food name (`kind = 'name'`) and one row per alias term
            (`kind = 'alias'`);
        *   `cnf_meta(key TEXT PRIMARY KEY, value TEXT)`, with `edition` (the
            constant "CNF 2026" in the script) and `built_at` (ISO date).
    *   **Skipped foods.** A CNF food with no energy value is not written. The
        script prints how many were skipped.
    *   **Checks before exit:**
        *   FTS5 is available;
        *   at least 5,000 foods were written;
        *   every alias points to an existing food;
        *   "apple" returns at least one result.
    *   It sets `journal_mode = DELETE`, runs `ANALYZE` and `VACUUM`, and
        writes into a temp file that is renamed over `--out`.

##### 54. `tools/cnf_aliases.csv` (Create)

*   **Type / Scope**: Data file with `term,food_id` and a header row.
*   **Proposed Changes**: It starts with about 30 everyday terms, for example
    egg, banana, apple, milk 2%, oatmeal, chicken breast, rice and bread. Each
    points to the CNF food the author would pick. The author adds to it
    whenever a search misses a food the author expected.

#### Tests (`CalTrackTests/`)

##### 55. `CalTrackTests/Rules/LocalDateTests.swift` (Create)

*   **Type / Scope**: Unit tests (`XCTest`).
*   **Proposed Changes**:
    *   Adding days across both daylight-saving changes in `America/Toronto`.
    *   Adding days across 2026-12-31 → 2027-01-01.
    *   `today` at 00:30 local time.
    *   The ISO text round trip.

##### 56. `CalTrackTests/Rules/WeekSummaryTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   7 days with 5 logged, one exercise-only and one empty give
        `countedDays == 5`.
    *   Future pre-logged days aren't counted.
    *   Today is counted only when its food kcal is more than 0.
    *   No counted days gives nil averages.
    *   Macro averages add unknown values as 0.
    *   The net average is the mean of (food − exercise).

##### 57. `CalTrackTests/Rules/DayTotalsTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   A `nil` protein entry adds 0 protein.
    *   A quick add adds kcal and 0 macros.
    *   `remaining` is checked for both exercise modes and with no goal.

##### 58. `CalTrackTests/Rules/AmountMathTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   The factor for base, portion and serving.
    *   The per-serving ↔ per-100 round trip.
    *   `availableUnits` for each basis.
    *   `prefill`: a `lastUse` of `.serving` for a food now per 100 g falls
        back to the first portion; a `lastUse` portion that no longer exists
        falls back the same way.

##### 59. `CalTrackTests/Rules/CalorieCheckAndRankingTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   `CalorieCheck`: a 19% difference gives no warning and 21% gives one;
        unknown macro → nil; 0 kcal → nil.
    *   `FoodRanking`:
        *   `sortSaved`: a later last-used date wins; on the same date, a
            higher use count wins; foods never logged come last;
        *   `merge`: a saved food named "Egg", whose `cnf_id` is the "Egg,
            whole, boiled" row, is listed in the saved group for the query
            "boiled egg", and that CNF row is not in the CNF group;
        *   `matches`: "greek yogurt" matches "Yogurt, Greek";
        *   "egg" puts "Egg, whole, raw" above "Eggplant, raw" and above
            "Egg, whole, fried", with no alias present;
        *   an alias hit for the whole query ranks first;
        *   "raw" is matched as a whole word, so "Strawberries, raw" gains
            nothing from "straw";
        *   equal keys keep their input (`bm25`) order;
        *   `suggestedShortName`;
        *   case- and accent-blind matching ("creme" matches "Crème").

##### 60. `CalTrackTests/Database/AppDatabaseTests.swift` (Create)

*   **Type / Scope**: Tests against `AppDatabase.inMemory()`.
*   **Proposed Changes**:
    *   `logFood` copies every field.
    *   Editing a food leaves past entries unchanged (G4).
    *   Deleting a food sets `food_id` to NULL and keeps the entries.
    *   `editUnits` includes the linked saved food's portions when the basis
        matches. It leaves them out when the food was deleted or the basis
        differs.
    *   `updateEntry` with one of the saved food's portions copies that
        portion's label and amount, and leaves the entry's nutrient values
        unchanged.
    *   `updateEntry` rejects a unit that isn't in `editUnits`.
    *   `quickAdd` creates no food row. `updateQuickAdd` changes only `kcal`,
        and throws for a food entry.
    *   `applyCurrentFoodValues` copies the food's corrected kcal into one
        entry and keeps its quantity and portion. Other entries of the same
        food are unchanged. It throws when the food was deleted or the bases
        differ.
    *   `applyCurrentFoodValues(entryIDs:)` updates every listed entry in one
        write. When one ID belongs to a deleted food, it throws and no entry
        changes.
    *   `copySlot` copies the stored values even after the source food was
        edited. It gives every copy the same `created_at`, and the copies
        keep the source order (G11). It copies the slot's drinks too, with
        their stored kcal and carbs, and a slot with only drinks copies.
        With `only`, it copies just those items, tells an entry from a
        drink with the same id, and ignores ids from another slot.
    *   A duplicate barcode or `cnf_id` throws
        `AppDatabaseError.duplicate(existingID:)` with the existing food's
        ID.
    *   `lastUse` returns the newest entry's amount.
    *   `quickAdd` writes `quantity = 1`, `unit = 'serving'` and NULL
        `serving_label`.
    *   `copySlot` onto its own source slot throws.
    *   `moveEntry` changes only the slot and keeps `created_at`, so the
        target slot's order and `lastUse` follow the logged time.

##### 61. `CalTrackTests/Barcode/BarcodeNormalizerTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   UPC-A reported as EAN-13 with a leading 0, and as 12 digits, give the
        same key.
    *   UPC-E expansion for each number-system/last-digit case.
    *   EAN-8: the key is padded to 13 digits.
    *   A typed 14-digit code gives `.invalid`.
    *   Typed 10- and 11-digit codes give `.invalid` (no guessed digits).
    *   A bad check digit gives `.invalid`.
    *   In-store prefixes give `.inStore`: UPC-A `2…`, EAN-13 `20`–`29`, and
        EAN-8 `0…`/`2…`.
    *   Typed 6- and 7-digit UPC-E codes get a computed check digit.
    *   A typed 8-digit UPC-E gives the same key as the camera read of the
        same code (`symbology: .upce`). A typed 8-digit EAN-8 starting with 4
        stays EAN-8.

##### 62. `CalTrackTests/OpenFoodFacts/OFFMapperTests.swift` (Create)

*   **Type / Scope**: Unit tests over the fixture files.
*   **Proposed Changes**: One test per product fixture in file 65
    (`not_found.json` is used by file 63).
    *   per-100 g only → `basis g`, no portion;
    *   kJ only → kcal = kJ ÷ 4.184 and `.convertedFromKJ`;
    *   per-serving only with `serving_quantity` → per-100 derived and
        `.perServingDerived`;
    *   per-100 mL → `basis ml`;
    *   numbers as strings, including a decimal comma → parsed;
    *   missing macros → nil macros, not 0;
    *   no energy at all → nil draft;
    *   energy only in `nutriments_estimated` (`estimated_only.json`) → nil
        draft, because estimated values are never used;
    *   `energy-kcal_100g` present but protein only as `proteins_serving` →
        protein nil (no mixing of bases);
    *   a `nutriments` value that is a JSON object decodes as nil and doesn't
        fail the reply;
    *   `brands` "Brand A, Brand B" → brand "Brand A".
    *   `FoodDraft.refreshed(with:)` keeps the name, brand and barcode, and
        takes the source, basis, values, portions and notes from the new
        draft.

##### 63. `CalTrackTests/OpenFoodFacts/OFFClientAndScanTests.swift` (Create)

*   **Type / Scope**: Unit tests with a stub `URLProtocol` and a fake
    `OFFLookup`.
*   **Proposed Changes**:
    *   **`OFFClient`:**
        *   HTTP 404 with the body from `not_found.json` (file 65) →
            `notFound`;
        *   `status: "failure"` with `product_not_found` → `notFound`;
        *   `status: "success"` with a product → `found`;
        *   `status: "success_with_warnings"` with a product → `found`;
        *   `status: "failure"` with any other error → `networkError`;
        *   HTTP 503 → `networkError`;
        *   a stub that delays 5 s → `networkError` within 4.5 s, through
            the client's own 4-second race;
        *   the request uses the `/api/v3/product/` path and carries the
            User-Agent and the `fields` parameter.
    *   **`ScanLookup`:** a local barcode hit makes no network call; in-store
        makes no network call; `notFound` and `networkError` keep the barcode;
        after `networkError`, a second `resolve` with the fake now returning
        the product gives `newProduct`; `refresh(key:)` asks the fake for the
        saved key and never touches the database.

##### 64. `CalTrackTests/Database/BackupTests.swift` (Create)

*   **Type / Scope**: Integration tests against temp-file databases. Each
    test opens `AppDatabase.openPersonal(directory:)` and `BackupService(
    database:snapshotURL:)` in its own temporary folder, so the app's real
    Application Support folder is never touched.
*   **Proposed Changes**:
    *   **Round trip:** export, then inspect and commit, gives the same rows.
    *   **Settings:** after commit, the goal and mode are the backup's. After
        undo, they are the ones from before the import.
    *   **`isOlder`** is true when the backup's latest `created_at` is
        earlier.
    *   **Undo:** restores the earlier data, then the snapshot is deleted.
        `hasUndoSnapshot` is true after commit and false after undo.
    *   **Rejections,** each generated inside the test:
        *   a text file → `.notADatabase`;
        *   a SQLite file with `application_id` 0 → `.notThisApp`;
        *   a valid export whose page 2 b-tree header (the first 8 bytes of
            the second page, at offset `page_size`) is overwritten with zeros
            → `.damaged`, whether the error is thrown or reported by
            `quick_check`;
        *   a valid export with an added trigger, and one with an extra
            column in `food`, → `.unexpectedSchema` after migration;
        *   a file with an extra `grdb_migrations` row "v999" →
            `.newerVersion`.
    *   **Migration fixtures:** every file in `Fixtures/exports/` imports and
        migrates without errors.

##### 65. `CalTrackTests/Fixtures/off/*.json` (Create)

*   **Type / Scope**: Nine saved Open Food Facts v3 responses: `per100g.json`,
    `kj_only.json`, `per_serving_only.json`, `per100ml.json`,
    `numbers_as_text.json`, `missing_macros.json`, `no_energy.json`,
    `estimated_only.json` and `not_found.json`.
*   **Proposed Changes**:
    *   Where possible, each is a real **v3** response (`/api/v3/product/`,
        with the same `fields` as file 33) captured for a product in the
        author's pantry during the Open Question 2 check.
    *   `not_found.json` holds the body of a real v3 404 reply. It settles
        the unverified `notFound` mapping and error-id path in files 32
        and 33.
    *   `estimated_only.json` is expected to be hand-edited: a real reply
        with every energy key removed from `nutriments` and kept in
        `nutriments_estimated`.
    *   A response is edited by hand only when no real product shows that
        case, and the first line of the test says so.

##### 66. `CalTrackTests/Database/RequestTests.swift` (Create)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   `DayRequest` groups entries by slot in `(created_at, id)` order,
        including entries that share a `created_at`.
    *   `SavedFoodSearchRequest` ranks a food used yesterday above one used
        twice 3 months ago. Its `savedByCNFID` includes a saved CNF food that
        doesn't match the query. A multi-word query in a different word order
        ("greek yogurt") finds "Yogurt, Greek".
    *   An empty query returns the recent list, distinct and with at most 20
        items, newest first. A quick add never appears in it (G10).
    *   `WeekRequest` returns the 7 rows of the week containing
        `weekContaining`, as the week start setting gives them, and counts
        days after `today` that have food. Its nutrients average leaves out
        a 0-kcal day that doesn't count, matches the summary's macros, and
        is nil with no counted day.
    *   `SettingsRequest` returns the defaults from Fixed values when the
        `setting` table is empty.
    *   `SlotPreviewRequest` returns a slot's entries and drinks and their
        kcal total, including a slot with only drinks. `excluding` leaves
        out the given items and their kcal.
    *   `FoodDetailRequest` returns a food and its portions in `sort_order`.
    *   `SavedFoodsListRequest` with a query returns only matching foods.
    *   (Added in M2.) `OlderEntriesRequest` returns the entries whose `kcal`
        or a macro differs from the edited food, newest first. A rename alone
        returns none. Entries with a different basis are left out of
        `entries` and counted in `differentBasisCount`. It returns no
        entries after `applyCurrentFoodValues(entryIDs:)`.

##### 67. (Removed)

Number reserved; no file. The `Core/` import rule is a convention (see the
rule above file 9).

##### 68. `CalTrackTests/Fixtures/exports/v1.sqlite` (Create, at the end of M1)

*   **Type / Scope**: Binary test fixture.
*   **Proposed Changes**:
    *   A real export made by the M1 build, before any real data is logged
        and before any second migration exists. It holds at least one food of each
        basis, one with portions, one quick add, one exercise entry, a goal
        and an exercise mode.
    *   It is never regenerated. Each later schema version adds
        `v<n>.sqlite` next to it.

##### 69. `CalTrackTests/CNFDatabaseTests.swift` (Create, M2)

*   **Type / Scope**: Tests against the bundled `cnf.sqlite`.
*   **Proposed Changes**:
    *   The file opens read-only, and `journal_mode` is `delete`.
    *   There are more than 5,000 foods.
    *   FTS5 `MATCH` works with the iOS system SQLite.
    *   "apple" returns an apple whose "1 medium" measure is close to 182 g.
    *   An alias term finds its food.
    *   `cnf_meta` has an edition.

##### 70. `CalTrack/App/SigningExpiry.swift` (Create, M0)

*   **Type / Scope**: A small reader for the build's provisioning profile
    and signing certificate.
*   **Proposed Changes**:
    *   `static func expirationDate(bundle: Bundle = .main) -> Date?` reads
        `embedded.mobileprovision` and the app's executable from the bundle,
        and returns the earlier of the profile's expiry and the signing
        certificate's (changed 2026-12-08; it first read the profile only,
        which overstated the date by seven months).
    *   The file is a signed CMS blob with a plain XML plist inside.
        `parseProfile(_ data: Data) -> Profile?` finds the bytes from
        `<?xml` to `</plist>`, decodes them with `PropertyListSerialization`,
        and returns `ExpirationDate` and `DeveloperCertificates`.
    *   The profile lists every development certificate of the team. The
        signing one is the certificate whose DER bytes appear in the
        executable's code signature (checked on a device build on
        2026-12-08). When none is found, the earliest certificate is used,
        so the date shown is never later than the real one.
    *   `CertificateDate.notAfter(_:)` reads the certificate's "not valid
        after" date from its DER bytes (UTCTime or GeneralizedTime), because
        `SecCertificateCopyNotValidAfterDate` needs iOS 18.
    *   It returns nil when the file is missing (Simulator builds) or can't
        be parsed. The UI then shows "Unknown" and no banner.
    *   `static func shouldWarn(expiry: Date?, now: Date) -> Bool` is true
        when the expiry is less than 30 days after `now`.
    *   It lives in `App/`, not `Core/`, because it reads the app bundle.

##### 71. `CalTrackTests/App/SigningExpiryTests.swift` (Create, M0)

*   **Type / Scope**: Unit tests.
*   **Proposed Changes**:
    *   `parseProfile` on bytes with junk around a plist containing
        `ExpirationDate` returns that date, and reads
        `DeveloperCertificates`.
    *   `parseProfile` on data with no plist returns nil.
    *   `CertificateDate.notAfter` reads both time forms from two
        self-signed test certificates (v1 and v3), and returns nil for
        malformed bytes.
    *   The expiry is the earlier of the profile's date and the certificate
        found in the executable; with no certificate found, the earliest
        one is used.
    *   The banner rule: a date 29 days away shows it, and 31 days away
        doesn't.

##### 72. `CalTrack/Core/Requests/OlderEntriesRequest.swift` (Create, M2)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**:
    *   `OlderEntriesRequest(foodID:)` returns `OlderEntries { food: Food;
        entries: [LogEntry]; differentBasisCount: Int }`. `food` gives the
        sheet the current values for its "new kcal" column.
    *   `entries` holds the entries with `food_id = foodID` and the same
        `basis` as the food, where `kcal`, `protein`, `fat` or `carbs`
        differs from the food. The comparison uses `IS NOT`, so a NULL on one
        side and a value on the other counts as different. Name, brand and
        serving label are not compared, so a rename alone lists nothing.
    *   `differentBasisCount` counts the food's entries with a different
        `basis`. These can't be updated (`applyCurrentFoodValues` throws for
        them), which happens after "Refresh from Open Food Facts" turns a
        per-serving food into a per-100 g one.
    *   Ordered by `date` descending, then `created_at` descending, then
        `id` descending.
    *   Because it is a `@Query`, the list empties itself as entries are
        updated.

##### 73. `CalTrack/Features/Foods/OlderEntriesSheet.swift` (Create, M2)

*   **Type / Scope**: SwiftUI sheet.
*   **Proposed Changes**:
    *   A list from `@Query(OlderEntriesRequest(foodID:))`. Each row shows the
        date, slot, amount, the entry's calories and the calories with the
        current values (from `AmountMath`), plus **Use current values**,
        which calls `applyCurrentFoodValues(entryID:)`.
    *   **Apply to all** shows "Replace the values in N entries? Amounts stay
        the same." and on confirm calls
        `applyCurrentFoodValues(entryIDs:)` with every listed ID.
    *   The sheet closes when the list is empty.

##### 74. `CalTrack.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` (Create, M0)

*   **Type / Scope**: Swift Package Manager lock file, generated by Xcode.
*   **Proposed Changes**: Committed, so every build resolves the same GRDB and
    GRDBQuery versions. It changes only when the author updates a package on
    purpose.

##### 75. `CalTrackTests/Features/FoodFormModelTests.swift` (Create, M1)

*   **Type / Scope**: Unit tests (`@MainActor`).
*   **Proposed Changes**:
    *   Loading a per-100 g food with a 28 g portion and saving without
        changes leaves every stored value identical, so
        `OlderEntriesRequest` lists nothing.
    *   Changing only kcal converts kcal and leaves the macros' stored values
        unchanged.
    *   Changing the serving amount converts every value again.
    *   A per-100 food with no portions loads per 100 g, saves with no
        portion, and gains one only when the serving fields are filled. Its
        unedited values are then shown per that serving and stored
        unchanged; an edited one is never converted.
    *   A new food shows every nutrient whatever the settings; a saved one
        shows only the visible ones.
    *   A per-serving food without a serving label fails validation.
    *   Display: 143.36 kcal shows as "143"; 3.25 g shows as "3.3".

##### 76. `CalTrack/Core/Requests/FoodDetailRequest.swift` (Create, M1)

*   **Type / Scope**: GRDBQuery request.
*   **Proposed Changes**: Input `foodID`. Output `FoodDetail { food: Food;
    portions: [Portion] }`, with portions in `sort_order`. Used by
    AmountSheet (file 41) and by FoodFormView in edit mode (file 44).

##### 77. `CalTrackTests/App/AppStateTests.swift` (Create, M0)

*   **Type / Scope**: Unit tests (`@MainActor`).
*   **Proposed Changes**:
    *   A day change while `selectedDate` is the old today moves it, and
        `today`, to the new day.
    *   A day change while another day is selected moves only `today`.
    *   Paging the week moves `selectedDate` by 7 days.

### Verification Plan

*   **Compilation/Build**: `xcodebuild -project CalTrack.xcodeproj -scheme
    CalTrack -destination 'platform=iOS Simulator,name=<an iPhone simulator
    from xcrun simctl list devices available>' build`, with no warnings in
    `Core/`. "iPhone 16" is the example name used in the README.
*   **Unit Tests**: the same command with `test`. Every test in files 55–64,
    66, 69, 71, 75 and 77 passes.
*   **CNF build**: `python3 tools/build_cnf.py --csv-dir tools/cnf-csv
    --aliases tools/cnf_aliases.csv --out CalTrack/Resources/cnf.sqlite`
    finishes with all of its own checks passing.
*   **Static Analysis & Linting**: No linter in v1. Instead, the same
    `xcodebuild` command with `analyze` reports no issues.
*   **Test Coverage Requirement**: No percentage target. Every function in
    `Core/Rules/`, `Core/Barcode/` and `OFFMapper` has at least one test.
    Every case in the brief's "Tests to plan for" list maps to a named test:

    | Brief test case | Covered by |
    | --- | --- |
    | Open Food Facts fixtures: per-100 g only, kJ only, per-serving only, per-100 mL, numbers as text, missing macros | Files 62 and 65 |
    | Amount conversion | File 58 |
    | Day grouping across daylight-saving changes and year boundaries | File 55 |
    | 7-day period for every week start, with future days counted once they have food | File 56 |
    | Importing an export from every database version | File 64 ("Migration fixtures") and file 68 |
    | Import rejections: newer version, another app's file, damaged file | File 64 ("Rejections") |
*   **Manual checks on the iPhone** (these can't run in the Simulator):
    1. **Open Question 1, at the end of M1, before real data.** The brief
       put this test in M0, but M0 has no screens for logging data, so it
       moves to the first build that does. Log test data and export it to
       iCloud Drive. Then:
       1. Install a new build from Xcode; the data should still be there.
       2. Delete the app and reinstall it; the data should be gone, which
          confirms the risk.
       3. Import the export made before step 1; the test data should come
          back.

       Record the results in the README.
    2. **Open Question 2, before M2.** Look up 30 pantry barcodes with the
       v3 URL from file 33, plus one barcode that doesn't exist, and save
       the responses for file 65. Note the energy and macro keys found in
       `nutriments`. If those keys are missing, or differ between products,
       the v2 fallback applies (A23 and the work-order rule).
    3. Scan one UPC-A, one EAN-13, one EAN-8 and one UPC-E product, and one
       deli label. Each should take the path its CUJ describes. The EAN-8
       product must be found by its padded 13-digit key. If it isn't, add the
       EAN-8 lookup code described in file 31.
    4. Turn on Airplane mode and scan. "Network error" should appear within 4
       seconds, with **Retry** and **Enter manually**. Turn Airplane mode off
       and tap Retry: the product's form should open. Repeat with Airplane
       mode on and tap Enter manually: the manual form should open with the
       barcode attached. Save it, go back online, and use "Refresh from Open
       Food Facts" on that food. The form should fill with the Open Food
       Facts values.
    5. Export to iCloud Drive. Evict the file from the device (Files app →
       "Remove Download"), then import it. The download should
       happen, and the import should succeed.
    6. On the iPhone build, Settings shows a "Signing expires" date. It should
       match the profile's expiry shown on the device (Settings → General →
       VPN & Device Management → the developer profile). Then reinstall from
       Xcode and check whether the date moved forward. If it didn't, delete
       the old profile from `~/Library/Developer/Xcode/UserData/Provisioning
       Profiles` **(unverified path)**, build again, and record in the README
       which step forced a new profile.

--------------------------------------------------------------------------------

*Drafted with EGM (the Elephant-Goldfish Model design-review workflow)*
