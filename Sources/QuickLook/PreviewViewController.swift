import AppKit
import Quartz

final class PreviewViewController: NSViewController, QLPreviewingController {
    static let maxPreviewBytes = 16 * 1024 * 1024
    private let moleculeView = MoleculeViewController()
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 620))
        addChild(moleculeView)
        moleculeView.view.frame = view.bounds
        moleculeView.view.autoresizingMask = [.width, .height]
        view.addSubview(moleculeView.view)
        preferredContentSize = NSSize(width: 800, height: 620)
    }
    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        _ = view
        // Keep our readable failure message in the preview instead of a generic host error.
        // Quick Look extensions get a small memory budget and a short deadline: read at most 16 MiB.
        moleculeView.load(url, maxBytes: PreviewViewController.maxPreviewBytes) { _ in handler(nil) }
    }
}
