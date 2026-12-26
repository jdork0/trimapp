import Foundation
import Observation

/// App-wide state shared by the screens.
@MainActor @Observable
final class AppState {
    /// The app's tabs.
    enum Tab: Hashable {
        case day, week, foods, weight, settings
    }

    /// The tab on screen. Selecting Week opens it on the week with today.
    var selectedTab = Tab.day {
        didSet {
            if selectedTab == .week, oldValue != .week {
                weekDate = today
            }
        }
    }

    /// A shared file that Trim was opened with, until its sheet is closed.
    struct OpenedFile: Identifiable {
        let id = UUID()
        let result: Result<SharedItem, any Error>
    }

    /// Shown by `RootTabs`, so it waits while the welcome screen is up.
    var openedFile: OpenedFile?

    /// Increased after an import, an undo or a factory reset. The root view
    /// is keyed on it, so every screen and query is rebuilt.
    var dataGeneration = 0

    /// The day open on the Day screen.
    var selectedDate: LocalDate

    /// A day in the week on the Week screen: today when Week is selected,
    /// then moved by paging. The week's 7 days come from this day and the
    /// week start setting (`WeekStart.firstDay(ofWeekContaining:)`), so
    /// changing the setting realigns the week without touching this. Apart
    /// from `selectedDate`, so opening a day from Week leaves the week in
    /// place.
    var weekDate: LocalDate

    /// The current calendar day, updated when the day changes.
    private(set) var today: LocalDate

    /// When this build stops opening, or nil when unknown.
    let signingExpiry: Date?

    init(today: LocalDate = .today(), signingExpiry: Date? = SigningExpiry.expirationDate()) {
        self.today = today
        self.selectedDate = today
        self.weekDate = today
        self.signingExpiry = signingExpiry
    }

    /// Called on `NSCalendarDayChanged` and when the app comes back to the
    /// foreground.
    func refreshToday(calendar: Calendar = .current, now: Date = .now) {
        let newToday = LocalDate.today(calendar: calendar, now: now)
        if newToday != today {
            dayChanged(to: newToday)
        }
    }

    /// Moves `today`. The open day, and the Week screen's day, each follow
    /// only if it was the old today.
    func dayChanged(to newToday: LocalDate) {
        if selectedDate == today {
            selectedDate = newToday
        }
        if weekDate == today {
            weekDate = newToday
        }
        today = newToday
    }

    /// Pages the week by `weeks` × 7 days. The Day screen stays put.
    func pageWeek(by weeks: Int) {
        weekDate = weekDate.adding(days: 7 * weeks)
    }

    /// Called after an import or an undo replaced the data.
    func dataReplaced() {
        dataGeneration += 1
    }

    /// Called when iOS opens Trim with a file. It is read at once, so that
    /// the file opened last is the one shown.
    func open(_ url: URL) {
        guard url.isFileURL else { return }
        openedFile = OpenedFile(result: Result { try SharedItemFile.open(url) })
    }

    /// Called after a factory reset deleted the data: opens the app as a
    /// first launch does, on the Day tab and today.
    func factoryReset() {
        selectedDate = today
        weekDate = today
        selectedTab = .day
        openedFile = nil
        dataReplaced()
    }
}
