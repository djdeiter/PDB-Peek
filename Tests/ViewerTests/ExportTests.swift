import XCTest
import AppKit
import SceneKit
import Metal
import MoleculeCore
@testable import Viewer

final class ExportTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testBundledCrambinSampleParsesTo327Atoms() throws {
        let url = Self.root.appendingPathComponent("Resources/Samples/1CRN.pdb")
        let m = try MoleculeParser.read(url)
        XCTAssertEqual(m.atoms.count, 327)
        XCTAssertEqual(m.title, "1CRN")
        XCTAssertFalse(m.bonds.isEmpty)
        let ethanol = try MoleculeParser.read(Self.root.appendingPathComponent("Resources/Samples/ethanol.xyz"))
        XCTAssertEqual(ethanol.atoms.count, 9)
    }
    func testDefaultFileName() {
        XCTAssertEqual(ImageExport.defaultFileName(forTitle: "1CRN"), "1CRN.png")
        XCTAssertEqual(ImageExport.defaultFileName(forTitle: "a/b:c"), "a-b-c.png")
        XCTAssertEqual(ImageExport.defaultFileName(forTitle: ""), "Structure.png")
        XCTAssertEqual(ImageExport.defaultFileName(forTitle: nil), "Structure.png")
        XCTAssertEqual(ImageExport.defaultFileName(forTitle: ".hidden"), "Structure.hidden.png")
    }
    func testPixelSizeIsTwiceTheViewAndBounded() {
        XCTAssertEqual(ImageExport.pixelSize(forViewSize: CGSize(width: 900, height: 600)), CGSize(width: 1800, height: 1200))
        let huge = ImageExport.pixelSize(forViewSize: CGSize(width: 10_000, height: 5_000))
        XCTAssertEqual(max(huge.width, huge.height), ImageExport.maxPixelSide)
        XCTAssertEqual(huge.width / huge.height, 2, accuracy: 0.001)
        XCTAssertEqual(ImageExport.pixelSize(forViewSize: .zero), CGSize(width: 2, height: 2))
    }
    func testPNGDataIsAValidPNGOfTheImagePixelSize() throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let image = NSImage(size: NSSize(width: 40, height: 30)); image.addRepresentation(rep)
        let png = try XCTUnwrap(ImageExport.pngData(from: image))
        XCTAssertEqual(Array(png.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual(decoded.pixelsWide, 40); XCTAssertEqual(decoded.pixelsHigh, 30)
    }
    func testPasteboardGetsImageAndPNG() throws {
        let pb = NSPasteboard(name: NSPasteboard.Name("pdbpeek-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
        let png = try XCTUnwrap(ImageExport.pngData(from: image))
        XCTAssertTrue(ImageExport.copy(image: image, png: png, to: pb))
        XCTAssertEqual(pb.data(forType: .png), png)
        XCTAssertNotNil(pb.data(forType: .tiff))
        XCTAssertNotNil(NSImage(pasteboard: pb))
    }
    func testSceneRendersToPNGAtRequestedPixelSize() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let molecule = try MoleculeParser.read(Self.root.appendingPathComponent("Resources/Samples/1CRN.pdb"))
        let built = try XCTUnwrap(MoleculeSceneBuilder.build(molecule, options: DisplayOptions(), cancellation: BuildCancellation()))
        let camera = SCNNode(); camera.camera = SCNCamera(); camera.position = SCNVector3(0, 0, 40)
        built.scene.rootNode.addChildNode(camera)
        let size = ImageExport.pixelSize(forViewSize: CGSize(width: 300, height: 200))
        let image = try XCTUnwrap(ImageExport.render(scene: built.scene, pointOfView: camera, pixelSize: size))
        let png = try XCTUnwrap(ImageExport.pngData(from: image))
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual(decoded.pixelsWide, 600); XCTAssertEqual(decoded.pixelsHigh, 400)
        // The render is not blank: the dark background plus colored atoms means more than one distinct color.
        var colors = Set<UInt32>()
        for y in stride(from: 0, to: 400, by: 7) { for x in stride(from: 0, to: 600, by: 7) {
            if let c = decoded.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                colors.insert(UInt32(c.redComponent * 31) << 10 | UInt32(c.greenComponent * 31) << 5 | UInt32(c.blueComponent * 31))
            }
        } }
        XCTAssertGreaterThan(colors.count, 3)
    }

    func testEntitlements() throws {
        func entitlements(_ name: String) throws -> [String: Any] {
            let data = try Data(contentsOf: Self.root.appendingPathComponent("Resources/\(name)"))
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        }
        let app = try entitlements("App.entitlements"), ext = try entitlements("QuickLook.entitlements")
        // App: sandbox plus read-write access to files the user picks (Export as PNG). Nothing else.
        XCTAssertEqual(Set(app.keys), ["com.apple.security.app-sandbox", "com.apple.security.files.user-selected.read-write"])
        XCTAssertEqual(app["com.apple.security.files.user-selected.read-write"] as? Bool, true)
        // Quick Look extension: sandbox only.
        XCTAssertEqual(Set(ext.keys), ["com.apple.security.app-sandbox"])
        XCTAssertEqual(ext["com.apple.security.app-sandbox"] as? Bool, true)
    }
    @MainActor func testMenuItemsAreDisabledWithoutAStructure() {
        let viewer = MoleculeViewController(); _ = viewer.view
        XCTAssertFalse(viewer.hasStructure)
        for action in [#selector(MoleculeViewController.copy(_:)), #selector(MoleculeViewController.exportPNG(_:)), #selector(MoleculeViewController.resetCamera),
                       #selector(MoleculeViewController.toggleRockFromMenu(_:)), #selector(MoleculeViewController.focusAtom)] {
            XCTAssertFalse(viewer.validateMenuItem(NSMenuItem(title: "x", action: action, keyEquivalent: "")), "\(action)")
        }
    }

    /// The free viewer ships with no add-ons and no measuring controls; add-ons attach through ViewerAddOns.
    @MainActor func testFreeViewerHasNoAddOnsAndAcceptsOne() {
        ViewerAddOns.removeAll()
        let plain = MoleculeViewController(); _ = plain.view
        XCTAssertTrue(plain.addOns.isEmpty)
        func titles(_ v: NSView) -> [String] { ((v as? NSButton).map { [$0.title] } ?? []) + v.subviews.flatMap(titles) }
        XCTAssertFalse(titles(plain.view).contains { $0.localizedCaseInsensitiveContains("measure") })
        final class Probe: ViewerAddOn {
            var attached = false, changes = 0
            func attach(to viewer: MoleculeViewController) { attached = true; viewer.addAccessoryRow([NSButton(title: "Probe", target: nil, action: nil)]) }
            func structureDidChange() { changes += 1 }
            func sceneDidRebuild() {}
            func atomPicked(_ index: Int) -> Bool { false }
            var idleHint: String? { "probe hint" }
            func validate(_ item: NSMenuItem) -> Bool? { item.title == "probe" ? false : nil }
        }
        ViewerAddOns.register { Probe() }
        defer { ViewerAddOns.removeAll() }
        let viewer = MoleculeViewController(); _ = viewer.view
        let probe = try! XCTUnwrap(viewer.addOns.first as? Probe)
        XCTAssertTrue(probe.attached)
        XCTAssertTrue(titles(viewer.view).contains("Probe"))
        XCTAssertFalse(viewer.validateMenuItem(NSMenuItem(title: "probe", action: #selector(NSText.paste(_:)), keyEquivalent: "")))
        viewer.show(Molecule(title: "t", atoms: [Atom(element: "C", x: 0, y: 0, z: 0)], bonds: []))
        XCTAssertEqual(probe.changes, 1)
    }
}
