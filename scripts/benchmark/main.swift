import Foundation
import SceneKit
for path in CommandLine.arguments.dropFirst() {
    do {
        let start = Date()
        let molecule = try MoleculeParser.read(URL(fileURLWithPath:path))
        let parsed = Date()
        let result = MoleculeSceneBuilder.build(molecule,options:DisplayOptions(),cancellation:BuildCancellation())!
        let end = Date()
        print(String(format:"%@ | %d atoms | parse %.1f ms | scene %.1f ms | %d nodes",path,molecule.atoms.count,parsed.timeIntervalSince(start)*1000,end.timeIntervalSince(parsed)*1000,result.moleculeRoot.childNodes.count))
    } catch { print(error); exit(1) }
}
