import AppKit
#if canImport(MoleculeCore)
import MoleculeCore // SwiftPM test builds; the Xcode targets compile MoleculeCore into the same module.
#endif
import SceneKit
import simd

final class BuildCancellation {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}
enum Representation: Int, CaseIterable {
    case automatic, ballStick, spaceFilling, backbone, lines, points
    var title: String { ["Auto", "Ball & stick", "Space filling", "Backbone", "Lines", "Points"][rawValue] }
}
enum Coloring: Int, CaseIterable {
    case element, chain, residue
    var title: String { ["Element", "Chain", "Residue rainbow"][rawValue] }
}
struct DisplayOptions {
    var representation = Representation.automatic
    var coloring = Coloring.element
    var filter = AtomFilter()
    /// Atoms the builder skips: an add-on draws them itself, or they are hidden. Empty unless an add-on sets it.
    var hidden: Set<Int> = []
    /// Replaces the color of every atom when an add-on supplies its own color choice.
    var customColor: ((Int) -> NSColor)? = nil
    var customLegend: String? = nil
    /// Set by an add-on that draws structure of its own, so an empty atom list is not reported as "nothing matches".
    var addOnDrawsContent = false
    /// Appended to the atom-count summary, e.g. what the add-on draws.
    var addOnSummary: String? = nil
}
struct BuiltMoleculeScene {
    let scene: SCNScene
    let moleculeRoot: SCNNode
    let center: SIMD3<Float>
    let halfExtent: SIMD3<Float>
    let visible: [Int]
    let summary: String
    let legend: String
}

enum MoleculeSceneBuilder {
    static let background = NSColor(calibratedRed: 0.035, green: 0.065, blue: 0.09, alpha: 1)
    static func elementColor(_ element: String) -> NSColor {
        switch element {
        case "H": return NSColor(white: 0.92, alpha: 1)
        case "C": return NSColor(calibratedRed: 0.43, green: 0.58, blue: 0.64, alpha: 1)
        case "N": return NSColor(calibratedRed: 0.25, green: 0.47, blue: 1, alpha: 1)
        case "O": return NSColor(calibratedRed: 1, green: 0.28, blue: 0.3, alpha: 1)
        case "S": return NSColor(calibratedRed: 1, green: 0.84, blue: 0.23, alpha: 1)
        case "P": return .systemOrange
        case "F", "Cl": return .systemGreen
        case "Br": return .systemBrown
        case "I": return .systemPurple
        default: return NSColor(calibratedRed: 0.43, green: 0.89, blue: 0.77, alpha: 1)
        }
    }
    static func cylinder(from a: SIMD3<Float>, to b: SIMD3<Float>, radius: CGFloat, material: SCNMaterial) -> SCNNode? {
        let delta = b-a, length = simd_length(delta)
        guard length > 0.001 else { return nil }
        let geometry = SCNCylinder(radius: radius, height: CGFloat(length))
        geometry.radialSegmentCount = 6; geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.simdPosition = (a+b)/2
        node.simdOrientation = simd_quatf(from: SIMD3(0,1,0), to: delta/length)
        return node
    }
    /// Blue → red ramp used for ordered values (0 blue, 1 red).
    static func ramp(_ fraction: Float) -> NSColor { NSColor(calibratedHue: CGFloat(0.67 * (1-min(1,max(0,fraction)))), saturation: 0.8, brightness: 0.95, alpha: 1) }
    static func legendText(_ coloring: Coloring) -> String {
        switch coloring {
        case .element: return "C gray · N blue · O red · S yellow · P orange"
        case .chain: return "One color per chain (unassigned atoms share a color)"
        case .residue: return "Residue order: blue → red · Missing residue data: gray"
        }
    }
    /// The color of each atom for these options (an add-on's own color choice wins).
    static func colorFunction(_ molecule: Molecule, options: DisplayOptions) -> (Int) -> NSColor {
        if let custom = options.customColor { return custom }
        let atoms = molecule.atoms
        switch options.coloring {
        case .element: return { elementColor(atoms[$0].element) }
        case .chain:
            let chains = Array(Set(atoms.map(\.chain))).sorted()
            let chainColors = Dictionary(uniqueKeysWithValues: chains.enumerated().map { i, chain in
                (chain, NSColor(calibratedHue: CGFloat((Double(i)*0.61803398875 + 0.42).truncatingRemainder(dividingBy: 1)), saturation: 0.65, brightness: 0.95, alpha: 1))
            })
            return { chainColors[atoms[$0].chain] ?? .gray }
        case .residue:
            // Residue keys preserve author numbering and insertion codes without assuming contiguous numbering.
            struct Residue: Hashable { let chain: String; let segment: Int; let id: String }
            var residueIndices: [Residue: Int] = [:]
            for atom in atoms where !atom.residueID.isEmpty {
                let key = Residue(chain: atom.chain, segment: atom.segment, id: atom.residueID)
                if residueIndices[key] == nil { residueIndices[key] = residueIndices.count }
            }
            let count = residueIndices.count
            return { i in
                let atom = atoms[i]
                guard let index = residueIndices[Residue(chain: atom.chain, segment: atom.segment, id: atom.residueID)] else { return .gray }
                return ramp(Float(index)/Float(max(1,count-1)))
            }
        }
    }
    static func build(_ molecule: Molecule, options: DisplayOptions, cancellation: BuildCancellation) -> BuiltMoleculeScene? {
        guard let first = molecule.atoms.first, !cancellation.isCancelled else { return nil }
        let atoms = molecule.atoms
        var low = first.position, high = first.position
        for atom in atoms { low = simd_min(low, atom.position); high = simd_max(high, atom.position) }
        let center = (low+high)/2
        let filtered = atoms.indices.filter { options.filter.includes(atoms[$0]) && !options.hidden.contains($0) }
        let trace = Inspection.backbone(atoms, visible: filtered)
        var representation = options.representation
        var reason = ""
        if representation == .automatic {
            representation = filtered.count <= 1_500 ? .ballStick : (trace.count > 1 ? .backbone : .points)
        }
        if [.ballStick, .spaceFilling].contains(representation) && filtered.count > 4_000 {
            representation = .points; reason = " · detail limit: 4,000 atoms"
        }
        if representation == .backbone && trace.isEmpty {
            representation = .points; reason = " · no connected backbone found"
        }
        let visible = representation == .backbone ? filtered.filter { atoms[$0].isTraceAtom || (atoms[$0].isHetero && !atoms[$0].isWater) } : filtered
        let color = colorFunction(molecule, options: options)
        let legend = options.customLegend ?? legendText(options.coloring)
        let scene = SCNScene(), root = SCNNode()
        scene.background.contents = background
        root.name = "molecule"; scene.rootNode.addChildNode(root)
        func vertices(_ indices: [Int], primitive: SCNGeometryPrimitiveType) -> SCNNode {
            let positions = indices.map { SCNVector3(atoms[$0].position-center) }
            let values: [Float] = indices.flatMap { i in
                let c = color(i).usingColorSpace(.deviceRGB) ?? NSColor(deviceRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
                return [Float(c.redComponent),Float(c.greenComponent),Float(c.blueComponent),1]
            }
            let colors = SCNGeometrySource(data: values.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: indices.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
            let element = SCNGeometryElement(indices: Array(0..<UInt32(indices.count)), primitiveType: primitive)
            if primitive == .point { element.pointSize = 3; element.minimumPointScreenSpaceRadius = 1.5; element.maximumPointScreenSpaceRadius = 4 }
            let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), colors], elements: [element])
            let material = SCNMaterial(); material.lightingModel = .constant; geometry.materials = [material]
            return SCNNode(geometry: geometry)
        }
        if [.points, .lines, .backbone].contains(representation) && !visible.isEmpty { root.addChildNode(vertices(visible, primitive: .point)) }
        if representation == .ballStick || representation == .spaceFilling {
            var spheres: [String: SCNSphere] = [:]
            for (offset, i) in visible.enumerated() {
                if offset % 128 == 0 && cancellation.isCancelled { return nil }
                let atom = atoms[i], c = color(i)
                let key = atom.element + ":" + c.description
                let sphere: SCNSphere
                if let cached = spheres[key] { sphere = cached } else {
                    sphere = SCNSphere(radius: CGFloat(Elements.radius(atom.element) * (representation == .spaceFilling ? 1.65 : 0.44)))
                    sphere.segmentCount = visible.count > 1_000 ? 8 : 12
                    sphere.firstMaterial?.diffuse.contents = c
                    spheres[key] = sphere
                }
                let node = SCNNode(geometry: sphere); node.simdPosition = atom.position-center; node.name = "atom:\(i)"
                root.addChildNode(node)
            }
        }
        if representation == .ballStick || representation == .backbone || representation == .lines {
            let included = Set(filtered)
            let bonds = representation == .backbone ? trace : molecule.bonds.filter { included.contains($0.a) && included.contains($0.b) }
            if representation == .lines || bonds.count > 8_000 {
                let bounded = bonds.prefix(200_000)
                if !bounded.isEmpty { root.addChildNode(vertices(bounded.flatMap { [$0.a,$0.b] }, primitive: .line)) }
                if bonds.count > 200_000 { reason += " · first 200,000 bonds" }
                if bonds.isEmpty { reason += " · no bonds available" }
            } else {
                var materials: [String: SCNMaterial] = [:]
                for (offset, bond) in bonds.enumerated() {
                    if offset % 128 == 0 && cancellation.isCancelled { return nil }
                    let c = representation == .backbone ? color(bond.a) : NSColor(calibratedWhite: 0.48, alpha: 1)
                    let key = c.description
                    let material = materials[key] ?? SCNMaterial()
                    material.diffuse.contents = c; materials[key] = material
                    if let node = cylinder(from: atoms[bond.a].position-center, to: atoms[bond.b].position-center, radius: representation == .backbone ? 0.28 : 0.09, material: material) { root.addChildNode(node) }
                }
            }
        }
        guard !cancellation.isCancelled else { return nil }
        return BuiltMoleculeScene(scene: scene, moleculeRoot: root, center: center, halfExtent: (high-low)/2, visible: visible,
                                  summary: (visible.isEmpty && options.addOnDrawsContent ? "\(atoms.count.formatted()) atoms" : "\(visible.count.formatted()) / \(atoms.count.formatted()) atoms · \(representation.title)") + reason + (options.addOnSummary.map { " · " + $0 } ?? ""), legend: legend)
    }
}
