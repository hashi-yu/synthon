import Foundation
import SynthonCore

final class CoreBehaviorChecks {
    let report = TestReporter()

    func runAll() -> Int32 {
        report.run("closed loop enters benzene radial session and all eight directions") {
            try self.closedLoopAndDirections()
        }
        report.run("fused ring lands outside the existing ring") {
            try self.fusedRingPlacement()
        }
        report.run("continuous chain builds a 120-degree zig-zag and closes magnetically") {
            try self.chainAndClosure()
        }
        report.run("transverse slash cuts a bond and splits the molecule") {
            try self.cutAndSplit()
        }
        report.run("scribble inside a six-ring aromatizes and toggles back") {
            try self.aromatizeToggle()
        }
        report.run("radial flick tables match the specification") {
            try self.radialTables()
        }
        report.run("reaction inherits lineages and diff detects a product edit") {
            try self.reactionLineageAndDiff()
        }
        report.run("scheme auto layout expands arrows and shifts downstream molecules") {
            try self.schemeLayout()
        }
        report.run("element labels format implicit hydrogens by direction") {
            try self.elementLabels()
        }
        report.run("Suzuki demo exports well-formed ACS SVG") {
            try self.svgExport()
        }
        return report.finish()
    }

    private func closedLoopAndDirections() throws {
        let center = Point2D(x: 120, y: 80)
        let polygon = RingGeometry.standalonePolygon(center: center, size: 6)
        let loop = polygon + [polygon[0]]

        switch StrokeClassifier.classify(loop, in: Document()) {
        case .loop(let detectedCenter, let radius):
            try report.close(detectedCenter.x, center.x, accuracy: 1, "loop center x")
            try report.close(detectedCenter.y, center.y, accuracy: 1, "loop center y")
            try report.close(radius, 36, accuracy: 2, "loop radius")
        default:
            try report.check(false, "expected closed loop classification")
        }

        var session = RingRadialSession(anchor: center)
        try report.close(session.deadzoneRadius, 28, accuracy: 0, "deadzone")
        try report.equal(session.selected, .benzene, "center defaults to benzene")
        try report.equal(session.resolve(at: center), .benzene, "center resolves to benzene")
        try report.equal(session.resolve(at: center + Point2D(x: 3, y: 2)), .benzene, "inside deadzone resolves to benzene")

        let directions: [(Double, RingChoice)] = [
            (225, .ring(3)), (270, .ring(4)), (315, .ring(5)), (0, .ring(6)),
            (45, .ring(7)), (90, .ring(8)), (135, .ring(9)), (180, .cancel)
        ]
        for (angle, expected) in directions {
            let cursor = center + Point2D(
                x: cos(angle * .pi / 180),
                y: sin(angle * .pi / 180)
            ) * 60
            try report.equal(session.resolve(at: cursor), expected, "direction at \(angle) degrees")
        }

        session.adjustWheel(by: 4)
        try report.equal(session.selected, .ring(10), "wheel to 10")
        session.update(cursor: center)
        try report.equal(session.selected, .ring(10), "wheel size survives centre update")
        session.adjustWheel(by: 10)
        try report.equal(session.selected, .ring(16), "wheel clamps at 16")
        session.adjustWheel(by: -30)
        try report.equal(session.selected, .ring(3), "wheel clamps at 3")
    }

    private func fusedRingPlacement() throws {
        var document = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        var molecule = document.molecules[0]
        let oldRing = molecule.sixMemberedRings()[0]
        let oldPolygon = molecule.worldPolygon(oldRing)
        let oldCenter = Point2D.centroid(of: oldPolygon)
        let oldAtomIDs = Set(molecule.atoms.map(\.id))
        let sharedBond = molecule.bonds[0]
        guard let a = molecule.worldPosition(of: sharedBond.a),
              let b = molecule.worldPosition(of: sharedBond.b) else {
            throw CheckFailure("shared bond endpoints missing")
        }
        let midpoint = Point2D.midpoint(a, b)

        document = DocumentEngine.addRing(
            document,
            at: .zero,
            size: 6,
            attachment: .fused(bond: sharedBond.id)
        )
        molecule = document.molecules[0]
        try report.equal(molecule.atoms.count, 10, "fused ring atom count")
        try report.equal(molecule.bonds.count, 11, "fused ring bond count")
        try report.equal(molecule.sixMemberedRings().count, 2, "two six-membered rings")

        let newAtoms = molecule.atoms.filter { !oldAtomIDs.contains($0.id) }
        try report.equal(newAtoms.count, 4, "new fused atoms")
        for atom in newAtoms {
            let world = molecule.worldPosition(of: atom)
            try report.check(
                !Point2D.pointInPolygon(world, oldPolygon),
                "fused ring folded inward"
            )
        }

        guard let newRing = molecule.sixMemberedRings().first(where: {
            !Set($0).isSubset(of: Set(oldRing))
        }) else {
            throw CheckFailure("expected a new six-membered ring")
        }
        let newCenter = Point2D.centroid(of: molecule.worldPolygon(newRing))
        try report.greater(
            (newCenter - midpoint).dot(midpoint - oldCenter),
            0,
            "new ring must sit on the outward side"
        )
    }

    private func chainAndClosure() throws {
        let step = Point2D(x: 36 * cos(Double.pi / 6), y: -18)
        let zigzag = [
            Point2D(x: 0, y: 0),
            step,
            Point2D(x: step.x * 2, y: 0),
            Point2D(x: step.x * 3, y: -18),
            Point2D(x: step.x * 4, y: 0)
        ]
        let chainDocument = DocumentEngine.addChain(Document(), points: zigzag)
        try report.equal(chainDocument.molecules.count, 1, "one chain molecule")
        try report.equal(chainDocument.molecules[0].atoms.count, 5, "five chain atoms")
        try report.equal(chainDocument.molecules[0].bonds.count, 4, "four chain bonds")

        let atoms = chainDocument.molecules[0].atoms
        for index in 0..<(atoms.count - 2) {
            let first = atoms[index + 1].localPosition - atoms[index].localPosition
            let second = atoms[index + 2].localPosition - atoms[index + 1].localPosition
            let exterior = Point2D.angleBetween(first, second) * 180 / .pi
            try report.close(exterior, 60, accuracy: 0.5, "120-degree interior angle")
        }

        let hexagon = RingGeometry.standalonePolygon(center: Point2D(x: 200, y: 0), size: 6)
        let closing = hexagon + [hexagon[0] + Point2D(x: 4, y: 2)]
        let ringDocument = DocumentEngine.addChain(Document(), points: closing)
        try report.equal(ringDocument.molecules[0].atoms.count, 6, "magnetic closure atom count")
        try report.equal(ringDocument.molecules[0].bonds.count, 6, "magnetic closure bond count")
        try report.equal(ringDocument.molecules[0].sixMemberedRings().count, 1, "closed ring detected")

        let freehand = [
            Point2D(x: 0, y: 0), Point2D(x: 18, y: -9), Point2D(x: 36, y: 0),
            Point2D(x: 54, y: -9), Point2D(x: 72, y: 0), Point2D(x: 90, y: -9),
            Point2D(x: 108, y: 0)
        ]
        switch StrokeClassifier.classify(freehand, in: Document()) {
        case .chain(let magnetized):
            try report.check(magnetized.count >= 4, "magnetized chain vertex count")
            for index in 0..<(magnetized.count - 1) {
                let delta = magnetized[index + 1] - magnetized[index]
                let snapped = (delta.angle / (Double.pi / 6)).rounded() * (Double.pi / 6)
                try report.close(delta.angle, snapped, accuracy: 1e-6, "segment angle snaps to 30 degrees")
            }
        default:
            try report.check(false, "expected a magnetized chain")
        }
    }

    private func cutAndSplit() throws {
        let line = [
            Point2D(x: 0, y: 0), Point2D(x: 36, y: 0), Point2D(x: 72, y: 0),
            Point2D(x: 108, y: 0), Point2D(x: 144, y: 0), Point2D(x: 180, y: 0)
        ]
        let document = DocumentEngine.addChain(Document(), points: line)
        let molecule = document.molecules[0]
        let targetBond = molecule.bonds[2]
        guard let a = molecule.worldPosition(of: targetBond.a),
              let b = molecule.worldPosition(of: targetBond.b) else {
            throw CheckFailure("target bond endpoints missing")
        }
        let midpoint = Point2D.midpoint(a, b)
        let slash = [midpoint + Point2D(x: 0, y: -30), midpoint + Point2D(x: 0, y: 30)]

        switch StrokeClassifier.classify(slash, in: document) {
        case .cut(let bonds):
            try report.equal(bonds, [targetBond.id], "slash hits the target bond")
        default:
            try report.check(false, "expected transverse cut classification")
        }

        let cut = DocumentEngine.cut(document, bonds: [targetBond.id])
        try report.equal(cut.molecules.count, 2, "cut splits into two molecules")
        try report.equal(cut.molecules.map(\.atoms.count).sorted(), [3, 3], "component atom counts")
        try report.check(cut.molecules.allSatisfy { $0.bonds.count == 2 }, "component bond counts")
        try report.check(
            !cut.molecules.contains { $0.bond(targetBond.id) != nil },
            "cut bond removed"
        )
    }

    private func aromatizeToggle() throws {
        let document = DocumentEngine.addRing(Document(), at: .zero, size: 6)
        let ring = document.molecules[0].sixMemberedRings()[0]
        let scribble = [
            Point2D(x: -12, y: 8), Point2D(x: 0, y: -14), Point2D(x: 12, y: 10),
            Point2D(x: -4, y: -2), Point2D(x: 12, y: 6)
        ]

        switch StrokeClassifier.classify(scribble, in: document) {
        case .aromatize(let detected):
            try report.equal(Set(detected), Set(ring), "scribble detects the six-ring")
        default:
            try report.check(false, "expected inside-ring scribble to aromatize")
        }

        let aromatic = DocumentEngine.aromatize(document, ring: ring)
        try report.equal(
            aromatic.molecules[0].bonds.filter { $0.order == .double }.count,
            3,
            "three aromatic double bonds"
        )
        let aliphatic = DocumentEngine.aromatize(aromatic, ring: ring)
        try report.equal(
            aliphatic.molecules[0].bonds.filter { $0.order == .double }.count,
            0,
            "second aromatize toggles back"
        )
    }

    private func radialTables() throws {
        let atomMenu = RadialFlickMenu(context: .atom(AtomID()))
        try report.close(atomMenu.deadzoneRadius, 24, accuracy: 0, "radial deadzone")
        try report.equal(labels(atomMenu), [
            .nw: "CO2Et", .n: "O", .ne: "N", .e: "Ph",
            .se: "NBoc", .s: "Delete", .sw: "OTBS", .w: "Cl"
        ], "atom menu labels")
        try report.equal(
            action(atomMenu, .n),
            RadialAction.setAtom(.element(.O)),
            "atom north sets oxygen"
        )

        let bondMenu = RadialFlickMenu(context: .bond(BondID()))
        try report.equal(labels(bondMenu), [
            .nw: "Fuse 5", .n: "Double", .ne: "Triple", .e: "Fuse 6",
            .se: "Fuse Benzene", .s: "Cut", .sw: "Dash", .w: "Wedge"
        ], "bond menu labels")
        try report.equal(action(bondMenu, .se), RadialAction.fuseBenzene, "bond south-east fuses benzene")
        try report.equal(action(bondMenu, .s), RadialAction.cutBond, "bond south cuts")

        let emptyMenu = RadialFlickMenu(context: .empty)
        try report.equal(labels(emptyMenu), [
            .nw: "Clear Selection", .n: "Benzene", .ne: "6-ring", .e: "Reaction Arrow",
            .se: "5-ring", .s: "3-ring", .sw: "4-ring", .w: "7-ring"
        ], "empty menu labels")
        try report.equal(action(emptyMenu, .e), RadialAction.reactionArrow, "empty east inserts arrow")

        let anchor = Point2D(x: 50, y: 50)
        try report.check(
            emptyMenu.slice(for: anchor + Point2D(x: 12, y: 0), anchor: anchor) == nil,
            "deadzone has no slice"
        )
        try report.equal(
            emptyMenu.slice(for: anchor + Point2D(x: 30, y: 0), anchor: anchor)?.direction,
            RadialDirection.e,
            "east slice"
        )
    }

    private func reactionLineageAndDiff() throws {
        let sourceDocument = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        let source = sourceDocument.molecules[0]
        let created = DocumentEngine.createReactionStep(
            sourceDocument,
            from: source.id,
            reagentTop: "Pd(PPh3)4",
            reagentBottom: "K2CO3"
        )
        let document = created.document
        try report.equal(document.molecules.count, 2, "source and product")
        try report.equal(document.arrows.count, 1, "one reaction arrow")

        guard let product = document.molecule(document.arrows[0].product) else {
            throw CheckFailure("product molecule missing")
        }
        try report.equal(
            Set(product.atoms.map(\.lineage)),
            Set(source.atoms.map(\.lineage)),
            "lineages preserved"
        )
        try report.greater(product.boundingBox.minX, source.boundingBox.maxX, "product sits downstream")

        let initialDiff = ReactionDiff.compare(source: source, product: product)
        try report.check(initialDiff.isEmpty, "unmodified clone has no diff")

        let editedAtom = product.atoms[0]
        let editedDocument = DocumentEngine.setAtomKind(
            document,
            atom: editedAtom.id,
            kind: .element(.O)
        )
        guard let editedProduct = editedDocument.molecule(product.id) else {
            throw CheckFailure("edited product missing")
        }
        let diff = ReactionDiff.compare(source: source, product: editedProduct)
        try report.check(!diff.isEmpty, "edit produces a diff")
        try report.check(diff.changed.contains(editedAtom.lineage), "edited lineage marked changed")
    }

    private func schemeLayout() throws {
        let sourceDocument = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        let sourceID = sourceDocument.molecules[0].id
        let created = DocumentEngine.createReactionStep(
            sourceDocument,
            from: sourceID,
            reagentTop: "",
            reagentBottom: ""
        )
        var document = created.document
        guard let arrowID = created.arrow else { throw CheckFailure("arrow missing") }
        let initialLayout = SchemeAutoLayout.layout(document).layout
        guard let initialArrow = initialLayout.arrows[arrowID] else {
            throw CheckFailure("initial arrow geometry missing")
        }
        try report.close(
            initialArrow.length,
            SchemeAutoLayout.minArrowLength,
            accuracy: 0.001,
            "minimum arrow length"
        )

        let productID = document.arrows[0].product
        guard let initialProduct = document.molecule(productID) else {
            throw CheckFailure("product missing")
        }
        let localPositions = initialProduct.atoms.map(\.localPosition)
        let initialMinX = initialProduct.boundingBox.minX

        let longReagent = "K2CO3 (3 equiv) and Pd(PPh3)4"
        document = DocumentEngine.updateReagents(
            document,
            arrow: arrowID,
            top: "",
            bottom: longReagent
        )
        let updatedLayout = SchemeAutoLayout.layout(document).layout
        guard let updatedArrow = updatedLayout.arrows[arrowID] else {
            throw CheckFailure("updated arrow geometry missing")
        }
        try report.close(
            updatedArrow.length,
            SchemeAutoLayout.textWidth(longReagent) + SchemeAutoLayout.reagentPadding,
            accuracy: 0.001,
            "arrow expands with reagent width"
        )
        try report.greater(updatedArrow.length, initialArrow.length, "long reagent grows the arrow")

        guard let updatedProduct = document.molecule(productID) else {
            throw CheckFailure("updated product missing")
        }
        try report.greater(updatedProduct.boundingBox.minX, initialMinX, "downstream molecule shifts right")
        try report.close(
            updatedProduct.boundingBox.minX,
            updatedArrow.end.x + 44,
            accuracy: 0.5,
            "product sits after the arrow"
        )
        try report.equal(updatedProduct.atoms.map(\.localPosition), localPositions, "local atom coordinates untouched")
        try report.close(
            updatedProduct.boundingBox.midY,
            updatedArrow.start.y,
            accuracy: 0.5,
            "product vertically centred on the arrow"
        )
        try report.equal(updatedLayout.compoundNumbers[sourceID], 1, "source is compound 1")
        try report.equal(updatedLayout.compoundNumbers[productID], 2, "product is compound 2")
    }

    private func elementLabels() throws {
        let carbonLeft = Atom(kind: .element(.C), localPosition: Point2D(x: -36, y: 0))
        let carbonRight = Atom(kind: .element(.C), localPosition: Point2D(x: 36, y: 0))
        let oxygen = Atom(kind: .element(.O), localPosition: .zero)
        let leftMolecule = Molecule(
            atoms: [oxygen, carbonLeft],
            bonds: [Bond(a: oxygen.id, b: carbonLeft.id)]
        )
        try report.equal(leftMolecule.displayLabel(for: oxygen.id), "OH", "oxygen to the right of bond")

        let rightMolecule = Molecule(
            atoms: [oxygen, carbonRight],
            bonds: [Bond(a: oxygen.id, b: carbonRight.id)]
        )
        try report.equal(rightMolecule.displayLabel(for: oxygen.id), "HO", "oxygen to the left of bond")

        let nitrogen = Atom(kind: .element(.N), localPosition: .zero)
        let nLeft = Molecule(
            atoms: [nitrogen, carbonLeft],
            bonds: [Bond(a: nitrogen.id, b: carbonLeft.id)]
        )
        try report.equal(nLeft.displayLabel(for: nitrogen.id), "NH2", "NH2 formatting")
        let nRight = Molecule(
            atoms: [nitrogen, carbonRight],
            bonds: [Bond(a: nitrogen.id, b: carbonRight.id)]
        )
        try report.equal(nRight.displayLabel(for: nitrogen.id), "H2N", "H2N formatting")

        try report.equal(leftMolecule.displayLabel(for: carbonLeft.id), "", "bonded carbon label hidden")
        let isolated = Molecule(atoms: [Atom(kind: .element(.C), localPosition: .zero)])
        try report.equal(isolated.displayLabel(for: isolated.atoms[0].id), "CH4", "isolated carbon shows methane")
    }

    private func svgExport() throws {
        let document = DemoScheme.makeSuzukiDemo()
        try report.equal(document.molecules.count, 2, "demo molecule count")
        try report.equal(document.arrows.count, 1, "demo arrow count")
        let layout = SchemeAutoLayout.layout(document).layout
        let svg = SVGExporter.svg(for: document, layout: layout)

        try report.check(svg.hasPrefix("<?xml"), "SVG has XML declaration")
        try report.check(svg.contains("<svg"), "SVG root")
        try report.check(svg.contains("<line"), "SVG bonds")
        try report.check(svg.contains("<polygon"), "SVG arrowhead")
        try report.check(svg.contains("<text"), "SVG labels")
        try report.check(svg.contains("Helvetica Neue"), "ACS font")
        try report.check(svg.contains(DemoScheme.reagentTop), "top reagent exported")
        try report.check(svg.contains("K2CO3"), "bottom reagent exported")
        try report.check(svg.contains("Synthon"), "Synthon metadata")
        try report.check(svg.contains("</svg>"), "SVG closes")
        try report.greater(Double(svg.count), 1000, "SVG is non-empty")

        let parser = XMLParser(data: Data(svg.utf8))
        try report.check(parser.parse(), "SVG is well-formed XML: \(parser.parserError?.localizedDescription ?? "unknown error")")
    }

    private func labels(_ menu: RadialFlickMenu) -> [RadialDirection: String] {
        Dictionary(uniqueKeysWithValues: menu.slices.map { ($0.direction, $0.label) })
    }

    private func action(_ menu: RadialFlickMenu, _ direction: RadialDirection) -> RadialAction? {
        menu.slices.first { $0.direction == direction }?.action
    }
}
