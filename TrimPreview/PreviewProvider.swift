import QuickLook
import UniformTypeIdentifiers

/// Shows a shared file in Messages, Files and Mail. Without it, tapping the
/// file in Messages does nothing (tried on an iPhone on 2026-12-22). It only
/// reads the file: adding the item is done in Trim.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let html = SharedItemPage.html(for: try SharedItemFile.read(request.fileURL))
        let reply = QLPreviewReply(
            dataOfContentType: .html, contentSize: CGSize(width: 390, height: 600)
        ) { _ in Data(html.utf8) }
        reply.stringEncoding = .utf8
        return reply
    }
}
