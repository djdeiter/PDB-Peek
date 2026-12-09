import Foundation

public struct AtomFilter: Sendable {
    public var chain: String?
    public var showWater = true
    public var showHydrogen = true
    public init(chain: String? = nil, showWater: Bool = true, showHydrogen: Bool = true) {
        self.chain = chain; self.showWater = showWater; self.showHydrogen = showHydrogen
    }
    public func includes(_ atom: Atom) -> Bool {
        (chain == nil || atom.chain == chain) && (showWater || !atom.isWater) && (showHydrogen || atom.element != "H")
    }
}
public enum Inspection {
    public static func distance(_ a: Atom, _ b: Atom) -> Float {
        let d = a.position - b.position
        return sqrt(d.x*d.x + d.y*d.y + d.z*d.z)
    }
    // Alpha-carbon / phosphate trace, deliberately not secondary-structure assignment.
    // Never join separate chains, TER segments, duplicate residues, or spatial gaps.
    public static func backbone(_ atoms: [Atom], visible: [Int]) -> [Bond] {
        struct Chain: Hashable { let chain: String; let segment: Int; let name: String }
        var previous: [Chain: Int] = [:]
        var seen: [Chain: Set<String>] = [:]
        var bonds: [Bond] = []
        for i in visible where atoms[i].isTraceAtom {
            let atom = atoms[i]
            let key = Chain(chain: atom.chain, segment: atom.segment, name: atom.name)
            guard seen[key, default: []].insert(atom.residueID).inserted else { continue }
            if let j = previous[key] {
                let d = distance(atoms[j], atom)
                if d > 1 && d < (atom.name == "P" ? 8 : 4.5) { bonds.append(Bond(j, i)) }
            }
            previous[key] = i
        }
        return bonds
    }
    // Smooth, symmetric rocking with zero velocity at each turnaround.
    public static func rockAngle(elapsed: Double, period: Double = 8, amplitude: Float = .pi/9) -> Float {
        guard period > 0 else { return 0 }
        return amplitude * Float(sin(elapsed * 2 * .pi / period))
    }
}
