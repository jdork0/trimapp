# Weight tab for Trim

*   **Author:** Jason Kelly
*   **Status:** Approved by the author on 2026-12-21, after two rounds of review.
    Implemented on 2026-12-21, in build 5 of Trim 1.0.
*   **Date:** 2026-12-20
*   **Source:** weight-tracking-brief.md (not in the public repository). "Answer n" below
    means row n of its answers table, and "finding n" its review finding n.

--------------------------------------------------------------------------------

## Overview

Trim gets an optional Weight tab, off by default. It records weight in kg and, if
wanted, body fat %. Readings are typed in, copied from Apple Health, or both. The tab
shows a line graph with one point per day, a list of every reading, and the change since
a starting date that the user can move at any time.

Trim reads weight and body fat from Apple Health and never writes to it. Everything is
kept on the phone, in the same database as the food diary, so exports, imports and
factory reset cover it.

The first version had no weight goals or calorie suggestions. Both were added on
2026-12-21: see "Goal weight and suggested calories".

## Terms

*   **Reading**: one measurement, a weight or a body fat %. Each is one database row.
*   **Weigh-in**: the readings taken together: a weight, a body fat % or both, from the
    same source, less than 1 second apart. The list shows one line per weigh-in. The
    app's own texts call a weigh-in a "reading" ("Add reading", "Deleted readings"), as
    people do.
*   **Typed** readings are entered in Trim. **Health** readings are copied from Apple
    Health.
*   **Bookmark**: the position Apple Health returns with each answer, so that the next
    sync can continue from there. Apple calls it an anchor, and the code and settings
    keys use that name (`weight_anchor`). Trim stores it with the phone's ID, which iOS
    gives each app maker (`identifierForVendor`) and which changes if all of the maker's
    apps are deleted from the phone. A bookmark from another phone is ignored.
*   **Deleted reading**: a Health reading the user deleted in Trim. Its row in
    `weight_deleted` has no value and keeps the sync from adding the reading again.
*   **Test export**: `TrimTests/Fixtures/exports/vN.sqlite`, a database at version N
    kept in the repository, which tests import to check that later versions still open
    it. The README calls it the export fixture. It isn't the export made on the author's
    phone before an install.
*   **Frozen**: a migration is frozen once its test export is saved. It is then never
    edited; a later change is a new migration. GRDB doesn't rerun an edited migration,
    so a phone that already ran the old text would keep different tables from everyone
    else's.

## The Problem

Managing weight and counting calories go together, but the author has to look at them in
two apps: calories in Trim, weight in Apple Health. Two groups need this to work
differently:

*   **The author** has a Withings scale that already sends readings to Apple Health, and
    has years of history there. Typing those again isn't acceptable.
*   **Friends on TestFlight** may have no scale that syncs. For them, typing a weight
    has to be enough, with no Health access at all.

With years of history, a graph of everything says little about the current effort. The
user needs to say "measure from here" and change that date when a new phase begins.

**The case against building it.** Apple Health already stores weight and draws a graph
of it for free. This version adds a tab in Trim, not a view of weight against calories,
so the gain is convenience: one app instead of two, a movable starting date, and typed
entry beside the diary. The price is a second Health sync, a database change that can't
be taken back once friends have it, and more health data to describe in the privacy
policy. The author accepted the overlap with Apple Health on 2026-12-20.

## Goals

Each goal has a check that decides whether it is met. Dates and weights in the checks
are examples.

*   **WG1. Optional tab.** A Weight switch in Settings, off by default, shows or hides a
    Weight tab. Turning it off also pauses the weight sync. It deletes nothing.

    *Check:* after the update, a user who changes nothing sees the same four tabs as
    before. Turning Weight on, adding a reading, turning it off and on again shows the
    reading.
*   **WG2. Typed entry without Apple Health.** A typed weigh-in has a weight in kg, a
    time that defaults to now, and an optional body fat %. Weight must be 20 to 350 kg
    and body fat 1 to 75%. Other values, and future times, are refused with a message.
    Typed weigh-ins can be edited and deleted.

    *Check:* on a phone that has never been asked for Health access, 82.4 kg can be
    added, edited to 82.1 and deleted. 805 is refused. Body fat without a weight is
    refused.
*   **WG3. The whole Health history.** Weight has its own Apple Health switch, which
    asks once for weight and body fat together. Trim then copies every weight and body
    fat reading Health has, and adds new ones whenever Trim opens. A reading outside the
    limits in WG2 is skipped and doesn't stop the others. So is one dated more than 1
    hour in the future.

    *Check:* several years of readings arrive after one request. A batch with a 0 kg
    reading in it adds all the others. A second sync adds nothing.
*   **WG4. Independent of workouts.** Neither weight sync nor workout sync can stop the
    other: either can be on, off, refused or failing while the other works. They share
    one database, so one's write waits while the other's runs.

    *Check:* a user who already syncs workouts gets the update and the next workout
    still arrives, with no new access request. Weight syncs with exercise tracking off.
*   **WG5. Health readings can be deleted and restored, not edited.** Deleting one in
    Trim keeps it from coming back at the next sync. A "Deleted readings" screen, opened
    from the Weight tab, reads it from Health again to restore it. While Health sync is on, a
    reading deleted in Apple Health also leaves Trim.

    *Check:* deleting a synced reading and reopening Trim doesn't bring it back;
    restoring it does. If it has since been deleted in Health, and Trim has synced, it
    is no longer offered.
*   **WG6. A list of every weigh-in.** A weight and a body fat reading with the same
    source and times less than 1 second apart show as one line. Each line shows where it
    came from.

    *Check:* a weigh-in from the scale shows once, with both values. Two weigh-ins on
    one day show as two lines.
*   **WG7. A graph with one point per day.** The day's latest reading is its point,
    worked out separately for weight and body fat. Weight has one chart. Body fat has a
    second one below it, if it is switched on. The ranges are 1 week, 2 weeks, 1 month,
    3 months, since the starting date, and all time. They end today, months are calendar
    months, the line crosses gaps, and Trim remembers the last range chosen. Each chart
    shows the change over its range, from the first point in it to the last.

    *Check:* readings of 82.9 kg at 07:00 and 82.1 kg at 20:00 give one point at 82.1.
    If only the 07:00 weigh-in had body fat, that value is still the day's body fat
    point.
*   **WG8. Change since a starting date.** The user can set one starting date on the
    Weight tab and move it at any time. The change runs from the daily point closest to
    that date, counted in days, to the latest point of all, whichever range is shown. If
    two are equally close, the earlier one is used. It is shown beside the latest value,
    and the "since start" graph names the point it measured from. Without a starting
    date there is no such change and no "since start" range.

    *Check:* the starting date is Mar 10, the points are Mar 9 (82.4 kg), Mar 14 and Apr
    20 (80.0 kg). The tab shows "-2.4" beside 80.0 kg, and the "since start" graph
    begins at Mar 9 and shows "-2.4 kg since Mar 9 (82.4 kg)". With points on
    Mar 8 and Mar 12 instead of Mar 9 and Mar 14, it measures from Mar 8.
*   **WG9. Body fat can be hidden.** Body fat has its own switch. Off hides its values,
    its chart and its form field. Readings from Health are still copied.

    *Check:* switching it off, syncing a new weigh-in and switching it on again shows
    that weigh-in's body fat.
*   **WG10. Backups protect typed readings.** Exports, imports, undo and factory reset
    cover all weight data. In the import review, typed weigh-ins count in "Last entry
    added" and, one each, in "Entries"; Health readings count in neither, because Trim
    can read them again.

    *Check:* the last food entry is Dec 1 and typed weights run to Dec 20. Importing a
    backup made on Dec 2 warns that it is older.
*   **WG11. The texts match what Trim does.** The first build that can ask for weight
    also carries the changed Health permission text, privacy policy, reset and import
    messages, README description, and the changed Non-Goals in the [calorie tracker
    design](calorie-tracker.md).

    *Check:* no text in the app or the README still says that workouts are the only
    thing Trim reads from Apple Health.

## Non-Goals

*   Changing the daily goal automatically, a target date, and a history of goal weights.
    (Weight goals and calorie suggestions were non-goals until 2026-12-21: see "Goal
    weight and suggested calories".)
*   Views of weight against calories, and weight on the Day or Week screens.
*   Trend lines, smoothing or averages.
*   Pounds. kg is the only unit.
*   Showing BMI (it is only a limit on losing weight), other body measurements, and
    reminders to weigh in.
*   Writing to Apple Health, and editing Health readings in Trim.
*   A record of past starting dates. A replaced date can't be recovered.
*   Background sync. Like workouts, weight syncs when Trim opens.
*   A sync status in Settings (answer 14). **Accepted risk:** a sync that fails looks
    the same as having no data or no access.
*   Restructuring the workout sync (answer 17).
*   Finding every deletion made in Apple Health. **Accepted limit:** a reading deleted
    in Health before a move to a new phone, while weight's Health switch was off, or
    before an older backup was imported may stay in Trim until the user deletes it in
    Trim.
*   Telling apart two Health records from the same app, of the same kind, less than 1
    second apart. **Accepted limit:** they become one row, as workouts do. Deleting one
    of them in Apple Health can remove the row while the other stays in Health.

## Open Questions

### To check on the iPhone before TestFlight

No build goes to TestFlight until these have results. They are tested in the real app
after version 13 is frozen, following an export (see "Freezing version 13"). No result
is expected to change a table. The design assumes the result named in each.

*   **OQ1. Do Withings weight and body fat readings of one weigh-in carry the same
    time?** The author checked on 2026-12-20 that they do. How exactly the stored times
    match is still to be seen in Trim. The design assumes they are less than 1 second
    apart, so that they join into one line.
*   **OQ2. Does a sync with no bookmark report old deletions?** The design assumes no,
    which is why the Non-Goal about deletions exists. Turning weight's Health switch off
    erases both bookmarks, as it does for workouts, so the answer decides what a user
    who turns it off and on again misses. The test uses a weight, not a workout: the
    workout query has a start date and the weight query has none.
*   **OQ3. If body fat is allowed later than weight, does its full history arrive?** The
    design assumes yes, as long as each type has its own bookmark. Testing this needs a
    build that reads weight. If it doesn't arrive, turning weight's Health switch off
    and on reads the whole history again.

### Settled while drafting, on 2026-12-20

*   **OQ4. Deleting a weigh-in while body fat is hidden** deletes both values, and Trim
    doesn't mention the hidden one. **Accepted risk:** the user finds out only after
    switching body fat on again. A typed value is then gone for good.
*   **OQ5. Readings skipped for being outside the limits** or too far in the future
    aren't stored. If a later version widens the limits, it clears the bookmarks once
    and reads the history again; readings Trim already has are recognised.
*   **OQ6. The same weigh-in typed and synced** stays in the list twice, and the later
    one is the day's point. **Accepted risk:** a morning weight typed in the evening,
    with the time left at "now", replaces the scale's reading on the graph.

## Critical User Journeys (CUJs)

### CUJ 1: Turn on weight with a syncing scale

*   **Given**: Apple Health holds several years of Withings readings. Weight is off in
    Trim, and workouts already sync.
*   **When**: the user turns on Weight, then its Apple Health switch, and allows both
    types.
*   **Then**: the Weight tab appears. While it is empty, it says that readings from
    Apple Health appear after the first import. The list and the weight chart then show
    the whole history. Body fat is copied too, but stays hidden until the user turns on
    **Show body fat**, which is off by default; the Health footer says so. Workout sync
    continues without a new request.

### CUJ 2: Track weight by typing only

*   **Given**: a friend with no syncing scale, who leaves Apple Health off.
*   **When**: the friend turns on Weight, opens the tab and adds 82.4 kg.
*   **Then**: the form already has the current time. The reading appears in the list and
    as a visible single point on the graph. Trim never asks for Health access.

### CUJ 3: Begin a new phase

*   **Given**: two years of readings and a starting date from last spring.
*   **When**: the user moves the starting date to Mar 10, a day with no reading.
*   **Then**: the change is measured from the closest daily point and names its date and
    value. The "since start" graph begins at the starting date, or at that point's day
    if it is earlier. No reading is deleted, and the old starting date is gone.

### CUJ 4: Correct a bad scale reading

*   **Given**: someone else stood on the scale, and Health sent 64.0 kg to Trim.
*   **When**: the user taps the reading, sees that Health readings can't be edited, and
    deletes it.
*   **Then**: the graph and the change are worked out again without it. The next sync
    doesn't add it back. It is listed under "Deleted readings" with its date, time and
    source, and can be restored while Health still has it.

### CUJ 5: Body fat refused at first

*   **Given**: the user allowed weight but refused body fat. Trim can't tell the
    difference between refused and empty.
*   **When**: the user allows body fat in iOS Settings a month later and opens Trim.
*   **Then**: the whole body fat history arrives, including the month in between
    (assumes OQ3).

### CUJ 6: Import an older backup by mistake

*   **Given**: typed weights up to Dec 20, the last food entry on Dec 1, and a backup
    from Dec 2.
*   **When**: the user picks that backup.
*   **Then**: the review warns that it is older, because the typed weights count. If the
    user imports it anyway, undo brings back the replaced data.

### CUJ 7: Move to a new phone

*   **Given**: a backup with typed readings, Health readings and deleted readings.
*   **When**: the user imports it on a new phone and allows Health access there.
*   **Then**: the whole history is read again. Each reading that Trim already has is
    recognised, even if Health gave it a new ID or its app a new name. Nothing appears
    twice, and readings deleted in Trim stay deleted. A reading deleted in Health before
    the move can stay (Non-Goals). Whether Health keeps its IDs on a new phone is
    untested, so the matching by time and source is covered by unit tests only.

## Technical Plan (Architecture)

Paths are relative to the repository root. "Unverified" marks a claim about iOS that
neither the code nor Apple's SDK headers confirm.

### The workout sync today

This design often compares itself with the workout sync, which "Workouts from Apple
Health" in the [calorie tracker design](calorie-tracker.md) describes. In short:

*   It reads workouts that start on or after the day it was turned on, using one
    bookmark. Turning it off erases the bookmark.
*   It applies deletions, then additions. A workout deleted in Trim is kept in
    `health_deleted`, and never comes back by itself.
*   It stops at once if iOS says that Trim still has to ask for access. That happens on
    a new phone after an import, and Settings then shows **Allow access to Apple
    Health**.

The last rule is why weight can't join the workout request. iOS answers for all the
types in a request together, so adding weight to it would make every current user's
access count as not yet asked. Their workouts would stop until they tapped **Allow
access to Apple Health**.

### Choices this plan rests on

*   **Weight gets its own sync.** It has its own source, switch, access check, bookmarks
    and deleted-items table. It follows the workout sync's rules except where this
    design says otherwise: no start date, matching by time and source, and additions
    before deletions. The two share only one helper, the code that ties a bookmark to a
    phone (answer 17).
*   **One row per measurement.** A weigh-in with body fat is two rows. They are joined
    into one line only when shown (answer 1).
*   **One calculation for every number on screen.** The headline, the graph, the change
    and the mark for the graph's point come from `WeightSummary`, a plain Swift type
    with no database or screen code, as `WeekSummary` is for the Week tab. The list's
    lines come from `WeighIn.group`. Both round with one function, so their figures
    agree.
*   **Version 13 only adds.** Two new tables and their indexes. No existing table,
    column or row changes. Switches and the starting date are rows in the existing
    `setting` table, which needs no migration for new keys since version 6.

### Components and data flow

```text
 Apple Health                                        Typed entry
      |                                                   |
      v                                                   v
 HealthKitWeightSource                             WeightFormSheet
  body mass    body fat                                   |
      |            |    one query and one bookmark each   |
      v            v                                      |
 WeightSync (actor): checks switches and access           |
      |                                                   |
      v                                                   v
 AppDatabase: applyWeightChanges, addWeighIn, updateWeighIn,
              deleteWeighIn, restoreReadings
      |
      v
 personal.sqlite: weight_reading, weight_deleted, setting
      |
      v
 WeightRequest --> WeighIn.group --> list
      |
      +----------> WeightSummary --> charts, change over the range and since start

 TrimApp, on opening or after an import:
      +--> HealthSync.sync()   (workouts, as today)
      +--> WeightSync.sync()   (separate task; neither waits for the other)
```

### Database version 13

**`weight_reading`**: one measurement.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | INTEGER PRIMARY KEY AUTOINCREMENT | `AUTOINCREMENT` means a deleted row's ID is never given to another row, so an open form can't edit the wrong reading (finding 23) |
| `kind` | TEXT NOT NULL | `weight` or `body_fat`, checked by the database |
| `value` | REAL NOT NULL | kg, or percent from 0 to 100. Stored unrounded. The database checks only that it is above 0 |
| `date` | TEXT NOT NULL | The day it belongs to, `YYYY-MM-DD` |
| `taken_at` | REAL NOT NULL | When it was measured, Unix seconds |
| `utc_offset` | INTEGER NOT NULL | Seconds east of UTC in the time zone its day was worked out in, at `taken_at`. Its time is shown in this offset, so the time shown always falls on its day |
| `created_at` | REAL NOT NULL | When it was added to Trim, Unix seconds |
| `health_uuid` | TEXT | Apple Health's ID. NULL for a typed reading |
| `source_id` | TEXT | Bundle ID of the app that recorded it. NULL for a typed reading |
| `source_name` | TEXT | That app's name. NULL for a typed reading |

Indexes: a unique one on `health_uuid` where it isn't NULL, and one on `(kind,
taken_at)`.

**`weight_deleted`**: a Health reading deleted in Trim. It has no value, because the
user asked to delete it (answer 2).

| Column | Type |
| --- | --- |
| `health_uuid` | TEXT NOT NULL PRIMARY KEY |
| `kind` | TEXT NOT NULL, the same check |
| `date` | TEXT NOT NULL |
| `source_id` | TEXT NOT NULL |
| `source_name` | TEXT NOT NULL |
| `taken_at` | REAL NOT NULL |
| `utc_offset` | INTEGER NOT NULL |
| `gone_from_health` | INTEGER NOT NULL DEFAULT 0, `0` or `1`. `1` once Apple Health reports it deleted too (see "Deleted in both places") |

No index on the time: the table holds only what one person deleted, as `drink_entry` in
version 9 has none for its slot. One can be added later without changing the table.

The limits from WG2 are in Swift, not in the database. A limit inside a frozen migration
could only be widened by rebuilding the table.

**New settings**

| Key | Value | Missing means |
| --- | --- | --- |
| `weight_enabled` | `1` or `0` | Off |
| `body_fat_enabled` | `1` or `0` | Off |
| `weight_health` | `1` or `0` | Off |
| `weight_anchor` | Phone ID, colon, bookmark for weight | Read everything |
| `body_fat_anchor` | The same for body fat | Read everything |
| `weight_start` | `YYYY-MM-DD` | No starting date |

Added on 2026-12-21 for the goal weight, with no migration. A value that can't be read
counts as missing:

| Key | Value | Missing means |
| --- | --- | --- |
| `goal_weight` | Kg, 20 to 350 | No goal weight |
| `weight_pace` | `0.25`, `0.5` or `0.75`, in kg a week, or `0` to maintain (added 2026-12-26; older builds read it as `0.5`) | `0.5` |
| `sex` | `male` or `female` | Not set, so no suggestion |
| `birth_year` | Whole year, from 1900 | Not set, so no suggestion |
| `height_cm` | Cm, 100 to 250 | Not set, so no suggestion |
| `activity_level` | `sedentary`, `light`, `moderate`, `very_active` or `extra_active` | Not set, so no suggestion |
| `suggest_with_body_fat` | `1` for Cunningham, `0` for Mifflin-St Jeor | Mifflin-St Jeor |

The chart range isn't here. Like **Recent**'s filter in `AddFoodSheet`, it is a view
preference, kept in `@AppStorage` under `weightRange`. Choosing one then writes nothing
to the database, exports don't hold it, and a factory reset clears it.

### Reading from Apple Health

**When it runs.** On opening Trim, which includes coming back to it from another app,
after an import, undo or reset, after turning on Weight, and after turning on its Health
switch. It stops at once unless Weight and its Health switch are both on, the phone has
Apple Health, and this phone has already been asked for access.

**Steps, separately for weight and then for body fat:**

1.  Read the stored bookmark. Ignore one that came from another phone.
2.  Ask Health for everything added or deleted since then. There is no start date.
3.  If the answer is empty, stop and keep the old bookmark. Trim can't tell "no changes"
    from "no access", and moving on could skip readings (finding 3).
4.  Convert the values: kg, and body fat from Apple's 0 to 1 into 0 to 100. Skip
    readings outside the limits, or dated more than 1 hour from now.
5.  In one database write, apply the additions, then the deletions, then save the new
    bookmark. If the switches or this bookmark changed while Health was answering, write
    nothing.

A failure for one kind doesn't stop the other. The next sync tries again.

**Readings from a fast clock.** The bookmark moves past whatever is skipped, so a
reading refused for being in the future is never offered again. A scale whose clock is a
minute ahead would lose weigh-ins that way. Readings up to 1 hour ahead are therefore
accepted, as an exception to answer 3, which allows no future times (author,
2026-12-20). Anything later is still skipped for good.

**Recognising a reading Trim already has** (answer 4, extended after review). For each
addition:

1.  Look for its Health ID among deleted readings, then live ones.
2.  Otherwise look for the same kind, a time less than 1 second apart, and the same
    source ID **or** the same source name, again deleted readings first. Either one is
    enough, so a reading is still recognised on a new phone if its app was renamed or
    its bundle ID changed. If several rows match, the one nearest in time wins, then the
    lowest ID.
3.  A match among live readings takes Health's ID, value, time, source ID and source
    name. Its day and UTC offset stay.
4.  A match among deleted readings takes the new ID, source ID and source name, and
    stays deleted. If it was marked as deleted in Health, the mark is cleared, so it is
    offered for restoring again.
5.  With no match, it is added.

The lookups by ID and among live readings use an index, so the work grows with the
number of new readings, not with its square (finding 4). Deleted readings are few, so
their times are searched without one.

**Deleted in both places** (answer 2, changed after review). When Health reports that a
reading the user deleted in Trim is gone, its `weight_deleted` row isn't removed. It is
marked `gone_from_health`: no longer offered for restoring, but still keeping the
reading out. An app that corrects a reading deletes it and saves a new copy with the
same time, sometimes in a later sync. The copy matches the marked row, takes the new ID
and stays deleted. The workout sync keeps its rows for the same reason. A marked row
lasts until a factory reset.

**Why additions come before deletions.** The workout sync does it the other way round.
With additions first, a live reading that an app replaces in one batch keeps its row and
takes the new ID, instead of being deleted and added again. A deletion made in Trim
survives either order, because of the mark above.

**A reading that belongs to a deleted weigh-in.** One kind can arrive long after the
other, for example when body fat access is allowed later (CUJ 5), or when one kind's
query failed. If a reading matched nothing in step 2, and `weight_deleted` holds the
other kind with the same source ID less than 1 second apart, marked or not, the late
reading goes straight to `weight_deleted`. Otherwise the body fat of the person in CUJ 4
would appear on the graph a month after their weight was deleted.

**No phone ID.** If iOS gives no ID for this phone, the sync reads from the start,
applies what it gets, and keeps the stored bookmark, as workouts do. Readings Trim
already has are recognised, so nothing is added twice.

**The day.** A Health reading belongs to the day it was taken, in its own time zone if
Health has one, otherwise in the phone's. Trim stores that zone's UTC offset at the time
taken, and shows the reading's time in it (answer 5, extended after review). Neither
ever moves afterwards. A reading with no time zone, first imported while travelling,
takes the time zone of the trip. **Accepted.**

**The first import** is one write per kind. Other saves wait while it runs. No state
says that a sync is running: the empty Weight tab shows one text that is true while
importing, after a failure and without access (see "Weight tab"). The target for writing
10,000 readings is under 2 seconds on the author's iPhone, still to be measured. The
time Health takes to answer comes on top. `WeightSync` is an actor, so the import
doesn't run on the main thread; the screen waits only if the user saves something
meanwhile. If the target is missed, this step is revised.

### Typed readings

*   The time is stored to the whole minute. A second typed weigh-in in the same minute
    is refused with "You already added a reading at this time. Edit that one instead."
    Without this, two of them would join into one line.
*   The day and UTC offset are worked out from the time in the phone's time zone. The
    form shows the time in the stored offset. Changing it works out the day again in
    that offset, which never changes, so correcting a weight while travelling doesn't
    move it.
*   With body fat shown, clearing its field removes that row. With body fat hidden, the
    form leaves the row alone, except that it moves with a changed time.

### Weigh-ins, deleting and restoring

A weigh-in is a weight and a body fat row with the same source ID and times less than 1
second apart. Typed rows, which have no source, join only with each other. It holds at
most one of each; an extra row becomes its own line. With body fat hidden, lines that
have only body fat aren't shown.

*   **Deleting** removes every row in the line, including a hidden body fat value,
    without mentioning it (OQ4). For Health readings, both IDs go to `weight_deleted`. A
    typed weigh-in is gone for good, as typed exercise is today.
*   **A deletion in Health** removes that measurement if it is live, or marks its
    `weight_deleted` row (see "Deleted in both places").
*   **Restoring** reads the weigh-in's IDs from Health again and puts back what it
    finds, on the day and in the UTC offset it had. If Health returns nothing, Trim
    shows the same kind of message as for workouts. IDs that weren't found stay in the
    list.
*   **Deleted readings** is offered only while Weight's Health switch is on, as for
    workouts. It lists only rows not marked as deleted in Health. Each line shows the
    date, time and source.

Every time shown, in the list, the form and Deleted readings, is in the reading's stored
UTC offset.

### The numbers: `WeightSummary`

Input: all readings and the starting date. The range and today only choose which points
the chart shows. Weight and body fat are worked out separately.

1.  **Daily points.** For each day, the latest reading by time taken. If two have the
    same time, the one added later, then the higher ID.
2.  **Start point.** The daily point closest to the starting date in days. The earlier
    one wins a tie.
3.  **Change.** The latest point of all minus the start point, each first rounded to one
    decimal. The latest point is the one on the latest day. After travel, a reading
    taken later on an earlier day doesn't replace it. The headline shows the same point.
    80.04 to 79.96 then shows as 80.0, 80.0 and "0.0". If the start point is also the
    latest, there is no change to show yet.
4.  **Range.** Every range ends today (answer 15). After flying west, the last reading
    can be dated tomorrow. It is then missing from the graph until that day, while the
    latest weight, the change and the list already include it. **Accepted.**
5.  **Change over the range.** The last point in the range minus the first, rounded as in
    rule 3. With fewer than two points there is none. For "Since start" it is the change
    in rule 3, except while the latest point is dated tomorrow.

| Range | First day |
| --- | --- |
| 1 week (1W) | 6 days before today |
| 2 weeks (2W) | 13 days before today |
| 1 month (1M), 3 months (3M) | The same day 1 or 3 months earlier, or that month's last day |
| Since start (Start) | The starting date, or the start point's day if that is earlier |
| All time (All) | The first point, or today when there are no readings |

The first day is never after the last. When a rule above gives a later day, the range is
today alone. That happens with "Since start" after flying west on the day the date was
set, and with "All time" when the only reading is dated tomorrow.

If there is no starting date while "Since start" is the stored choice, 1 month is shown.
The choice itself isn't changed, so "Since start" returns when a date is set again.

### Screens

**Weight tab**, between Foods and Settings. From top to bottom:

1.  The latest weight, and body fat if shown: each kind's point on its latest day, with
    its date below the value, so an old value never looks like today's. To the right of
    the value, smaller and in a neutral colour, is the change since the starting date:
    "-2.4", "+1.5" or "0.0". VoiceOver reads it in full: "-2.4 kg since Mar 9 (82.4
    kg)". Without a starting date, or while the start point is also the latest, there is
    no number.
2.  The starting date: "Starting date: Mar 10", or "Set a starting date" when there is
    none. Tapping it opens a date picker that ends today, with a **Remove starting
    date** button. It says that changing the date deletes nothing.
3.  The range control: 1W, 2W, 1M, 3M, Start, All. Start is missing without a date.
4.  The weight chart, then the body fat chart. Under each title is the change over the
    range, such as "-0.3 kg since Sep 21 (82.8 kg)", in a neutral colour. Body fat reads
    "-1.5 points since Mar 9 (21.3%)". The year is added when it isn't this one. It
    names the first reading in the range, which can be later than the range's first day.
    If the range has no readings, the chart says so.
5.  An **All readings** link with the number of lines in the list, like **Logged foods**
    in the Foods tab.
6.  A **Deleted readings** link, when there are any to restore.

**All readings** is the list, by day and then time, newest first, in sections by the
month of the day. Each line shows its day, and its time in the stored UTC offset. On a
day with several weights, a small filled circle before the value marks the one the graph
uses, spoken as "Used on the graph". Typed lines are edited, and all are deleted, here.
Deleting the last one goes back to the Weight tab.

**When it is empty.** The tab counts as empty when the list has no lines. With body fat
hidden, lines that have only body fat don't count. Items 1 to 5 are then replaced by "No
readings", an **Add reading** button and one of these texts, but **Deleted readings**
stays, so the only reading, deleted by mistake, can still be restored:

*   Health switch on: "Readings from Apple Health appear here after the first import. If
    none appear, check Trim's access in iOS Settings > Privacy & Security > Health. Trim
    tries again each time you open it." This is true while importing, after a failure
    and without access, so it needs no state.
*   Health switch off: "Add a reading to begin."

**Rounding.** Outside the form, every value shown is first rounded to one decimal by one
function, with halves away from zero, then formatted. The headline, the list, the
graph's labels, the change and the alert therefore never show the same reading two ways.

**The charts** are new, not an extension of the Week chart, whose scale starts at 0. The
scale fits the data and covers at least 2 kg or 2 points, so that a change of 0.2 kg
isn't drawn as a steep drop. Single readings show as dots. Above 62 points, only the
line is drawn. Tapping or dragging picks the nearest day and shows its value below.
In the line-art theme (added 2026-12-21) the line is a smooth curve, with one open ring
on the last reading, and one on the picked day, instead of the dots.

Swift Charts may be slow with thousands of points (unverified). "All time" is tested
with 5,000 daily points. If the author sees it stutter when scrolling, the chart is
revised to draw fewer points, always keeping the first, the last and the start point.

**Tapping a line.** A typed weigh-in opens the form. A Health one, marked with the heart
icon used for workouts, says that it can't be edited in Trim and offers Delete.

**Settings** gets a Weight page, under Tracking: **Track weight**, then, while that is
on, **Show body fat** and **Add weight from Apple Health**. The last one is missing on a
phone without Apple Health. On a new phone, **Allow access to Apple Health** appears as
it does for workouts. The footer never says "Connected".

**The tab bar.** `RootView` gives database access to the screens inside it, so it can't
read a setting itself. Its tabs move into a child view that can.

### Goal weight and suggested calories

Added 2026-12-21, on the **Goal weight** page under Settings > Goals. The rules are in
`CalorieSuggestion`:

*   **Resting energy** is Mifflin-St Jeor, from the latest weight, height, age and sex.
    If the **Formula** list is set to Cunningham (Katch-McArdle), it is that, from lean mass.
    That needs **Show body fat** on and a reading within 30 days of the weight. While Show
    body fat is off, Cunningham is dimmed and Mifflin-St Jeor shows as selected, but a
    stored Cunningham choice is kept. The list replaced a **Use body fat** switch on
    2026-12-22, and is stored in the same `suggest_with_body_fat`.
*   **Maintenance** is resting energy times an activity factor from 1.2 to 1.9. While
    exercise adds to the budget, the page says to leave out workouts tracked in Trim,
    so that they don't count twice. Each level gives examples of jobs
    as well as exercise.
*   **The suggestion** takes away or adds 275, 550 or 825 kcal a day for 0.25, 0.5 or
    0.75 kg a week, at 7,700 kcal per kg. Gaining stops at 0.5 kg a week. Within 1 kg of
    the goal it is maintenance, so daily swings don't flip it.
*   **Maintain weight**, a choice in the Pace list since 2026-12-26, suggests maintenance
    at any weight. It ignores the goal weight, which stays stored, and works without one.
*   **The lowest** when losing is 1,500 kcal for men and 1,200 for women. There is no
    suggestion under 19, for losing towards a BMI below 18.5, or when maintenance is
    already at the lowest.

The daily goal changes only with **Use as daily goal**. Notes under it appear only when
the number is limited or less reliable. Since 2026-12-26 the medical advice is in About, and
there is no note for people over 78. About also links to the sources of both formulas and
the lowest suggestions (`CalorieSuggestion.sources`). Every value is a row in
`setting`, so there is no migration. The Health Canada (2023 EER) equations were
considered and run 400 to 550 kcal higher for a sedentary person, so the author chose
the usual method.

### Backups

Exports, undo and factory reset copy or replace the whole database, so they need no
change. The import review's summary does: typed weigh-ins count in "Last entry added"
and "Entries", one per weigh-in. Health readings count in neither.

After an import, the bookmark may be older than the phone's history or from another
phone. Health then sends some readings again, and Trim recognises them. Deletions made
in Health in between can be missed: always with a bookmark from another phone (OQ2), and
with an old one if Apple has removed its old deletion records (unverified). A leftover
stays until the user deletes it in Trim (Non-Goals).

### Freezing version 13

Version 13 is frozen before any build with it goes on a phone, as the brief and the
[README](../../README.md) require (author's decision after review, 2026-12-20; W31). The
iPhone tests then run in the real app, after an export and before the upload. None is
expected to change a table: each result leads to a change in Swift or in the text. The
steps are in "Work order".

#### If a test shows that a table is wrong

Version 14 corrects it before the upload, so no friend ever has either version. Version
13 only adds the two weight tables, so version 14 can drop and recreate them and clear
the two bookmarks. The next sync then reads Health again. Typed readings added during
the test are lost, so the author types as few as possible. Version 14 needs its own test
export.

### Rules added while drafting

The brief doesn't contain these. Each follows from an answer or from the code. The
author approved them with this plan on 2026-12-20.

| Rule | Reason |
| --- | --- |
| Additions before deletions | A reading an app replaces in one batch keeps its row |
| A late reading follows its deleted weigh-in | Answer 1 says deleting acts on both |
| One typed weigh-in per minute | Two would join into one line |
| Health readings up to 1 hour ahead are accepted, an exception to answer 3 | A scale with a fast clock would lose weigh-ins |
| Limits in Swift, not in the database | Widening them later needs no table rebuild |
| Body fat hidden until **Show body fat** is turned on | It is optional (WG2), and answer 12 gives it a switch without saying which way it starts |

### Decisions after review

The author made these on 2026-12-20, after the design
review (not in the public repository). Each replaces an earlier answer
or the order of work, and is reflected throughout this document.

| Decision | Replaces | Alternative |
| --- | --- | --- |
| Version 13 is frozen before any build with it goes on a phone | Testing on the phone first | W31 |
| A reading is recognised by the same source ID **or** the same source name. A weigh-in joins rows with the same source ID less than 1 second apart. `weight_deleted` stores the source ID | Answer 4, and exact times in WG6 | W32 |
| Turning off weight's Health switch clears both bookmarks. Turning off the Weight tab keeps them | Answer 11 | W19 |
| A deleted reading's row stays, marked, after Health deletes it too | Answer 2, "Trim forgets it too" | W33 |
| Each reading stores the UTC offset its day was worked out in, and its time is shown in it | Answer 5 | W34 |
| Two Health records from one app, of one kind, less than 1 second apart become one row | Nothing; now an accepted limit | W35 |

The author made these on 2026-12-21, after trying the finished screens:

| Decision | Replaces | Reason |
| --- | --- | --- |
| The Weight tab sits between Foods and Settings | Between Week and Foods | Next to Week, it drew too much attention to weight |
| Each chart shows the change over its range | Only the change since the starting date | To see the gain or loss for the range chosen |
| The box at the top shows the change as a small signed number beside each value | A line of text for each change | A smaller box; the graphs give the details |
| The list of readings has its own screen, All readings | The list below the graphs on the Weight tab | A shorter tab, and the same pattern as Logged foods |

## Alternatives Considered

The brief (not in the public repository) is the decision record: its answers table, its
list "Rejected by the author" and its list "Advised against by reviewers, not decided by
the author". Each reason below names the answer, finding or open question behind it.
Unless a reason begins with one of these labels, the author decided it there:

*   **Reviewers**: the brief lists it as advised against by reviewers. The author
    approved a plan without it on 2026-12-20.
*   **Plan**: the brief doesn't discuss it. The author approved a plan without it on
    2026-12-20.
*   **After review**: the author decided it after the design review (see "Decisions
    after review").

### Product scope

#### W1. Leave weight to Apple Health

*   **Pros**: Nothing to build or maintain. Health already stores weight and graphs it.
*   **Cons**: Two apps for one habit. Health has no starting date that can be moved.
*   **Reason for Rejection**: Seeing calories and weight in one app is the purpose of
    the feature. The overlap is accepted.

#### W2. Weight first, body fat in a later version

*   **Pros**: Removes a chart, a switch and the whole question of pairing two readings.
*   **Cons**: Access has to be requested a second time later, and the sync changed
    again.
*   **Reason for Rejection**: One access request covers both, and one row per
    measurement keeps body fat from complicating storage (answers 1 and 12).

#### W3. Typed entry first, Health sync in a later release

*   **Pros**: A smaller first release. Friends without a scale lose nothing.
*   **Cons**: The same total work. The author's own readings would arrive only with the
    second release.
*   **Reason for Rejection**: One release (answer 18).

#### W4. A weight row on the Day screen, or a section on the Week tab

*   **Pros**: Puts weight and calories on one screen, which is closer to the stated
    purpose. Keeps the tab bar at four.
*   **Cons**: Both screens are already long. The graph, list and starting date need a
    place of their own.
*   **Reason for Rejection**: Weight is only on its own tab (answer 16). Calories and
    weight therefore share an app, not a screen, as "The case against building it" says.

#### W5. Fewer ranges

*   **Pros**: 1 week and 2 weeks hold few points for someone who weighs in once a day.
    Fewer choices fit the screen more easily.
*   **Cons**: Short ranges are the ones that show the last few days clearly.
*   **Reason for Rejection**: The six ranges are the author's own list (finding 18).

#### W6. One chart with a switch between weight and body fat

*   **Pros**: Less scrolling.
*   **Cons**: The two can't be compared without switching back and forth.
*   **Reason for Rejection**: Two charts show both at once (answer 15).

#### W7. Keep a history of starting dates

*   **Pros**: Past phases could be looked up and compared.
*   **Cons**: Needs its own table and screen, for something nothing in this version
    uses.
*   **Reason for Rejection**: One replaceable date. A replaced date can't be recovered.

### Storage

#### W8. One row per weigh-in, holding both values

*   **Pros**: Matches how a weigh-in looks in the list. Typed entries write one row.
*   **Cons**: Health sends two items with two IDs. Body fat that arrives late, one value
    deleted in Health, and body fat with no weight would each need a special rule.
*   **Reason for Rejection**: One row per measurement needs none of those rules in
    storage (answer 1).

#### W9. Keep a deleted reading's row and mark it deleted

*   **Pros**: Restoring works without Health, can't fail, and needs no second table.
*   **Cons**: Every query has to leave marked rows out. The value stays in the database
    and in exports.
*   **Reason for Rejection**: It keeps a value the user asked to delete (answer 2).

#### W10. Put deleted readings in the existing `health_deleted` table

*   **Pros**: No new table.
*   **Cons**: That table requires workout columns and has no type. The Day screen would
    offer weights under "Restore deleted workouts".
*   **Reason for Rejection**: Reviewers: it would break the Day screen (finding 6).

#### W11. Delete Health readings only in Apple Health

*   **Pros**: The least code: no deleted-items table, no restore screen.
*   **Cons**: The user has to leave Trim to remove a bad reading, and find it in Health
    first.
*   **Reason for Rejection**: Deleting and restoring in Trim is a goal (answers 2 and
    10).

#### W12. Read Health live and store only typed readings

*   **Pros**: No copy of Health's history, no matching on a new phone, no bookmark.
*   **Cons**: The graph needs two sources. The history vanishes if access is removed.
    Deleting in Trim still needs storage.
*   **Reason for Rejection**: Reviewers: the workout design turned this down for the
    first two reasons.

#### W13. A general table for body measurements, or goal columns now

*   **Pros**: Later features might need no migration.
*   **Cons**: It guesses at features that aren't designed. The calorie goal began as a
    setting and moved to its own table only when that was needed.
*   **Reason for Rejection**: Reviewers: later versions add what they need (Non-Goals).

#### W14. Limits enforced by the database

*   **Pros**: No code path could store a weight of 805 kg.
*   **Cons**: The limits would be frozen with version 13, and widening them would mean
    rebuilding the table. One bad reading that slipped through would undo a whole sync.
*   **Reason for Rejection**: Plan: the limits are in Swift, and the database checks
    only that a value is above 0.

### Syncing

#### W15. Extend the workout sync to weight

*   **Pros**: One sync, one switch, the least new code.
*   **Cons**: Adding a type to its access request stops workouts for current users until
    they allow it. Weight would stop whenever exercise tracking is off.
*   **Reason for Rejection**: Reviewers: it breaks WG4 (finding 2).

#### W16. One common sync used by both

*   **Pros**: The rules are written once. A later fix reaches both.
*   **Cons**: It rewrites workout code finished on 2026-12-19. The two differ in start
    date, matching and order of additions and deletions.
*   **Reason for Rejection**: The workout sync isn't restructured (answer 17). The cost
    is that a fault common to both has to be fixed twice.

#### W17. One bookmark for weight and body fat

*   **Pros**: One setting and one query result to save.
*   **Cons**: If body fat is refused, weight results move the bookmark past it. Body fat
    allowed later could miss its history for good.
*   **Reason for Rejection**: Plan: each kind has its own (finding 3).

#### W18. Import only from the day sync is turned on, as workouts do

*   **Pros**: A small, fast first import.
*   **Cons**: The author's years of history stay out of Trim.
*   **Reason for Rejection**: The whole history is imported.

#### W19. Keep the bookmarks when sync is turned off

*   **Pros**: Readings deleted in Health while sync was off leave Trim when it is turned
    on again (answer 11).
*   **Cons**: If Trim's copy of the history is ever incomplete, nothing in the app reads
    it again except a factory reset, which also deletes the diary.
*   **Reason for Rejection**: After review, replacing answer 11: turning the Health
    switch off and on reads everything again, as for workouts. Known readings are
    recognised, so nothing appears twice.

#### W20. Remove readings that Health no longer returns

*   **Pros**: Would catch every deletion, even after a move to a new phone.
*   **Cons**: Without access, Health looks empty, so losing access would delete
    everything.
*   **Reason for Rejection**: Reviewers: the risk of deleting the whole history
    outweighs a few leftovers (finding 5).

#### W21. Apply deletions before additions, as workouts do

*   **Pros**: The same order in both syncs.
*   **Cons**: When an app replaces a live reading in one batch, Trim deletes its row and
    adds a new one instead of updating it.
*   **Reason for Rejection**: Plan: with additions first, that reading keeps its row. A
    deletion made in Trim survives either order (W33).

#### W22. A sync status in Settings

*   **Pros**: A friend whose weight doesn't appear could see whether the sync failed,
    and tell the author.
*   **Cons**: More text and state to maintain.
*   **Reason for Rejection**: Left out to keep this version small (answer 14). A failed
    sync stays invisible.

#### W23. Edit Health readings in Trim

*   **Pros**: A bad reading could be corrected in one step.
*   **Cons**: Trim and Health would disagree, and every sync would need a rule for which
    one wins.
*   **Reason for Rejection**: Delete the reading and type the right one.

### Rules for the numbers

#### W24. Count "closest" in hours

*   **Pros**: More exact when two readings are near the starting date.
*   **Cons**: A date has no hour to count from. The start value could be a reading that
    isn't a point on the graph.
*   **Reason for Rejection**: Closest is counted in days, between daily points (answer
    6).

#### W25. Health readings win over typed ones on the same day

*   **Pros**: A morning weight typed in the evening would not replace the scale's
    reading.
*   **Cons**: A real evening weigh-in that was typed would be ignored, and "the latest
    reading wins" would have an exception.
*   **Reason for Rejection**: The later one is the day's point (OQ6).

#### W26. Hide a typed reading that closely matches a Health one

*   **Pros**: The same weigh-in would show once.
*   **Cons**: Needs a limit for how close is close. It could hide a real second
    weigh-in, or miss a duplicate typed hours later.
*   **Reason for Rejection**: Both are kept (OQ6).

#### W27. Delete only the weight while body fat is hidden

*   **Pros**: Never deletes a value the user can't see.
*   **Cons**: Leaves body fat with no weight, which appears when body fat is shown
    again.
*   **Reason for Rejection**: Deleting acts on both (OQ4).

#### W28. Mention hidden body fat when deleting

*   **Pros**: The user knows before a typed value is gone for good.
*   **Cons**: Another step in an action that has none today, about something the user
    chose to hide.
*   **Reason for Rejection**: Trim doesn't mention it (OQ4).

### Screens and testing

#### W29. Extend the Week chart

*   **Pros**: One chart to maintain.
*   **Cons**: It has seven named weekdays and a scale that starts at 0, which would
    flatten a change of 1 or 2 kg.
*   **Reason for Rejection**: Reviewers: a separate chart (finding 17).

#### W30. Run the iPhone tests in a separate test app

*   **Pros**: The author's data is never at risk, and version 13 can change freely.
*   **Cons**: Needs a second app ID in the developer account. It can't show whether
    workout sync keeps working after the update.
*   **Reason for Rejection**: No second app ID. Version 13 is frozen first, so the real
    app is tested with its final tables (W31).

#### W31. Test on the phone before freezing version 13

*   **Pros**: A result on the iPhone could still change the tables without a version 14.
*   **Cons**: An exception to the README's rule, and a risk to the data on the author's
    phone. A changed table meant deleting Trim and importing the export made before,
    losing the food logged since. No result in the planned tests changes a table.
*   **Reason for Rejection**: After review: version 13 is frozen first. A wrong table
    before TestFlight becomes version 14.

### Decided after review

#### W32. Recognise a reading by source name only

*   **Pros**: One rule, and no source ID in `weight_deleted`.
*   **Cons**: On a new phone Health gives readings new IDs. If the app was also renamed,
    nothing matches: the whole history is added again and deleted readings come back
    (unverified for Withings, whose app was renamed).
*   **Reason for Rejection**: After review, extending answer 4: the same source ID or
    the same source name is enough.

#### W33. Forget a deleted reading once Health deletes it too

*   **Pros**: Nothing is kept about a reading deleted in both places (answer 2).
*   **Cons**: An app that deletes a reading and saves it again, with a sync in between,
    brings back a reading the user deleted. Workouts keep their rows for this reason.
*   **Reason for Rejection**: After review: the row stays, marked `gone_from_health`,
    until a factory reset. The privacy policy says so.

#### W34. Show times in the phone's current time zone

*   **Pros**: No column. Workouts do this today.
*   **Cons**: A weigh-in typed abroad shows, back home, a time that never happened on
    its day, and changing its time in the form can move its day.
*   **Reason for Rejection**: After review: each reading stores its UTC offset, and its
    time is shown in it.

#### W35. Take a new ID for a time match only in certain cases

*   **Pros**: Two real Health records at the same time would stay two rows.
*   **Cons**: More rules for something that is almost always a duplicate.
*   **Reason for Rejection**: After review: an accepted limit, as for workouts
    (Non-Goals).

--------------------------------------------------------------------------------

## Non-Functional Requirements

*   **Privacy.** Weight and body fat are kept in Trim's database on the phone. Copies
    are also in iPhone backups, in files the user exports, and in the undo copy an
    import keeps until it is undone, another import replaces it or a factory reset
    deletes it. Trim sends none of it anywhere. Access is requested only when the user
    turns on **Add weight from Apple Health**. Trim asks to read two types and to write
    none. Deleting a reading in Trim removes its value from the database. Copies made
    before the deletion still hold it. For a Health reading, its ID, kind, date, time,
    UTC offset and source are kept so that it stays deleted. They stay after it is also
    deleted in Apple Health, until a factory reset. The privacy policy says all of this.
*   **Data safety.** No update or sync may lose data. See "Choices this plan rests on"
    (version 13 only adds), W20 (a reading missing from Health isn't deleted) and
    "Freezing version 13".
*   **Performance.** Targets, to be measured on the author's iPhone and in the Simulator
    (see "Verification Plan"): writing a first import of 10,000 readings to the database
    takes under 2 seconds, and with 5,000 weigh-ins the Weight tab shows its chart
    within half a second of a tap. By design, the work of a sync grows with the number
    of new readings.
*   **Rollout.** The tab is off by default, but the database change runs for every
    friend at the first launch. TestFlight can update Trim automatically, so the author
    asks friends to export before adding the build to the external group. The build's
    What to Test text says it again.
*   **Rollback.** There is none for the database. An older build refuses to open version
    13 and shows an error screen with no export. Problems are fixed with a newer build.
    If needed, such a build hides the tab and skips the weight sync in code, with no
    further migration.

## Risks

Each is described once, in the place named.

*   A sync that fails looks like having no data: Non-Goals, W22.
*   A reading deleted in Health can stay in Trim: Non-Goals, "Backups", OQ2.
*   Deleting a weigh-in also deletes a hidden body fat value: OQ4.
*   A weight typed late replaces the scale's reading on the graph: OQ6.
*   Adding body fat access later may not bring its history: OQ3.
*   The database change can't be undone once friends have it: "Rollback", "Freezing
    version 13".
*   Exported files aren't encrypted, as today, and now also hold weight: "Privacy".
*   A long history may scroll slowly: "The charts".

--------------------------------------------------------------------------------

## Additional Resources

*   Weight tracking brief (not in the public repository): the review findings and the
    author's 18 answers.
*   [Calorie tracker design](calorie-tracker.md): migration rules, backup steps and the
    workout sync.
*   Workout sync alternatives and checklist (not in the public repository).

## Future Improvements

*   **Weight against calories**: the view that would put both on one screen (W4).
*   **Pull to refresh**: for a weigh-in made while Trim is open. Until then, leaving
    Trim and coming back syncs.
*   **Sync status**: if friends report missing readings (W22).

--------------------------------------------------------------------------------

## Detailed Implementation Plan

New files under `Trim/` and `TrimTests/` need no change to the Xcode project: both are
folders whose contents are included automatically.

### Fixed values

| Value | Setting |
| --- | --- |
| Weight limits | 20 to 350 kg, both included |
| Body fat limits | 1 to 75%, both included |
| Future times | Typed: refused. From Health: accepted up to 1 hour ahead |
| Window for matching and joining | Less than 1 second apart (`WeighIn.sameTime`) |
| Match between two Health readings | Same kind, less than 1 second apart, and the same source ID or the same source name |
| Join into one weigh-in | Same source ID (none, for typed rows), less than 1 second apart |
| Default range | 1 month |
| Smallest chart scale | 2 kg, or 2 percentage points |
| Space above and below the line | 10% of the span |
| Dots on the line | Up to 62 points |
| Decimals shown | One, except in the form's fields, which show up to 3 |

### Work order

Each step ends with all tests passing.

1.  **Rules**: files 1 to 4, with tests 33 and 34 and the `FormatTests` part of 41.
2.  **Storage**: files 5 to 9, with tests 35, 38 and 39, except 39's test of the version
    13 test export, and the settings part of `RequestTests` (41). Version 13 isn't
    frozen. File 1 already holds `HealthReading`, so the database code can take Health
    readings before the sync exists.
3.  **Sync**: files 10 to 15, with tests 36 and 37.
4.  **Screens**: files 16 to 28, with the Weight tab part of `RequestTests` (41).
5.  **Documents**: files 29 to 32.
6.  **Freeze**: file 40, the version 13 test export, and its test in file 39. Record the
    date in the README and the calorie tracker design.
7.  **iPhone tests** in the real app, after an export (see "Manual checks on the
    iPhone"). Fix results in Swift. A result that changes a table needs version 14 (see
    "Freezing version 13").
8.  **Release**: the README's upload steps. Their step 5 exports again on the author's
    phone, right before installing from TestFlight. Before the README's step 6, which
    adds the build to the external group, ask friends to export.

### Target Files to Create/Modify

#### Rules and model

##### 1. `Trim/Core/Model/WeightReading.swift` (Create)

*   **Type / Scope**: Swift model types.
*   **Why**: the stored rows, and the weigh-ins made from them.
*   **Proposed Changes**:
    *   `enum WeightKind: String, Codable, CaseIterable`: `weight`, `bodyFat =
        "body_fat"`. `limits: ClosedRange<Double>` holds the fixed values. `isValid(_:)`
        also refuses values that aren't finite. `rounded(_ value: Double) -> Double`
        gives one decimal, halves away from zero. It is the only rounding used for
        showing a value outside the form.
    *   `struct WeightReading`: one `weight_reading` row, with the columns in "Database
        version 13". `isSynced` is true when `healthUuid` isn't nil.
    *   `struct HealthReading`: one reading as Apple Health gives it (fields in file
        12). It is here, not in file 12, so that the database code in step 2 can use it.
    *   `struct DeletedReading`: one `weight_deleted` row. Its ID is `healthUuid`.
        `isGoneFromHealth` reads `gone_from_health`.
    *   `struct WeighIn`: `weight: WeightReading?`, `bodyFat: WeightReading?`, and one
        `takenAt`, `date`, `utcOffset` and source for the line. These come from the
        weight, or from the body fat when there is no weight, because the two rows can
        differ slightly. Its ID comes from its row IDs. `static let sameTime:
        TimeInterval = 1` is the one place that says how close two times must be: both
        `group` functions and the matching in file 6 use it.
    *   `WeighIn.group(_ readings:) -> [WeighIn]`: joins a weight and a body fat row
        with the same `sourceId` (nil for both, for typed rows) and `takenAt` less than
        1 second apart, newest first. It reads the rows sorted by `takenAt`, newest
        first, then by `id`, and pairs them in that order. A second row of the same kind
        starts its own weigh-in.
    *   `DeletedWeighIn` and its `group`, the same for deleted readings, with the same
        rule for the line's time and day.

##### 2. `Trim/Core/Rules/WeightSummary.swift` (Create)

*   **Type / Scope**: pure Swift, importing only `Foundation`.
*   **Why**: one calculation for the graph, the list's mark and the change (WG7, WG8).
*   **Proposed Changes**:
    *   `enum WeightRange: String, CaseIterable`: `week = "1w"`, `twoWeeks = "2w"`,
        `month = "1m"`, `threeMonths = "3m"`, `sinceStart = "start"`, `all`.
    *   `struct WeightPoint`: `date`, `value`, `readingID`. `shown` is the value rounded
        to one decimal with `WeightKind.rounded`. Screens format `shown`, never `value`,
        so the figures always agree.
    *   `struct WeightSeries`: `points` (every daily point), `latest`, `startPoint`, and
        `change`, which is nil without a starting date or when the start point is the
        latest.
    *   `WeightSeries.window(_ range:start:today:) -> WeightWindow`: `points` in the
        range, `firstDay` and `lastDay`. `lastDay` is today. `firstDay` is never
        optional and never after `lastDay`: a later day becomes `lastDay`, so no range
        is built backwards. `WeightWindow.change` is the change over the range, nil with
        fewer than two points. It and `WeightSeries.change` both use
        `WeightPoint.change(to:)`, so they round the same way.
    *   `WeightRange.usable(hasStart:) -> WeightRange`: `sinceStart` without a date
        gives `month`. Any other range is unchanged.
    *   `struct WeightSummary`: `weight: WeightSeries` and `bodyFat: WeightSeries`.
        `static func compute(readings:start:) -> WeightSummary` makes both.
    *   `WeightSummary.scale(for values: [Double]) -> ClosedRange<Double>?`, static: the
        chart's scale, from the `shown` values of the visible points. Nil with no
        values. Otherwise the span is the larger of (highest − lowest) and the smallest
        chart scale, 2. It is centred on the midpoint of the lowest and highest, then
        widened by 10% of the span at each end. The lower end is never below 0. Values
        all at 80.0 give 78.8 to 81.2.
    *   The rules are those in "The numbers: `WeightSummary`".

##### 3. `Trim/Core/Rules/LocalDate.swift` (Modify)

*   **Type / Scope**: pure Swift.
*   **Why**: it can add days, but can't add months or count the days between two dates.
*   **Proposed Changes**: add `adding(months:)`, which gives the month's last day when
    the day doesn't exist, and `days(to:) -> Int`. Both go through noon in UTC, so a
    change to daylight saving time can't move them.

##### 4. `Trim/Features/Shared/Format.swift` (Modify)

*   **Type / Scope**: display text.
*   **Why**: weights, changes and dates need one format on every screen.
*   **Proposed Changes**: each takes `locale: Locale = .current`, as the number
    formatters do, so tests can fix it. `weight(_:)` rounds with `WeightKind.rounded`,
    then uses `Format.oneDecimal`, and gives "82.4 kg". `bodyFat(_:)` does the same and
    gives "21.3%". `weightChange(_:kind:from:today:)` gives "-2.4 kg since Mar 9 (82.4
    kg)", "+1.5 points since Mar 9 (21.3%)" or "No change since Mar 9 (82.4 kg)".
    `signedChange(_:)` gives only the number: "-2.4", "+1.5" or "0.0".
    `monthDay(_:today:locale:)` is new and adds the year when it isn't this year. The
    existing `monthDay(_:)`, which the Week and Foods screens use, doesn't change. `time(_:utcOffset:)` gives a reading's time in its
    stored offset, for the list and Deleted readings. Reading a typed number uses the
    existing `parse`.

#### Storage

##### 5. `Trim/Core/Database/Migrations.swift` (Modify)

*   **Type / Scope**: database schema.
*   **Why**: version 13.
*   **Proposed Changes**: register `v13` after `v12`, with this SQL and a comment in the
    style of the others. At the freeze, add to the freeze dates in the file's header:
    "v13 (weight): (date), when v13.sqlite was saved from the Simulator with `VACUUM
    INTO`." The rules above them don't change: version 13 follows them.

```sql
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
```

##### 6. `Trim/Core/Database/AppDatabase+Weight.swift` (Create)

*   **Type / Scope**: every write to the weight tables, each in one transaction.
*   **Why**: `AppDatabase.swift` already has 1,419 lines.
*   **Proposed Changes**:
    *   `addWeighIn(weight:bodyFat:takenAt:now:timeZone:)`, with `timeZone: TimeZone =
        .current`, so that a test can add in another zone: checks the limits, refuses a
        future time, cuts the time to the whole minute, refuses a minute that already
        has a typed weigh-in, and writes one or two rows with the same `taken_at`,
        `created_at` and `utc_offset`, that zone's at that time.
    *   `updateWeighIn(_ opened: WeighIn, weight:bodyFat:takenAt:now:)`: `bodyFat` is
        `.keep`, `.set(value)` or `.remove`. Throws `notFound` if the weight row is
        gone, and `readingFromHealth` for a synced one. It makes the checks of
        `addWeighIn` on the values and time it is given: the limits, no future time, the
        time cut to the whole minute, and the minute rule, which ignores the opened
        weigh-in's own rows. If the minute changed, the day is worked out again in the
        stored `utc_offset`, which never changes. Both rows move together. Edited rows
        keep their `created_at`, as edited food entries and drinks do. A body fat row
        added by `.set` is new, so it gets `now`.
    *   `deleteWeighIn(_:)`: deletes its rows by ID, and first copies synced ones to
        `weight_deleted`, with their source ID and UTC offset. If the opened weigh-in
        has only one kind, it also looks for a row of the other kind that joins it by
        now, and does the same with that. Otherwise a swipe made just as a sync added
        the body fat would leave that value behind.
    *   `struct WeightSyncState: Hashable, Sendable`: `kind` and `anchor: String?`, the
        stored bookmark text for that kind, the counterpart of `HealthSyncState`.
        `weightSyncState(for kind:) -> WeightSyncState?` reads it, and is nil unless
        Weight and its Health switch are both on. `applyWeightChanges` takes it as
        `expected`.
    *   `@discardableResult applyWeightChanges(_
        readings:kind:deleted:newAnchor:expected:now:) -> Bool`: the steps under
        "Reading from Apple Health". Returns false, writing nothing, when the stored
        state isn't `expected`. `created_at` is the time of the import. A deletion
        removes a live row, or sets `gone_from_health` on a `weight_deleted` row. A
        match with a marked row clears the mark. Uses cached statements. A time match
        narrows `taken_at` to between `WeighIn.sameTime` before and after, which the
        index on live readings serves, then keeps rows less than that apart. No second
        value for the window appears here.
    *   `restoreReadings(_ readings:now:)`: puts each back on its stored date and UTC
        offset, and removes its `weight_deleted` row. Does nothing for one that is no
        longer deleted.
    *   Setters: `setWeightEnabled`, `setBodyFatEnabled`, `setWeightHealth`,
        `setWeightStart(_: LocalDate?)`. `setWeightHealth(false)` also deletes both
        bookmarks, in the same write. No other setter touches them.

##### 7. `Trim/Core/Database/AppDatabase.swift` (Modify)

*   **Type / Scope**: error cases only.
*   **Why**: the new functions need messages.
*   **Proposed Changes**: add to `AppDatabaseError`:

| Case | Message |
| --- | --- |
| `weightOutOfRange` | Enter a weight from 20 to 350 kg. |
| `bodyFatOutOfRange` | Enter a body fat % from 1 to 75. |
| `readingInFuture` | Choose a time that isn't in the future. |
| `readingTimeTaken` | You already added a reading at this time. Edit that one instead. |
| `readingFromHealth` | Readings from Apple Health can't be edited in Trim. |

##### 8. `Trim/Core/Requests/SettingsRequest.swift` (Modify)

*   **Type / Scope**: settings.
*   **Why**: the new keys in "Database version 13".
*   **Proposed Changes**: add weight's defaults to the comment on `AppSettings`, which
    lists every default. Add the six keys to `AppSettings.Key`, and `weightEnabled`,
    `bodyFatEnabled`, `weightHealth` and `weightStart: LocalDate?` to `AppSettings`.
    Each new property is declared with its default (`false`, `false`, `false`, `nil`),
    as `alcoholEnabled` is, so the existing tests that build
    `AppSettings(goalKcal:exerciseMode:)` still compile. An unreadable value gives the
    default. The two bookmarks aren't loaded, as for workouts. `WeightKind.anchorKey`
    maps a kind to its key.

##### 9. `Trim/Core/Database/BackupService.swift` (Modify)

*   **Type / Scope**: the import review's summary.
*   **Why**: without this, recent weigh-ins can be replaced without a warning (WG10).
*   **Proposed Changes**: in `summary`, add typed `weight_reading` rows to the newest
    `created_at`. Add typed rows of kind `weight` to the entry count, so a weigh-in with
    body fat counts once. Update the comments on `DataSummary`.

#### Sync

##### 10. `Trim/Core/Health/HealthBookmark.swift` (Create)

*   **Type / Scope**: two functions.
*   **Why**: the one piece of code both syncs share.
*   **Proposed Changes**: `encode(_ anchor: Data, device: String) -> String` and
    `decode(_ stored: String?, device: String?) -> Data?`, moved from `HealthSync`.
    `decode` returns nil when either is nil or the stored text came from another phone.

##### 11. `Trim/Core/Health/HealthSync.swift` (Modify)

*   **Type / Scope**: the workout sync.
*   **Why**: to use the helper.
*   **Proposed Changes**: replace its private `anchor(in:device:)` and the line that
    builds the stored text. Nothing else changes, and its tests pass unedited.

##### 12. `Trim/Core/Health/WeightSource.swift` (Create)

*   **Type / Scope**: a protocol and its data types.
*   **Why**: tests and previews need a stand-in for Apple Health. A separate protocol
    leaves the workout one and its stand-ins alone (finding 24).
*   **Proposed Changes**:
    *   `HealthReading`, declared in file 1: `id: UUID`, `kind`, `value` (kg or 0 to
        100), `sourceID`, `sourceName`, `takenAt: Date`, `timeZone: TimeZone?`, and
        `date` and `utcOffset`, both worked out in that time zone at `takenAt`, or in
        the phone's when it is nil.
    *   `struct ReadingChanges`: `added`, `deleted: [UUID]`, `anchor: Data`, `isEmpty`.
    *   `protocol WeightSource: Sendable`: `isAvailable`, `needsAccessRequest()`,
        `requestAccess()`, `changes(of kind:anchor:)`, `readings(of kind:ids:)`.

##### 13. `Trim/Core/Health/HealthKitWeightSource.swift` (Create)

*   **Type / Scope**: the second file in `Core/` that imports `HealthKit`.
*   **Why**: the real source.
*   **Proposed Changes**: reads `.bodyMass` in kilograms and `.bodyFatPercentage`, which
    Apple gives as 0.0 to 1.0, times 100. `needsAccessRequest` and `requestAccess` ask
    to read both types and to write none. `changes` runs an anchored query for one type
    with no predicate. The time is the sample's `startDate`. The time zone comes from
    its metadata when present. The conversion from a sample is a separate function, for
    tests.

##### 14. `Trim/Core/Health/WeightSync.swift` (Create)

*   **Type / Scope**: an actor, like `HealthSync`.
*   **Why**: runs the steps under "Reading from Apple Health".
*   **Proposed Changes**:
    *   `nonisolated var isAvailable`: the source's, as in `HealthSync`, so that
        Settings can read it in a view.
    *   `sync(now:)`: weight, then body fat. An error in one is kept until the other has
        run, then thrown. Drops readings outside the limits or more than 1 hour after
        `now`. Without a phone ID it passes no bookmark to the query and saves none, as
        `HealthSync` does.
    *   `turnOn(now:)`: asks for access, sets `weight_health`, then syncs with `try?`,
        as `HealthSync.turnOn` does. Only a failed request or a failed write throws, and
        then the switch stays off. A failed sync is tried again the next time Trim
        opens. If it threw, Settings would show "Couldn't ask for access" with the
        switch already on.
    *   `needsAccess()`: false unless Health is available and `weightSyncState(for:
        .weight)` is not nil, that is, **Track weight** and **Add weight from Apple
        Health** are both on. Then it returns `needsAccessRequest()`.
    *   `requestAccess()`: asks for access, then syncs with `try?`, as in `HealthSync`.
    *   `restore(_ weighIn: DeletedWeighIn)`: reads each ID from Health and restores
        those it finds. Throws `WeightSyncError.readingNotFound` if it finds none:
        "Apple Health doesn't have this reading any more, or Trim can't read it. Check
        Trim's access in iOS Settings > Privacy & Security > Health."

##### 15. `Trim/App/EnvironmentValues+Services.swift` (Modify)

*   **Type / Scope**: services for screens.
*   **Why**: Settings and the Weight tab need the sync.
*   **Proposed Changes**: add `weightSync`, with a `NoReadings` stand-in for previews.

#### App and screens

##### 16. `Trim/App/TrimApp.swift` (Modify)

*   **Type / Scope**: app entry.
*   **Why**: starts the sync.
*   **Proposed Changes**: add `weight: WeightSync` to `Services`, with the same device
    ID closure as `health`. Add `.environment(\.weightSync, services.weight)` beside
    `\.healthSync`. Without it, Settings and the Weight tab get the preview stand-in,
    which has no Apple Health, and the Health switch would never appear. `syncHealth()`
    starts two tasks, one per sync, each with its own `try?`. Its comment, "Adds new
    workouts from Apple Health", gains weight and body fat.

##### 17. `Trim/App/AppState.swift` (Modify)

*   **Type / Scope**: app-wide state.
*   **Why**: the new tab.
*   **Proposed Changes**: add `weight` to `Tab`. Its comment stays true.

##### 18. `Trim/App/RootView.swift` (Modify)

*   **Type / Scope**: the tab bar.
*   **Why**: the tab depends on a setting, which `RootView` can't read (finding 19).
*   **Proposed Changes**: move the `TabView` into a `RootTabs` view, not private so that
    tests can use it, with a `@Query(SettingsRequest())`. `RootView` keeps
    `.id(dataGeneration)` and the database access. `WeightView` sits between Foods and
    Settings, with the label "Weight" and the symbol `scalemass`, while `weightEnabled`
    is true. `nonisolated static func tabs(weightEnabled:) -> [AppState.Tab]` gives the
    tabs in order, so that a test can check them. It is `nonisolated` as
    `AboutView.version` is, because the test doesn't run on the main actor. If Weight is
    turned off while its tab is selected, Day is selected. The comment "The app's tabs:
    Day, Week, Foods and Settings" moves to `RootTabs` and gains Weight.

##### 19. `Trim/Core/Requests/WeightRequest.swift` (Create)

*   **Type / Scope**: database observation for the Weight tab.
*   **Why**: the tab must follow syncs and edits.
*   **Proposed Changes**: `WeightRequest()` returns `WeightData`, with `weighIns:
    [WeighIn]`, `summary: WeightSummary`, `settings: AppSettings` and `hasDeleted:
    Bool`. `weighIns` are sorted by day, then time, newest first.
    `DeletedReadingsRequest` returns the deleted weigh-ins without the
    `gone_from_health` mark, newest first. With body fat hidden, `weighIns` and
    `DeletedReadingsRequest` both leave out lines that have only body fat. `hasDeleted`
    is true exactly when the Health switch is on and `DeletedReadingsRequest` would
    return at least one line, so the link never opens an empty screen. A line that also
    has a weight keeps its body fat row, so that deleting it removes both.

##### 20. `Trim/Features/Weight/WeightView.swift` (Create)

*   **Type / Scope**: the tab.
*   **Why**: WG6 to WG8.
*   **Proposed Changes**: the tab described under "Screens", with **+** in the toolbar.
    The range is `@AppStorage("weightRange") private var range = WeightRange.month`, and
    the chart gets `usable(hasStart:)` of it. The empty state, the headline's date and
    change, and the starting-date row are as described under "Screens". The empty state
    keeps the **Deleted readings** link when `hasDeleted` is true.
*   **Added later**: `WeightReadingsView.swift`, the **All readings** screen, with the
    list and its day mark. Swiping a line deletes it without a confirmation, as for
    exercise. Tapping a typed line edits it. Tapping a Health line shows "From [source].
    Readings from Apple Health can't be edited in Trim. You can delete this reading from
    Trim and add the right values yourself. It stays in Apple Health." with **Delete**
    and **Cancel**.

##### 21. `Trim/Features/Weight/WeightChart.swift` (Create)

*   **Type / Scope**: Swift Charts.
*   **Why**: the Week chart has seven fixed days and a scale that starts at 0 (W29).
*   **Proposed Changes**: takes a `WeightWindow` and a kind. It keeps the selected point
    in its own state, so that dragging doesn't redraw the list. A `LineMark` per point,
    a `PointMark` up to 62 points or for a single point, and the fitted scale. Each
    point sits at its day's `noonDate`. The x axis runs from noon on `firstDay` to noon
    on `lastDay`, widened by half a day at each end, so a range of one day still has
    width. Swift Charts chooses the marks, labelled with the new
    `Format.monthDay(_:today:)`, with `lastDay` as today, so that a mark from another
    year shows its year. A tap or a sideways drag picks the nearest point, the earlier
    one on a tie. The drag is a UIKit pan (since 2026-12-21; `chartXSelection` didn't
    start one in the List), so an up or down drag still scrolls. The line and dot on the
    picked day are drawn over the chart, not as marks in it: as marks, each new day
    rebuilt the whole line, and a drag stalled with 5,000 points. Each point has a
    spoken label with its date and value. The change over the range is under the title,
    in the text of `Format.weightChange`. An empty range shows "No weight readings in
    this range" or "No body fat readings in this range".

##### 22. `Trim/Features/Weight/WeightFormSheet.swift` (Create)

*   **Type / Scope**: adding and editing a typed weigh-in.
*   **Why**: WG2.
*   **Proposed Changes**: a weight field with "kg", a body fat field with "%" while body
    fat is shown, and a date and time picker that ends now. When editing, the picker
    uses the reading's stored UTC offset as its time zone. When editing, both fields are
    filled with `Format.editable`, which keeps up to 3 decimals, so saving an unchanged
    82.45 doesn't change it. Both fields are read with `Format.parse`. Save is off until
    the weight is a number, and while the body fat text is neither empty nor a number:
    without that, "21.." would count as empty and delete a typed value. An empty field
    passes `.remove`, or adds no body fat row for a new weigh-in; a number passes
    `.set`. Editing with body fat hidden passes `.keep`. Errors from file 6 appear in an
    alert and keep the sheet open.

##### 23. `Trim/Features/Weight/WeightStartSheet.swift` (Create)

*   **Type / Scope**: choosing the starting date.
*   **Why**: WG8.
*   **Proposed Changes**: a calendar that opens on the starting date, or on today when
    there is none, and ends today. **Save**, and **Remove starting date** when there is
    one. Text: "The change is measured from the closest day with a reading. Moving this
    date doesn't delete anything."

##### 24. `Trim/Features/Weight/DeletedReadingsView.swift` (Create)

*   **Type / Scope**: the restore screen.
*   **Why**: WG5.
*   **Proposed Changes**: one line per deleted weigh-in with its date, time and source,
    and a **Restore** button. A failure shows the message from file 14 under "Couldn't
    restore".

##### 25. `Trim/Features/Settings/SettingsView.swift` (Modify)

*   **Type / Scope**: settings.
*   **Why**: the switches, and two texts.
*   **Proposed Changes**:
    *   Add weight to the list in the comment on `SettingsView`.
    *   Add `@Environment(\.weightSync) private var weight` and `@State private var
        needsWeightAccess = false`.
    *   `weightSection`, after the workout Health section and shown whatever the
        exercise mode, holds:
        *   **Track weight**: `setWeightEnabled`. Turning it on while `weightHealth` is
            already on also starts `Task { try? await weight.sync() }`.
        *   While `weightEnabled`: **Show body fat** (`setBodyFatEnabled`), and, only if
            `weight.isAvailable`, **Add weight from Apple Health**. Turning it on calls
            `askHealth { try await weight.turnOn() }`. Turning it off calls `perform {
            try database.setWeightHealth(false) }`.
        *   While `weightEnabled`, `weightHealth` and `needsWeightAccess`: **Allow
            access to Apple Health**, which calls `askHealth { try await
            weight.requestAccess() }`.
        *   `.task(id: settings.weightEnabled && settings.weightHealth) { await
            checkWeightAccess() }`, where `checkWeightAccess()` sets `needsWeightAccess`
            to `(try? await weight.needsAccess()) ?? false`, as `checkHealthAccess()`
            does.
    *   `askHealth` stays as it is, except that after the request it awaits both
        `checkHealthAccess()` and `checkWeightAccess()`. Its error title, "Couldn't ask
        for access", now appears only when asking or saving the switch fails, because
        both `turnOn` functions drop sync errors.
    *   The footer is made of these sentences, in this order, each shown only when its
        condition holds (shortened 2026-12-26):
        *   Always: "Adds a Weight tab, and uses your weight to estimate calories for
            runs and walks. Turning a switch off keeps the readings already added."
        *   `weightEnabled`, `weight.isAvailable` and not `weightHealth`: "Apple
            Health adds your past weight and body fat readings, and new ones when you
            open Trim." While `bodyFatEnabled` is off, it
            ends with "Turn on Show body fat to see body fat."
        *   `weightEnabled`, `weight.isAvailable`, `weightHealth` and
            `needsWeightAccess`: "Tap Allow access to Apple Health to add readings."
        *   `weightEnabled`, `weight.isAvailable`, `weightHealth` and not
            `needsWeightAccess`: "New readings are added when you open Trim. If none
            appear, check iOS Settings > Privacy & Security > Health."

        On a phone without Apple Health, only the first can show. The footer never
        says "Connected", as for workouts.
    *   Factory reset's message begins "Your diary, weight readings, saved foods, meals
        and recipes will be deleted".

##### 26. `Trim/Features/Settings/ImportReviewSheet.swift` (Modify)

*   **Type / Scope**: one text.
*   **Why**: the import also replaces weight data.
*   **Proposed Changes**: "Replaces all your data, including your weight readings and
    your goal, exercise, alcohol and weight settings, with the backup's. If the backup
    has no weight readings, yours are removed. You can undo this once." It doesn't say
    "all settings", because the chart range and the theme stay.

##### 27. `Trim/Features/Settings/PrivacyPolicyView.swift` (Modify)

*   **Type / Scope**: the privacy policy.
*   **Why**: it must be right in the first build that asks for weight (WG11).
*   **Proposed Changes**: three of the five sections are replaced by the text below. In
    **What Trim sends**, the last sentence becomes "It never sends your diary, weight or
    Health data." **Questions** doesn't change. Paragraphs within a section are joined
    with `"\n\n"` in `sections`. Switch names are in bold here only; the app shows plain
    text.
    *   **Apple Health**, three paragraphs:

        > If you turn on **Add workouts from Apple Health**, Trim reads your workouts,
        > with their distance and active calories, from Apple Health. It copies each
        > workout's type, whether it was indoors, distance, duration, date, start and
        > end times, calories, Health ID and the app that recorded it into your diary.
        >
        > If you turn on **Add weight from Apple Health**, Trim reads your weight and
        > body fat percentage from Apple Health, including all past readings. It copies
        > each reading's value, date, time, time zone, Health ID and the app that
        > recorded it. Body fat is copied even while **Show body fat** is off. While
        > **Track weight** is on, Trim uses your weight, copied or typed, to estimate
        > calories for runs and walks, on your iPhone.
        >
        > To know where the last sync stopped, Trim keeps a bookmark from Apple Health
        > for workouts, one for weight and one for body fat, and an ID for this iPhone.
        > Trim never writes to Apple Health.

    *   **Where it's kept**:

        > All of this is stored in Trim on your iPhone, and is included in your iPhone
        > backups and any files you export. When you import a file, Trim keeps a copy of
        > the data it replaced so that you can undo the import. That copy is deleted
        > when you undo, import another file or reset Trim. Trim doesn't send any of
        > this to us or anyone else, and it isn't used for advertising.

    *   **Your choices**:

        > You can turn off either Apple Health switch in Trim, or remove access in iOS
        > Settings > Privacy & Security > Health. Workouts and readings already copied
        > stay until you delete them.
        >
        > While Trim tracks exercise or weight and its Apple Health switch is on, a
        > workout or reading you delete in Apple Health is also removed from Trim the
        > next time Trim syncs. It can stay in Trim if you deleted it while either was
        > off, before moving to a new phone, or before importing an older file. You can
        > delete it in Trim yourself.
        >
        > When you delete a copied workout in Trim, Trim keeps its type, whether it was
        > indoors, distance, duration, date, start and end times, app and Health ID.
        > When you delete a copied weight or body fat reading, Trim removes its value
        > but keeps its type, date, time, time zone, app and Health ID. This is so that
        > it isn't added again and you can restore it. These details stay even after the
        > workout or reading is deleted in Apple Health, until you reset Trim.
        >
        > Deleting something in Trim doesn't remove it from backups, exported files or
        > an import's undo copy made before you deleted it. Factory reset or deleting
        > Trim removes everything on the phone, but not backups or files you exported.

    *   The comment on `PrivacyPolicyView` stays: the public copy for the App Store must
        match this text before the upload.

##### 28. `Trim.xcodeproj/project.xcproj` (Modify)

*   **Type / Scope**: build settings.
*   **Why**: one permission text covers both features.
*   **Proposed Changes**:
    *   `INFOPLIST_KEY_NSHealthShareUsageDescription`: "Trim adds your workouts, with
        their distance and active calories, to your exercise. If you turn on weight in
        Trim, it also adds your weight and body fat to the Weight tab, and uses your
        weight to estimate calories." iOS shows this
        text for workouts too, to people who have Weight off.
    *   `INFOPLIST_KEY_NSHealthUpdateUsageDescription`, which exists because App Store
        Connect refuses an upload without it, changes from "Trim only reads your
        workouts. It doesn't add or change anything in Apple Health." to "Trim only
        reads from Apple Health. It doesn't add or change anything there."
    *   `CURRENT_PROJECT_VERSION` goes up at the upload, as the README says.

#### Documents

##### 29. `README.md` (Modify)

*   **Type / Scope**: descriptions and release rules.
*   **Why**: it says that Trim "does one job" and adds only workouts from Health.
*   **Proposed Changes**: the full description begins "Trim helps you keep track of what
    you eat." "Track exercise, alcohol" becomes "Track exercise, weight, alcohol". In
    the last paragraph, "Your diary is stored on your phone" becomes "Your diary and
    weight are stored on your phone", and the last sentence becomes "If you let it, Trim
    can also read your workouts, weight and body fat from Apple Health." At the freeze,
    add "v13 since (date)" to the list of frozen migrations. The request to export isn't
    in the README. The author sends it to friends before step 6 of "Every upload", which
    adds the build to the external group, and repeats it in the build's What to Test
    text in App Store Connect.

##### 30. `docs/designs/calorie-tracker.md` (Modify)

*   **Type / Scope**: the main design document.
*   **Why**: several statements stop being true.
*   **Proposed Changes**: change two Non-Goals. "Features unrelated to logging food and
    exercise against a goal" becomes "Features unrelated to food, exercise or weight".
    "Writing to Apple Health, or reading anything but workouts, their distance and their
    active calories" gains "weight and body fat", and its note in brackets gains the
    date on which weight stopped being a non-goal. Name the second file that imports
    `HealthKit`. Add the two tables and six settings by reference. Update the tab count,
    the Settings list, the permission text and the freeze dates. Then these places,
    found by their text rather than their line number:

| Place | Change |
| --- | --- |
| Overview, "A native iOS app…" | Add: "An optional tab tracks weight and body fat (see [weight-tracking.md](weight-tracking.md))." |
| Import goal, "Before replacing anything…" | "the last entry was added" includes typed weigh-ins. In "It replaces everything", add weight readings and the weight settings |
| Architecture diagram, Features box | Add `WeightView`, `WeightFormSheet`, `WeightStartSheet` and `DeletedReadingsView`. In the Core box, add the line `Health/HealthSync, WeightSync ──► Apple Health (read-only)`; the diagram has neither today |
| After "Workouts from Apple Health" | Add: "`WeightSync` copies weight and body fat separately (see [weight-tracking.md](weight-tracking.md))." |
| `DataSummary`, "entryCount = food + exercise + drink entries" | Add "+ typed weigh-ins" |
| Inspect step 4, "Read `max(created_at)` over food, exercise and drink entries" | Add typed weigh-ins. Say that weight readings from Health are left out of both the date and the count |
| "Indexes are on…" | Add `weight_reading(kind, taken_at)` and, unique, `weight_reading(health_uuid)` where it isn't NULL |
| Import steps 3 and 4 | Step 3: typed weigh-ins count in the last entry added. Step 4: "The goal, exercise, alcohol and weight settings, and the weight readings, come from the backup" |
| Alternatives, "HealthKit: not in v1…" | Add: "Extended on (date) to weight and body fat, also read-only (schema v13)" |
| Permission text, "If a later version reads another type…" | Add: "Weight and body fat have a request and sync of their own, so this one doesn't change" |
| "Default settings on a new database" | Add: "Weight off, with body fat hidden, weight's Health switch off, and no starting date" |
| Import text, "Replaces all your data…" | The new text in file 26 |

##### 31. `TODO.md` (Modify)

*   **Type / Scope**: task list.
*   **Why**: weight tracking is listed there as parked.
*   **Proposed Changes**: remove "(Parked)", link to this design instead of the brief,
    and tick the item at release.

##### 32. `docs/designs/weight-tracking-brief.md` (Modify)

*   **Type / Scope**: status line.
*   **Why**: so that a reader finds the newer document.
*   **Proposed Changes**: change the status to say that this design is the current plan
    and wins where the two differ, and that the brief remains the record of the first
    decisions.

#### Tests

##### 33. `TrimTests/Rules/WeightSummaryTests.swift` (Create)

*   **Why**: WG7 and WG8 are rules about numbers.
*   **Proposed Changes**: the examples in WG7 and WG8, with the results given there;
    ties between days, and between readings at one time; body fat only in the morning;
    the start point before and after the date; no date, no readings, one reading; 80.04
    to 79.96; every range's first day, including Mar 31 less one month; a last reading
    dated tomorrow, which is left out of the graph and still used for the change; a
    first day that would come after today, for "Since start" (a starting date of
    tomorrow) and "All time" (one reading, dated tomorrow), giving today alone; "All
    time" with no readings; the latest point when a later reading has an earlier day;
    the scale for no values (nil), equal values (78.8 to 81.2), a span over 2, and
    values near 0. Also `WeighIn.group`: a pair, a pair 0.5 seconds apart, weight only,
    body fat only, two sources at one time, typed rows, and a second row of one kind.
    Each `WeightRange` keeps the stored text given in file 2, and `usable` gives 1 month
    for "Since start" without a date (WG7). The change over a range: from its first point
    to its last, the same as the headline's for "Since start", from rounded values, and
    none with fewer than two points.

##### 34. `TrimTests/Rules/LocalDateTests.swift` (Modify)

*   **Why**: the two new functions.
*   **Proposed Changes**: months across a year end and into February, and the days
    between two dates across both daylight saving changes.

##### 35. `TrimTests/Database/WeightDatabaseTests.swift` (Create)

*   **Why**: every function in file 6, and version 13 itself.
*   **Proposed Changes**:
    *   Version 13 keeps every row of a version 12 database.
    *   Typed readings: limits, future time, the minute rule, editing, the day kept or
        moved, `.keep`, `.set` and `.remove`, and an edit after the row was deleted. An
        edit that keeps the time succeeds; one that moves to a minute another typed
        weigh-in has is refused; one with a weight out of range or a future time is
        refused. An edit keeps `created_at`, and a body fat row added by `.set` gets the
        edit's time. A reading added in one offset and edited in another keeps its
        offset, and its new day is worked out in it.
    *   Sync: added once, again with new IDs, with a changed value, and for both kinds
        at the same time. Recognised again with a new source name and the same source
        ID, and with a new source ID and the same name. A deleted reading stays deleted
        under its old and new ID. A reading replaced by its app in one batch stays, and
        stays deleted if it was. Late body fat follows its deleted weight, also when
        that weight is marked `gone_from_health`, and late weight follows its deleted
        body fat. Several rows within 1 second: the nearest wins. A deletion in Health
        removes a live row, or marks a deleted one, which then isn't offered but still
        keeps out a copy that arrives in a later sync and loses its mark.
    *   In a database file in the temporary folder, 10,000 readings are added, and a
        second import with all new IDs adds nothing. Each import's time is printed, so
        that running this test on the iPhone measures the database part of the first
        import. It fails above 10 seconds, which catches a lookup without an index,
        whose time would grow with the square of the number of readings.
    *   Deleting a weigh-in read before its body fat arrived deletes both.
    *   Restoring keeps the stored day and UTC offset, and works only once.

##### 36. `TrimTests/Health/WeightSyncTests.swift` (Create)

*   **Why**: WG3 to WG5.
*   **Proposed Changes**: with a stand-in source: nothing runs while either switch is
    off or access was never requested; each kind has its own bookmark; an empty answer
    keeps it; weight works while body fat is refused, and body fat's history arrives
    later; an error in one kind leaves the other working; a batch with 0 kg and a
    reading 2 hours ahead adds the rest, and a reading 1 minute ahead is added; turning
    the Health switch off and on clears both bookmarks and reads everything again,
    adding nothing twice and keeping deleted readings deleted; turning Weight off and on
    keeps them; a bookmark from another phone is ignored; a result that arrives after
    turning off is dropped; a restore that finds one of two IDs; weight syncs with
    exercise off; body fat that arrives while **Show body fat** is off is stored, and is
    shown once it is on (WG9); `turnOn` with a source whose query throws turns the
    switch on and doesn't throw, and one whose access request throws leaves it off and
    throws; `needsAccess()` is false while either switch is off.

##### 37. `TrimTests/Health/HealthKitWeightSourceTests.swift` (Create)

*   **Why**: a wrong unit can give a believable number, such as pounds stored as
    kilograms.
*   **Proposed Changes**: samples built in memory: 82.4 kg, pounds converted to kg,
    0.213 as 21.3%, and a time zone in the metadata.

##### 38. `TrimTests/Health/HealthFixtures.swift` (Modify)

*   **Why**: shared readings for files 35, 36 and 39.
*   **Proposed Changes**: `reading(kind:value:offset:source:id:timeZone:)`.

##### 39. `TrimTests/Database/BackupTests.swift` (Modify)

*   **Why**: its list of tables is written by hand, so new ones aren't covered (finding
    9).
*   **Proposed Changes**: add `weight_reading` and `weight_deleted` to `allRows()`, and
    weight data to the export, import, undo and reset tests. Add the Dec 1, Dec 2 and
    Dec 20 example in WG10. A weigh-in with body fat counts as one entry, and Health
    readings don't count. Add weight versions of
    `testSyncingAgainAfterAnImportAddsNothingTwice`,
    `testASyncFromBeforeAnImportIsDropped` and
    `testASyncFromBeforeAFactoryResetIsDropped` (CUJ 7). A test for the version 13 test
    export, like the one for version 12.

##### 40. `TrimTests/Fixtures/exports/v13.sqlite` (Create)

*   **Why**: required for every version. Saving it freezes the migration.
*   **Proposed Changes**: made in step 6 in the Simulator, as `v12.sqlite` was, and
    never from the phone, whose real readings must not enter the repository:
    1.  Import `v12.sqlite` in the finished build, which moves it to version 13.
    2.  In the app, add a typed weigh-in with body fat and one without, and set a
        starting date.
    3.  With SQL, add what the Simulator can't produce, with IDs
        `B1000000-0000-4000-8000-00000000000n`: a pair from Withings, a weight from
        Withings alone and with another UTC offset, a deleted pair, and a deleted
        reading marked `gone_from_health`. Set `weight_enabled`, `body_fat_enabled` and
        `weight_health` to `1`, and both bookmarks to `FIXTURE-PHONE:` followed by any
        base64 text. No real phone has that ID, so any sync ignores them, as after a
        move to a new phone.
    4.  Save the database with `VACUUM INTO`, the statement Export runs.

    The test, like `testV12FixtureKeepsWorkouts`, checks every row and setting above.

##### 41. `TrimTests/Database/RequestTests.swift` and `TrimTests/Features/FormatTests.swift` (Modify)

*   **Why**: the changes in files 4, 8, 18 and 19.
*   **Proposed Changes**: what the Weight tab gets with body fat hidden and shown, and
    with the Health switch off; `hasDeleted` false when the only deleted reading is body
    fat and body fat is hidden; defaults and unreadable settings; every text in file 4,
    in a fixed locale; and `RootTabs.tabs` gives Day, Week, Foods and Settings by
    default, and Weight between Foods and Settings once it is on (WG1).

### Verification Plan

*   **Build and unit tests**: in Xcode, Product → Test, or the command under "Running
    tests" in the [README](../../README.md), with any iPhone simulator. All existing
    tests pass. `HealthSyncTests` passes without an edit, which shows that the workout
    sync behaviour it covers is unchanged. That it still starts when Trim opens is
    checked on the iPhone ("Workouts").
*   **Static analysis**: no new compiler warnings. The project uses complete concurrency
    checking and has no linter.
*   **Coverage**: the tests listed in files 33 to 39 and 41. A function in files 1, 2,
    3, 6 or 14 that none of them reaches gets one. There is no percentage target.

#### Manual checks in the Simulator

1.  Follow CUJs 1 to 4 and 6, adding readings in the Simulator's Health app.
2.  Turn Weight on and off in Settings. The screen keeps its place and the tab bar
    follows.
3.  On a 375-point-wide iPhone, the narrowest that runs iOS 17 at standard Display Zoom,
    the six ranges fit on one line. With Display Zoom set to Larger Text, no range is
    cut off.
4.  Choose 3M, close Trim completely and open it again: 3M is still chosen (WG7).
5.  With the largest text size and with VoiceOver, every value and button can be read.
6.  Search the app and the README for "only" and "workouts" to find texts that are no
    longer true.
7.  Import `v13.sqlite` and open the Weight tab: its readings, its deleted readings and
    its starting date are there. Weight's Health switch is already on. If Settings shows
    **Allow access to Apple Health**, tap it and allow both types. Expected: the
    imported readings are unchanged, and the readings in the Simulator's Health app
    appear once each. Turn the switch off and on: still nothing appears twice. This
    covers bookmarks from another phone; matching readings with new IDs is covered by
    file 35 (CUJ 7).
8.  With Trim closed, add 5,000 daily weights to the Simulator's `personal.sqlite`, then
    open the Weight tab on **All**. Expected: the chart appears within half a second and
    scrolls without stutter.

    ```sql
    WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 5000)
    INSERT INTO weight_reading (kind, value, date, taken_at, utc_offset, created_at)
    SELECT 'weight', 80 + (i % 40) / 10.0, date('now', '-' || i || ' days'),
           unixepoch(date('now', '-' || i || ' days')) + 25200, 0, unixepoch()
    FROM n;
    ```

#### Manual checks on the iPhone

After version 13 is frozen and before the upload, in the real app. Export first, and
check that the file is in Files.

| Check | How | If it differs |
| --- | --- | --- |
| Update | Install the build over Trim. Old days, foods and settings are unchanged | Stop. Delete Trim, reinstall the last release and import the export made just before |
| Workouts | The next workout arrives with no new access request | Fix it before anything else: friends would lose workout sync |
| OQ3: late body fat (CUJ 5) | At the first request, allow weight and refuse body fat. Note how long the readings take to appear. Turn on **Show body fat**, allow body fat in iOS Settings and reopen Trim. Expected: all past body fat arrives | Turn weight's Health switch off and on, which reads the whole history again. Find out what Health returned, then revise the sync in Swift |
| OQ1: matching times | **Track weight**, **Show body fat** and **Add weight from Apple Health** are still on from the OQ3 check. Look at the list. Expected: every Withings weigh-in shows as one line with both values | Find how far apart the two times are, and raise `WeighIn.sameTime` (file 1), which widens both the joining and the matching. Update "less than 1 second" in this document, including the Non-Goal about two records that become one row |
| OQ2: old deletions | In the Health app, add a weight dated today, and open Trim so that it arrives. In Trim, turn off **Add weight from Apple Health**, which erases both bookmarks. Delete the weight in Health, then turn the switch on again. Expected: the weight stays in Trim, because a sync with no bookmark doesn't report old deletions. Then delete it in Trim | A sync with no bookmark does report them: reword the Non-Goal about deletions and "Backups" |
| Import time | From Xcode, run the 10,000-reading test in file 35 on the iPhone. It writes to its own database, not Trim's, but Xcode installs a Debug build of Trim over the one on the phone. Expected: the first import takes under 2 seconds. This leaves out the time Health takes to answer, which the OQ3 check times | Debug builds aren't optimised, so repeat it in Release first: `xcodebuild test` with `-configuration Release ENABLE_TESTABILITY=YES`. If it still misses, revise "The first import" |
| Chart speed | Choose **All** and scroll. Expected: it scrolls without stutter | Revise "The charts" to draw fewer points |
| Chart drag on iOS 17, the oldest version supported | On a phone or simulator with iOS 17, drag sideways across a graph, scroll up and down from it, tap a day, then tap it again. Expected: the drag picks days, the list scrolls, and the taps pick and clear | Give the pan's view its own tap recognizer, or raise the minimum iOS version |

The checks are in the order to run them. OQ3 comes before OQ1, because it needs body fat
refused at the first request, and OQ1 needs both values. A result that changes only
Swift code is fixed by installing a new build over the old one. A change to a table
needs version 14 (see "Freezing version 13").

#### After release

| Check | How | If it differs |
| --- | --- | --- |
| Suggested calories | Set the suggestion as the daily goal and log everything for four weeks, weighing in most days. Compare the average of the first and the last week's weights. Expected: the change is within 0.25 kg a week of the pace the suggestion implies, which is (To stay the same weight − Suggested) ÷ 1,100 kg a week. That is slower than the chosen pace when the lowest suggestion applies | Look for food that wasn't logged first. Then revisit the activity factors and the 7,700 kcal per kg, which are common rules of thumb and not from a study |

--------------------------------------------------------------------------------

*Drafted and reviewed with EGM, the Elephant-Goldfish Model.*
