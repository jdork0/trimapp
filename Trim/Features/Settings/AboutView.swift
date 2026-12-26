import SwiftUI

/// Health advice for the whole app, the sources of suggested calories, attributions for the bundled Canadian Nutrient File, Health Canada's nutrient targets and Open Food Facts,
/// their editions, the privacy policy, the libraries' licences and the app version.
struct AboutView: View {
    @Environment(\.cnfDatabase) private var cnf
    @Environment(\.scanLookup) private var scanLookup
    @State private var showsPrivacyPolicy = false

    nonisolated static let openGovernmentLicence = URL(string: "https://open.canada.ca/en/open-government-licence-canada")!
    nonisolated static let cnfDataset = URL(string: "https://open.canada.ca/data/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109")!
    nonisolated static let odbl = URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!
    nonisolated static let openFoodFacts = URL(string: "https://world.openfoodfacts.org")!
    nonisolated static let sourceCode = URL(string: "https://github.com/jdork0/trimapp")!
    nonisolated static let issues = URL(string: "https://github.com/jdork0/trimapp/issues")!
    nonisolated static let offlineCopy = URL(string: "https://github.com/jdork0/trimapp/blob/main/Trim/Resources/off.sqlite")!

    var body: some View {
        ThemedForm {
            // The only place for medical advice, so the other screens stay short.
            Section("Health information") {
                Text("Trim isn't medical advice. Talk to a doctor or dietitian before changing your diet or exercise, or making any medical decision.")
                Text("Suggested calories, exercise and alcohol calories, and nutrient targets are estimates or general guidance for healthy adults. Actual weight change varies and usually slows over time.")
                Text("Don't use suggested calories or nutrient targets while pregnant or breastfeeding.")
            }

            Section {
                Text("Contains information licensed under the Open Government Licence – Canada.")
                Link("Open Government Licence – Canada", destination: Self.openGovernmentLicence)
                Link("Canadian Nutrient File on open.canada.ca", destination: Self.cnfDataset)
                if let meta {
                    LabeledContent("Edition", value: meta["edition"] ?? "Unknown")
                    LabeledContent("Built", value: meta["built_at"].flatMap(Self.builtDate) ?? "Unknown")
                } else {
                    Text("Canadian Nutrient File unavailable").foregroundStyle(.secondary)
                }
            } header: {
                Text("Canadian Nutrient File")
            } footer: {
                Text("Health Canada's food composition data, bundled with the app for food search.")
            }

            // Canada.ca's terms for non-commercial reproduction ask for the
            // title, the author and where the original is.
            Section {
                Text("Nutrient targets are reproduced from these pages by Health Canada. They're a copy of the versions available on Canada.ca, read on December 25, 2026.")
                ForEach(NutrientTarget.sources, id: \.url) { Link($0.title, destination: $0.url) }
                Text("Saturated and trans fat, cholesterol and sugars have no target.")
                Text("Health Canada's ranges for adults are 10–35% protein, 20–35% fat and 45–65% carbs.")
            } header: {
                Text("Nutrient targets")
            }

            Section("Suggested calories") {
                ForEach(CalorieSuggestion.sources, id: \.url) { Link($0.title, destination: $0.url) }
                Text("Activity levels and pace use common rules of thumb.")
            }

            Section {
                Text("Product data from Open Food Facts, available under the Open Database License (ODbL).")
                Link("Open Food Facts", destination: Self.openFoodFacts)
                Link("Open Database License (ODbL)", destination: Self.odbl)
                if let offMeta {
                    LabeledContent("Offline copy built", value: offMeta["built_at"].flatMap(Self.builtDate) ?? "Unknown")
                    // The ODbL asks for an offer of the modified database to
                    // everyone who gets the app.
                    Text("The offline copy is a modified extract of the Open Food Facts database, also under the ODbL.")
                    Link("Get the offline copy on GitHub", destination: Self.offlineCopy)
                } else {
                    Text("Offline copy unavailable").foregroundStyle(.secondary)
                }
            } header: {
                Text("Open Food Facts")
            } footer: {
                Text("Products sold in Canada are bundled with the app. A scan the copy doesn't have sends the barcode to Open Food Facts; an online search sends what you typed.")
            }

            Section("Trim") {
                Link("Help and feedback on GitHub", destination: Self.issues)
                Link("Source code on GitHub", destination: Self.sourceCode)
                Button("Privacy policy") { showsPrivacyPolicy = true }
                NavigationLink("Licences") { LicencesView() }
                LabeledContent("Version", value: Self.version())
            }
        }
        .sheet(isPresented: $showsPrivacyPolicy) { PrivacyPolicyView() }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var meta: [String: String]? {
        try? cnf?.meta()
    }

    private var offMeta: [String: String]? {
        try? scanLookup.offline?.meta()
    }

    /// "1.0 (1)", from the bundle's version and build number.
    nonisolated static func version(bundle: Bundle = .main) -> String {
        let info = bundle.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "Unknown"
        guard let build = info["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }

    /// `built_at` ("2026-12-08") as a medium date, or nil when unreadable.
    nonisolated static func builtDate(_ iso: String) -> String? {
        LocalDate(iso: iso)?.noonDate.formatted(date: .abbreviated, time: .omitted)
    }
}
