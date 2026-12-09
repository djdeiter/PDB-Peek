import Foundation

public enum MoleculeParser {
    public static let extensions = ["pdb", "ent", "cif", "mmcif", "xyz", "mol", "sdf", "mol2"]
    /// True for files the app opens, by extension (case-insensitive). Used to accept or refuse drags onto the drop box.
    public static func isSupportedFile(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }
    public static let maxBytes = 32 * 1024 * 1024
    public static let maxAtoms = 100_000
    /// Largest number of CONECT pairs kept; more would only burn memory (a 32 MiB file can hold millions).
    static let maxConnections = 500_000
    /// Reads and parses a structure. `maxBytes` can only lower the global byte limit (Quick Look uses a smaller budget).
    public static func read(_ url: URL, maxBytes limit: Int = MoleculeParser.maxBytes) throws -> Molecule {
        guard url.isFileURL else { throw MoleculeError.unsupported }
        let byteLimit = max(1, min(limit, maxBytes))
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // Decode inside a closure so the raw bytes are freed before parsing starts (halves peak memory).
        let text: String = try {
            var data = try handle.read(upToCount: byteLimit + 1) ?? Data()
            guard data.count <= byteLimit else { throw MoleculeError.tooLarge }
            // NUL bytes in the first block mean a binary file; don't guess a text encoding for it.
            guard !data.prefix(8192).contains(0) else { throw MoleculeError.invalid("A text molecular file is required.") }
            if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
            // Older exporters write Latin-1 comments/names; fall back instead of rejecting the file.
            guard let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw MoleculeError.invalid("A text molecular file is required.")
            }
            return decoded
        }()
        return try parse(text, extension: url.pathExtension, title: url.deletingPathExtension().lastPathComponent)
    }
    /// Lazily yields lines split on LF, CRLF or lone CR, so a 32 MiB file never becomes a second, line-by-line copy in memory.
    /// (`components(separatedBy: .newlines)` turned every CRLF into an extra empty line, which broke the fixed line
    /// positions of XYZ and MOL/SDF files written on Windows, and allocated every line up front.)
    /// A final element is always produced, even when empty, like `components(separatedBy:)` did. Copies restart from the top.
    struct LineSequence: Sequence, IteratorProtocol {
        let text: String
        private var start: String.Index
        private var finished = false
        init(_ text: String) { self.text = text; start = text.startIndex }
        mutating func next() -> String? {
            guard !finished else { return nil }
            let bytes = text.utf8
            var i = start
            while i != bytes.endIndex {
                let b = bytes[i]
                if b == 10 || b == 13 {
                    let line = String(text[start..<i])
                    var next = bytes.index(after: i)
                    if b == 13, next != bytes.endIndex, bytes[next] == 10 { next = bytes.index(after: next) }
                    start = next
                    return line
                }
                i = bytes.index(after: i)
            }
            finished = true
            return String(text[start...])
        }
    }
    static func splitLines(_ text: String) -> [String] { Array(LineSequence(text)) }
    public static func parse(_ text: String, extension ext: String, title: String = "Molecule") throws -> Molecule {
        guard text.utf8.count <= maxBytes else { throw MoleculeError.tooLarge }
        let lines = LineSequence(text)
        var result: Molecule
        switch ext.lowercased() {
        case "pdb", "ent": result = try pdb(lines, title: title)
        case "xyz": result = try xyz(lines, title: title)
        case "mol", "sdf": result = try mol(lines, title: title)
        case "mol2": result = try mol2(lines, title: title)
        case "cif", "mmcif": result = try cif(text, title: title)
        default: throw MoleculeError.unsupported
        }
        guard !result.atoms.isEmpty else { throw MoleculeError.empty }
        guard result.atoms.count <= maxAtoms else { throw MoleculeError.tooLarge }
        guard result.atoms.allSatisfy({ a in
            [a.position.x, a.position.y, a.position.z].allSatisfy { $0.isFinite && abs($0) <= 1_000_000 }
        }) else { throw MoleculeError.invalid("Coordinates must be finite and within ±1,000,000 Å.") }
        result.bonds = Array(Set(result.bonds.filter { $0.a >= 0 && $0.b < result.atoms.count && $0.a != $0.b })).sorted { ($0.a, $0.b, $0.order) < ($1.a, $1.b, $1.order) }
        if result.bonds.isEmpty && result.atoms.count <= 4_000 {
            result.bonds = BondInference.infer(result.atoms)
            result.notes.append("Bonds estimated from distance; not a chemical assignment.")
        }
        if result.atoms.count > 4_000 { result.notes.append("Large structure: detailed spheres are limited to 4,000 visible atoms.") }
        return result
    }
    static func field(_ line: String, _ start: Int, _ end: Int) -> String {
        String(line.dropFirst(start).prefix(end-start)).trimmingCharacters(in: .whitespaces)
    }
    static func number(_ value: String) throws -> Float {
        guard let n = Float(value), n.isFinite, abs(n) <= 1_000_000 else { throw MoleculeError.invalid("Invalid atom coordinate: \(value.prefix(24)).") }
        return n
    }
    static func optionalNumber(_ value: String) -> Float? {
        guard let number = Float(value), number.isFinite else { return nil }
        return number
    }
    static func append(_ atom: Atom, to atoms: inout [Atom]) throws {
        guard atoms.count < maxAtoms else { throw MoleculeError.tooLarge }
        atoms.append(atom)
    }
    static func pdb(_ lines: LineSequence, title: String) throws -> Molecule {
        var atoms: [Atom] = [], serials: [String: Int] = [:], connections: [(String, String)] = []
        var ended = false, modelSeen = false, skippedAlternate = false, droppedConnections = false
        var segment = 0
        var secondary: [SecondaryRange] = []
        for line in lines {
            let record = field(line, 0, 6)
            if record == "TER" { segment += 1 }
            if (record == "HELIX" || record == "SHEET") && secondary.count < 20_000 && !ended {
                // HELIX: chain 20, residues 22-26 / 34-38; SHEET: chain 22, residues 23-27 / 34-38 (1-based columns).
                let helix = record == "HELIX"
                let chain = field(line, helix ? 19 : 21, helix ? 20 : 22)
                let start = field(line, helix ? 21 : 22, helix ? 26 : 27), end = field(line, 33, 38)
                if !start.isEmpty && !end.isEmpty { secondary.append(SecondaryRange(kind: helix ? .helix : .strand, chain: chain, start: start, end: end)) }
            }
            if record == "MODEL" { if modelSeen { ended = true }; modelSeen = true }
            if record == "ENDMDL" { ended = true }
            if record == "ATOM" || record == "HETATM" {
                if ended { continue }
                let alt = field(line, 16, 17)
                if !alt.isEmpty && alt != "A" && alt != "1" { skippedAlternate = true; continue }
                let rawName = String(line.dropFirst(12).prefix(4))
                let name = rawName.trimmingCharacters(in: .whitespaces)
                var element = Elements.normalized(field(line, 76, 78))
                if element == "X" {
                    let letters = name.drop(while: { $0.isNumber })
                    // Right-aligned protein CA means carbon, not calcium.
                    element = Elements.normalized(String(letters.prefix(rawName.first == " " || name.first?.isNumber == true ? 1 : 2)))
                }
                let atom = Atom(element: element, x: try number(field(line, 30, 38)), y: try number(field(line, 38, 46)), z: try number(field(line, 46, 54)), name: name, chain: field(line, 21, 22),
                                residueName: field(line, 17, 20), residueID: field(line, 22, 27),
                                bFactor: optionalNumber(field(line, 60, 66)), occupancy: optionalNumber(field(line, 54, 60)),
                                isHetero: record == "HETATM", segment: segment)
                serials[field(line, 6, 11)] = atoms.count
                try append(atom, to: &atoms)
            } else if record == "CONECT" {
                let from = field(line, 6, 11)
                for start in stride(from: 11, to: min(line.count, 31), by: 5) {
                    let to = field(line, start, start+5)
                    guard !to.isEmpty else { continue }
                    if connections.count < maxConnections { connections.append((from, to)) } else { droppedConnections = true }
                }
            }
        }
        let bonds = connections.compactMap { a, b -> Bond? in guard let i = serials[a], let j = serials[b] else { return nil }; return Bond(i,j) }
        var notes = ["First model; alternate locations blank/A/1."]
        if skippedAlternate { notes.append("Other alternate locations omitted.") }
        if droppedConnections { notes.append("CONECT records beyond \(maxConnections.formatted()) were ignored.") }
        // PDB CONECT often covers only ligands; complete nearby polymer bonds too.
        let combined = bonds + (atoms.count <= 4_000 ? BondInference.infer(atoms) : [])
        if !combined.isEmpty { notes.append("Includes distance-estimated bonds; not a chemical assignment.") }
        var molecule = Molecule(title: title, atoms: atoms, bonds: combined, notes: notes)
        molecule.secondary = secondary
        return molecule
    }
    static func xyz(_ lines: LineSequence, title: String) throws -> Molecule {
        guard let first = lines.first(where: { _ in true }), let count = Int(first.trimmingCharacters(in: .whitespaces)), count > 0 else { throw MoleculeError.invalid("XYZ must start with an atom count.") }
        guard count <= maxAtoms else { throw MoleculeError.tooLarge }
        let rows = Array(lines.prefix(count + 2))
        guard rows.count >= count + 2 else { throw MoleculeError.invalid("XYZ atom count exceeds the available rows.") }
        var atoms: [Atom] = []
        for line in rows[2..<(count+2)] {
            let p = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard p.count >= 4 else { throw MoleculeError.invalid("An XYZ row needs an element and three coordinates.") }
            try append(Atom(element: Elements.normalized(p[0]), x: try number(p[1]), y: try number(p[2]), z: try number(p[3])), to: &atoms)
        }
        return Molecule(title: title, atoms: atoms, notes: ["First XYZ frame. Coordinates interpreted as Å."])
    }
    static func mol(_ lines: LineSequence, title: String) throws -> Molecule {
        let header = Array(lines.prefix(4))
        guard header.count >= 4 else { throw MoleculeError.invalid("Missing MOL counts line.") }
        guard !header[3].contains("V3000") else { throw MoleculeError.invalid("MOL/SDF V3000 is not supported yet. Export as V2000.") }
        // V2000 counts are three digits each, so at most 999 atoms and 999 bonds are read; the row slice below stays small.
        guard let count = Int(field(header[3], 0, 3)), let bondCount = Int(field(header[3], 3, 6)), count >= 0, bondCount >= 0 else { throw MoleculeError.invalid("Invalid MOL V2000 counts.") }
        let rows = Array(lines.prefix(4 + count + bondCount))
        guard rows.count >= 4 + count + bondCount else { throw MoleculeError.invalid("Invalid MOL V2000 counts.") }
        var atoms: [Atom] = [], bonds: [Bond] = []
        for line in rows[4..<(4+count)] {
            try append(Atom(element: Elements.normalized(field(line,31,34)), x: try number(field(line,0,10)), y: try number(field(line,10,20)), z: try number(field(line,20,30))), to: &atoms)
        }
        for line in rows[(4+count)..<(4+count+bondCount)] {
            guard let a = Int(field(line,0,3)), let b = Int(field(line,3,6)), a > 0, b > 0, a <= count, b <= count, a != b else { throw MoleculeError.invalid("Invalid MOL bond index.") }
            bonds.append(Bond(a-1,b-1,order: Int(field(line,6,9)) ?? 1))
        }
        return Molecule(title: title, atoms: atoms, bonds: bonds, notes: ["First MOL/SDF record (V2000). Bond orders are rendered as single sticks."])
    }
    static func mol2(_ lines: LineSequence, title: String) throws -> Molecule {
        var section = "", molecules = 0, atoms: [Atom] = [], ids: [String:Int] = [:], connections: [(String,String)] = []
        for line in lines {
            if line.hasPrefix("@<TRIPOS>") {
                section = line
                if section == "@<TRIPOS>MOLECULE" { molecules += 1; if molecules > 1 { break } }
                continue
            }
            let p = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if p.isEmpty || line.hasPrefix("#") { continue }
            if section == "@<TRIPOS>ATOM" {
                guard p.count >= 6, ids[p[0]] == nil else { throw MoleculeError.invalid("Invalid MOL2 atom row.") }
                ids[p[0]] = atoms.count
                try append(Atom(element: Elements.normalized(String(p[5].split(separator: ".").first ?? "X")), x: try number(p[2]), y: try number(p[3]), z: try number(p[4]), name: p[1]), to: &atoms)
            } else if section == "@<TRIPOS>BOND" {
                guard p.count >= 4 else { throw MoleculeError.invalid("Invalid MOL2 bond row.") }
                connections.append((p[1],p[2]))
            }
        }
        var bonds: [Bond] = []
        for (a,b) in connections {
            guard let i = ids[a], let j = ids[b], i != j else { throw MoleculeError.invalid("Invalid MOL2 bond index.") }
            bonds.append(Bond(i,j))
        }
        return Molecule(title: title, atoms: atoms, bonds: bonds, notes: ["First MOL2 molecule. Bond orders are rendered as single sticks."])
    }
}
