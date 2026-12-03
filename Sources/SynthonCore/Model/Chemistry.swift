import Foundation

public enum ElementSymbol: String, CaseIterable, Codable, Hashable, Sendable {
    case C, H, N, O, S, P, F, Cl, Br, I

    public var symbol: String { rawValue }

    public var valence: Int {
        switch self {
        case .C: return 4
        case .H, .F, .Cl, .Br, .I: return 1
        case .N, .P: return 3
        case .O, .S: return 2
        }
    }

    public var isCarbon: Bool { self == .C }

    public func displayLabel(
        hydrogenCount: Int,
        neighborDirection: HorizontalDirection?,
        isExplicit: Bool,
        hasBonds: Bool
    ) -> String {
        if self == .C && hasBonds && !isExplicit { return "" }
        guard hydrogenCount > 0 else { return symbol }
        let hydrogens = hydrogenCount == 1 ? "H" : "H\(hydrogenCount)"
        if neighborDirection == .right { return hydrogens + symbol }
        return symbol + hydrogens
    }
}

public enum HorizontalDirection: String, Codable, Hashable, Sendable {
    case left, right, none
}

public enum FunctionalGroup: String, CaseIterable, Codable, Hashable, Sendable {
    case Ph, NBoc, OTBS, CO2Et, Bpin, CF3

    public var text: String { rawValue }
}

public enum AtomKind: Codable, Hashable, Sendable {
    case element(ElementSymbol)
    case group(FunctionalGroup)

    public var label: String {
        switch self {
        case .element(let element): return element.symbol
        case .group(let group): return group.text
        }
    }

    public var element: ElementSymbol? {
        if case .element(let value) = self { return value }
        return nil
    }

    public var functionalGroup: FunctionalGroup? {
        if case .group(let value) = self { return value }
        return nil
    }

    public var valence: Int? {
        element?.valence
    }
}
