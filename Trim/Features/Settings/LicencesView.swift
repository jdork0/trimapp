import SwiftUI

/// The open-source libraries in the app, with the licence text each asks to be
/// shipped with every copy. Built in so it can be read offline. When a package
/// is added or its licence changes, change it here too.
struct LicencesView: View {
    struct Library: Identifiable {
        let name: String
        let copyright: String
        let url: URL

        var id: String { name }
    }

    static let libraries = [
        Library(name: "GRDB", copyright: "Copyright (C) 2015-2025 Gwendal Roué",
                url: URL(string: "https://github.com/groue/GRDB.swift")!),
        Library(name: "GRDBQuery", copyright: "Copyright (C) 2021 Gwendal Roué",
                url: URL(string: "https://github.com/groue/GRDBQuery")!),
    ]

    /// The MIT License, word for word the same in every library above.
    static let mit = [
        "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:",
        "The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.",
        "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.",
    ].joined(separator: "\n\n")

    var body: some View {
        ThemedForm {
            ForEach(Self.libraries) { library in
                Section(library.name) {
                    Link("\(library.name) on GitHub", destination: library.url)
                    Text(library.copyright + "\n\n" + Self.mit)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}
