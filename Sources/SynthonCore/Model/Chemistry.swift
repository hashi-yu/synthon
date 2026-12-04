import Foundation

/// One rendered piece of an atom label. Digits that follow a token become its
/// subscript, so `C O 2 Et` renders as `CO₂Et`.
public struct LabelGroup: Hashable, Sendable {
    public var text: String
    public var sub: String

    public init(text: String, sub: String = "") {
        self.text = text
        self.sub = sub
    }
}

/// A label prepared for drawing. `anchor` is the group whose centre sits on the
/// atom; groups before it are laid out to the left, groups after it to the right.
public struct LabelLayout: Hashable, Sendable {
    public var groups: [LabelGroup]
    public var anchor: Int
    public var reversed: Bool
    public var freeValence: Int
    public var bondOrderSum: Int

    public init(
        groups: [LabelGroup],
        anchor: Int,
        reversed: Bool,
        freeValence: Int,
        bondOrderSum: Int
    ) {
        self.groups = groups
        self.anchor = anchor
        self.reversed = reversed
        self.freeValence = freeValence
        self.bondOrderSum = bondOrderSum
    }

    /// The label asks for more bonds than its free valence can carry.
    public var isOverValent: Bool { freeValence < bondOrderSum }
}

/// What a typed word means before it is applied to an atom.
public struct ParsedLabel: Hashable, Sendable {
    public var label: [String]?
    public var freeValence: Int

    public init(label: [String]?, freeValence: Int) {
        self.label = label
        self.freeValence = freeValence
    }
}

/// The token grammar from `prototype/draw.html`.
public enum Chemistry {
    public static let tokenTable: [String] = [
        "TBDPS", "Bpin", "TIPS", "Fmoc", "TBS", "TMS", "TES", "Boc", "Cbz",
        "iPr", "tBu", "nBu", "Ph", "Bn", "Bz", "Ac", "Me", "Et", "Pr", "Bu",
        "Ts", "Ms", "Tf", "Cl", "Br", "Si", "Li",
        "B", "C", "N", "O", "F", "P", "S", "I", "H"
    ]

    public static let valence: [String: Int] = ["N": 3, "O": 2, "S": 2]
    public static let freeValenceTable: [String: Int] = [
        "C": 4, "N": 3, "O": 2, "S": 2, "B": 3, "P": 3, "Si": 4
    ]

    public static func tokenize(_ text: String) -> [String] {
        let source = text.lowercased()
        var result: [String] = []
        var index = source.startIndex
        while index < source.endIndex {
            let character = source[index]
            if character.isNumber {
                result.append(String(character))
                index = source.index(after: index)
                continue
            }
            let remainder = source[index...].lowercased()
            if let token = tokenTable.first(where: { remainder.hasPrefix($0.lowercased()) }) {
                result.append(token)
                index = source.index(index, offsetBy: token.count)
            } else {
                result.append(String(character).uppercased())
                index = source.index(after: index)
            }
        }
        return result
    }

    /// A typed word, and how many bonds it can take.
    public static func parseTyped(_ text: String) -> ParsedLabel? {
        let tokens = tokenize(text)
        guard let head = tokens.first else { return nil }
        let rest = Array(tokens.dropFirst())
        let restIsHydrogens = rest.isEmpty
            || (rest.first == "H" && rest.dropFirst().allSatisfy { $0.allSatisfy(\.isNumber) })
        let bare = freeValenceTable[head] != nil && restIsHydrogens
        guard bare else { return ParsedLabel(label: tokens, freeValence: 1) }

        let hydrogens: Int
        if rest.isEmpty {
            hydrogens = 0
        } else if rest.count == 1 {
            hydrogens = 1
        } else {
            hydrogens = Int(rest.dropFirst().joined()) ?? Int.max
        }
        let label: [String]?
        if head == "C" {
            label = rest.isEmpty ? nil : tokens
        } else if valence[head] != nil {
            label = [head]
        } else {
            label = tokens
        }
        return ParsedLabel(
            label: label,
            freeValence: max(0, (freeValenceTable[head] ?? 1) - hydrogens)
        )
    }

    public static func freeValence(of tokens: [String]?) -> Int {
        guard let head = tokens?.first, let value = freeValenceTable[head] else { return 1 }
        return value
    }

    /// Builds the drawable groups, including implicit hydrogens for a bare
    /// N, O or S, subscripts, and the right-to-left reversal.
    public static func groups(
        tokens: [String]?,
        orderSum: Int,
        neighborDX: Double,
        hasNeighbor: Bool
    ) -> LabelLayout? {
        guard var shown = tokens, !shown.isEmpty else { return nil }
        if shown.count == 1, let elementValence = valence[shown[0]] {
            let hydrogens = max(0, elementValence - orderSum)
            if hydrogens == 1 {
                shown = [shown[0], "H"]
            } else if hydrogens > 1 {
                shown = [shown[0], "H", String(hydrogens)]
            }
        }

        var groups: [LabelGroup] = []
        for token in shown {
            if token.allSatisfy(\.isNumber), !groups.isEmpty {
                groups[groups.count - 1].sub += token
            } else {
                groups.append(LabelGroup(text: token))
            }
        }

        let reversed = groups.count > 1 && hasNeighbor && neighborDX > 3 * DocumentEngine.structuralScale
        if reversed { groups.reverse() }
        let parsedFree = parseTyped(shown.joined())?.freeValence ?? freeValence(of: tokens)
        return LabelLayout(
            groups: groups,
            anchor: reversed ? groups.count - 1 : 0,
            reversed: reversed,
            freeValence: parsedFree,
            bondOrderSum: orderSum
        )
    }

    public static func concatenated(_ tokens: [String]?) -> String {
        tokens?.joined() ?? ""
    }
}
