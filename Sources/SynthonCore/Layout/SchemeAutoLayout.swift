import Foundation

public struct SchemeLayout: Hashable, Codable, Sendable {
    public struct ArrowGeometry: Hashable, Codable, Sendable {
        public var id: ReactionID
        public var source: MoleculeID
        public var product: MoleculeID
        public var start: Point2D
        public var end: Point2D

        public init(id: ReactionID, source: MoleculeID, product: MoleculeID, start: Point2D, end: Point2D) {
            self.id = id
            self.source = source
            self.product = product
            self.start = start
            self.end = end
        }

        public var length: Double { start.distance(to: end) }
        public var midpoint: Point2D { Point2D.midpoint(start, end) }
        public var direction: Point2D { (end - start).normalized() }
    }

    public var arrows: [ReactionID: SchemeLayout.ArrowGeometry]
    public var compoundNumbers: [MoleculeID: Int]
    public var moleculeBounds: [MoleculeID: BoundingBox]
    public var totalBounds: BoundingBox

    public init(
        arrows: [ReactionID: SchemeLayout.ArrowGeometry] = [:],
        compoundNumbers: [MoleculeID: Int] = [:],
        moleculeBounds: [MoleculeID: BoundingBox] = [:],
        totalBounds: BoundingBox = BoundingBox(minX: 0, minY: 0, maxX: 0, maxY: 0)
    ) {
        self.arrows = arrows
        self.compoundNumbers = compoundNumbers
        self.moleculeBounds = moleculeBounds
        self.totalBounds = totalBounds
    }

    public func arrowFrame(_ geometry: ArrowGeometry, padding: Double = 28) -> BoundingBox {
        BoundingBox(
            minX: min(geometry.start.x, geometry.end.x) - padding,
            minY: geometry.start.y - padding,
            maxX: max(geometry.start.x, geometry.end.x) + padding,
            maxY: geometry.start.y + padding
        )
    }
}

public struct SchemeAutoLayout {
    public static let horizontalGap: Double = 44
    public static let minArrowLength: Double = 84
    public static let reagentPadding: Double = 28
    public static let characterWidth: Double = 7
    public static let reagentFontSize: Double = 13

    public static func textWidth(_ text: String) -> Double {
        Double(text.count) * characterWidth
    }

    public static func arrowLength(top: String, bottom: String) -> Double {
        max(minArrowLength, textWidth(top) + reagentPadding, textWidth(bottom) + reagentPadding)
    }

    public static func layout(_ document: Document) -> (document: Document, layout: SchemeLayout) {
        var document = document
        let productIDs = Set(document.arrows.map(\.product))
        let sources = document.molecules.filter { !productIDs.contains($0.id) }
        var placed = Set<MoleculeID>()
        var geometries: [ReactionID: SchemeLayout.ArrowGeometry] = [:]

        func boundingBox(of moleculeID: MoleculeID) -> BoundingBox? {
            document.molecule(moleculeID)?.boundingBox
        }

        var queue: [MoleculeID] = sources.map(\.id)
        placed.formUnion(queue)

        while !queue.isEmpty {
            let sourceID = queue.removeFirst()
            guard let sourceBox = boundingBox(of: sourceID) else { continue }
            let outgoing = document.arrows.filter { $0.source == sourceID }
            for (offset, arrow) in outgoing.enumerated() {
                let verticalOffset = outgoing.count > 1
                    ? (Double(offset) - Double(outgoing.count - 1) / 2) * (sourceBox.height + 48)
                    : 0
                let start = Point2D(x: sourceBox.maxX + horizontalGap, y: sourceBox.midY + verticalOffset)
                let length = arrowLength(top: arrow.reagentTop, bottom: arrow.reagentBottom)
                let end = start + Point2D(x: length, y: 0)

                if let productIndex = document.moleculeIndex(arrow.product) {
                    var product = document.molecules[productIndex]
                    if !placed.contains(product.id) {
                        let localBox = product.localBoundingBox()
                        product.origin = Point2D(
                            x: end.x + horizontalGap - localBox.minX,
                            y: end.y - localBox.midY
                        )
                        document.molecules[productIndex] = product
                        placed.insert(product.id)
                        queue.append(product.id)
                    }
                }

                geometries[arrow.id] = SchemeLayout.ArrowGeometry(
                    id: arrow.id,
                    source: arrow.source,
                    product: arrow.product,
                    start: start,
                    end: end
                )
            }
        }

        var compoundNumbers: [MoleculeID: Int] = [:]
        for (index, molecule) in document.molecules.enumerated() {
            compoundNumbers[molecule.id] = index + 1
        }

        var moleculeBounds: [MoleculeID: BoundingBox] = [:]
        var total = BoundingBox(minX: 0, minY: 0, maxX: 0, maxY: 0)
        var hasBounds = false

        for molecule in document.molecules {
            let box = molecule.boundingBox
            moleculeBounds[molecule.id] = box
            total = hasBounds ? total.union(box) : box
            hasBounds = true
        }

        for arrow in document.arrows {
            guard let geometry = geometries[arrow.id] else { continue }
            let halfText = max(
                textWidth(arrow.reagentTop),
                textWidth(arrow.reagentBottom),
                42
            ) / 2
            let arrowBox = BoundingBox(
                minX: min(geometry.start.x, geometry.end.x) - halfText - 8,
                minY: geometry.start.y - 42,
                maxX: max(geometry.start.x, geometry.end.x) + halfText + 8,
                maxY: geometry.start.y + 42
            )
            total = hasBounds ? total.union(arrowBox) : arrowBox
            hasBounds = true
        }

        let layout = SchemeLayout(
            arrows: geometries,
            compoundNumbers: compoundNumbers,
            moleculeBounds: moleculeBounds,
            totalBounds: total
        )
        return (document, layout)
    }
}
