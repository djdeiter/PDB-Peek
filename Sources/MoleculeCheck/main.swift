import Foundation
import MoleculeCore
var failed = false
for path in CommandLine.arguments.dropFirst() {
    do {
        let molecule = try MoleculeParser.read(URL(fileURLWithPath: path))
        print("\(path): \(molecule.atoms.count) atoms, \(molecule.bonds.count) bonds")
    } catch {
        fputs("\(path): \(error.localizedDescription)\n", stderr)
        failed = true
    }
}
exit(failed ? 1 : 0)
