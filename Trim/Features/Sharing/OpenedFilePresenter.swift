import SwiftUI
import UIKit

extension View {
    /// Shows `AppState.openedFile` over whatever is on screen.
    ///
    /// Not a `sheet`: when another sheet is open, SwiftUI closes it to show
    /// this one, and what was being typed in it is lost.
    func presentsOpenedFile() -> some View {
        modifier(OpenedFilePresenter())
    }
}

private struct OpenedFilePresenter: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(\.appDatabase) private var database

    func body(content: Content) -> some View {
        // Runs again for a newer file. When the sheet is already up, the sheet
        // shows the newer file itself.
        content.task(id: appState.openedFile?.id) {
            while appState.openedFile != nil, !Task.isCancelled {
                if let top = Self.topController() {
                    if top is OpenedFileController, !top.isBeingDismissed { return }
                    if Self.canPresent(from: top) {
                        top.present(OpenedFileController(appState: appState, database: database), animated: true)
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private static func topController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        var top = windows.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    /// False while a sheet is moving, and for an alert or the share sheet:
    /// closing one of those would close this one with it.
    private static func canPresent(from top: UIViewController) -> Bool {
        !top.isBeingPresented && !top.isBeingDismissed && !(top is UIAlertController) && !isShareSheet(top)
    }

    private static func isShareSheet(_ controller: UIViewController) -> Bool {
        controller is UIActivityViewController || controller.children.contains(where: isShareSheet)
    }
}

/// Holds the sheet, and clears `openedFile` once it is closed by a button or
/// a swipe.
private final class OpenedFileController: UIHostingController<AnyView> {
    private let appState: AppState
    private var closingID: UUID?

    init(appState: AppState, database: AppDatabase) {
        self.appState = appState
        super.init(rootView: AnyView(
            OpenedFileView().appTheme().environment(appState).environment(\.appDatabase, database)))
    }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) { fatalError("Not used") }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        closingID = appState.openedFile?.id
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A file opened while this was closing gets its own sheet.
        if isBeingDismissed, appState.openedFile?.id == closingID {
            appState.openedFile = nil
        }
    }
}

private struct OpenedFileView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if let opened = appState.openedFile {
            SharedItemSheet(opened: opened).id(opened.id)
        }
    }
}
