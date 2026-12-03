import AppKit
import SynthonCore

let arguments = CommandLine.arguments

if let index = arguments.firstIndex(of: "--export-svg"), index + 1 < arguments.count {
    let path = arguments[index + 1]
    let document = DemoScheme.makeSuzukiDemo()
    let layout = SchemeAutoLayout.layout(document).layout
    do {
        try SVGExporter.svg(for: document, layout: layout)
            .write(toFile: path, atomically: true, encoding: .utf8)
        print("Wrote \(path)")
        exit(0)
    } catch {
        print("Export failed: \(error)")
        exit(1)
    }
}

if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    _ = NSApplication.shared
    let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 820))
    canvas.loadDemo(nil)
    canvas.layoutSubtreeIfNeeded()
    guard let representation = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else {
        print("Snapshot failed: no bitmap")
        exit(1)
    }
    canvas.cacheDisplay(in: canvas.bounds, to: representation)
    guard let png = representation.representation(using: .png, properties: [:]) else {
        print("Snapshot failed: no PNG")
        exit(1)
    }
    do {
        try png.write(to: URL(fileURLWithPath: arguments[index + 1]))
        print("Wrote \(arguments[index + 1]) \(png.count) bytes")
        exit(0)
    } catch {
        print("Snapshot failed: \(error)")
        exit(1)
    }
}

if arguments.contains("--smoke") {
    _ = NSApplication.shared
    let document = DemoScheme.makeSuzukiDemo()
    let layout = SchemeAutoLayout.layout(document).layout
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("synthon-smoke", isDirectory: true)
    let ok = PasteboardExporter.writeSmokeExports(
        document: document,
        layout: layout,
        directory: directory
    )
    exit(ok ? 0 : 1)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
