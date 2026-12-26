import Foundation

/// The page shown when a shared file is tapped in Messages, before it is
/// opened in Trim.
enum SharedItemPage {
    /// HTML, for a file's contents or for the reason it can't be read.
    static func html(for data: Data) -> String {
        do {
            return page(try SharedItem(data: data))
        } catch {
            return document("<p>\(escaped(error.localizedDescription))</p>")
        }
    }

    private static func page(_ item: SharedItem) -> String {
        var body = "<p class=\"note\">\(item.kind) from Trim</p><h1>\(escaped(item.name))</h1>"
        if case .food(let food) = item, let brand = food.brand {
            body += "<p class=\"note\">\(escaped(brand))</p>"
        }
        body += "<p><b>\(Format.kcal(item.nutrients.kcal)) kcal</b> in \(escaped(item.nutrientsBasis))<br>"
        body += "\(escaped(Format.macros(item.nutrients)))</p>"
        if case .group(let group) = item, let servings = group.servings {
            body += "<p>Servings: \(Format.editable(servings))</p>"
        }
        if !item.items.isEmpty {
            body += "<table>"
            for entry in item.items {
                body += "<tr><td>\(escaped(entry.item.name))<br><span class=\"note\">\(escaped(entry.amountText))</span></td>"
                body += "<td class=\"number\">\(Format.kcal(entry.totals?.kcal ?? 0))</td></tr>"
            }
            body += "</table>"
        }
        body += "<p class=\"add\">To add it, tap the Share button, then Trim.</p>"
        return document(body)
    }

    private static func document(_ body: String) -> String {
        """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <style>
        body { font: -apple-system-body; margin: 20px; }
        h1 { font: -apple-system-title1; font-weight: bold; margin: 0; }
        table { width: 100%; border-collapse: collapse; }
        td { padding: 8px 0; border-top: 1px solid rgba(128, 128, 128, 0.3); }
        .number { text-align: right; vertical-align: top; }
        .note { opacity: 0.6; margin: 0; }
        .add { margin-top: 24px; font-weight: bold; }
        </style></head><body>\(body)</body></html>
        """
    }

    /// The text comes from the file, so it can't be used as HTML.
    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
