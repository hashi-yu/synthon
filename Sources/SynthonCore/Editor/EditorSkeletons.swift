import Foundation

/// Named skeletons built in flat local coordinates, ported from `buildCore`.
enum EditorSkeletons {
    static let names = [
        "benzene", "pyridine", "pyrrole", "furan", "thiophene", "imidazole",
        "naphthalene", "indole", "quinoline"
    ]
    static let aliases = ["py": "pyridine", "naph": "naphthalene"]

    /// Locant number by core atom index, from the prototype's `POS` table.
    static let positions: [String: [Int: Int]] = [
        "indole": [0: 4, 3: 7, 4: 6, 5: 5, 6: 1, 7: 2, 8: 3],
        "pyridine": [2: 2, 4: 2, 1: 3, 5: 3, 0: 4],
        "quinoline": [0: 5, 3: 8, 4: 7, 5: 6, 7: 2, 8: 3, 9: 4],
        "naphthalene": [6: 1, 7: 2, 8: 3, 9: 4, 0: 5, 5: 6, 4: 7, 3: 8],
        "pyrrole": [0: 1, 1: 2, 2: 3, 3: 4, 4: 5],
        "furan": [1: 2, 2: 3, 3: 4, 4: 5],
        "thiophene": [1: 2, 2: 3, 3: 4, 4: 5],
        "imidazole": [0: 1, 1: 2, 3: 4, 4: 5]
    ]

    static let textForms: [String: [String]] = [
        "ph": ["Ph"], "benzene": ["Ph"],
        "py": ["Py"], "pyridine": ["Py"],
        "naph": ["Naph"], "naphthalene": ["Naph"]
    ]

    static func textForm(for text: String) -> [String]? {
        textForms[text]
    }

    static func defaultForm(for text: String) -> SkeletonForm {
        textForm(for: text) != nil && text == "ph" ? .text : .structure
    }

    /// In a typed run, ph is also benzene. On empty canvas it is not a skeleton name.
    static func runCore(for text: String) -> CoreSkeleton? {
        core(for: text == "ph" ? "benzene" : text)
    }

    static func core(for text: String) -> CoreSkeleton? {
        let name = aliases[text] ?? text
        guard names.contains(name) else { return nil }
        var builder = CoreBuilder(locants: positions[name] ?? [:])
        switch name {
        case "benzene":
            _ = builder.ring(6, aromatic: true)
        case "pyridine":
            let ring = builder.ring(6, aromatic: false)
            builder.set(ring[3], element: "N")
            builder.double(ring[0], ring[1])
            builder.double(ring[2], ring[3])
            builder.double(ring[4], ring[5])
        case "pyrrole":
            _ = builder.five("N")
        case "furan":
            _ = builder.five("O")
        case "thiophene":
            _ = builder.five("S")
        case "imidazole":
            let ring = builder.ring(5, aromatic: false)
            builder.set(ring[0], element: "N")
            builder.set(ring[2], element: "N")
            builder.double(ring[1], ring[2])
            builder.double(ring[3], ring[4])
            builder.flip()
        case "naphthalene":
            let ring = builder.ring(6, aromatic: true)
            _ = builder.fuse(ring[1], ring[2], size: 6, aromatic: true)
        case "indole":
            let ring = builder.ring(6, aromatic: true)
            let fused = builder.fuse(ring[1], ring[2], size: 5, aromatic: false)
            builder.set(fused[2], element: "N")
            builder.double(fused[3], fused[4])
        case "quinoline":
            let ring = builder.ring(6, aromatic: true)
            let fused = builder.fuse(ring[1], ring[2], size: 6, aromatic: false)
            builder.set(fused[2], element: "N")
            builder.double(fused[2], fused[3])
            builder.double(fused[4], fused[5])
        default:
            return nil
        }
        return builder.finish(name: name)
    }

    static func knownPrefix(_ text: String) -> Bool {
        names.contains { $0.hasPrefix(text) }
            || aliases.keys.contains { $0.hasPrefix(text) }
    }
}

private struct CoreBuilder {
    var atoms: [CoreAtom] = []
    var bonds: [CoreBond] = []
    var locants: [Int: Int]
    var nextID = 1

    init(locants: [Int: Int] = [:]) {
        self.locants = locants
    }

    mutating func add(_ point: Point2D, tokens: [String]? = nil) -> Int {
        let id = nextID
        nextID += 1
        atoms.append(CoreAtom(id: id, point: point, tokens: tokens))
        return id
    }

    mutating func bond(_ first: Int, _ second: Int, order: BondOrder = .single) {
        guard !bonds.contains(where: {
            ($0.a == first && $0.b == second) || ($0.a == second && $0.b == first)
        }) else { return }
        bonds.append(CoreBond(a: first, b: second, order: order))
    }

    mutating func set(_ id: Int, element: String) {
        guard let index = atoms.firstIndex(where: { $0.id == id }) else { return }
        atoms[index].tokens = [element]
    }

    mutating func double(_ first: Int, _ second: Int) {
        guard let index = bonds.firstIndex(where: {
            ($0.a == first && $0.b == second) || ($0.a == second && $0.b == first)
        }) else { return }
        bonds[index].order = .double
    }

    mutating func flip() {
        for index in atoms.indices { atoms[index].point.y = -atoms[index].point.y }
    }

    mutating func ring(_ size: Int, aromatic: Bool) -> [Int] {
        let radius = DocumentEngine.bondLength / (2 * sin(.pi / Double(size)))
        let points = EditorGeometry.polygon(
            center: .zero,
            start: Point2D(x: 0, y: -radius),
            step: EditorGeometry.twoPi / Double(size),
            count: size
        )
        let ids = points.map { add($0) }
        for index in ids.indices {
            bond(ids[index], ids[(index + 1) % ids.count])
        }
        if aromatic { aromatize(ids, toggle: false) }
        return ids
    }

    mutating func fuse(_ first: Int, _ second: Int, size: Int, aromatic: Bool) -> [Int] {
        guard let a = atoms.first(where: { $0.id == first }),
              let b = atoms.first(where: { $0.id == second }) else { return [] }
        let center = Point2D.centroid(of: atoms.map(\.point))
        let midpoint = Point2D.midpoint(a.point, b.point)
        let outward = Point2D(x: 2 * midpoint.x - center.x, y: 2 * midpoint.y - center.y)
        let vertices = fusedVertices(a: a.point, b: b.point, size: size, toward: outward)
        guard vertices.count == size else { return [] }
        var ids: [Int] = [first, second]
        for vertex in vertices.dropFirst(2) {
            ids.append(add(vertex))
        }
        for index in ids.indices {
            bond(ids[index], ids[(index + 1) % ids.count])
        }
        if aromatic { aromatize(ids, toggle: false) }
        return ids
    }

    private func fusedVertices(a: Point2D, b: Point2D, size: Int, toward: Point2D) -> [Point2D] {
        let midpoint = Point2D.midpoint(a, b)
        let length = (b - a).length
        guard length > 1e-9 else { return [] }
        var nx = -(b.y - a.y) / length
        var ny = (b.x - a.x) / length
        if (toward.x - midpoint.x) * nx + (toward.y - midpoint.y) * ny < 0 {
            nx = -nx
            ny = -ny
        }
        let apothem = length / (2 * tan(.pi / Double(size)))
        let center = Point2D(x: midpoint.x + nx * apothem, y: midpoint.y + ny * apothem)
        var step = EditorGeometry.angle(center, b) - EditorGeometry.angle(center, a)
        while step > .pi { step -= EditorGeometry.twoPi }
        while step < -.pi { step += EditorGeometry.twoPi }
        return EditorGeometry.polygon(
            center: center,
            start: a,
            step: step < 0 ? -EditorGeometry.twoPi / Double(size) : EditorGeometry.twoPi / Double(size),
            count: size
        )
    }

    private mutating func aromatize(_ ids: [Int], toggle: Bool) {
        let ringBonds: [Int] = ids.indices.compactMap { index in
            let first = ids[index]
            let second = ids[(index + 1) % ids.count]
            return bonds.firstIndex(where: {
                ($0.a == first && $0.b == second) || ($0.a == second && $0.b == first)
            })
        }
        guard ringBonds.count == ids.count else { return }
        func canDouble(_ id: Int) -> Bool {
            let incident = bonds.filter { $0.a == id || $0.b == id }
            if incident.contains(where: { $0.order != .single }) { return false }
            let element = atoms.first(where: { $0.id == id })?.tokens?.first ?? "C"
            let sum = incident.reduce(0) { $0 + $1.order.rawValue }
            if element == "C" { return sum <= 3 }
            if element == "N" { return sum <= 2 }
            return false
        }
        var best: [Int] = []
        for offset in ids.indices {
            var busy = Set<Int>()
            var picked: [Int] = []
            for step in ids.indices {
                let bondIndex = ringBonds[(offset + step) % ids.count]
                let bond = bonds[bondIndex]
                if bond.order != .single || busy.contains(bond.a) || busy.contains(bond.b) { continue }
                if !canDouble(bond.a) || !canDouble(bond.b) { continue }
                picked.append(bondIndex)
                busy.insert(bond.a)
                busy.insert(bond.b)
            }
            if picked.count > best.count { best = picked }
        }
        if !best.isEmpty {
            for index in best { bonds[index].order = .double }
        } else if toggle {
            for index in ringBonds where bonds[index].order == .double {
                bonds[index].order = .single
            }
        }
    }

    mutating func five(_ element: String) -> [Int] {
        let ring = ring(5, aromatic: false)
        set(ring[0], element: element)
        double(ring[1], ring[2])
        double(ring[3], ring[4])
        flip()
        return ring
    }

    func finish(name: String) -> CoreSkeleton {
        guard !atoms.isEmpty else {
            return CoreSkeleton(atoms: [], bonds: [], attachments: [], name: name)
        }
        let center = Point2D.centroid(of: atoms.map(\.point))
        var centered = atoms.map { atom -> CoreAtom in
            var copy = atom
            copy.point = atom.point - center
            return copy
        }
        // Stable sort by id keeps the prototype's insertion order, which is
        // the order its `POS` locant tables index.
        centered.sort { $0.id < $1.id }
        let orderedIDs = centered.map(\.id)
        var locantByID: [Int: Int] = [:]
        for (index, id) in orderedIDs.enumerated() {
            if let locant = locants[index] { locantByID[id] = locant }
        }

        var attachments: [CoreAttachment] = []
        for atom in centered {
            let incident = bonds.filter { $0.a == atom.id || $0.b == atom.id }
            let element = atom.tokens?.first ?? "C"
            let free = Chemistry.freeValenceTable[element] ?? 1
            let sum = incident.reduce(0) { $0 + $1.order.rawValue }
            guard incident.count == 2, sum < free else { continue }
            var vx = 0.0
            var vy = 0.0
            for bond in incident {
                let otherID = bond.a == atom.id ? bond.b : bond.a
                guard let other = centered.first(where: { $0.id == otherID }) else { continue }
                let delta = other.point - atom.point
                let length = delta.length
                guard length > 1e-9 else { continue }
                vx += delta.x / length
                vy += delta.y / length
            }
            attachments.append(CoreAttachment(atom: atom.id, outward: atan2(-vy, -vx)))
        }
        // The prototype's `attList` orders by locant, unknown last.
        attachments.sort {
            (locantByID[$0.atom] ?? 99) < (locantByID[$1.atom] ?? 99)
        }
        return CoreSkeleton(
            atoms: centered,
            bonds: bonds,
            attachments: attachments,
            locants: locantByID,
            name: name
        )
    }
}
