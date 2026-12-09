import XCTest
@testable import MoleculeCore

final class ParserTests: XCTestCase {
    func pdbLine(_ serial: Int, _ name: String, _ alt: String = " ", _ element: String = "C", _ x: Float = 0) -> String {
        String(format: "ATOM  %5d %@%@ALA A   1    %8.3f%8.3f%8.3f  1.00 20.00          %2@", serial, name, alt, x, 0.0, 0.0, element)
    }
    func testPDBModelsAlternatesAndCarbonAlpha() throws {
        let text = ["MODEL        1",pdbLine(1," CA "," ","",0),pdbLine(2," N  ","A","N",1.4),pdbLine(3," N  ","B","N",1.5),"ENDMDL","MODEL        2",pdbLine(4," CA "),"ENDMDL"].joined(separator:"\n")
        let m = try MoleculeParser.parse(text, extension:"pdb")
        XCTAssertEqual(m.atoms.count,2); XCTAssertEqual(m.atoms[0].element,"C"); XCTAssertEqual(m.bonds.count,1)
    }
    func testCIFQuotesCommentsMultilineAndReorderedColumns() throws {
        let cif = """
        data_example
        _struct.title
        ;A multiline
        structure title
        ;
        loop_
        _atom_site.label_atom_id
        _atom_site.Cartn_z
        _atom_site.type_symbol
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.pdbx_PDB_model_num
        _atom_site.label_alt_id
        'C 1' 0 C 0 0 1 . # comment
        "O 1" 0 O 1.2 0 1 A
        O2 0 O 2 0 1 B
        C1 0 C 0 0 2 .
        #
        """
        let m = try MoleculeParser.parse(cif, extension:"mmcif")
        XCTAssertEqual(m.atoms.count,2); XCTAssertEqual(m.atoms[1].element,"O"); XCTAssertEqual(m.atoms[1].position.x,1.2)
    }
    func testCIFRejectsIncompleteRowsAndQuotes() {
        XCTAssertThrowsError(try MoleculeParser.parse("loop_\n_atom_site.Cartn_x\n_atom_site.Cartn_y\n_atom_site.Cartn_z\n_atom_site.type_symbol\n1 2",extension:"cif"))
        XCTAssertThrowsError(try MoleculeParser.parse("data_x\n_title 'unterminated",extension:"cif"))
        XCTAssertThrowsError(try MoleculeParser.parse("data_x\nloop_\n_atom_site.fract_x\n0.2",extension:"cif"))
    }
    func testXYZFirstFrameAndInference() throws {
        let m = try MoleculeParser.parse("3\nWater\nO 0 0 0\nH 0.96 0 0\nH -0.24 0.93 0\n1\nSecond frame\nC 0 0 0",extension:"xyz")
        XCTAssertEqual(m.atoms.count,3); XCTAssertEqual(m.bonds.count,2)
    }
    func testXYZInvalidAndOversized() {
        for s in ["3\nx\nC 0 0 0", "1\nx\nC nan 0 0", "1\nx\nC inf 0 0", "1\nx\nC 1000001 0 0", "100001\nx", "-1\nx"] {
            XCTAssertThrowsError(try MoleculeParser.parse(s,extension:"xyz"))
        }
    }
    func molText() -> String {
        let a = String(format:"%10.4f%10.4f%10.4f C   0  0  0  0  0",0.0,0.0,0.0)
        let b = String(format:"%10.4f%10.4f%10.4f O   0  0  0  0  0",1.2,0.0,0.0)
        return "Example\nPDB Peek\n\n  2  1  0  0  0  0            999 V2000\n\(a)\n\(b)\n  1  2  2  0\nM  END\n$$$$\n"
    }
    func testSDFExplicitBondOrderAndFirstRecord() throws {
        let m = try MoleculeParser.parse(molText()+molText(),extension:"sdf")
        XCTAssertEqual(m.atoms.count,2); XCTAssertEqual(m.bonds,[Bond(0,1,order:2)])
    }
    func testRejectV3000AndBadBondIndex() {
        XCTAssertThrowsError(try MoleculeParser.parse(molText().replacingOccurrences(of:"V2000",with:"V3000"),extension:"mol"))
        XCTAssertThrowsError(try MoleculeParser.parse(molText().replacingOccurrences(of:"  1  2  2  0",with:"  1  9  2  0"),extension:"mol"))
    }
    func testMOL2NoncontiguousIDs() throws {
        let m = try MoleculeParser.parse("@<TRIPOS>MOLECULE\nExample\n@<TRIPOS>ATOM\n10 C1 0 0 0 C.ar\n20 N1 1.3 0 0 N.ar\n@<TRIPOS>BOND\n1 10 20 ar",extension:"mol2")
        XCTAssertEqual(m.atoms.map(\.element),["C","N"]); XCTAssertEqual(m.bonds,[Bond(0,1)])
    }
    func testGridMatchesReference() {
        let atoms = (0..<100).map { i in Atom(element: i % 3 == 0 ? "O" : "C", x: Float(i % 10)*1.3-7, y: Float(i / 10)*1.4-7, z:0) }
        let actual = Set(BondInference.infer(atoms))
        var expected = Set<Bond>()
        for i in atoms.indices { for j in 0..<i {
            let d = atoms[i].position-atoms[j].position
            let r = Elements.radius(atoms[i].element)+Elements.radius(atoms[j].element)+0.45
            let s = d.x*d.x+d.y*d.y+d.z*d.z
            if s > 0.16 && s < r*r { expected.insert(Bond(i,j)) }
        } }
        XCTAssertEqual(actual,expected)
    }
    func testLargeStructureSkipsBondsWithoutDroppingAtoms() throws {
        let text = "5000\nLarge\n" + (0..<5000).map { "C \($0) 0 0" }.joined(separator:"\n")
        let m = try MoleculeParser.parse(text,extension:"xyz")
        XCTAssertEqual(m.atoms.count,5000); XCTAssertTrue(m.bonds.isEmpty)
    }
    func testUnknownElementAndUnsupportedFile() throws {
        let m = try MoleculeParser.parse("1\nx\nQq 0 0 0",extension:"XYZ")
        XCTAssertEqual(m.atoms.first?.element,"X")
        XCTAssertThrowsError(try MoleculeParser.parse("",extension:"exe"))
        XCTAssertThrowsError(try MoleculeParser.read(URL(string:"https://example.com/file.pdb")!))
    }
    func testDenseStructureWorkIsBounded() {
        let atoms = (0..<4000).map { i in Atom(element:"C",x:Float(i%10)*0.1,y:Float((i/10)%10)*0.1,z:Float(i/100)*0.01) }
        XCTAssertLessThanOrEqual(BondInference.infer(atoms).count,16000)
    }

    // MARK: Robustness regressions (hostile / unusual files)
    func testCRLFAndLoneCRLineEndings() throws {
        let xyz = try MoleculeParser.parse("2\r\ncomment\r\nC 0 0 0\r\nO 1.2 0 0\r\n", extension: "xyz")
        XCTAssertEqual(xyz.atoms.count, 2)
        XCTAssertEqual(try MoleculeParser.parse("2\rcomment\rC 0 0 0\rO 1.2 0 0\r", extension: "xyz").atoms.count, 2)
        let mol = "name\r\n  prog\r\n\r\n  2  1  0  0  0  0  0  0  0  0999 V2000\r\n    0.0000    0.0000    0.0000 C   0  0\r\n    1.5000    0.0000    0.0000 O   0  0\r\n  1  2  1\r\nM  END\r\n"
        let m = try MoleculeParser.parse(mol, extension: "mol")
        XCTAssertEqual(m.atoms.count, 2); XCTAssertEqual(m.bonds.count, 1)
        XCTAssertEqual(MoleculeParser.splitLines("a\r\nb\n\nc\rd"), ["a", "b", "", "c", "d"])
    }
    func testReadHandlesBOMLatin1AndBinary() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pdbpeek-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ name: String, _ bytes: [UInt8]) throws -> URL { let u = dir.appendingPathComponent(name); try Data(bytes).write(to: u); return u }
        let body = Array("1\ncomment caf".utf8) + [0xE9] + Array("\nC 0 0 0\n".utf8)
        XCTAssertEqual(try MoleculeParser.read(try write("latin1.xyz", body)).atoms.count, 1)
        XCTAssertEqual(try MoleculeParser.read(try write("bom.xyz", [0xEF, 0xBB, 0xBF] + Array("1\nc\nC 0 0 0\n".utf8))).atoms.count, 1)
        XCTAssertThrowsError(try MoleculeParser.read(try write("binary.pdb", [0x50, 0x00, 0x01, 0xFF] + Array(repeating: 0, count: 64))))
        XCTAssertThrowsError(try MoleculeParser.read(try write("empty.pdb", [])))
        // The caller (Quick Look) can lower the byte budget below the global limit but never raise it.
        let big = try write("big.xyz", Array("1\nc\nC 0 0 0\n".utf8) + Array(repeating: 32, count: 2_000))
        XCTAssertThrowsError(try MoleculeParser.read(big, maxBytes: 1_000)) { XCTAssertTrue("\($0)".contains("tooLarge")) }
        XCTAssertEqual(try MoleculeParser.read(big, maxBytes: Int.max).atoms.count, 1)
    }
    func testConectRecordsAreCapped() throws {
        var lines = [pdbLine(1, " CA ", " ", "C", 0), pdbLine(2, " CA ", " ", "C", 1.5)]
        lines += Array(repeating: "CONECT    1    2    1    2", count: MoleculeParser.maxConnections + 1_000)
        let m = try MoleculeParser.parse(lines.joined(separator: "\n"), extension: "pdb")
        XCTAssertEqual(m.bonds.count, 1)
        XCTAssertTrue(m.notes.contains { $0.contains("CONECT records beyond") })
    }
    func testBondInferenceSurvivesNonFiniteAndHugeCoordinates() {
        let atoms = [Atom(element: "C", x: .nan, y: 0, z: 0), Atom(element: "C", x: .infinity, y: 0, z: 0),
                     Atom(element: "C", x: 1e30, y: 0, z: 0), Atom(element: "C", x: 0, y: 0, z: 0), Atom(element: "C", x: 1.5, y: 0, z: 0)]
        XCTAssertEqual(BondInference.infer(atoms), [Bond(3, 4)])
    }
    func testCIFWithManyChainsAndCoincidentAtomsStaysBounded() throws {
        var rows = ["data_x", "loop_", "_atom_site.group_PDB", "_atom_site.type_symbol", "_atom_site.label_atom_id", "_atom_site.auth_asym_id", "_atom_site.Cartn_x", "_atom_site.Cartn_y", "_atom_site.Cartn_z"]
        for i in 0..<3_000 { rows.append("ATOM C CA C\(i) 0 0 0") }
        let m = try MoleculeParser.parse(rows.joined(separator: "\n"), extension: "cif")
        XCTAssertEqual(m.atoms.count, 3_000); XCTAssertTrue(m.bonds.isEmpty)
    }
    func testMalformedInputsThrowInsteadOfTrapping() {
        let cases: [(String, String)] = [("2\nc\nC nan 0 0\nC 1 0 0", "xyz"), ("2\nc\nC 1e39 0 0\nC 1 0 0", "xyz"), ("99999999999999999999\nc\n", "xyz"),
            ("-5\nc\n", "xyz"), ("5\nc\nC 0 0 0", "xyz"), ("x\n\n\n999999  5  0  0  0  0  0  0  0  0999 V2000", "mol"),
            ("@<TRIPOS>MOLECULE\nx\n@<TRIPOS>ATOM\n1 C 0 0 0 C.3\n1 C 0 0 0 C.3", "mol2"), ("data_x\n;\nunterminated", "cif"),
            ("ATOM\nATOM  \nHETATM\nCONECT", "pdb"), ("", "pdb"), ("garbage", "unknown")]
        for (text, ext) in cases { XCTAssertThrowsError(try MoleculeParser.parse(text, extension: ext), "\(ext): \(text.prefix(20))") }
    }
}
