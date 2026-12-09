import AppKit

/// An optional tool attached to every viewer window, such as extra controls drawn over the structure.
/// The viewer works on its own: with nothing registered (the Quick Look extension, and builds that
/// ship no add-ons) it shows the standard controls only.
protocol ViewerAddOn: AnyObject {
    /// Called once, after the viewer's view is loaded.
    func attach(to viewer: MoleculeViewController)
    /// A different structure is loading. Drop anything tied to the old one.
    func structureDidChange()
    /// The scene was rebuilt (new structure or changed display options). Re-add overlay nodes.
    func sceneDidRebuild()
    /// An atom was clicked. Return true when the add-on set the inspector text itself.
    func atomPicked(_ index: Int) -> Bool
    /// Inspector text to show when nothing is selected, or nil for the default.
    var idleHint: String? { get }
    /// Validates menu items the add-on owns. Return nil for items it does not handle.
    func validate(_ item: NSMenuItem) -> Bool?
    /// Called on the main thread before every scene build, after the standard controls set `options`.
    func adjust(_ options: inout DisplayOptions)
}
extension ViewerAddOn {
    func structureDidChange() {}
    func sceneDidRebuild() {}
    func atomPicked(_ index: Int) -> Bool { false }
    var idleHint: String? { nil }
    func validate(_ item: NSMenuItem) -> Bool? { nil }
    func adjust(_ options: inout DisplayOptions) {}
}

enum ViewerAddOns {
    /// Factories run for each new viewer window. Registered once at app launch.
    private(set) static var factories: [() -> ViewerAddOn] = []
    static func register(_ factory: @escaping () -> ViewerAddOn) { factories.append(factory) }
    static func makeAll() -> [ViewerAddOn] { factories.map { $0() } }
    /// Tests only.
    static func removeAll() { factories = [] }
}
