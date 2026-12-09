import AppKit
import Metal
import SceneKit
import UniformTypeIdentifiers

/// Rendering the current structure to an image (PNG export and Copy). No file or network access happens here;
/// the caller decides where the data goes (a user-chosen file via NSSavePanel, or the pasteboard).
enum ImageExport {
    /// Export resolution relative to the on-screen point size.
    static let scale: CGFloat = 2
    /// Largest side we ask the GPU for; keeps huge windows and full-screen views inside texture limits.
    static let maxPixelSide: CGFloat = 8192

    /// Pixel size for a view of `viewSize` points: 2x, reduced proportionally if a side would exceed `maxPixelSide`.
    static func pixelSize(forViewSize viewSize: CGSize, scale: CGFloat = ImageExport.scale) -> CGSize {
        guard viewSize.width >= 1, viewSize.height >= 1 else { return CGSize(width: 2, height: 2) }
        var w = viewSize.width * scale, h = viewSize.height * scale
        let longest = max(w, h)
        if longest > maxPixelSide { let k = maxPixelSide / longest; w *= k; h *= k }
        return CGSize(width: max(1, w.rounded()), height: max(1, h.rounded()))
    }

    /// "1CRN" -> "1CRN.png". Characters that are not allowed in file names are replaced.
    static func defaultFileName(forTitle title: String?) -> String {
        var base = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        for bad in ["/", ":", "\\", "\0"] { base = base.replacingOccurrences(of: bad, with: "-") }
        if base.hasPrefix(".") { base = "Structure" + base }
        if base.isEmpty { base = "Structure" }
        return base + ".png"
    }

    /// Renders `scene` from `pointOfView` into an image whose pixel size is `pixelSize`. Returns nil without a Metal device.
    static func render(scene: SCNScene, pointOfView: SCNNode?, pixelSize: CGSize) -> NSImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = pointOfView
        renderer.autoenablesDefaultLighting = true
        return renderer.snapshot(atTime: 0, with: pixelSize, antialiasingMode: .multisampling4X)
    }

    /// PNG bytes for an image (nil if it cannot be rasterized).
    static func pngData(from image: NSImage) -> Data? {
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    /// Puts the image on the pasteboard as both an NSImage (TIFF) and PNG data.
    @discardableResult
    static func copy(image: NSImage, png: Data, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        guard pasteboard.writeObjects([image]) else { return false }
        pasteboard.addTypes([.png], owner: nil)
        return pasteboard.setData(png, forType: .png)
    }
}
