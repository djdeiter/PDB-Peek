import Foundation

public struct Atom: Sendable {
    public let element: String
    public let position: SIMD3<Float>
    public let name: String
    public let chain: String
    public let residueName: String
    public let residueID: String
    public let bFactor: Float?
    public let occupancy: Float?
    public let isHetero: Bool
    public let segment: Int
    public var isWater: Bool { ["HOH", "WAT", "DOD", "H2O"].contains(residueName.uppercased()) }
    public var isTraceAtom: Bool {
        guard !residueName.isEmpty, !residueID.isEmpty, !isWater,
              !isHetero || ["MSE", "SEC", "PYL"].contains(residueName) else { return false }
        return (name == "CA" && element == "C") || (name == "P" && element == "P")
    }
    public init(element: String, x: Float, y: Float, z: Float, name: String = "", chain: String = "",
                residueName: String = "", residueID: String = "", bFactor: Float? = nil,
                occupancy: Float? = nil, isHetero: Bool = false, segment: Int = 0) {
        self.element = element; self.position = SIMD3(x, y, z); self.name = name; self.chain = chain
        self.residueName = residueName; self.residueID = residueID; self.bFactor = bFactor
        self.occupancy = occupancy; self.isHetero = isHetero; self.segment = segment
    }
}
public struct Bond: Hashable, Sendable {
    public let a: Int
    public let b: Int
    public let order: Int
    public init(_ a: Int, _ b: Int, order: Int = 1) {
        self.a = min(a, b); self.b = max(a, b); self.order = order
    }
}
/// A HELIX or SHEET range read from a PDB file header (author residue numbering, insertion code included).
public struct SecondaryRange: Hashable, Sendable {
    public enum Kind: Sendable { case helix, strand }
    public let kind: Kind
    public let chain: String
    public let start: String
    public let end: String
    public init(kind: Kind, chain: String, start: String, end: String) { self.kind = kind; self.chain = chain; self.start = start; self.end = end }
}
public struct Molecule: Sendable {
    public var title: String
    /// HELIX/SHEET ranges from the file, when it has any. Empty for other formats.
    public var secondary: [SecondaryRange] = []
    public var atoms: [Atom]
    public var bonds: [Bond]
    public var notes: [String]
    public init(title: String, atoms: [Atom], bonds: [Bond] = [], notes: [String] = []) {
        self.title = title; self.atoms = atoms; self.bonds = bonds; self.notes = notes
    }
}
public enum MoleculeError: LocalizedError {
    case unsupported, tooLarge, invalid(String), empty
    public var errorDescription: String? {
        switch self {
        case .unsupported: return "This file type isn’t supported. Choose PDB, ENT, CIF, mmCIF, XYZ, MOL, SDF, or MOL2."
        case .tooLarge: return "This structure exceeds the preview limit (32 MiB or 100,000 atoms). Open a smaller structure."
        case .invalid(let reason): return "Couldn’t read this structure. " + reason
        case .empty: return "No supported Cartesian atom coordinates were found in this file."
        }
    }
}
public enum Elements {
    public static let symbols = Set("H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg Tl Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu Am Cm Bk Cf Es Fm Md No Lr Rf Db Sg Bh Hs Mt Ds Rg Cn Nh Fl Mc Lv Ts Og".split(separator: " ").map(String.init))
    public static func normalized(_ raw: String) -> String {
        let letters = raw.prefix(while: { $0.isLetter })
        let symbol = letters.prefix(1).uppercased() + letters.dropFirst().lowercased()
        if symbol == "D" || symbol == "T" { return "H" }
        return symbols.contains(symbol) ? symbol : "X"
    }
    public static func radius(_ symbol: String) -> Float {
        switch symbol {
        case "H": return 0.31
        case "C": return 0.76
        case "N": return 0.71
        case "O": return 0.66
        case "F": return 0.57
        case "P": return 1.07
        case "S": return 1.05
        case "Cl": return 1.02
        case "Br": return 1.20
        case "I": return 1.39
        default: return 1.15
        }
    }
}

public enum BondInference {
    // A bounded spatial grid avoids an O(n²) all-pairs scan on ordinary structures.
    public static func infer(_ atoms: [Atom]) -> [Bond] {
        guard atoms.count <= 4_000 else { return [] }
        struct Cell: Hashable { let x: Int; let y: Int; let z: Int }
        func cell(_ p: SIMD3<Float>) -> Cell { Cell(x: Int(floor(p.x / 3.2)), y: Int(floor(p.y / 3.2)), z: Int(floor(p.z / 3.2))) }
        var grid: [Cell: [Int]] = [:]
        var bonds: [Bond] = []
        var checks = 0
        for (i, atom) in atoms.enumerated() {
            // Int(floor(NaN/huge)) would trap; parsers already bound coordinates, but this API is public.
            let p = atom.position
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite, abs(p.x) <= 1_000_000, abs(p.y) <= 1_000_000, abs(p.z) <= 1_000_000 else { continue }
            let c = cell(atom.position)
            for x in -1...1 { for y in -1...1 { for z in -1...1 {
                for j in grid[Cell(x: c.x+x, y: c.y+y, z: c.z+z)] ?? [] {
                    checks += 1
                    if checks > 2_000_000 || bonds.count >= 16_000 { return bonds }
                    let delta = atom.position - atoms[j].position
                    let squared = delta.x*delta.x + delta.y*delta.y + delta.z*delta.z
                    let cutoff = min(3.2, Elements.radius(atom.element) + Elements.radius(atoms[j].element) + 0.45)
                    if squared > 0.16 && squared < cutoff*cutoff && !(atom.element == "H" && atoms[j].element == "H") {
                        bonds.append(Bond(i, j))
                    }
                }
            } } }
            grid[c, default: []].append(i)
        }
        return bonds
    }
}
