// MIGRATION RULES (design doc, "Migration rules"):
//
// * Each migration may be edited only until its export fixture
//   (TrimTests/Fixtures/exports/vN.sqlite) is saved. From that day it
//   is frozen: never edited or removed. Later changes add a new migration.
// * GRDB doesn't notice an edited migration, so a build with an edited,
//   not-yet-frozen migration goes on the phone only after deleting the app.
//   Save the fixture before putting a build with a new migration on the
//   phone at all.
// * Freeze dates:
//   * v1: 2026-12-08, when v1.sqlite was saved from an M1 Simulator export.
//   * v2 (meals): 2026-12-09, when v2.sqlite was saved from a Simulator export.
//   * v3 (alcohol): 2026-12-09, when v3.sqlite was saved from a Simulator export.
//   * v4 (recipes): 2026-12-10, when v4.sqlite was saved from a Simulator export.
//   * v5 (meal slots): 2026-12-13, when v5.sqlite was saved from a Simulator export.
//   * v6 (week start): 2026-12-13, when v6.sqlite was saved from a Simulator export.
//   * v7 (listed foods): 2026-12-13, when v7.sqlite was saved from a Simulator export.
//   * v8 (nutrients): 2026-12-14, when v8.sqlite was saved from the Simulator
//     with `VACUUM INTO`, the statement Export runs.
//   * v9 (drinks in meal slots): 2026-12-14, when v9.sqlite was saved from
//     the Simulator with `VACUUM INTO`.
//   * v10 (only typed foods listed): 2026-12-17, when v10.sqlite was saved
//     from the Simulator with `VACUUM INTO`.
//   * v11 (goal history): 2026-12-17, when v11.sqlite was saved from the
//     Simulator with `VACUUM INTO`.
//   * v12 (workouts from Apple Health): 2026-12-19, when v12.sqlite was
//     saved from the Simulator with `VACUUM INTO`.
//   * v13 (weight): 2026-12-21, when v13.sqlite was saved from the
//     Simulator with `VACUUM INTO`.
//   * v14 (seltzer and custom drinks): 2026-12-22, when v14.sqlite was
//     saved from the Simulator with `VACUUM INTO`.
//   * v15 (macro goals): 2026-12-25, when v15.sqlite was saved from the
//     Simulator with `VACUUM INTO`.
//   * v16 (steps): 2026-12-26, when v16.sqlite was saved from the Simulator
//     with `VACUUM INTO`.
//   * v17 (everyday meals): 2026-12-30, when v17.sqlite was saved from the
//     Simulator with `VACUUM INTO`.
// * `eraseDatabaseOnSchemaChange` is never turned on.
// * Each new schema version adds a saved export of that version to
//   TrimTests/Fixtures/exports/.

import Foundation
import GRDB

enum Migrations {
    /// The bundled restaurants' names on 2026-12-17, as restaurant items
    /// store them in `food.brand`. Frozen with v10, which moves their items
    /// to Logged foods: never edit it, and use it nowhere else. Restaurants
    /// added later need no entry, as their items are saved unlisted.
    static let v10RestaurantBrands = [
        "Harvey's", "Subway", "Papa Johns", "Domino's", "Tim Hortons", "KFC",
        "Arby's", "Mary Brown's", "East Side Mario's", "McDonald's",
    ]

    /// "CALT" in ASCII. Import uses it to recognize the app's own files.
    /// It dates from when the app was called CalTrack, and every backup
    /// made since carries it. Never change it: older backups would stop
    /// importing.
    static let applicationID: Int32 = 0x4341_4C54

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.execute(sql: "PRAGMA application_id = \(applicationID)")

            try db.execute(sql: """
                CREATE TABLE food (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL,
                    brand TEXT,
                    source TEXT NOT NULL CHECK (source IN ('off', 'cnf', 'manual')),
                    barcode TEXT UNIQUE,
                    cnf_id INTEGER UNIQUE,
                    basis TEXT NOT NULL CHECK (basis IN ('g', 'ml', 'serving')),
                    serving_label TEXT,
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    protein REAL CHECK (protein IS NULL OR protein >= 0),
                    fat REAL CHECK (fat IS NULL OR fat >= 0),
                    carbs REAL CHECK (carbs IS NULL OR carbs >= 0),
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );

                CREATE TABLE portion (
                    id INTEGER PRIMARY KEY,
                    food_id INTEGER NOT NULL REFERENCES food(id) ON DELETE CASCADE,
                    label TEXT NOT NULL,
                    amount REAL NOT NULL CHECK (amount > 0),
                    sort_order INTEGER NOT NULL
                );

                CREATE TABLE log_entry (
                    id INTEGER PRIMARY KEY,
                    date TEXT NOT NULL,
                    slot TEXT NOT NULL CHECK (slot IN ('breakfast', 'lunch', 'dinner', 'snacks')),
                    created_at REAL NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('food', 'quick')),
                    food_id INTEGER REFERENCES food(id) ON DELETE SET NULL,
                    name TEXT NOT NULL,
                    brand TEXT,
                    source TEXT CHECK (source IS NULL OR source IN ('off', 'cnf', 'manual')),
                    barcode TEXT,
                    cnf_id INTEGER,
                    basis TEXT NOT NULL CHECK (basis IN ('g', 'ml', 'serving')),
                    serving_label TEXT,
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    protein REAL CHECK (protein IS NULL OR protein >= 0),
                    fat REAL CHECK (fat IS NULL OR fat >= 0),
                    carbs REAL CHECK (carbs IS NULL OR carbs >= 0),
                    portion_label TEXT,
                    portion_amount REAL CHECK (portion_amount IS NULL OR portion_amount > 0),
                    quantity REAL NOT NULL CHECK (quantity > 0),
                    unit TEXT NOT NULL CHECK (unit IN ('base', 'portion', 'serving')),
                    CHECK ((portion_label IS NULL) = (portion_amount IS NULL)),
                    CHECK ((unit = 'portion') = (portion_label IS NOT NULL)),
                    CHECK ((unit = 'serving') = (basis = 'serving')),
                    CHECK ((kind = 'quick') = (source IS NULL)),
                    CHECK (kind <> 'quick' OR food_id IS NULL)
                );

                CREATE TABLE exercise_entry (
                    id INTEGER PRIMARY KEY,
                    date TEXT NOT NULL,
                    description TEXT NOT NULL,
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    created_at REAL NOT NULL
                );

                CREATE TABLE setting (
                    key TEXT PRIMARY KEY CHECK (key IN ('goal_kcal', 'exercise_mode')),
                    value TEXT NOT NULL
                );

                CREATE INDEX log_entry_on_date_slot ON log_entry(date, slot, created_at);
                CREATE INDEX log_entry_on_food ON log_entry(food_id, created_at);
                CREATE INDEX exercise_entry_on_date ON exercise_entry(date);
                """)
        }

        // Meals: named groups of saved foods, each with an amount. An item
        // links to its food and stores the basis it was saved with, so a
        // later basis change makes it unavailable rather than wrong.
        migrator.registerMigration("v2") { db in
            try db.execute(sql: """
                CREATE TABLE meal (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );

                CREATE TABLE meal_item (
                    id INTEGER PRIMARY KEY,
                    meal_id INTEGER NOT NULL REFERENCES meal(id) ON DELETE CASCADE,
                    food_id INTEGER NOT NULL REFERENCES food(id) ON DELETE CASCADE,
                    quantity REAL NOT NULL CHECK (quantity > 0),
                    unit TEXT NOT NULL CHECK (unit IN ('base', 'portion', 'serving')),
                    portion_label TEXT,
                    portion_amount REAL CHECK (portion_amount IS NULL OR portion_amount > 0),
                    basis TEXT NOT NULL CHECK (basis IN ('g', 'ml', 'serving')),
                    sort_order INTEGER NOT NULL,
                    CHECK ((portion_label IS NULL) = (portion_amount IS NULL)),
                    CHECK ((unit = 'portion') = (portion_label IS NOT NULL)),
                    CHECK ((unit = 'serving') = (basis = 'serving'))
                );

                CREATE INDEX meal_item_on_meal ON meal_item(meal_id, sort_order);
                CREATE INDEX meal_item_on_food ON meal_item(food_id);
                """)
        }

        // Alcohol: drinks in their own table, so `log_entry` and its CHECKs
        // stay as they are, and the `alcohol_enabled` setting. SQLite can't
        // change a CHECK in place, so `setting` is rebuilt with the wider
        // key list and its rows copied across.
        migrator.registerMigration("v3") { db in
            try db.execute(sql: """
                CREATE TABLE drink_entry (
                    id INTEGER PRIMARY KEY,
                    date TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    type TEXT NOT NULL CHECK (type IN ('beer', 'wine', 'spirit', 'cider')),
                    subtype TEXT NOT NULL,
                    abv REAL NOT NULL CHECK (abv >= 0 AND abv < 100),
                    volume_ml REAL NOT NULL CHECK (volume_ml > 0),
                    count INTEGER NOT NULL CHECK (count >= 1),
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    carbs REAL NOT NULL CHECK (carbs >= 0)
                );

                CREATE INDEX drink_entry_on_date ON drink_entry(date, created_at);

                CREATE TABLE setting_new (
                    key TEXT PRIMARY KEY CHECK (key IN ('goal_kcal', 'exercise_mode', 'alcohol_enabled')),
                    value TEXT NOT NULL
                );
                INSERT INTO setting_new (key, value) SELECT key, value FROM setting;
                DROP TABLE setting;
                ALTER TABLE setting_new RENAME TO setting;
                """)
        }

        // Recipes: a meal with a number of servings and a linked food that
        // holds the values of one serving. Deleting that food deletes the
        // recipe.
        migrator.registerMigration("v4") { db in
            try db.execute(sql: """
                ALTER TABLE meal ADD COLUMN recipe_food_id INTEGER
                    REFERENCES food(id) ON DELETE CASCADE;
                ALTER TABLE meal ADD COLUMN servings REAL CHECK (
                    (servings IS NULL) = (recipe_food_id IS NULL)
                    AND (servings IS NULL OR servings > 0));
                CREATE UNIQUE INDEX meal_on_recipe_food ON meal(recipe_food_id);
                """)
        }

        // Meal slots: user-named, ordered slots in `meal_slot`, seeded with
        // the four that used to be fixed. `log_entry.slot` keeps its values
        // and becomes a foreign key to `meal_slot.key`. SQLite can't drop a
        // CHECK in place, so `log_entry` is rebuilt: same columns and
        // CHECKs as v1 except `slot`, rows copied by name with their ids,
        // and both indexes recreated. No table references `log_entry`.
        // GRDB defers foreign key checks to the end of a migration, so the
        // drop and rename are safe, and a bad slot value aborts it.
        migrator.registerMigration("v5") { db in
            try db.execute(sql: """
                CREATE TABLE meal_slot (
                    key TEXT PRIMARY KEY,
                    name TEXT NOT NULL CHECK (trim(name) <> ''),
                    sort_order INTEGER NOT NULL,
                    hidden INTEGER NOT NULL DEFAULT 0 CHECK (hidden IN (0, 1))
                );
                INSERT INTO meal_slot (key, name, sort_order) VALUES
                    ('breakfast', 'Breakfast', 0),
                    ('lunch', 'Lunch', 1),
                    ('dinner', 'Dinner', 2),
                    ('snacks', 'Snacks', 3);

                CREATE TABLE log_entry_new (
                    id INTEGER PRIMARY KEY,
                    date TEXT NOT NULL,
                    slot TEXT NOT NULL REFERENCES meal_slot(key),
                    created_at REAL NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('food', 'quick')),
                    food_id INTEGER REFERENCES food(id) ON DELETE SET NULL,
                    name TEXT NOT NULL,
                    brand TEXT,
                    source TEXT CHECK (source IS NULL OR source IN ('off', 'cnf', 'manual')),
                    barcode TEXT,
                    cnf_id INTEGER,
                    basis TEXT NOT NULL CHECK (basis IN ('g', 'ml', 'serving')),
                    serving_label TEXT,
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    protein REAL CHECK (protein IS NULL OR protein >= 0),
                    fat REAL CHECK (fat IS NULL OR fat >= 0),
                    carbs REAL CHECK (carbs IS NULL OR carbs >= 0),
                    portion_label TEXT,
                    portion_amount REAL CHECK (portion_amount IS NULL OR portion_amount > 0),
                    quantity REAL NOT NULL CHECK (quantity > 0),
                    unit TEXT NOT NULL CHECK (unit IN ('base', 'portion', 'serving')),
                    CHECK ((portion_label IS NULL) = (portion_amount IS NULL)),
                    CHECK ((unit = 'portion') = (portion_label IS NOT NULL)),
                    CHECK ((unit = 'serving') = (basis = 'serving')),
                    CHECK ((kind = 'quick') = (source IS NULL)),
                    CHECK (kind <> 'quick' OR food_id IS NULL)
                );
                INSERT INTO log_entry_new (
                    id, date, slot, created_at, kind, food_id, name, brand, source, barcode,
                    cnf_id, basis, serving_label, kcal, protein, fat, carbs, portion_label,
                    portion_amount, quantity, unit)
                SELECT
                    id, date, slot, created_at, kind, food_id, name, brand, source, barcode,
                    cnf_id, basis, serving_label, kcal, protein, fat, carbs, portion_label,
                    portion_amount, quantity, unit
                FROM log_entry;
                DROP TABLE log_entry;
                ALTER TABLE log_entry_new RENAME TO log_entry;

                CREATE INDEX log_entry_on_date_slot ON log_entry(date, slot, created_at);
                CREATE INDEX log_entry_on_food ON log_entry(food_id, created_at);
                """)
        }

        // Week start: the `week_start` setting. `setting` is rebuilt, as in
        // v3, but with no CHECK on `key`: every write goes through
        // `AppSettings.Key` and `AppSettings.fetch` ignores unknown keys, so
        // a later setting needs no rebuild. Rows are copied across.
        migrator.registerMigration("v6") { db in
            try db.execute(sql: """
                CREATE TABLE setting_new (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                INSERT INTO setting_new (key, value) SELECT key, value FROM setting;
                DROP TABLE setting;
                ALTER TABLE setting_new RENAME TO setting;
                """)
        }

        // Listed foods: `food.listed` says whether the Foods tab lists the
        // food, or keeps it under "Logged foods". Foods typed into the
        // form and foods in a meal or recipe are listed; foods saved by
        // logging a search or scan result aren't. Existing foods are listed
        // when they are `manual` (restaurant items included, as the schema
        // can't tell them apart) or used in a meal or recipe.
        migrator.registerMigration("v7") { db in
            try db.execute(sql: """
                ALTER TABLE food ADD COLUMN listed INTEGER NOT NULL DEFAULT 0
                    CHECK (listed IN (0, 1));
                UPDATE food SET listed = 1
                WHERE source = 'manual' OR id IN (SELECT food_id FROM meal_item);
                """)
        }

        // Nutrients (`NutrientField`), on `food` and `log_entry`: the 9 values
        // on a Canadian Nutrition Facts table besides calories and macros,
        // and vitamins A, D, C, folate and B12. Saturated fat, trans fat,
        // fibre and sugars are in g; vitamins A (RAE), D, folate (DFE) and
        // B12 in µg; the others in mg. Like `kcal`, per 100 base units or per 1 serving. NULL means
        // unknown, and every row starts NULL: past CNF and Open Food Facts
        // rows are filled in by `AppDatabase.fillNutrients`, in Swift, not
        // here, so this migration never depends on a bundled database.
        migrator.registerMigration("v8") { db in
            try db.execute(sql: """
                ALTER TABLE food ADD COLUMN saturated_fat REAL CHECK (saturated_fat IS NULL OR saturated_fat >= 0);
                ALTER TABLE food ADD COLUMN trans_fat REAL CHECK (trans_fat IS NULL OR trans_fat >= 0);
                ALTER TABLE food ADD COLUMN fibre REAL CHECK (fibre IS NULL OR fibre >= 0);
                ALTER TABLE food ADD COLUMN sugars REAL CHECK (sugars IS NULL OR sugars >= 0);
                ALTER TABLE food ADD COLUMN cholesterol REAL CHECK (cholesterol IS NULL OR cholesterol >= 0);
                ALTER TABLE food ADD COLUMN sodium REAL CHECK (sodium IS NULL OR sodium >= 0);
                ALTER TABLE food ADD COLUMN potassium REAL CHECK (potassium IS NULL OR potassium >= 0);
                ALTER TABLE food ADD COLUMN calcium REAL CHECK (calcium IS NULL OR calcium >= 0);
                ALTER TABLE food ADD COLUMN iron REAL CHECK (iron IS NULL OR iron >= 0);
                ALTER TABLE food ADD COLUMN vitamin_a REAL CHECK (vitamin_a IS NULL OR vitamin_a >= 0);
                ALTER TABLE food ADD COLUMN vitamin_d REAL CHECK (vitamin_d IS NULL OR vitamin_d >= 0);
                ALTER TABLE food ADD COLUMN vitamin_c REAL CHECK (vitamin_c IS NULL OR vitamin_c >= 0);
                ALTER TABLE food ADD COLUMN folate REAL CHECK (folate IS NULL OR folate >= 0);
                ALTER TABLE food ADD COLUMN vitamin_b12 REAL CHECK (vitamin_b12 IS NULL OR vitamin_b12 >= 0);
                ALTER TABLE log_entry ADD COLUMN saturated_fat REAL CHECK (saturated_fat IS NULL OR saturated_fat >= 0);
                ALTER TABLE log_entry ADD COLUMN trans_fat REAL CHECK (trans_fat IS NULL OR trans_fat >= 0);
                ALTER TABLE log_entry ADD COLUMN fibre REAL CHECK (fibre IS NULL OR fibre >= 0);
                ALTER TABLE log_entry ADD COLUMN sugars REAL CHECK (sugars IS NULL OR sugars >= 0);
                ALTER TABLE log_entry ADD COLUMN cholesterol REAL CHECK (cholesterol IS NULL OR cholesterol >= 0);
                ALTER TABLE log_entry ADD COLUMN sodium REAL CHECK (sodium IS NULL OR sodium >= 0);
                ALTER TABLE log_entry ADD COLUMN potassium REAL CHECK (potassium IS NULL OR potassium >= 0);
                ALTER TABLE log_entry ADD COLUMN calcium REAL CHECK (calcium IS NULL OR calcium >= 0);
                ALTER TABLE log_entry ADD COLUMN iron REAL CHECK (iron IS NULL OR iron >= 0);
                ALTER TABLE log_entry ADD COLUMN vitamin_a REAL CHECK (vitamin_a IS NULL OR vitamin_a >= 0);
                ALTER TABLE log_entry ADD COLUMN vitamin_d REAL CHECK (vitamin_d IS NULL OR vitamin_d >= 0);
                ALTER TABLE log_entry ADD COLUMN vitamin_c REAL CHECK (vitamin_c IS NULL OR vitamin_c >= 0);
                ALTER TABLE log_entry ADD COLUMN folate REAL CHECK (folate IS NULL OR folate >= 0);
                ALTER TABLE log_entry ADD COLUMN vitamin_b12 REAL CHECK (vitamin_b12 IS NULL OR vitamin_b12 >= 0);
                """)
        }

        // Drinks in meal slots: `drink_entry.slot`, NULL for a drink with no
        // slot (listed in the Alcohol section), which every existing drink
        // starts as. SQLite allows a REFERENCES column in ADD COLUMN because
        // its default is NULL. No index: the table holds one person's drinks.
        migrator.registerMigration("v9") { db in
            try db.execute(sql: """
                ALTER TABLE drink_entry ADD COLUMN slot TEXT REFERENCES meal_slot(key);
                """)
        }

        // Only typed foods listed: from v10, the Foods tab lists only foods
        // typed into the blank form, and adding a food to a meal or recipe no
        // longer lists it. Data only, no schema change. Every CNF and Open
        // Food Facts food moves to Logged foods, and so does every `manual`
        // food whose brand is a bundled restaurant's name
        // (`v10RestaurantBrands`), since restaurant items are `manual`.
        migrator.registerMigration("v10") { db in
            let placeholders = Array(repeating: "?", count: v10RestaurantBrands.count).joined(separator: ", ")
            try db.execute(
                sql: """
                    UPDATE food SET listed = 0
                    WHERE source IN ('cnf', 'off')
                        OR (source = 'manual' AND brand IN (\(placeholders)))
                    """,
                arguments: StatementArguments(v10RestaurantBrands))
        }

        // Goal history: `goal_change` holds each goal with the date it took
        // effect, so a new goal applies from that day onward and past days
        // keep theirs (`GoalHistory`). A NULL `goal_kcal` means the goal was
        // cleared from that date. `effective_date` is NOT NULL because SQLite
        // lets a TEXT primary key hold NULL.
        //
        // The `goal_kcal` setting, when it is a finite number above 0, moves
        // to one row dated yesterday, not today: a goal changed on the day of
        // the upgrade then adds a second row instead of overwriting the old
        // goal, which would hand the new goal to every past day. Days before
        // the first row use it, so the upgrade changes nothing on screen. The
        // setting row is deleted in every case. `setting.key` has had no
        // CHECK since v6, so `setting` isn't rebuilt.
        //
        // Frozen code: only SQL, the literal key and the date as ISO text.
        // Nothing here goes through `AppSettings`, `GoalHistory` or
        // `LocalDate`'s database encoding, so editing them can't change v11.
        migrator.registerMigration("v11") { db in
            try db.execute(sql: """
                CREATE TABLE goal_change (
                    effective_date TEXT NOT NULL PRIMARY KEY,
                    goal_kcal REAL CHECK (goal_kcal IS NULL OR goal_kcal > 0)
                );
                """)
            let value = try String.fetchOne(db, sql: "SELECT value FROM setting WHERE key = 'goal_kcal'")
            if let goal = value.flatMap(Double.init), goal.isFinite, goal > 0 {
                let yesterday = LocalDate.today().adding(days: -1).iso
                try db.execute(
                    sql: "INSERT INTO goal_change (effective_date, goal_kcal) VALUES (?, ?)",
                    arguments: [yesterday, goal])
            }
            try db.execute(sql: "DELETE FROM setting WHERE key = 'goal_kcal'")
        }

        // Exercise from Apple Health. A synced row has every nullable column
        // set; typed-in exercise has none. `kcal_edited` is 1 once the user
        // changed the calories, and `preferred` is 1 on the workout the user
        // chose to count when two overlap. `health_deleted` lists synced
        // workouts deleted in Trim, so a later sync doesn't add them back and
        // their day can offer to restore them.
        migrator.registerMigration("v12") { db in
            try db.execute(sql: """
                ALTER TABLE exercise_entry ADD COLUMN health_uuid TEXT;
                ALTER TABLE exercise_entry ADD COLUMN source_id TEXT;
                ALTER TABLE exercise_entry ADD COLUMN source_name TEXT;
                ALTER TABLE exercise_entry ADD COLUMN start_at REAL;
                ALTER TABLE exercise_entry ADD COLUMN end_at REAL;
                ALTER TABLE exercise_entry ADD COLUMN kcal_edited INTEGER NOT NULL DEFAULT 0;
                ALTER TABLE exercise_entry ADD COLUMN preferred INTEGER NOT NULL DEFAULT 0;

                CREATE UNIQUE INDEX exercise_entry_on_health_uuid ON exercise_entry(health_uuid)
                    WHERE health_uuid IS NOT NULL;

                CREATE TABLE health_deleted (
                    health_uuid TEXT NOT NULL PRIMARY KEY,
                    date TEXT NOT NULL,
                    description TEXT NOT NULL,
                    source_name TEXT NOT NULL,
                    start_at REAL NOT NULL,
                    end_at REAL NOT NULL
                );
                CREATE INDEX health_deleted_on_date ON health_deleted(date);
                """)
        }

        // Weight and body fat: one `weight_reading` row per measurement, in kg
        // or percent, so a weigh-in with body fat is two rows. A reading from
        // Apple Health has every nullable column set; a typed one has none.
        // `utc_offset` is the one its `date` was worked out in, in seconds.
        // AUTOINCREMENT keeps a deleted row's ID from being given to another
        // row, so an open form can't edit the wrong reading. The limits are in
        // Swift (`WeightKind.limits`), as widening a CHECK means rebuilding
        // the table. `weight_deleted` lists Health readings deleted in Trim,
        // without their values, so a later sync doesn't add them back.
        // `gone_from_health` is 1 once Health reports one deleted too: it is
        // no longer offered for restoring, but still keeps out a copy its app
        // saves again. No index on the time there: the table holds only what
        // one person deleted.
        migrator.registerMigration("v13") { db in
            try db.execute(sql: """
                CREATE TABLE weight_reading (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    kind TEXT NOT NULL CHECK (kind IN ('weight', 'body_fat')),
                    value REAL NOT NULL CHECK (value > 0),
                    date TEXT NOT NULL,
                    taken_at REAL NOT NULL,
                    utc_offset INTEGER NOT NULL,
                    created_at REAL NOT NULL,
                    health_uuid TEXT,
                    source_id TEXT,
                    source_name TEXT
                );
                CREATE UNIQUE INDEX weight_reading_on_health_uuid ON weight_reading(health_uuid)
                    WHERE health_uuid IS NOT NULL;
                CREATE INDEX weight_reading_on_kind_taken_at ON weight_reading(kind, taken_at);

                CREATE TABLE weight_deleted (
                    health_uuid TEXT NOT NULL PRIMARY KEY,
                    kind TEXT NOT NULL CHECK (kind IN ('weight', 'body_fat')),
                    date TEXT NOT NULL,
                    source_id TEXT NOT NULL,
                    source_name TEXT NOT NULL,
                    taken_at REAL NOT NULL,
                    utc_offset INTEGER NOT NULL,
                    gone_from_health INTEGER NOT NULL DEFAULT 0 CHECK (gone_from_health IN (0, 1))
                );
                """)
        }

        // Seltzer and custom drinks. SQLite can't change a CHECK in place, so
        // `drink_entry` is rebuilt with the wider type list, and its rows and
        // index are carried across. No table references it.
        migrator.registerMigration("v14") { db in
            try db.execute(sql: """
                CREATE TABLE drink_entry_new (
                    id INTEGER PRIMARY KEY,
                    date TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    type TEXT NOT NULL CHECK (type IN ('beer', 'wine', 'spirit', 'cider', 'seltzer', 'custom')),
                    subtype TEXT NOT NULL,
                    abv REAL NOT NULL CHECK (abv >= 0 AND abv < 100),
                    volume_ml REAL NOT NULL CHECK (volume_ml > 0),
                    count INTEGER NOT NULL CHECK (count >= 1),
                    kcal REAL NOT NULL CHECK (kcal >= 0),
                    carbs REAL NOT NULL CHECK (carbs >= 0),
                    slot TEXT REFERENCES meal_slot(key)
                );
                INSERT INTO drink_entry_new
                    (id, date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs, slot)
                    SELECT id, date, created_at, type, subtype, abv, volume_ml, count, kcal, carbs, slot
                    FROM drink_entry;
                DROP TABLE drink_entry;
                ALTER TABLE drink_entry_new RENAME TO drink_entry;
                CREATE INDEX drink_entry_on_date ON drink_entry(date, created_at);
                """)
        }

        // Macro goals: each split of the calorie goal with the date it took
        // effect, like `goal_change` (`MacroGoalHistory`). All three NULL means
        // macro goals were turned off from that date. `typeof` is never NULL,
        // so a row with only some of them can't pass the CHECK by making it
        // NULL.
        migrator.registerMigration("v15") { db in
            try db.execute(sql: """
                CREATE TABLE macro_goal_change (
                    effective_date TEXT NOT NULL PRIMARY KEY,
                    protein INTEGER,
                    fat INTEGER,
                    carbs INTEGER,
                    CHECK (
                        (typeof(protein) = 'null' AND typeof(fat) = 'null' AND typeof(carbs) = 'null')
                        OR (typeof(protein) = 'integer' AND typeof(fat) = 'integer' AND typeof(carbs) = 'integer'
                            AND protein BETWEEN 0 AND 100 AND fat BETWEEN 0 AND 100 AND carbs BETWEEN 0 AND 100
                            AND protein + fat + carbs = 100)
                    )
                );
                """)
        }

        // Steps from Apple Health: one row per day, replaced by each sync that
        // covers the day. `everyday_steps` leaves out the ones taken during
        // workouts. The calories are worked out when read (`StepMath`).
        migrator.registerMigration("v16") { db in
            try db.execute(sql: """
                CREATE TABLE day_steps (
                    date TEXT NOT NULL PRIMARY KEY,
                    steps INTEGER NOT NULL CHECK (steps >= 0),
                    everyday_steps INTEGER NOT NULL CHECK (everyday_steps BETWEEN 0 AND steps),
                    kcal_per_step REAL NOT NULL CHECK (kcal_per_step >= 0)
                );
                """)
        }

        // Everyday meals: a list of foods for each meal slot, logged there once
        // a day. A list is a `meal` with `everyday_slot` set, one per slot, and
        // goes when its slot is deleted. `fills_missed_days` also adds it to
        // days Trim wasn't opened. `everyday_day` holds the dates each list has
        // handled, whether or not anything was logged, so an entry the user
        // deleted isn't added again.
        migrator.registerMigration("v17") { db in
            try db.execute(sql: """
                ALTER TABLE meal ADD COLUMN everyday_slot TEXT
                    REFERENCES meal_slot(key) ON DELETE CASCADE
                    CHECK (everyday_slot IS NULL OR recipe_food_id IS NULL);
                ALTER TABLE meal ADD COLUMN fills_missed_days INTEGER NOT NULL DEFAULT 0
                    CHECK (fills_missed_days IN (0, 1));
                CREATE UNIQUE INDEX meal_on_everyday_slot ON meal(everyday_slot);

                CREATE TABLE everyday_day (
                    meal_id INTEGER NOT NULL REFERENCES meal(id) ON DELETE CASCADE,
                    date TEXT NOT NULL,
                    PRIMARY KEY (meal_id, date)
                );
                """)
        }

        return migrator
    }
}

extension LocalDate: DatabaseValueConvertible {
    var databaseValue: DatabaseValue { iso.databaseValue }

    static func fromDatabaseValue(_ dbValue: DatabaseValue) -> LocalDate? {
        String.fromDatabaseValue(dbValue).flatMap(LocalDate.init(iso:))
    }
}
