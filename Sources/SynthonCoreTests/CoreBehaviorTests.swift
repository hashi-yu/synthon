import Foundation
import SynthonCore

final class CoreBehaviorChecks {
    let report = TestReporter()

    func runAll() -> Int32 {
        report.run("fused ring lands outside the existing ring") {
            try self.fusedRingPlacement()
        }
        report.run("reaction inherits lineages and diff detects a product edit") {
            try self.reactionLineageAndDiff()
        }
        report.run("scheme auto layout expands arrows and shifts downstream molecules") {
            try self.schemeLayout()
        }
        report.run("scheme layout never moves a placed or duplicated molecule") {
            try self.staticMoleculesStayPut()
        }
        report.run("token labels format implicit hydrogens, subscripts and reversal") {
            try self.elementLabels()
        }
        report.run("Suzuki demo exports well-formed ACS SVG") {
            try self.svgExport()
        }
        report.run("axis-aligned chains stay inside the SVG viewBox") {
            try self.axisAlignedSVGBounds()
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
        report.run("stereo edits enforce single bonds and order edits clear stereo") {
            try self.stereoAndOrderRules()
        }
        return report.finish()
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
            try report.check(!Point2D.pointInPolygon(world, oldPolygon), "fused ring folded inward")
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
        let orderEdited = DocumentEngine.setBondOrder(document, bond: productBond.id, order: .double)
        guard let orderEditedProduct = orderEdited.molecule(product.id) else {
            throw CheckFailure("order-edited product missing")
        }
        let bondDiff = ReactionDiff.compare(source: source, product: orderEditedProduct)
        try report.check(bondDiff.changedBonds.contains(productBond.lineage), "changed bond lineage is reported")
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
        try report.close(initialArrow.length, SchemeAutoLayout.minArrowLength, accuracy: 0.001, "minimum arrow length")

        let productID = document.arrows[0].product
        guard let initialProduct = document.molecule(productID) else {
            throw CheckFailure("product missing")
        }
        let localPositions = initialProduct.atoms.map(\.localPosition)
        let initialMinX = initialProduct.boundingBox.minX

        let longReagent = "K2CO3 (3 equiv) and Pd(PPh3)4"
        document = DocumentEngine.updateReagents(document, arrow: arrowID, top: "", bottom: longReagent)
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
        try report.close(updatedProduct.boundingBox.minX, updatedArrow.end.x + 44, accuracy: 0.5, "product sits after the arrow")
        try report.equal(updatedProduct.atoms.map(\.localPosition), localPositions, "local atom coordinates untouched")
        try report.close(updatedProduct.boundingBox.midY, updatedArrow.start.y, accuracy: 0.5, "product vertically centred on the arrow")
        try report.equal(updatedLayout.compoundNumbers[sourceID], 1, "source is compound 1")
        try report.equal(updatedLayout.compoundNumbers[productID], 2, "product is compound 2")
    }

    private func staticMoleculesStayPut() throws {
        let placed = Point2D(x: 120, y: 80)
        var document = DocumentEngine.addRing(Document(), at: placed, size: 6, aromatic: true)
        guard let molecule = document.molecules.first else {
            throw CheckFailure("placed molecule missing")
        }
        let originalOrigin = molecule.origin
        let originalAtoms = molecule.atoms.map { molecule.worldPosition(of: $0) }
        let laidOut = SchemeAutoLayout.layout(document)
        try report.equal(laidOut.document.molecules[0].origin, originalOrigin, "placed ring origin unchanged")
        try report.equal(
            laidOut.document.molecules[0].atoms.map { laidOut.document.molecules[0].worldPosition(of: $0) },
            originalAtoms,
            "placed ring atom positions unchanged"
        )

        let copy = DocumentEngine.clone(molecule)
        let offset = Point2D(x: 240, y: 90)
        var duplicated = copy
        duplicated.origin += offset
        document.molecules.append(duplicated)
        let duplicateWorld = duplicated.atoms.map { duplicated.worldPosition(of: $0) }
        let after = SchemeAutoLayout.layout(document)
        try report.equal(
            after.document.molecules[1].origin,
            originalOrigin + offset,
            "duplicate origin unchanged"
        )
        try report.equal(
            after.document.molecules[1].atoms.map { after.document.molecules[1].worldPosition(of: $0) },
            duplicateWorld,
            "duplicate atom positions unchanged"
        )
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
        let nLeft = Molecule(atoms: [nitrogen, carbonLeft], bonds: [Bond(a: nitrogen.id, b: carbonLeft.id)])
        try report.equal(nLeft.labelText(for: nitrogen.id), "NH2", "NH2 formatting")
        let nRight = Molecule(atoms: [nitrogen, carbonRight], bonds: [Bond(a: nitrogen.id, b: carbonRight.id)])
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
        let etherRight = Molecule(atoms: [methylEther, carbonRight], bonds: [Bond(a: methylEther.id, b: carbonRight.id)])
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
        try report.equal(polygon.first, shape.worldPosition(of: central.id), "wedge narrow end sits on bond.a")
    }

    private func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure("\(message) missing") }
        return value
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
}
