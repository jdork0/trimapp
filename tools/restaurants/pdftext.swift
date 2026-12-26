// Prints the text of a PDF, page by page, using PDFKit. The restaurant
// extractors run it because the standard Python library can't read PDFs.
//
// Usage: swift tools/restaurants/pdftext.swift file.pdf > file.txt

import Foundation
import PDFKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: swift pdftext.swift file.pdf\n".data(using: .utf8)!)
    exit(2)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let document = PDFDocument(url: url) else {
    FileHandle.standardError.write("Can't open \(url.path) as a PDF.\n".data(using: .utf8)!)
    exit(1)
}
for index in 0..<document.pageCount {
    print(document.page(at: index)?.string ?? "")
}
