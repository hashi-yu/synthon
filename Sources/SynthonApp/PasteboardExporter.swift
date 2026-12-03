import AppKit
import CoreGraphics
import SynthonCore
import UniformTypeIdentifiers

enum PasteboardExporter {
    static let svgType = NSPasteboard.PasteboardType(UTType.svg.identifier)

    static func exportBounds(document: Document, layout: SchemeLayout) -> BoundingBox {
        let bounds = layout.totalBounds
        let hasContent = !document.molecules.isEmpty || !document.arrows.isEmpty
        if !hasContent || !bounds.isFinite {
            return BoundingBox(minX: 0, minY: 0, maxX: 640, maxY: 420)
        }
        return bounds.expanded(by: 40)
    }

    static func copy(document: Document, layout: SchemeLayout) {
        let svg = SVGExporter.svg(for: document, layout: layout)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.pdf, .png, .string, svgType], owner: nil)
        if let pdf = pdfData(document: document, layout: layout) {
            pasteboard.setData(pdf, forType: .pdf)
        }
        if let png = pngData(document: document, layout: layout) {
            pasteboard.setData(png, forType: .png)
        }
        pasteboard.setString(svg, forType: svgType)
        pasteboard.setString(summary(document: document, layout: layout), forType: .string)
    }

    static func pngData(document: Document, layout: SchemeLayout) -> Data? {
        let bounds = exportBounds(document: document, layout: layout)
        let size = NSSize(width: bounds.width, height: bounds.height)
        let options = RenderOptions(showHandles: false, labelBackground: .white)
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.translateBy(x: -bounds.minX, y: -bounds.minY)
            SchemeRenderer.draw(document: document, layout: layout, options: options)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        guard let tiff = image.tiffRepresentation,
              let representation = NSBitmapImageRep(data: tiff) else { return nil }
        return representation.representation(using: .png, properties: [:])
    }

    static func pdfData(document: Document, layout: SchemeLayout) -> Data? {
        let bounds = exportBounds(document: document, layout: layout)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data) else { return nil }
        var mediaBox = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(mediaBox)
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)

        let graphicsContext = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        SchemeRenderer.draw(
            document: document,
            layout: layout,
            options: RenderOptions(showHandles: false, labelBackground: .white)
        )
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    static func summary(document: Document, layout: SchemeLayout) -> String {
        var lines: [String] = ["Synthon scheme", ""]
        for molecule in document.molecules {
            let number = layout.compoundNumbers[molecule.id] ?? 0
            lines.append("\(number). molecule \(molecule.id): \(molecule.atoms.count) atoms, \(molecule.bonds.count) bonds")
        }
        if !document.arrows.isEmpty {
            lines.append("")
        }
        for arrow in document.arrows {
            let source = layout.compoundNumbers[arrow.source] ?? 0
            let product = layout.compoundNumbers[arrow.product] ?? 0
            lines.append("Reaction \(source) -> \(product)")
            if !arrow.reagentTop.isEmpty { lines.append("  top: \(arrow.reagentTop)") }
            if !arrow.reagentBottom.isEmpty { lines.append("  bottom: \(arrow.reagentBottom)") }
        }
        return lines.joined(separator: "\n")
    }

    static func writeSmokeExports(
        document: Document,
        layout: SchemeLayout,
        directory: URL
    ) -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let svgURL = directory.appendingPathComponent("demo.svg")
        let pdfURL = directory.appendingPathComponent("demo.pdf")
        let pngURL = directory.appendingPathComponent("demo.png")

        let svg = SVGExporter.svg(for: document, layout: layout)
        let pdf = pdfData(document: document, layout: layout)
        let png = pngData(document: document, layout: layout)

        do {
            try svg.write(to: svgURL, atomically: true, encoding: .utf8)
            if let pdf { try pdf.write(to: pdfURL) }
            if let png { try png.write(to: pngURL) }
        } catch {
            print("SMOKE FAIL write: \(error)")
            return false
        }

        var ok = svg.contains("<svg") && svg.contains("<polygon") && svg.contains("Synthon")
        print("SMOKE svg \(svgURL.path) \(svg.utf8.count) bytes")

        if let pdf, let provider = CGDataProvider(url: pdfURL as CFURL),
           let pdfDocument = CGPDFDocument(provider) {
            let pages = pdfDocument.numberOfPages
            ok = ok && pages == 1
            print("SMOKE pdf \(pdfURL.path) \(pdf.count) bytes pages=\(pages)")
        } else {
            print("SMOKE FAIL pdf unreadable")
            ok = false
        }

        if let png, let representation = NSBitmapImageRep(data: png) {
            var inkPixels = 0
            let step = 3
            for y in stride(from: 0, to: representation.pixelsHigh, by: step) {
                for x in stride(from: 0, to: representation.pixelsWide, by: step) {
                    guard let color = representation.colorAt(x: x, y: y) else { continue }
                    if color.brightnessComponent < 0.85 { inkPixels += 1 }
                }
            }
            ok = ok && inkPixels > 200
            print("SMOKE png \(pngURL.path) \(png.count) bytes inkPixels=\(inkPixels)")
        } else {
            print("SMOKE FAIL png unreadable")
            ok = false
        }

        print(ok ? "SMOKE PASS" : "SMOKE FAIL")
        return ok
    }
}
