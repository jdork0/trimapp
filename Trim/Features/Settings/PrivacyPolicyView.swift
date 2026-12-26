import SwiftUI

/// The privacy policy, built in so it can be read offline. The public copy,
/// `PRIVACY.md`, must say the same.
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    private static let sections: [(title: String, text: String)] = [
        ("What you enter",
         "Trim keeps what you log: the food, drinks, exercise, weight and body fat you enter, with their dates and times. It also keeps the foods, meals, recipes and meal slots you save, your daily goal and your other settings."),
        ("Apple Health",
         [
             "If you turn on Add workouts from Apple Health, Trim reads your workouts, with their distance and active calories, from Apple Health. It copies each workout's type, whether it was indoors, distance, duration, date, start and end times, calories, Health ID and the app that recorded it into your diary.",
             "If you turn on Add steps from Apple Health, Trim reads your steps from Apple Health. For each day it keeps the date, the number of steps, how many were outside your workouts, and the calories it estimates for one step from your weight and height, on your iPhone. It also keeps the step goal you enter, if any.",
             "If you turn on Add weight from Apple Health, Trim reads your weight and body fat percentage from Apple Health, including all past readings. It copies each reading's value, date, time, time zone, Health ID and the app that recorded it. Body fat is copied even while Show body fat is off. While Track weight is on, Trim uses your weight, copied or typed, to estimate calories for runs and walks, on your iPhone.",
             "To know where the last sync stopped, Trim keeps a bookmark from Apple Health for workouts, one for weight and one for body fat, and an ID for this iPhone. Trim never writes to Apple Health.",
         ].joined(separator: "\n\n")),
        ("Goal weight",
         "If you use Goal weight, Trim keeps the goal weight, pace, sex, birth year, height and activity level you enter, and works out suggested calories on your iPhone. None of it is read from Apple Health. Your height is also used to estimate calories for steps."),
        ("Macro goals and nutrient targets",
         "If you set macro goals, Trim keeps the percentages you enter and the dates they changed. If you turn on daily targets, Trim keeps your sex and birth year, and uses them on your iPhone to choose the amounts for you."),
        ("Where it's kept",
         "All of this is stored in Trim on your iPhone, and is included in your iPhone backups and any files you export. When you import a file, Trim keeps a copy of the data it replaced so that you can undo the import. That copy is deleted when you undo, import another file or reset Trim. Trim doesn't send any of this to us or anyone else, and it isn't used for advertising."),
        ("What Trim sends",
         "When you look up a product online, Trim sends the barcode or search text to Open Food Facts. It never sends your diary, weight, goal weight details or Health data."),
        ("What you share",
         "When you share a food, meal or recipe, Trim makes a file with its name, amounts, nutrition values and barcodes, and those of the foods in it. The file goes only to the person or app you choose. It never includes your diary, weight, goals or Health data."),
        ("Your choices",
         [
             "You can turn off any Apple Health switch in Trim, or remove access in iOS Settings > Privacy & Security > Health. Workouts and readings already copied stay until you delete them. Turning off steps hides the ones already copied, and they stay until you reset Trim.",
             "While Trim tracks exercise or weight and its Apple Health switch is on, a workout or reading you delete in Apple Health is also removed from Trim the next time Trim syncs. It can stay in Trim if you deleted it while either was off, before moving to a new phone, or before importing an older file. You can delete it in Trim yourself.",
             "When you delete a copied workout in Trim, Trim keeps its type, whether it was indoors, distance, duration, date, start and end times, app and Health ID. When you delete a copied weight or body fat reading, Trim removes its value but keeps its type, date, time, time zone, app and Health ID. This is so that it isn't added again and you can restore it. These details stay even after the workout or reading is deleted in Apple Health, until you reset Trim.",
             "Deleting something in Trim doesn't remove it from backups, exported files or an import's undo copy made before you deleted it. Factory reset or deleting Trim removes everything on the phone, but not backups or files you exported.",
         ].joined(separator: "\n\n")),
        ("Questions", "Open an issue on Trim's GitHub Issues page. Issues are public, so leave out personal and health details."),
    ]

    var body: some View {
        NavigationStack {
            ThemedForm {
                ForEach(Self.sections, id: \.title) { section in
                    Section(section.title) { Text(section.text) }
                }
            }
            .navigationTitle("Privacy policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
