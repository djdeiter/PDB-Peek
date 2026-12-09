import XCTest
@testable import MoleculeCore
final class InspectionTests: XCTestCase {
    func atom(_ x: Float, chain: String = "A", residue: String = "1", segment: Int = 0) -> Atom {
        Atom(element:"C",x:x,y:0,z:0,name:"CA",chain:chain,residueName:"ALA",residueID:residue,segment:segment)
    }
    func testRockTurnsBackSmoothly() {
        XCTAssertEqual(Inspection.rockAngle(elapsed:0),0,accuracy:0.00001)
        XCTAssertEqual(Inspection.rockAngle(elapsed:2),Float.pi/9,accuracy:0.00001)
        XCTAssertEqual(Inspection.rockAngle(elapsed:4),0,accuracy:0.00001)
        XCTAssertEqual(Inspection.rockAngle(elapsed:6),-Float.pi/9,accuracy:0.00001)
        XCTAssertEqual(Inspection.rockAngle(elapsed:8),0,accuracy:0.00001)
    }
    func testTraceDoesNotCrossChainsSegmentsOrGaps() {
        let atoms = [atom(0),atom(3.8,residue:"2"),atom(7.6,chain:"B",residue:"3"),atom(11.4,segment:1),atom(30,residue:"4")]
        XCTAssertEqual(Inspection.backbone(atoms,visible:Array(atoms.indices)),[Bond(0,1)])
    }
    func testFiltersAndDistance() {
        let water = Atom(element:"O",x:0,y:0,z:0,residueName:"HOH")
        XCTAssertFalse(AtomFilter(showWater:false).includes(water))
        XCTAssertFalse(AtomFilter(showHydrogen:false).includes(Atom(element:"H",x:0,y:0,z:0)))
        XCTAssertFalse(AtomFilter(chain:"B").includes(atom(0)))
        XCTAssertEqual(Inspection.distance(atom(0),atom(3.8)),3.8,accuracy:0.00001)
    }
    func testPDBMetadata() throws {
        let m = try MoleculeParser.parse(ParserTests().pdbLine(1," CA "),extension:"pdb")
        XCTAssertEqual(m.atoms[0].residueName,"ALA")
        XCTAssertEqual(m.atoms[0].residueID,"1")
        XCTAssertEqual(m.atoms[0].bFactor,20)
        XCTAssertEqual(m.atoms[0].occupancy,1)
    }
    func testCIFMetadataAndMissingValues() throws {
        let text = """
        data_x
        loop_
        _atom_site.type_symbol
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        _atom_site.auth_comp_id
        _atom_site.auth_seq_id
        _atom_site.pdbx_PDB_ins_code
        _atom_site.B_iso_or_equiv
        _atom_site.occupancy
        _atom_site.group_PDB
        O 0 0 0 HOH 20 A 12.5 0.5 HETATM
        C 1 0 0 ALA 21 ? ? . ATOM
        """
        let m = try MoleculeParser.parse(text,extension:"cif")
        XCTAssertTrue(m.atoms[0].isWater); XCTAssertTrue(m.atoms[0].isHetero)
        XCTAssertEqual(m.atoms[0].residueID,"20A"); XCTAssertEqual(m.atoms[0].bFactor,12.5)
        XCTAssertNil(m.atoms[1].bFactor); XCTAssertNil(m.atoms[1].occupancy)
    }
}
