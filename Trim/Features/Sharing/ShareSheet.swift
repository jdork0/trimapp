import SwiftUI
import UIKit

/// A file ready to share. Setting one shows the share sheet
/// (`View.shareSheet`).
struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL

    init(_ item: SharedItem) throws {
        url = try SharedItemFile.write(item)
    }
}

extension View {
    /// The iPhone's share sheet, for AirDrop, Messages and the rest.
    ///
    /// Not a `ShareLink`: that needs its file before the tap, so it couldn't
    /// first save what is being typed, or say why there is no file.
    func shareSheet(_ file: Binding<ShareFile?>) -> some View {
        sheet(item: file) { shared in
            ActivityView(url: shared.url) { file.wrappedValue = nil }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    let onFinish: @MainActor () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // By now the receiver has its copy, which was checked with Files.
        // When the sheet is swiped away this may not run, and the next share
        // deletes the file.
        controller.completionWithItemsHandler = { [url, onFinish] _, _, _, _ in
            try? FileManager.default.removeItem(at: url)
            onFinish()
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
