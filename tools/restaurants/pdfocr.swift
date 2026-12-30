// Prints the text of a PDF whose letters are drawn shapes or pictures, so
// pdftext.swift and pdflines.swift find nothing in it. Each page is drawn
// large and read with Apple's text recognition (macOS), a tile at a time.
//
// Usage: swift tools/restaurants/pdfocr.swift file.pdf
//
// One line per piece of text, as pdflines.swift prints them:
//     page <tab> x <tab> y <tab> width <tab> height <tab> text
// in points from the page's top left. Each page is read twice, with large and
// small tiles that overlap, because each misses text the other finds. So a
// piece is usually printed several times, sometimes read differently.
// Compare the result with the page: recognition makes mistakes.

import PDFKit
import Vision

let scale: CGFloat = 6
let tilings = [(tile: CGSize(width: 1800, height: 600), overlap: CGSize(width: 200, height: 60)),
               (tile: CGSize(width: 1000, height: 240), overlap: CGSize(width: 500, height: 120))]

guard CommandLine.arguments.count == 2,
      let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else {
    FileHandle.standardError.write(Data("usage: swift pdfocr.swift file.pdf\n".utf8))
    exit(1)
}

for index in 0..<document.pageCount {
    let page = document.page(at: index)!
    let box = page.bounds(for: .cropBox)
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    let context = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -box.minX, y: -box.minY)
    page.draw(with: .cropBox, to: context)
    let image = context.makeImage()!

    let whole = CGRect(origin: .zero, size: size)
    let areas = tilings.flatMap { tile, overlap in
        stride(from: 0, to: size.height, by: tile.height).flatMap { top in
            stride(from: 0, to: size.width, by: tile.width).map { left in
                CGRect(x: left, y: top, width: tile.width + overlap.width, height: tile.height + overlap.height)
                    .intersection(whole)
            }
        }
    }
    var found = [[String]](repeating: [], count: areas.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: areas.count) { number in
        let area = areas[number]
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image.cropping(to: area)!).perform([request])
        } catch {
            FileHandle.standardError.write(Data("page \(index + 1): \(error)\n".utf8))
            exit(1)
        }
        let lines = (request.results ?? []).compactMap { result -> String? in
            let bounds = result.boundingBox
            let box = CGRect(x: area.minX + bounds.minX * area.width, y: area.minY + (1 - bounds.maxY) * area.height,
                             width: bounds.width * area.width, height: bounds.height * area.height)
            // Text at a tile's edge may be cut; another tile has all of it.
            let inside = CGRect(x: area.minX == 0 ? -9 : area.minX + 6, y: area.minY == 0 ? -9 : area.minY + 6,
                                width: 0, height: 0)
                .union(CGRect(x: area.maxX == size.width ? size.width + 9 : area.maxX - 6,
                              y: area.maxY == size.height ? size.height + 9 : area.maxY - 6, width: 0, height: 0))
            guard inside.contains(box) else { return nil }
            let numbers = [box.minX, box.minY, box.width, box.height].map { String(format: "%.1f", $0 / scale) }
            let text = result.topCandidates(1)[0].string.replacingOccurrences(of: "\t", with: " ")
            return "\(index + 1)\t" + numbers.joined(separator: "\t") + "\t" + text
        }
        lock.withLock { found[number] = lines }
    }
    found.joined().forEach { print($0) }
}
