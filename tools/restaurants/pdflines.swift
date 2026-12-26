// Prints the text of a PDF with positions, using PDFKit, for tables whose
// reading order doesn't follow their rows (pdftext.swift is enough when it
// does). One tab-separated line per text line:
//
//     page  x  y  width  height  text
//
// page counts from 1; x and y are the left and top edges in points,
// measured from the page's top-left corner, so sorting by (page, y, x)
// gives reading order. A line can merge neighbouring table cells ("1 27
// 4"); PDFKit's per-character positions aren't reliable in every PDF, so
// place each part by its share of the line's width.
//
// Usage: swift tools/restaurants/pdflines.swift file.pdf > file.tsv

import Foundation
import PDFKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: swift pdflines.swift file.pdf\n".data(using: .utf8)!)
    exit(2)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let document = PDFDocument(url: url) else {
    FileHandle.standardError.write("Can't open \(url.path) as a PDF.\n".data(using: .utf8)!)
    exit(1)
}

func emit(_ page: Int, _ bounds: CGRect, _ box: CGRect, _ text: String) {
    func rounded(_ value: CGFloat) -> String { String(format: "%.1f", value) }
    let clean = text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespaces)
    guard !clean.isEmpty else { return }
    print([String(page), rounded(bounds.minX - box.minX), rounded(box.maxY - bounds.maxY), rounded(bounds.width),
           rounded(bounds.height), clean].joined(separator: "\t"))
}

for index in 0..<document.pageCount {
    guard let page = document.page(at: index) else { continue }
    let box = page.bounds(for: .mediaBox)
    guard let all = page.selection(for: box) else { continue }
    for line in all.selectionsByLine() {
        emit(index + 1, line.bounds(for: page), box, line.string ?? "")
    }
}
