import AppKit
import CoreGraphics
import SynthonCore

/// Headless smoke run. Every benchmark is drawn by posting real mouse and key
/// events to a real `CanvasNSView`, then exported and checked.
enum SmokeRunner {
    static func run() -> Int32 {
        var passed = true
        passed = runBenchmark(
            name: "N-Boc-4-methoxyindole",
            draw: drawIndole,
            expectedAtoms: 11,
            expectedLabels: ["Boc:1", "N:3", "OMe:1"],
            expectedBonds: 12,
            expectedDoubleBonds: 4,
            expectedTripleBonds: 0,
            expectedStereo: [],
            expectedLabelsInSVG: ["Boc", "Me"],
            extraChecks: nil
        ) && passed
        passed = runBenchmark(
            name: "heptan-3-one",
            draw: drawHeptanone,
            expectedAtoms: 8,
            expectedLabels: ["O:1"],
            expectedBonds: 7,
            expectedDoubleBonds: 1,
            expectedTripleBonds: 0,
            expectedStereo: [],
            expectedLabelsInSVG: ["O"],
            extraChecks: nil
        ) && passed
        passed = runBenchmark(
            name: "4-aminocyclohexanol",
            draw: drawCyclohexanol,
            expectedAtoms: 8,
            expectedLabels: ["N:1", "O:1"],
            expectedBonds: 8,
            expectedDoubleBonds: 0,
            expectedTripleBonds: 0,
            expectedStereo: [],
            expectedLabelsInSVG: ["N", "O"],
            extraChecks: nil
        ) && passed
        passed = runBondDragCheck() && passed
        passed = runPlacementCheck() && passed
        passed = runRolloverCheck() && passed
        passed = runShiftHandleCheck() && passed
        passed = runToolbarCheck() && passed
        print(passed ? "SMOKE PASS" : "SMOKE FAIL")
        return passed ? 0 : 1
    }

    // MARK: - Benchmarks

    private static func drawIndole(_ canvas: CanvasNSView) {
        let driver = Driver(canvas)
        driver.move(430, 330)
        driver.type("indole")
        driver.click(430, 330)

        let atoms = DocumentView(canvas.currentDocument).atoms
        let nitrogen = atoms.first { $0.atom.tokens == ["N"] }!
        let carbon = atoms.first {
            $0.atom.tokens == nil && $0.degree == 2 && $0.atom.id != nitrogen.atom.id
        }!

        driver.click(carbon.point.x, carbon.point.y)
        driver.press(.space)
        driver.type("ome")
        driver.press(.returnKey)

        driver.click(nitrogen.point.x, nitrogen.point.y)
        driver.press(.space)
        driver.type("boc")
        driver.press(.returnKey)
    }

    private static func drawHeptanone(_ canvas: CanvasNSView) {
        let driver = Driver(canvas)
        driver.move(260, 470)
        driver.drag(from: Point2D(x: 260, y: 470), to: Point2D(x: 260 + 36 * 5.6, y: 472))

        let atoms = DocumentView(canvas.currentDocument).atoms.sorted { $0.point.x < $1.point.x }
        guard atoms.count >= 3 else { return }
        let carbon3 = atoms[2]
        driver.click(carbon3.point.x, carbon3.point.y)
        driver.press(.equals)
        driver.type("o")
        driver.press(.returnKey)
    }

    private static func drawCyclohexanol(_ canvas: CanvasNSView) {
        let driver = Driver(canvas)
        driver.move(430, 330)
        driver.press(.digit(6))
        driver.click(430, 330)

        let atoms = DocumentView(canvas.currentDocument).atoms
        let top = atoms.min { $0.point.y < $1.point.y }!
        let bottom = atoms.max { $0.point.y < $1.point.y }!

        driver.click(top.point.x, top.point.y)
        driver.press(.space)
        driver.type("oh")
        driver.press(.returnKey)

        driver.click(bottom.point.x, bottom.point.y)
        driver.press(.space)
        driver.type("nh2")
        driver.press(.returnKey)
    }

    /// Drag the middle bond of a chain through real view events. Everything
    /// beyond the grabbed end must move, and its bond lengths must stay 36.
    private static func runBondDragCheck() -> Bool {
        _ = NSApplication.shared
        let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
        canvas.layoutSubtreeIfNeeded()
        let driver = Driver(canvas)
        driver.drag(from: Point2D(x: 260, y: 470), to: Point2D(x: 260 + 36 * 4.4, y: 472))

        let before = DocumentView(canvas.currentDocument)
        let atoms = before.atoms.sorted { $0.point.x < $1.point.x }
        guard atoms.count == 6 else {
            print("SMOKE FAIL bond drag: \(atoms.count) atoms expected 6")
            return false
        }
        let pivot = atoms[2]
        let grabbed = atoms[3]
        guard before.bonds.contains(where: {
            ($0.a == pivot.atom.id && $0.b == grabbed.atom.id)
                || ($0.a == grabbed.atom.id && $0.b == pivot.atom.id)
        }) else {
            print("SMOKE FAIL bond drag: middle bond missing")
            return false
        }

        let grab = pivot.point + (grabbed.point - pivot.point) * 0.62
        let angle = atan2(grabbed.point.y - pivot.point.y, grabbed.point.x - pivot.point.x)
        let end = Point2D(x: grab.x - sin(angle) * 22, y: grab.y + cos(angle) * 22)
        driver.drag(from: grab, to: end)

        let after = DocumentView(canvas.currentDocument)
        let positions = Dictionary(uniqueKeysWithValues: after.atoms.map { ($0.atom.id, $0.point) })
        func position(_ index: Int) -> Point2D? { positions[atoms[index].atom.id] }

        var ok = true
        func check(_ condition: Bool, _ message: @autoclosure () -> String) {
            if !condition {
                print("SMOKE FAIL bond drag: \(message())")
                ok = false
            }
        }
        for index in 0...2 {
            let distance = position(index)?.distance(to: atoms[index].point) ?? .infinity
            check(distance < 0.01, "atom \(index) moved")
        }
        for index in 3...5 {
            let distance = position(index)?.distance(to: atoms[index].point) ?? 0
            check(distance > 0.01, "atom \(index) stayed")
        }
        for pair in [(3, 4), (4, 5)] {
            let first = atoms[pair.0].atom.id
            let second = atoms[pair.1].atom.id
            let length = after.bonds.first {
                ($0.a == first && $0.b == second) || ($0.a == second && $0.b == first)
            }?.length
            check(length.map { abs($0 - 36) < 0.01 } ?? false, "length beyond \(String(describing: length))")
        }
        print("SMOKE bond drag: moved 3 atoms, beyond lengths kept")
        return ok
    }

    /// Digits choose what an empty-canvas click places. Check the default single
    /// bond, `2` for a double bond, `6` for cyclohexane, and `6` twice for benzene.
    private static func runPlacementCheck() -> Bool {
        _ = NSApplication.shared
        var ok = true
        func check(_ condition: Bool, _ message: @autoclosure () -> String) {
            if !condition {
                print("SMOKE FAIL placement: \(message())")
                ok = false
            }
        }
        func canvas() -> CanvasNSView {
            let view = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
            view.layoutSubtreeIfNeeded()
            return view
        }

        do {
            let view = canvas()
            let driver = Driver(view)
            driver.move(250, 300)
            driver.click(250, 300)
            let placement = DocumentView(view.currentDocument)
            check(placement.atoms.count == 2, "default atoms \(placement.atoms.count)")
            check(placement.bonds.count == 1, "default bonds \(placement.bonds.count)")
            if placement.atoms.count == 2, placement.bonds.count == 1 {
                let bond = placement.bonds[0]
                let a = placement.atoms[0].point
                let b = placement.atoms[1].point
                let angle = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
                check(bond.order == .single, "default order \(bond.order)")
                check(abs(angle + 30) < 0.01, "default angle \(angle)")
                check(abs(bond.length - 36) < 0.01, "default length \(bond.length)")
            }
        }
        do {
            let view = canvas()
            let driver = Driver(view)
            driver.move(250, 300)
            driver.press(.digit(2))
            driver.click(250, 300)
            let placement = DocumentView(view.currentDocument)
            check(placement.atoms.count == 2, "2 atoms \(placement.atoms.count)")
            check(
                placement.bonds.count == 1 && placement.bonds[0].order == .double,
                "2 bonds \(placement.bonds.map(\.order))"
            )
        }
        do {
            let view = canvas()
            let driver = Driver(view)
            driver.move(250, 300)
            driver.press(.digit(6))
            driver.click(250, 300)
            let placement = DocumentView(view.currentDocument)
            check(placement.atoms.count == 6, "6 atoms \(placement.atoms.count)")
            check(
                placement.bonds.count == 6 && placement.bonds.allSatisfy { $0.order == .single },
                "6 bonds \(placement.bonds.map(\.order))"
            )
        }
        do {
            let view = canvas()
            let driver = Driver(view)
            driver.move(250, 300)
            driver.press(.digit(1))
            driver.press(.digit(6))
            driver.press(.digit(6))
            driver.click(250, 300)
            let placement = DocumentView(view.currentDocument)
            check(placement.atoms.count == 6, "twice atoms \(placement.atoms.count)")
            check(
                placement.bonds.filter { $0.order == .double }.count == 3,
                "twice doubles \(placement.bonds.filter { $0.order == .double }.count)"
            )
        }
        print("SMOKE placement: default bond, 2 double, 6 cyclohexane, 6 twice benzene")
        return ok
    }

    /// Space fires on keyDown now. Fast typing can deliver the next key before
    /// Space's key-up, which must grow a bond rather than replace the atom.
    private static func runRolloverCheck() -> Bool {
        _ = NSApplication.shared
        var ok = true
        func check(_ condition: Bool, _ message: @autoclosure () -> String) {
            if !condition {
                print("SMOKE FAIL rollover: \(message())")
                ok = false
            }
        }

        let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
        canvas.layoutSubtreeIfNeeded()
        let driver = Driver(canvas)
        driver.move(250, 300)
        driver.click(250, 300)

        let before = DocumentView(canvas.currentDocument)
        driver.move(before.atoms[0].point)
        driver.keyDown(.space)
        driver.keyDown(.letter("o"))
        driver.keyUp(.space)
        driver.press(.returnKey)

        let after = DocumentView(canvas.currentDocument)
        check(
            after.atoms.count == before.atoms.count + 1,
            "atoms \(after.atoms.count) expected \(before.atoms.count + 1)"
        )
        check(after.labels == ["O:1"], "labels \(after.labels) expected [O:1]")
        print("SMOKE rollover: Space keyDown grows an O bond while Space is held")
        return ok
    }

    /// Shift pressed or released with the pointer still shows or hides the
    /// reaction handle at once, through flagsChanged.
    private static func runShiftHandleCheck() -> Bool {
        _ = NSApplication.shared
        var ok = true
        func check(_ condition: Bool, _ message: @autoclosure () -> String) {
            if !condition {
                print("SMOKE FAIL shift handle: \(message())")
                ok = false
            }
        }
        let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
        let window = NSWindow(contentRect: canvas.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = canvas
        canvas.layoutSubtreeIfNeeded()
        let driver = Driver(canvas)
        driver.click(250, 300)
        guard let molecule = canvas.currentDocument.molecules.first else {
            print("SMOKE FAIL shift handle: no molecule")
            return false
        }
        let frame = DocumentEngine.reactionHandleFrame(for: molecule)
        let zoom = Double(canvas.zoom)
        driver.move(frame.midX * zoom + Double(canvas.pan.x), frame.midY * zoom + Double(canvas.pan.y))
        let isHandle = { if case .reactionHandle = canvas.editor.hover { return true } else { return false } }
        check(!isHandle(), "handle shown before Shift")
        let region = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        func handlePixels() -> Data? {
            guard let image = canvas.bitmapImageRepForCachingDisplay(in: region),
                  let bytes = image.bitmapData else { return nil }
            canvas.cacheDisplay(in: region, to: image)
            return Data(bytes: bytes, count: image.bytesPerRow * image.pixelsHigh)
        }
        guard let hidden = handlePixels() else { return false }
        driver.flags([.shift])
        check(isHandle(), "Shift down with a still pointer left hover \(canvas.editor.hover)")
        check(handlePixels() != hidden, "Shift did not draw the idle handle")
        driver.flags([])
        check(!isHandle(), "Shift up with a still pointer kept the handle")
        driver.type("p")
        guard case .naming = canvas.editor.mode, let naming = handlePixels() else { return false }
        driver.flags([.shift])
        check(handlePixels() == naming, "Shift drew the handle during naming")
        print("SMOKE shift handle: Shift down and up update the handle without a pointer move")
        return ok
    }

    /// Status texts of different lengths in turn, across resizes that set the
    /// canvas frame before the window size. Every button keeps its full title
    /// and, at a given width, the same frame whatever the status says.
    private static func runToolbarCheck() -> Bool {
        let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 820))
        let window = NSWindow(contentRect: canvas.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = canvas
        window.layoutIfNeeded()
        guard let stack = canvas.subviews.flatMap(\.subviews).compactMap({ $0 as? NSStackView }).first,
              let status = stack.arrangedSubviews.last as? NSTextField else {
            print("SMOKE FAIL toolbar: missing status field")
            return false
        }
        let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
        let messages = ["", "Type at the caret", String(repeating: "Long status ", count: 40)]
        var reference: [Int: [NSRect]] = [:]
        for width in [1280, 900, 1600, 1280, 900, 1600] {
            let size = NSSize(width: width, height: 820)
            canvas.frame = NSRect(origin: .zero, size: size)
            window.setContentSize(size)
            window.layoutIfNeeded()
            for index in [0, 1, 2, 1, 0, 2, 0] {
                status.stringValue = messages[index]
                window.layoutIfNeeded()
                canvas.layoutSubtreeIfNeeded()
                for button in buttons where button.bounds.width + 0.5 < button.intrinsicContentSize.width {
                    print("SMOKE FAIL toolbar: clipped \(button.title) to \(button.bounds.width) at width \(width)")
                    return false
                }
                let frames = buttons.map { $0.convert($0.bounds, to: canvas) }
                if let expected = reference[width], expected != frames {
                    print("SMOKE FAIL toolbar: changing status moved a button at width \(width)")
                    return false
                }
                reference[width] = frames
            }
        }
        print("SMOKE toolbar: button frames and titles fit across status changes and resizes")
        return true
    }

    // MARK: - Check and export

    private static func runBenchmark(
        name: String,
        draw: (CanvasNSView) -> Void,
        expectedAtoms: Int,
        expectedLabels: [String],
        expectedBonds: Int,
        expectedDoubleBonds: Int,
        expectedTripleBonds: Int,
        expectedStereo: [BondStereo],
        expectedLabelsInSVG: [String],
        extraChecks: ((DocumentView) -> [(Bool, String)])?
    ) -> Bool {
        _ = NSApplication.shared
        let canvas = CanvasNSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
        canvas.layoutSubtreeIfNeeded()
        draw(canvas)

        let document = canvas.currentDocument
        let view = DocumentView(document)
        var ok = true

        func check(_ condition: Bool, _ message: @autoclosure () -> String) {
            if !condition {
                print("SMOKE FAIL \(name): \(message())")
                ok = false
            }
        }

        check(view.atoms.count == expectedAtoms, "atoms \(view.atoms.count) expected \(expectedAtoms)")
        check(view.labels == expectedLabels.sorted(), "labels \(view.labels) expected \(expectedLabels.sorted())")
        check(view.bonds.count == expectedBonds, "bonds \(view.bonds.count) expected \(expectedBonds)")
        check(
            view.bonds.filter { $0.order == .double }.count == expectedDoubleBonds,
            "double bonds \(view.bonds.filter { $0.order == .double }.count) expected \(expectedDoubleBonds)"
        )
        check(
            view.bonds.filter { $0.order == .triple }.count == expectedTripleBonds,
            "triple bonds \(view.bonds.filter { $0.order == .triple }.count) expected \(expectedTripleBonds)"
        )
        for bond in view.bonds {
            check(abs(bond.length - 36) < 0.01, "bond length \(bond.length)")
        }
        let stereo = view.bonds.compactMap { $0.stereo == .none ? nil : $0.stereo }
        check(stereo == expectedStereo, "stereo \(stereo) expected \(expectedStereo)")
        for (condition, message) in extraChecks?(view) ?? [] {
            check(condition, message)
        }

        let layout = SchemeAutoLayout.layout(document).layout
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("synthon-smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let slug = name.replacingOccurrences(of: " ", with: "-").lowercased()
        let svgURL = directory.appendingPathComponent("\(slug).svg")
        let pdfURL = directory.appendingPathComponent("\(slug).pdf")
        let pngURL = directory.appendingPathComponent("\(slug).png")

        let svg = SVGExporter.svg(for: document, layout: layout)
        for label in expectedLabelsInSVG {
            check(svg.contains(">\(label)<"), "SVG label \(label)")
        }
        check(svg.contains("Helvetica Neue"), "SVG font")
        guard let pdf = PasteboardExporter.pdfData(document: document, layout: layout),
              let png = PasteboardExporter.pngData(document: document, layout: layout) else {
            print("SMOKE FAIL \(name): export data missing")
            return false
        }
        do {
            try svg.write(to: svgURL, atomically: true, encoding: .utf8)
            try pdf.write(to: pdfURL)
            try png.write(to: pngURL)
        } catch {
            print("SMOKE FAIL \(name): write \(error)")
            return false
        }

        if let provider = CGDataProvider(url: pdfURL as CFURL),
           let pdfDocument = CGPDFDocument(provider) {
            check(pdfDocument.numberOfPages == 1, "PDF pages \(pdfDocument.numberOfPages)")
        } else {
            check(false, "PDF unreadable")
        }

        if let representation = NSBitmapImageRep(data: png) {
            var inkPixels = 0
            let step = 3
            for y in stride(from: 0, to: representation.pixelsHigh, by: step) {
                for x in stride(from: 0, to: representation.pixelsWide, by: step) {
                    guard let color = representation.colorAt(x: x, y: y) else { continue }
                    if color.brightnessComponent < 0.85 { inkPixels += 1 }
                }
            }
            check(inkPixels > 30, "PNG ink pixels \(inkPixels)")
            print("SMOKE \(name): \(view.atoms.count) atoms, \(view.bonds.count) bonds, SVG \(svg.utf8.count) bytes, PDF \(pdf.count) bytes, PNG \(png.count) bytes inkPixels=\(inkPixels)")
        } else {
            check(false, "PNG unreadable")
        }
        return ok
    }
}

// MARK: - Synthetic events

private final class Driver {
    let canvas: CanvasNSView

    init(_ canvas: CanvasNSView) {
        self.canvas = canvas
    }

    func move(_ x: Double, _ y: Double) {
        canvas.mouseMoved(with: mouse(.mouseMoved, NSPoint(x: x, y: y)))
    }

    func move(_ point: Point2D) {
        move(point.x, point.y)
    }

    func click(_ x: Double, _ y: Double) {
        move(x, y)
        canvas.mouseDown(with: mouse(.leftMouseDown, NSPoint(x: x, y: y)))
        canvas.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: x, y: y)))
    }

    func drag(from: Point2D, to: Point2D) {
        move(from)
        canvas.mouseDown(with: mouse(.leftMouseDown, NSPoint(x: from.x, y: from.y)))
        for step in 1...12 {
            let t = Double(step) / 12
            let point = from + (to - from) * t
            canvas.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: point.x, y: point.y)))
        }
        canvas.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: to.x, y: to.y)))
    }

    func type(_ text: String) {
        for character in text {
            press(.letter(character))
        }
    }

    func press(_ key: EditorKey) {
        keyDown(key)
        if case .space = key {
            keyUp(key)
        }
    }

    func flags(_ flags: NSEvent.ModifierFlags) {
        let event = NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56
        )!
        canvas.flagsChanged(with: event)
    }

    func keyDown(_ key: EditorKey) {
        guard let event = keyEvent(key) else { return }
        canvas.keyDown(with: event)
    }

    func keyUp(_ key: EditorKey) {
        guard let event = keyEvent(key, type: .keyUp) else { return }
        canvas.keyUp(with: event)
    }

    private func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
        let location = canvas.convert(point, to: nil)
        return NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: type == .leftMouseDragged ? 0 : 1,
            pressure: type == .mouseMoved ? 0 : 1
        )!
    }

    private func keyEvent(_ key: EditorKey, type: NSEvent.EventType = .keyDown) -> NSEvent? {
        guard let code = keyCode(key) else { return nil }
        let characters: String
        switch key {
        case .letter(let character): characters = String(character)
        case .digit(let digit): characters = String(digit)
        case .space: characters = " "
        case .equals: characters = "="
        case .hash: characters = "#"
        case .returnKey: characters = "\r"
        case .escape: characters = "\u{1b}"
        case .backspace, .forwardDelete: characters = "\u{7f}"
        case .comma: characters = ","
        case .period: characters = "."
        default: characters = ""
        }
        return NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: code
        )
    }

    private func keyCode(_ key: EditorKey) -> UInt16? {
        switch key {
        case .letter(let character):
            let map: [Character: UInt16] = [
                "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4,
                "i": 34, "j": 38, "k": 40, "l": 37, "m": 46, "n": 45, "o": 31,
                "p": 35, "q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9,
                "w": 13, "x": 7, "y": 16, "z": 6
            ]
            return map[Character(character.lowercased())]
        case .digit(let digit):
            return [0: 29, 1: 18, 2: 19, 3: 20, 4: 21, 5: 23, 6: 22, 7: 26, 8: 28, 9: 25][digit]
        case .space: return 49
        case .minus: return 27
        case .equals: return 24
        case .hash: return 20
        case .returnKey: return 36
        case .escape: return 53
        case .backspace: return 51
        case .forwardDelete: return 117
        case .tab: return 48
        case .arrowLeft: return 123
        case .arrowRight: return 124
        case .arrowDown: return 125
        case .arrowUp: return 126
        case .comma: return 43
        case .period: return 47
        }
    }
}

// MARK: - Document inspection

private struct AtomRow {
    var atom: Atom
    var point: Point2D
    var degree: Int
}

private struct BondRow {
    var a: AtomID
    var b: AtomID
    var order: BondOrder
    var stereo: BondStereo
    var length: Double
}

private struct DocumentView {
    var atoms: [AtomRow] = []
    var bonds: [BondRow] = []

    init(_ document: Document) {
        for molecule in document.molecules {
            atoms.append(contentsOf: molecule.atoms.map { atom in
                AtomRow(
                    atom: atom,
                    point: molecule.worldPosition(of: atom),
                    degree: molecule.degree(of: atom.id)
                )
            })
            bonds.append(contentsOf: molecule.bonds.compactMap { bond in
                guard let a = molecule.worldPosition(of: bond.a),
                      let b = molecule.worldPosition(of: bond.b) else { return nil }
                return BondRow(
                    a: bond.a,
                    b: bond.b,
                    order: bond.order,
                    stereo: bond.stereo,
                    length: a.distance(to: b)
                )
            })
        }
    }

    var labels: [String] {
        atoms
            .filter { ($0.atom.tokens?.joined() ?? "C") != "C" }
            .map { "\($0.atom.tokens?.joined() ?? "C"):\($0.degree)" }
            .sorted()
    }
}
