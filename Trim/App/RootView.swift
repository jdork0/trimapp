import GRDBQuery
import SwiftUI

/// Gives the tabs access to the database, and rebuilds them after an import. The
/// welcome screen takes their place until Continue is tapped on it.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database
    @AppStorage(Welcome.pendingKey) private var welcomePending = false

    var body: some View {
        Group {
            if welcomePending {
                WelcomeView()
            } else {
                RootTabs()
            }
        }
        // A new value rebuilds every screen and @Query after an import.
        .id(appState.dataGeneration)
        .appTheme()
        .databaseContext(.readOnly { database.reader })
    }
}

/// The app's tabs: Day, Week, Foods, Weight while it is on, and Settings. Apart
/// from `RootView`, whose own queries wouldn't have the database access it
/// gives.
struct RootTabs: View {
    @Environment(AppState.self) private var appState
    @Query(SettingsRequest()) private var settings: AppSettings

    var body: some View {
        @Bindable var appState = appState
        TabView(selection: $appState.selectedTab) {
            ForEach(Self.tabs(weightEnabled: settings.weightEnabled), id: \.self) { tab in
                screen(tab).tag(tab)
            }
        }
        .presentsOpenedFile()
        .onChange(of: settings.weightEnabled) { _, enabled in
            if !enabled, appState.selectedTab == .weight {
                appState.selectedTab = .day
            }
        }
    }

    /// The tabs shown, in order.
    nonisolated static func tabs(weightEnabled: Bool) -> [AppState.Tab] {
        weightEnabled ? [.day, .week, .foods, .weight, .settings] : [.day, .week, .foods, .settings]
    }

    @ViewBuilder
    private func screen(_ tab: AppState.Tab) -> some View {
        switch tab {
        case .day: DayView().tabItem { Label("Day", image: .tabDay) }
        case .week: WeekView().tabItem { Label("Week", image: .tabWeek) }
        case .foods: SavedFoodsView().tabItem { Label("Foods", image: .tabFoods) }
        case .weight: WeightView().tabItem { Label("Weight", image: .tabWeight) }
        case .settings: SettingsView().tabItem { Label("Settings", image: .tabSettings) }
        }
    }
}
