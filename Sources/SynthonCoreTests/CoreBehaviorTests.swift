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
        report.run("empty-canvas bond preserves existing molecules") {
            try self.emptyClickPreservesDocument()
        }
        report.run("outward drag from a terminal atom does not cut its bond") {
            try self.terminalAtomOutwardDrag()
        }
        report.run("axis-aligned chains stay inside the SVG viewBox") {
            try self.axisAlignedSVGBounds()
        }
        report.run("straight out-and-back stroke is not a loop") {
            try self.straightOutAndBack()
        }
        report.run("ring radial wheel starts from selection and directions override it") {
            try self.ringRadialWheelOverride()
        }
        report.run("tracing a bond backwards still classifies as a trace") {
            try self.backwardsBondTrace()
        }
        report.run("cyclohexene aromatizes to three alternating double bonds") {
            try self.cyclohexeneAromatization()
        }
        report.run("benzene fused on a double bond has no adjacent double bonds") {
            try self.benzeneFusionPhase()
        }
        report.run("reagent arrow grows past the text width") {
            try self.reagentArrowWidth()
        }
        report.run("chain joining another molecule merges instead of duplicating atoms") {
            try self.chainMergesMolecules()
        }
        report.run("stereo edits enforce single bonds and order edits clear stereo") {
            try self.stereoAndOrderRules()
        }
        report.run("short straight drags make exactly one bond") {
            try self.shortDragsMakeOneBond()
        }
        report.run("long straight drag makes an alternating 120-degree zig-zag") {
            try self.longDragZigzag()
        }
        report.run("curving arc over a bond previews a forming loop, never a cut") {
            try self.curvingArcFormsLoop()
        }
        report.run("closing a loop on an atom attaches a ring to that atom") {
            try self.loopAttachesToAtom()
        }
        report.run("clicking an atom sprouts one bond at the ideal 120-degree direction") {
            try self.atomClickSproutsIdealBond()
        }
        report.run("rough benzene circle with a start bounce and 42pt gap classifies as a loop") {
            try self.roughBenzeneCircleCloses()
        }
        report.run("self-intersecting loop crossing near the end segment classifies as a loop") {
            try self.selfIntersectingLoopNearEnd()
        }
        report.run("open 240-degree arc previews a forming loop instead of crashing") {
            try self.openArcPreviewsFormingLoop()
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
            RadialAction.setAtom(["O"]),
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
        let editedDocument = DocumentEngine.setAtomTokens(
            document,
            atom: editedAtom.id,
            tokens: ["O"]
        )
        guard let editedProduct = editedDocument.molecule(product.id) else {
            throw CheckFailure("edited product missing")
        }
        let diff = ReactionDiff.compare(source: source, product: editedProduct)
        try report.check(!diff.isEmpty, "edit produces a diff")
        try report.check(diff.changed.contains(editedAtom.lineage), "edited lineage marked changed")

        guard let productBond = product.bonds.first(where: { $0.order == .single }) else {
            throw CheckFailure("expected a single bond in the product")
        }
        let orderEdited = DocumentEngine.setBondOrder(
            document,
            bond: productBond.id,
            order: .double
        )
        guard let orderEditedProduct = orderEdited.molecule(product.id) else {
            throw CheckFailure("order-edited product missing")
        }
        let bondDiff = ReactionDiff.compare(source: source, product: orderEditedProduct)
        try report.check(
            bondDiff.changedBonds.contains(productBond.lineage),
            "changed bond lineage is reported"
        )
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
        let carbonLeft = Atom(localPosition: Point2D(x: -36, y: 0))
        let carbonRight = Atom(localPosition: Point2D(x: 36, y: 0))
        let oxygen = Atom(tokens: ["O"], localPosition: .zero)
        let leftMolecule = Molecule(
            atoms: [oxygen, carbonLeft],
            bonds: [Bond(a: oxygen.id, b: carbonLeft.id)]
        )
        try report.equal(leftMolecule.labelText(for: oxygen.id), "OH", "oxygen left of its neighbour")

        let rightMolecule = Molecule(
            atoms: [oxygen, carbonRight],
            bonds: [Bond(a: oxygen.id, b: carbonRight.id)]
        )
        try report.equal(rightMolecule.labelText(for: oxygen.id), "HO", "oxygen reverses when its neighbour is to the right")

        let nitrogen = Atom(tokens: ["N"], localPosition: .zero)
        let nLeft = Molecule(
            atoms: [nitrogen, carbonLeft],
            bonds: [Bond(a: nitrogen.id, b: carbonLeft.id)]
        )
        try report.equal(nLeft.labelText(for: nitrogen.id), "NH2", "NH2 formatting")
        let nRight = Molecule(
            atoms: [nitrogen, carbonRight],
            bonds: [Bond(a: nitrogen.id, b: carbonRight.id)]
        )
        try report.equal(nRight.labelText(for: nitrogen.id), "H2N", "H2N formatting")

        try report.equal(leftMolecule.labelText(for: carbonLeft.id), "", "bonded carbon label hidden")
        let isolated = Molecule(atoms: [Atom(localPosition: .zero)])
        try report.equal(isolated.labelText(for: isolated.atoms[0].id), "", "bare carbon has no label")

        let rightLayout = try unwrap(rightMolecule.labelLayout(for: oxygen.id), "right layout")
        try report.equal(rightLayout.reversed, true, "right neighbour reverses the groups")
        try report.equal(rightLayout.anchor, rightLayout.groups.count - 1, "reversed anchor is the last group")
        let leftLayout = try unwrap(leftMolecule.labelLayout(for: oxygen.id), "left layout")
        try report.equal(leftLayout.reversed, false, "left neighbour keeps the group order")
        try report.equal(leftLayout.anchor, 0, "unreversed anchor is the first group")

        let methylEther = Atom(tokens: ["O", "Me"], localPosition: .zero)
        let etherRight = Molecule(
            atoms: [methylEther, carbonRight],
            bonds: [Bond(a: methylEther.id, b: carbonRight.id)]
        )
        let etherLayout = try unwrap(etherRight.labelLayout(for: methylEther.id), "OMe layout")
        try report.equal(etherLayout.groups.map(\.text), ["Me", "O"], "OMe reverses to MeO")
        try report.equal(etherLayout.anchor, 1, "MeO anchors on Me")

        let ester = Atom(tokens: ["C", "O", "2", "Et"], localPosition: .zero)
        let esterMolecule = Molecule(atoms: [ester, carbonRight], bonds: [Bond(a: ester.id, b: carbonRight.id)])
        let esterLayout = try unwrap(esterMolecule.labelLayout(for: ester.id), "ester layout")
        try report.equal(
            esterLayout.groups.map { $0.text + $0.sub },
            ["Et", "O2", "C"],
            "CO2Et reverses to EtO2C with a subscript"
        )

        let over = Atom(tokens: ["O"], localPosition: .zero)
        let overA = Atom(localPosition: Point2D(x: -36, y: 0))
        let overB = Atom(localPosition: Point2D(x: 36, y: 0))
        let overValent = Molecule(
            atoms: [over, overA, overB],
            bonds: [
                Bond(a: over.id, b: overA.id, order: .double),
                Bond(a: over.id, b: overB.id, order: .double)
            ]
        )
        let overLayout = try unwrap(overValent.labelLayout(for: over.id), "over-valent layout")
        try report.equal(overLayout.isOverValent, true, "O with two double bonds is red")
    }

    private func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure("\(message) missing") }
        return value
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

    private func emptyClickPreservesDocument() throws {
        let original = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        let updated = DocumentEngine.addStandardBond(original, at: Point2D(x: 300, y: 300))
        try report.equal(updated.molecules.count, 2, "empty click adds a molecule")
        try report.equal(updated.molecules[0].atoms.count, 6, "existing ring atoms preserved")
        try report.equal(updated.molecules[0].bonds.count, 6, "existing ring bonds preserved")
        try report.equal(updated.molecules[1].atoms.count, 2, "new standard bond atoms")
        try report.equal(updated.molecules[1].bonds.count, 1, "new standard bond")
    }

    private func terminalAtomOutwardDrag() throws {
        let document = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        let stroke = [Point2D(x: 0, y: 0), Point2D(x: 18, y: -36)]
        switch StrokeClassifier.classify(stroke, in: document) {
        case .cut(let bonds):
            try report.check(false, "outward drag cut \(bonds.count) bond(s)")
        default:
            try report.check(true, "outward drag did not cut")
        }
    }

    private func axisAlignedSVGBounds() throws {
        try assertSVGEnclosesBonds(points: [Point2D(x: 100, y: -400), Point2D(x: 100, y: 400)])
        try assertSVGEnclosesBonds(points: [Point2D(x: -400, y: 60), Point2D(x: 900, y: 60)])
    }

    private func assertSVGEnclosesBonds(points: [Point2D]) throws {
        let document = DocumentEngine.addChain(Document(), points: points)
        let svg = SVGExporter.svg(for: document)
        guard let viewBox = svgViewBox(svg) else { throw CheckFailure("viewBox missing") }
        let lines = svgLines(svg)
        try report.check(!lines.isEmpty, "axis-aligned chain draws bonds")
        let maxX = viewBox.minX + viewBox.width
        let maxY = viewBox.minY + viewBox.height
        for line in lines {
            try report.check(line.x1 >= viewBox.minX && line.x1 <= maxX, "x1 inside viewBox")
            try report.check(line.x2 >= viewBox.minX && line.x2 <= maxX, "x2 inside viewBox")
            try report.check(line.y1 >= viewBox.minY && line.y1 <= maxY, "y1 inside viewBox")
            try report.check(line.y2 >= viewBox.minY && line.y2 <= maxY, "y2 inside viewBox")
        }
    }

    private func straightOutAndBack() throws {
        var points: [Point2D] = []
        for x in stride(from: 0.0, through: 100.0, by: 5.0) {
            points.append(Point2D(x: x, y: 0))
        }
        for x in stride(from: 100.0, through: 0.0, by: -5.0) {
            points.append(Point2D(x: x, y: 0))
        }
        switch StrokeClassifier.classify(points, in: Document()) {
        case .loop:
            try report.check(false, "straight out-and-back stroke reported a loop")
        default:
            try report.check(true, "straight out-and-back stroke is not a loop")
        }
    }

    private func ringRadialWheelOverride() throws {
        let center = Point2D(x: 100, y: 100)
        var session = RingRadialSession(anchor: center)
        session.adjustWheel(by: 4)
        try report.equal(session.selected, .ring(10), "wheel starts from the current selection")
        session.update(cursor: center + Point2D(x: 60, y: 0))
        try report.equal(session.selected, .ring(6), "east direction overrides the wheel size")
        session.update(cursor: center + Point2D(x: -60, y: 0))
        try report.equal(session.selected, .cancel, "west direction cancels after the wheel")

        var fromNine = RingRadialSession(anchor: center)
        fromNine.selected = .ring(9)
        fromNine.adjustWheel(by: 1)
        try report.equal(fromNine.selected, .ring(10), "wheel adds to a non-default selection")

        var wheelAtCenter = RingRadialSession(anchor: center)
        wheelAtCenter.adjustWheel(by: 3)
        wheelAtCenter.update(cursor: center)
        try report.equal(wheelAtCenter.selected, .ring(9), "wheel size survives the centre deadzone")
    }

    private func backwardsBondTrace() throws {
        let document = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        let bond = document.molecules[0].bonds[0]
        let stroke = [
            Point2D(x: 36, y: 0),
            Point2D(x: 18, y: 0),
            Point2D(x: 0, y: 0)
        ]
        switch StrokeClassifier.classify(stroke, in: document) {
        case .trace(let traced):
            try report.equal(traced, bond.id, "backwards trace finds the bond")
        default:
            try report.check(false, "expected backwards trace classification")
        }
    }

    private func cyclohexeneAromatization() throws {
        var document = DocumentEngine.addRing(Document(), at: .zero, size: 6)
        let ring = document.molecules[0].sixMemberedRings()[0]
        let target = ringBonds(document.molecules[0], ring)[1]
        document = DocumentEngine.setBondOrder(document, bond: target.id, order: .double)

        let aromatized = DocumentEngine.aromatize(document, ring: ring)
        let molecule = aromatized.molecules[0]
        let orders = ringBonds(molecule, ring).map(\.order)
        try report.equal(orders.filter { $0 == .double }.count, 3, "cyclohexene gains two double bonds")
        try report.equal(orders[1], .double, "existing double bond phase is respected")
        try assertNoAdjacentDoubles(orders)

        let aliphatic = DocumentEngine.aromatize(aromatized, ring: ring)
        try report.equal(
            ringBonds(aliphatic.molecules[0], ring).filter { $0.order == .double }.count,
            0,
            "a second aromatize toggles back to all single bonds"
        )
    }

    private func benzeneFusionPhase() throws {
        var document = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        let original = document.molecules[0]
        let oldRing = original.sixMemberedRings()[0]
        let oldSet = Set(oldRing)
        guard let shared = ringBonds(original, oldRing).first(where: { $0.order == .double }) else {
            throw CheckFailure("expected a double bond in the aromatic ring")
        }

        document = DocumentEngine.addRing(
            document,
            at: .zero,
            size: 6,
            aromatic: true,
            attachment: .fused(bond: shared.id)
        )
        let fused = document.molecules[0]
        for ring in fused.sixMemberedRings() {
            try assertNoAdjacentDoubles(ringBonds(fused, ring).map(\.order))
        }

        guard let newRing = fused.sixMemberedRings().first(where: { !Set($0).isSubset(of: oldSet) }) else {
            throw CheckFailure("expected a new fused ring")
        }
        let bonds = ringBonds(fused, newRing)
        guard let sharedIndex = bonds.firstIndex(where: { $0.id == shared.id }) else {
            throw CheckFailure("shared bond missing from the fused ring")
        }
        let previous = bonds[(sharedIndex + bonds.count - 1) % bonds.count]
        let next = bonds[(sharedIndex + 1) % bonds.count]
        try report.equal(previous.order, .single, "bond before the shared double is single")
        try report.equal(next.order, .single, "bond after the shared double is single")
    }

    private func reagentArrowWidth() throws {
        let top = "Pd(PPh3)4, K2CO3"
        let bottom = "K2CO3, 80 °C"
        let expected = max(
            SchemeAutoLayout.minArrowLength,
            SchemeAutoLayout.textWidth(top) + SchemeAutoLayout.reagentPadding,
            SchemeAutoLayout.textWidth(bottom) + SchemeAutoLayout.reagentPadding
        )
        try report.close(
            SchemeAutoLayout.arrowLength(top: top, bottom: bottom),
            expected,
            accuracy: 0.001,
            "arrow length covers the widest reagent"
        )
        try report.check(
            SchemeAutoLayout.arrowLength(top: top, bottom: bottom) >= SchemeAutoLayout.textWidth(top),
            "arrow is at least as wide as its text"
        )

        let source = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        let created = DocumentEngine.createReactionStep(
            source,
            from: source.molecules[0].id,
            reagentTop: top,
            reagentBottom: bottom
        )
        guard let arrowID = created.arrow,
              let geometry = SchemeAutoLayout.layout(created.document).layout.arrows[arrowID] else {
            throw CheckFailure("reaction arrow geometry missing")
        }
        try report.check(geometry.length >= SchemeAutoLayout.textWidth(top), "laid-out arrow covers the text")
        try report.check(geometry.length >= 92, "laid-out arrow keeps the minimum length")
    }

    private func chainMergesMolecules() throws {
        let first = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        let two = DocumentEngine.addChain(
            first,
            points: [Point2D(x: 108, y: 0), Point2D(x: 144, y: 0)]
        )
        try report.equal(two.molecules.count, 2, "two separate chains")
        let merged = DocumentEngine.addChain(
            two,
            points: [Point2D(x: 36, y: 0), Point2D(x: 108, y: 0)]
        )
        try report.equal(merged.molecules.count, 1, "chains merge into one molecule")
        try report.equal(merged.molecules[0].atoms.count, 4, "no duplicate atoms at the join")
        let molecule = merged.molecules[0]
        let positions = molecule.atoms.map { molecule.worldPosition(of: $0) }
        for i in positions.indices {
            for j in (i + 1)..<positions.count {
                try report.check(
                    positions[i].distance(to: positions[j]) > 1,
                    "atoms do not stack at the same coordinate"
                )
            }
        }
    }

    private func stereoAndOrderRules() throws {
        var document = DocumentEngine.addRing(Document(), at: .zero, size: 6)
        let bondID = document.molecules[0].bonds[0].id
        document = DocumentEngine.setBondOrder(document, bond: bondID, order: .double)
        document = DocumentEngine.setBondStereo(document, bond: bondID, stereo: .wedge)
        guard let wedge = document.molecules[0].bond(bondID) else {
            throw CheckFailure("bond missing after stereo edit")
        }
        try report.equal(wedge.stereo, .wedge, "stereo applied")
        try report.equal(wedge.order, .single, "stereo forces a single bond")

        document = DocumentEngine.setBondOrder(document, bond: bondID, order: .triple)
        guard let triple = document.molecules[0].bond(bondID) else {
            throw CheckFailure("bond missing after order edit")
        }
        try report.equal(triple.order, .triple, "triple order applied")
        try report.equal(triple.stereo, .none, "multiple order clears stereo")

        let central = Atom(localPosition: .zero)
        let left = Atom(localPosition: Point2D(x: -36, y: 0))
        let right = Atom(localPosition: Point2D(x: 36, y: 0))
        let top = Atom(localPosition: Point2D(x: 0, y: 36))
        let oxygen = Atom(tokens: ["O"], localPosition: Point2D(x: 0, y: -36))
        let shape = Molecule(
            atoms: [central, left, right, top, oxygen],
            bonds: [
                Bond(a: central.id, b: left.id),
                Bond(a: central.id, b: right.id),
                Bond(a: central.id, b: top.id),
                Bond(a: central.id, b: oxygen.id, stereo: .wedge)
            ]
        )
        let wedgeBond = shape.bonds[3]
        let polygon = ACSGeometry.wedgePolygon(for: wedgeBond, in: shape)
        try report.equal(polygon.first, shape.worldPosition(of: central.id), "wedge tip sits on the chiral atom")
    }

    private func shortDragsMakeOneBond() throws {
        for chord in [45.0, 55.0] {
            let start = Point2D(x: 100, y: 100)
            let stroke = [start, Point2D(x: 100 + chord, y: 100)]
            guard case .chain(let points) = StrokeClassifier.classify(stroke, in: Document()) else {
                throw CheckFailure("expected a chain for a \(chord)pt drag")
            }
            try report.equal(points.count, 2, "one bond for a \(chord)pt drag")
            try report.close(
                points[0].distance(to: points[1]),
                36,
                accuracy: 0.001,
                "fixed bond length for a \(chord)pt drag"
            )
            try report.close(points[0].x, start.x, accuracy: 0.001, "start x preserved")
            try report.close(points[0].y, start.y, accuracy: 0.001, "start y preserved")
        }

        let chain = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        guard let molecule = chain.molecules.first,
              let terminal = molecule.atoms.first(where: {
                  molecule.worldPosition(of: $0).distance(to: Point2D(x: 36, y: 0)) < 0.5
              }),
              let terminalPosition = molecule.worldPosition(of: terminal.id),
              let neighbor = molecule.neighbors(of: terminal.id).first,
              let neighborPosition = molecule.worldPosition(of: neighbor) else {
            throw CheckFailure("terminal chain atom missing")
        }
        let outward = [terminalPosition, terminalPosition + Point2D(x: 55, y: 0)]
        guard case .chain(let single) = StrokeClassifier.classify(outward, in: chain) else {
            throw CheckFailure("expected a single bond from the terminal atom")
        }
        try report.equal(single.count, 2, "terminal drag makes one bond")
        let firstBond = (neighborPosition - terminalPosition).normalized()
        let newBond = (single[1] - single[0]).normalized()
        let angle = Point2D.angleBetween(firstBond, newBond) * 180 / .pi
        try report.check(angle > 90, "single bond never runs 180 degrees colinear (got \(angle))")
    }

    private func longDragZigzag() throws {
        let stroke = [Point2D(x: 0, y: 0), Point2D(x: 130, y: 0)]
        guard case .chain(let points) = StrokeClassifier.classify(stroke, in: Document()) else {
            throw CheckFailure("expected a chain for a 130pt drag")
        }
        try report.equal(points.count, 5, "130pt drag builds four bonds")
        for index in 1..<(points.count - 1) {
            let incoming = points[index] - points[index - 1]
            let outgoing = points[index + 1] - points[index]
            let turn = Point2D.angleBetween(incoming, outgoing) * 180 / .pi
            try report.close(turn, 60, accuracy: 0.5, "120-degree interior angle at vertex \(index)")
            try report.check(turn > 30, "adjacent bonds are never colinear")
        }
        for index in 0..<(points.count - 1) {
            let segment = points[index + 1] - points[index]
            try report.close(segment.length, 36, accuracy: 0.001, "bond \(index) length")
            let fromAxis = Point2D.angleBetween(segment, Point2D(x: 1, y: 0)) * 180 / .pi
            try report.close(fromAxis, 30, accuracy: 0.5, "bond \(index) alternates 30 degrees off axis")
        }
    }

    private func curvingArcFormsLoop() throws {
        let line = [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0), Point2D(x: 72, y: 0), Point2D(x: 108, y: 0)]
        let document = DocumentEngine.addChain(Document(), points: line)

        let center = Point2D(x: 54, y: 0)
        let radius = 50.0
        var arc: [Point2D] = []
        for step in 0...40 {
            let angle = -Double.pi / 2 + Double.pi * Double(step) / 40
            arc.append(center + Point2D(x: cos(angle), y: sin(angle)) * radius)
        }

        switch StrokeClassifier.classify(arc, in: document) {
        case .formingLoop:
            try report.check(true, "half circle previews a forming loop")
        case .cut(let bonds):
            throw CheckFailure("curved arc flashed a cut over \(bonds.count) bond(s)")
        case .chain:
            throw CheckFailure("curved arc classified as a chain")
        default:
            throw CheckFailure("expected .formingLoop")
        }
    }

    private func loopAttachesToAtom() throws {
        let document = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        guard let molecule = document.molecules.first,
              let anchor = molecule.atoms.first(where: {
                  molecule.worldPosition(of: $0).distance(to: Point2D(x: 0, y: 0)) < 0.5
              }) else {
            throw CheckFailure("anchor atom missing")
        }

        let center = Point2D(x: -36, y: 0)
        var stroke: [Point2D] = []
        for step in 0...72 {
            let angle = 2 * Double.pi * Double(step) / 72
            stroke.append(center + Point2D(x: cos(angle), y: sin(angle)) * 36)
        }

        guard case .loop(let loopCenter, _) = StrokeClassifier.classify(stroke, in: document) else {
            throw CheckFailure("expected a closed loop")
        }
        let target = RingRadialSession.resolveAttachment(
            start: stroke[0],
            end: stroke[stroke.count - 1],
            loopCenter: loopCenter,
            in: document
        )
        guard case .attached(let attachedAtom, let direction) = target else {
            throw CheckFailure("loop should attach to the starting atom")
        }
        try report.equal(attachedAtom, anchor.id, "attached to the starting atom")
        try report.close(direction.x, -1, accuracy: 0.01, "ring points toward the loop")
        try report.close(direction.y, 0, accuracy: 0.01, "ring points toward the loop")

        let updated = DocumentEngine.addRing(
            document,
            at: loopCenter,
            size: 6,
            aromatic: true,
            attachment: .attached(atom: anchor.id, direction: direction)
        )
        try report.equal(updated.molecules.count, 1, "ring stays in one connected molecule")
        guard let grown = updated.molecules.first else {
            throw CheckFailure("molecule missing after ring attach")
        }
        try report.equal(grown.atoms.count, molecule.atoms.count + 6, "ring adds six atoms")
        try report.equal(grown.sixMemberedRings().count, 1, "attached ring is a six-membered ring")
        try report.equal(grown.degree(of: anchor.id), 2, "anchor gains exactly one ring bond")
    }

    private func atomClickSproutsIdealBond() throws {
        let ringDocument = DocumentEngine.addRing(Document(), at: .zero, size: 6, aromatic: true)
        guard let ringMolecule = ringDocument.molecules.first,
              let vertex = ringMolecule.atoms.first else {
            throw CheckFailure("benzene vertex missing")
        }
        guard let vertexPosition = ringMolecule.worldPosition(of: vertex.id) else {
            throw CheckFailure("benzene vertex position missing")
        }
        guard let ringDirection = DocumentEngine.idealSproutDirection(for: vertex.id, in: ringDocument) else {
            throw CheckFailure("benzene sprout direction missing")
        }
        let outward = (vertexPosition - ringMolecule.centroid()).normalized()
        try report.close(
            Point2D.angleBetween(ringDirection, outward) * 180 / .pi,
            0,
            accuracy: 0.5,
            "benzene vertex sprouts along its outward bisector"
        )
        for neighbor in ringMolecule.neighbors(of: vertex.id) {
            guard let other = ringMolecule.worldPosition(of: neighbor) else { continue }
            let bondDirection = (other - vertexPosition).normalized()
            try report.close(
                Point2D.angleBetween(ringDirection, bondDirection) * 180 / .pi,
                120,
                accuracy: 0.5,
                "benzene sprout is 120 degrees from every incident bond"
            )
        }

        let oldIDs = Set(ringMolecule.atoms.map(\.id))
        let sprouted = DocumentEngine.sproutBond(ringDocument, atom: vertex.id)
        guard let sproutedMolecule = sprouted.molecules.first,
              let newAtom = sproutedMolecule.atoms.first(where: { !oldIDs.contains($0.id) }) else {
            throw CheckFailure("sprouted atom missing")
        }
        try report.equal(sproutedMolecule.atoms.count, oldIDs.count + 1, "one atom sprouted")
        guard let newAtomPosition = sproutedMolecule.worldPosition(of: newAtom.id) else {
            throw CheckFailure("sprouted atom position missing")
        }
        try report.close(
            newAtomPosition.distance(to: vertexPosition),
            36,
            accuracy: 0.01,
            "sprouted bond is 36pt"
        )

        let chainDocument = DocumentEngine.addChain(
            Document(),
            points: [Point2D(x: 0, y: 0), Point2D(x: 36, y: 0)]
        )
        guard let chain = chainDocument.molecules.first,
              let terminal = chain.atoms.first(where: {
                  chain.worldPosition(of: $0).distance(to: Point2D(x: 36, y: 0)) < 0.5
              }),
              let neighbor = chain.neighbors(of: terminal.id).first else {
            throw CheckFailure("terminal chain atom missing")
        }
        guard let terminalPosition = chain.worldPosition(of: terminal.id) else {
            throw CheckFailure("terminal position missing")
        }
        guard let neighborPosition = chain.worldPosition(of: neighbor) else {
            throw CheckFailure("neighbor position missing")
        }
        guard let chainDirection = DocumentEngine.idealSproutDirection(for: terminal.id, in: chainDocument) else {
            throw CheckFailure("terminal sprout direction missing")
        }
        try report.close(
            Point2D.angleBetween(chainDirection, (neighborPosition - terminalPosition).normalized()) * 180 / .pi,
            120,
            accuracy: 0.5,
            "terminal atom sprouts at 120 degrees to its bond"
        )
        let chainOldIDs = Set(chain.atoms.map(\.id))
        let chainSprouted = DocumentEngine.sproutBond(chainDocument, atom: terminal.id)
        guard let chainSproutedMolecule = chainSprouted.molecules.first,
              let chainNewAtom = chainSproutedMolecule.atoms.first(where: { !chainOldIDs.contains($0.id) }) else {
            throw CheckFailure("terminal sprouted atom missing")
        }
        try report.equal(chainSproutedMolecule.atoms.count, chainOldIDs.count + 1, "terminal sprouts one atom")
        guard let chainNewPosition = chainSproutedMolecule.worldPosition(of: chainNewAtom.id) else {
            throw CheckFailure("terminal sprout position missing")
        }
        try report.close(
            chainNewPosition.distance(to: terminalPosition),
            36,
            accuracy: 0.01,
            "terminal sprout is 36pt"
        )
    }

    private func roughBenzeneCircleCloses() throws {
        let center = Point2D(x: 200, y: 200)
        let radius = 55.0
        let gap = 42.0
        let gapAngle = 2 * asin(gap / (2 * radius))
        let sweep = 2 * Double.pi - gapAngle
        let steps = 96

        var stroke: [Point2D] = [center + Point2D(x: radius, y: 0)]
        // A real mouse leaves a 1-2px bounce at the start of the stroke.
        stroke.append(center + Point2D(x: radius - 1.5, y: 1.0))
        stroke.append(center + Point2D(x: radius - 0.5, y: 2.0))
        for step in 1...steps {
            let angle = sweep * Double(step) / Double(steps)
            stroke.append(center + Point2D(x: cos(angle), y: sin(angle)) * radius)
        }

        let gapDistance = stroke[0].distance(to: stroke[stroke.count - 1])
        try report.close(gapDistance, gap, accuracy: 1.0, "rough circle ends about 42pt short")

        switch StrokeClassifier.classify(stroke, in: Document()) {
        case .loop:
            try report.check(true, "rough nearly-closed circle is a loop")
        case .formingLoop:
            try report.check(false, "42pt gap on a 55pt circle must close, not stay forming")
        default:
            try report.check(false, "expected .loop for a rough benzene circle")
        }
    }

    private func selfIntersectingLoopNearEnd() throws {
        var stroke: [Point2D] = []
        for step in 0...35 {
            let angle = 10 * Double.pi / 180 * Double(step)
            stroke.append(Point2D(x: cos(angle), y: sin(angle)) * 40)
        }
        // The last segment sweeps back across the stroke's second segment.
        stroke.append(Point2D(x: 20, y: 25))
        stroke.append(Point2D(x: 100, y: -35))

        switch StrokeClassifier.classify(stroke, in: Document()) {
        case .loop:
            try report.check(true, "self-intersecting loop near the end is a loop")
        default:
            try report.check(false, "expected .loop for a self-intersecting loop")
        }
    }

    private func openArcPreviewsFormingLoop() throws {
        let center = Point2D(x: 100, y: 100)
        let radius = 30.0
        var stroke: [Point2D] = []
        for step in 0...48 {
            let angle = 4 * Double.pi / 3 * Double(step) / 48
            stroke.append(center + Point2D(x: cos(angle), y: sin(angle)) * radius)
        }

        try report.close(
            stroke[0].distance(to: stroke[stroke.count - 1]),
            51.96,
            accuracy: 0.5,
            "240-degree arc is still open"
        )

        switch StrokeClassifier.classify(stroke, in: Document()) {
        case .formingLoop:
            try report.check(true, "open 240-degree arc previews a forming loop")
        case .loop:
            try report.check(false, "open 240-degree arc must not commit as a loop")
        default:
            try report.check(false, "expected .formingLoop for an open arc")
        }
    }

    private func ringBonds(_ molecule: Molecule, _ ring: [AtomID]) -> [Bond] {
        zip(ring, ring.dropFirst() + [ring[0]]).compactMap { molecule.bond(between: $0.0, and: $0.1) }
    }

    private func assertNoAdjacentDoubles(_ orders: [BondOrder]) throws {
        for index in orders.indices {
            let next = orders[(index + 1) % orders.count]
            if orders[index] == .double && next == .double {
                throw CheckFailure("adjacent double bonds at \(index)")
            }
        }
    }

    private func svgViewBox(_ svg: String) -> (minX: Double, minY: Double, width: Double, height: Double)? {
        guard let range = svg.range(of: "viewBox=\"") else { return nil }
        let rest = svg[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let parts = rest[..<end].split(separator: " ").compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    private func svgLines(_ svg: String) -> [(x1: Double, y1: Double, x2: Double, y2: Double)] {
        let pattern = #"<line x1="([-0-9.]+)" y1="([-0-9.]+)" x2="([-0-9.]+)" y2="([-0-9.]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let source = svg as NSString
        return regex.matches(in: svg, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard match.numberOfRanges == 5,
                  let x1 = Double(source.substring(with: match.range(at: 1))),
                  let y1 = Double(source.substring(with: match.range(at: 2))),
                  let x2 = Double(source.substring(with: match.range(at: 3))),
                  let y2 = Double(source.substring(with: match.range(at: 4))) else { return nil }
            return (x1, y1, x2, y2)
        }
    }

    private func labels(_ menu: RadialFlickMenu) -> [RadialDirection: String] {
        Dictionary(uniqueKeysWithValues: menu.slices.map { ($0.direction, $0.label) })
    }

    private func action(_ menu: RadialFlickMenu, _ direction: RadialDirection) -> RadialAction? {
        menu.slices.first { $0.direction == direction }?.action
    }
}
