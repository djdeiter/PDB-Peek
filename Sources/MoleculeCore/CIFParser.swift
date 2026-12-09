import Foundation

extension MoleculeParser {
    // CIF 1.1 tokenization: quoted values, comments and column-one semicolon text.
    // Streams tokens so unrelated metadata loops don't become a second copy of the file.
    struct CIFToken { let value: String; let quoted: Bool }
    struct CIFLexer {
        let bytes: [UInt8]
        var offset = 0
        var tokens = 0
        mutating func next() throws -> CIFToken? {
            while offset < bytes.count {
                if bytes[offset] <= 32 { offset += 1; continue }
                if bytes[offset] == 35 {
                    while offset < bytes.count && bytes[offset] != 10 { offset += 1 }
                    continue
                }
                break
            }
            guard offset < bytes.count else { return nil }
            tokens += 1
            guard tokens <= 4_000_000 else { throw MoleculeError.tooLarge }
            let start = offset
            let c = bytes[offset]
            if c == 59 && (offset == 0 || bytes[offset-1] == 10) {
                offset += 1
                let content = offset
                while offset < bytes.count {
                    if bytes[offset] == 59 && bytes[offset-1] == 10 {
                        let value = String(decoding: bytes[content..<offset], as: UTF8.self)
                        offset += 1
                        return CIFToken(value: value, quoted: true)
                    }
                    offset += 1
                }
                throw MoleculeError.invalid("Unterminated CIF text field.")
            }
            if c == 39 || c == 34 {
                offset += 1
                let content = offset
                while offset < bytes.count {
                    if bytes[offset] == c && (offset+1 == bytes.count || bytes[offset+1] <= 32) {
                        let value = String(decoding: bytes[content..<offset], as: UTF8.self)
                        offset += 1
                        return CIFToken(value: value, quoted: true)
                    }
                    offset += 1
                }
                throw MoleculeError.invalid("Unterminated CIF quoted value.")
            }
            while offset < bytes.count && bytes[offset] > 32 { offset += 1 }
            return CIFToken(value: String(decoding: bytes[start..<offset], as: UTF8.self), quoted: false)
        }
    }
    static func cif(_ text: String, title: String) throws -> Molecule {
        var lexer = CIFLexer(bytes: Array(text.utf8))
        var token = try lexer.next()
        var atoms: [Atom] = []
        var firstModel: String?
        func control(_ t: CIFToken) -> Bool {
            if t.quoted { return false }
            let v = t.value.lowercased()
            return v.hasPrefix("_") || v == "loop_" || v == "stop_" || v.hasPrefix("data_") || v.hasPrefix("save_")
        }
        while let current = token {
            guard !current.quoted && current.value.lowercased() == "loop_" else { token = try lexer.next(); continue }
            var columns: [String] = []
            token = try lexer.next()
            while let t = token, !t.quoted, t.value.hasPrefix("_") {
                guard columns.count < 1024 else { throw MoleculeError.tooLarge }
                columns.append(t.value.lowercased()); token = try lexer.next()
            }
            guard !columns.isEmpty else { throw MoleculeError.invalid("CIF loop has no columns.") }
            let atomLoop = columns.contains("_atom_site.cartn_x")
            func index(_ names: String...) -> Int? { names.compactMap { columns.firstIndex(of: $0) }.first }
            let xi = index("_atom_site.cartn_x"), yi = index("_atom_site.cartn_y"), zi = index("_atom_site.cartn_z")
            let ei = index("_atom_site.type_symbol")
            let ni = index("_atom_site.auth_atom_id", "_atom_site.label_atom_id")
            let ci = index("_atom_site.auth_asym_id", "_atom_site.label_asym_id")
            let ri = index("_atom_site.auth_comp_id", "_atom_site.label_comp_id")
            let si = index("_atom_site.auth_seq_id", "_atom_site.label_seq_id")
            let ii = index("_atom_site.pdbx_pdb_ins_code")
            let bi = index("_atom_site.b_iso_or_equiv"), oi = index("_atom_site.occupancy")
            let gi = index("_atom_site.group_pdb")
            let mi = index("_atom_site.pdbx_pdb_model_num"), ai = index("_atom_site.label_alt_id")
            if atomLoop && (yi == nil || zi == nil || ei == nil) { throw MoleculeError.invalid("mmCIF atom_site loop needs type_symbol and Cartn_x/y/z.") }
            while let t = token, !control(t) {
                var row: [String] = []
                for _ in columns {
                    guard let value = token, !control(value) else { throw MoleculeError.invalid("Incomplete CIF loop row.") }
                    if atomLoop { row.append(value.value) }
                    token = try lexer.next()
                }
                if atomLoop, let x = xi, let y = yi, let z = zi, let e = ei {
                    if let m = mi {
                        if firstModel == nil { firstModel = row[m] }
                        if row[m] != firstModel { continue }
                    }
                    if let a = ai, ![".", "?", "A", "1"].contains(row[a]) { continue }
                    func value(_ index: Int?) -> String {
                        guard let index, row[index] != ".", row[index] != "?" else { return "" }
                        return row[index]
                    }
                    try append(Atom(element: Elements.normalized(row[e]), x: try number(row[x]), y: try number(row[y]), z: try number(row[z]), name: value(ni), chain: value(ci), residueName: value(ri), residueID: value(si) + value(ii),
                                    bFactor: optionalNumber(value(bi)), occupancy: optionalNumber(value(oi)), isHetero: value(gi) == "HETATM"), to: &atoms)
                }
            }
            if atomLoop && !atoms.isEmpty { break }
        }
        return Molecule(title: title, atoms: atoms, notes: ["First Cartesian atom_site loop and model; alternate locations blank/A/1. Fractional-coordinate CIF is not supported."])
    }
}
