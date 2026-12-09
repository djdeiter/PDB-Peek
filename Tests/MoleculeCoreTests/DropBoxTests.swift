import XCTest
@testable import MoleculeCore

final class DropBoxTests: XCTestCase {
    func testEverySupportedFormatIsAcceptedByTheDropBox() {
        for ext in ["pdb", "ent", "cif", "mmcif", "xyz", "mol", "sdf", "mol2", "PDB", "Cif", "MOL2"] {
            XCTAssertTrue(MoleculeParser.isSupportedFile(URL(fileURLWithPath: "/tmp/structure.\(ext)")), ext)
        }
        for name in ["notes.txt", "image.png", "archive.zip", "noextension", "structure.pdb.bak"] {
            XCTAssertFalse(MoleculeParser.isSupportedFile(URL(fileURLWithPath: "/tmp/\(name)")), name)
        }
        XCTAssertFalse(MoleculeParser.isSupportedFile(URL(string: "https://example.invalid/1CRN.pdb")!))
    }
}
