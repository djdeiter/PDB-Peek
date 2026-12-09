import AppKit
#if canImport(MoleculeCore)
import MoleculeCore // SwiftPM test builds; the Xcode targets compile MoleculeCore into the same module.
#endif
import SceneKit
import simd

final class MoleculeViewController: NSViewController, NSMenuItemValidation {
    let sceneView = InteractiveMoleculeView()
    private let heading = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let inspector = NSTextField(wrappingLabelWithString: "Click an atom to inspect it.")
    private let note = NSTextField(wrappingLabelWithString: "")
    private let representation = NSPopUpButton()
    private let coloring = NSPopUpButton()
    private let chains = NSPopUpButton()
    private let water = NSButton(title: "Water", target: nil, action: nil)
    private let hydrogen = NSButton(title: "Hydrogens", target: nil, action: nil)
    private let rock = NSButton(title: "Rock", target: nil, action: nil)
    private let focus = NSButton(title: "Focus atom", target: nil, action: nil)
    private let clear = NSButton(title: "Clear", target: nil, action: nil)
    private let reset = NSButton(title: "Reset view", target: nil, action: nil)
    private var controls: [NSControl] { [representation,coloring,chains,water,hydrogen,rock,focus,clear,reset] }
    private(set) var molecule: Molecule?
    private(set) var built: BuiltMoleculeScene?
    /// Optional tools attached to this viewer (see ViewerAddOn). None are registered in the Quick Look extension.
    private(set) var addOns: [ViewerAddOn] = []
    private var addOnRows: [NSStackView] = []
    private let topStack = NSStackView()
    /// App windows use a quieter layout: no repeated title, fewer and smaller control rows, one short footer line.
    /// Quick Look leaves this off and is unchanged.
    var compactChrome = false
    private var camera: SCNNode?
    private var initialCamera = SCNVector3Zero
    private var chainValues: [String] = []
    private var selected: [Int] = []
    private let annotations = SCNNode()
    private var generation = UUID()
    /// The file being shown (nil for in-memory molecules). Used only to name exports.
    private(set) var sourceURL: URL?
    private var renderGeneration = UUID()
    private var cancellation = BuildCancellation()
    private let worker = OperationQueue()
    private var windowObserver: NSObjectProtocol?
    /// The options used for the scene on screen, after add-ons adjusted them.
    private(set) var displayOptions = DisplayOptions()
    private var sceneBottom: NSLayoutConstraint?
    /// App windows: one compact bar across the top that holds every control (see `buildBar`).
    private let bar = NSView()
    private let barStack = NSStackView()
    private let countLabel = NSTextField(labelWithString: "")
    private var barFixedWidth: CGFloat = 0
    static let barColor = NSColor(calibratedRed: 0.075, green: 0.105, blue: 0.14, alpha: 1)
    private var bottomAccessories: NSStackView?

    override func loadView() {
        view = NSView()
        view.wantsLayer = true; view.layer?.backgroundColor = MoleculeSceneBuilder.background.cgColor
        worker.maxConcurrentOperationCount = 1; worker.qualityOfService = .userInitiated
        sceneView.backgroundColor = MoleculeSceneBuilder.background
        sceneView.allowsCameraControl = true
        sceneView.defaultCameraController.interactionMode = .orbitTurntable
        sceneView.defaultCameraController.inertiaEnabled = false
        sceneView.autoenablesDefaultLighting = true
        sceneView.antialiasingMode = .multisampling4X
        sceneView.isPlaying = false; sceneView.rendersContinuously = false
        sceneView.preferredFramesPerSecond = 30
        sceneView.setAccessibilityLabel("Molecular structure. Click to inspect an atom, drag to orient, scroll to zoom. Rock gently swings the structure back and forth.")
        sceneView.beganInteraction = { [weak self] in self?.stopRock() }
        sceneView.picked = { [weak self] point in self?.pickAtom(at: point) }
        heading.font = .systemFont(ofSize: compactChrome ? 15 : 22, weight: .semibold); heading.textColor = .white
        heading.lineBreakMode = .byTruncatingMiddle
        detail.font = .monospacedSystemFont(ofSize: 11, weight: .regular); detail.textColor = .lightGray
        inspector.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        inspector.textColor = NSColor(calibratedRed: 0.6, green: 0.95, blue: 0.83, alpha: 1)
        inspector.isSelectable = true; inspector.maximumNumberOfLines = 3
        note.font = .systemFont(ofSize: 10); note.textColor = .lightGray; note.maximumNumberOfLines = 3
        representation.addItems(withTitles: Representation.allCases.map(\.title))
        coloring.addItems(withTitles: Coloring.allCases.map(\.title))
        chains.addItem(withTitle: "All chains")
        representation.setAccessibilityLabel("Representation"); coloring.setAccessibilityLabel("Color by"); chains.setAccessibilityLabel("Chain filter")
        for popup in [representation,coloring,chains] { popup.target = self; popup.action = #selector(displayChanged) }
        // Checkboxes in Quick Look's layout; toggle buttons in the app's compact bar (see buildBar).
        for button in [water,hydrogen] { button.setButtonType(compactChrome ? .pushOnPushOff : .switch); button.state = .on; button.target = self; button.action = #selector(displayChanged) }
        rock.setButtonType(.toggle); rock.bezelStyle = .rounded; rock.target = self; rock.action = #selector(toggleRock)
        rock.toolTip = "Gently rock ±20° over 8 seconds. Click again or drag to stop."
        focus.target = self; focus.action = #selector(focusAtom)
        clear.target = self; clear.action = #selector(clearSelection)
        reset.target = self; reset.action = #selector(resetCamera)
        for button in [focus,clear,reset] { button.bezelStyle = .rounded }
        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text); field.font = .systemFont(ofSize: 11); field.textColor = .lightGray; return field
        }
        var rows: [[NSView]]
        if compactChrome {
            // Every control lives in the bar; the title bar names the file and the bar ends with the atom count.
            rows = []
            heading.isHidden = true; detail.isHidden = true
            buildBar()
        } else {
            rows = [[label("View"),representation,label("Color"),coloring], [chains,water,hydrogen], [rock,focus,clear,reset]]
        }
        let top = topStack
        if !compactChrome { [heading,detail].forEach(top.addArrangedSubview) }
        for views in rows { let row = NSStackView(views: views); row.spacing = compactChrome ? 8 : 10; top.addArrangedSubview(row) }
        top.orientation = .vertical; top.alignment = .leading; top.spacing = compactChrome ? 6 : 8
        for v in [sceneView,top,inspector,note] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        if compactChrome { top.isHidden = true }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.topAnchor, constant: compactChrome ? 12 : 18), top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22), top.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -22),
        ])
        // Only constrain the title when it is in the view: a constraint to a view outside the hierarchy throws.
        if !compactChrome { heading.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -44).isActive = true }
        NSLayoutConstraint.activate([
            compactChrome ? sceneView.topAnchor.constraint(equalTo: bar.bottomAnchor) : sceneView.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 10), sceneView.leadingAnchor.constraint(equalTo: view.leadingAnchor), sceneView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inspector.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22), inspector.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22), inspector.bottomAnchor.constraint(equalTo: note.topAnchor, constant: -8),
            note.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22), note.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22), note.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14)
        ])
        let bottom = sceneView.bottomAnchor.constraint(equalTo: inspector.topAnchor, constant: -8); bottom.isActive = true; sceneBottom = bottom
        controls.forEach { $0.isEnabled = false }
        addOns = ViewerAddOns.makeAll()
        addOns.forEach { $0.attach(to: self) }
        windowObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self, let window = notification.object as? NSWindow, window === self.view.window else { return }
            if !window.occlusionState.contains(.visible) { self.stopRock() }
        }
    }
    deinit { cancellation.cancel(); worker.cancelAllOperations(); if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) } }
    override func viewDidLayout() {
        super.viewDidLayout()
        // The atom count shows only when it fits whole next to the controls (never as "1…").
        guard compactChrome else { return }
        if barFixedWidth == 0 { _ = minimumBarWidth }
        let hide = view.bounds.width < barFixedWidth + 12 + countLabel.intrinsicContentSize.width
        if countLabel.isHidden != hide { countLabel.isHidden = hide }
    }
    override func viewDidDisappear() { super.viewDidDisappear(); stopRock() }

    /// Longest chain list shown in the popup. Hostile mmCIF files can carry one chain id per atom.
    static let maxChainChoices = 256
    func load(_ url: URL, maxBytes: Int = MoleculeParser.maxBytes, completion: @escaping (Error?) -> Void = { _ in }) {
        _ = view
        stopRock(); cancellation.cancel(); worker.cancelAllOperations()
        let ticket = UUID(); generation = ticket; renderGeneration = UUID()
        sourceURL = url
        molecule = nil; built = nil; camera = nil; selected = []
        sceneView.scene = nil
        addOns.forEach { $0.structureDidChange() }
        heading.stringValue = url.lastPathComponent; detail.stringValue = "Reading local structure…"
        inspector.stringValue = ""; note.stringValue = ""
        controls.forEach { $0.isEnabled = false }
        // The file read is bounded. Newer requests supersede queued parsing/build work.
        worker.addOperation { [weak self] in
            let result = Result { try MoleculeParser.read(url, maxBytes: maxBytes) }
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { completion(CocoaError(.userCancelled)); return }
                switch result {
                case .success(let molecule): self.show(molecule, completion: completion)
                case .failure(let error):
                    var message = error.localizedDescription
                    if case MoleculeError.tooLarge = error, maxBytes < MoleculeParser.maxBytes {
                        message = "This structure is too large for a Quick Look preview (\(maxBytes / 1_048_576) MiB or \(MoleculeParser.maxAtoms.formatted()) atoms). Open it in PDB Peek instead."
                    }
                    self.detail.stringValue = "Preview unavailable"; self.note.stringValue = message
                    completion(error)
                }
            }
        }
    }
    func show(_ loaded: Molecule, completion: @escaping (Error?) -> Void = { _ in }) {
        _ = view
        var molecule = loaded
        let allChains = Array(Set(molecule.atoms.map(\.chain))).sorted()
        if allChains.count > Self.maxChainChoices {
            molecule.notes.append("Chain filter lists the first \(Self.maxChainChoices) of \(allChains.count.formatted()) chains.")
        }
        stopRock(); self.molecule = molecule; built = nil; selected = []
        addOns.forEach { $0.structureDidChange() }
        heading.stringValue = molecule.title
        representation.selectItem(at: 0); coloring.selectItem(at: 0)
        water.state = .on; hydrogen.state = .on
        chainValues = Array(allChains.prefix(Self.maxChainChoices))
        chains.removeAllItems(); chains.addItem(withTitle: "All chains")
        chains.addItems(withTitles: chainValues.map { $0.isEmpty ? "Unassigned chain" : "Chain \($0)" })
        render(preserveView: false, completion: completion)
    }
    @objc private func displayChanged() { render(preserveView: true) }

    // MARK: Menu actions
    // These are reached through the responder chain (menu items have no fixed target), so each menu item
    // acts on the structure shown in the key window and is disabled when there is none.
    var hasStructure: Bool { built != nil && molecule != nil }
    var chainMenuTitles: [String] { (0..<chains.numberOfItems).map { chains.itemTitle(at: $0) } }
    var selectedChainIndex: Int { chains.indexOfSelectedItem }
    @objc func selectRepresentation(_ sender: NSMenuItem) {
        guard hasStructure, (0..<representation.numberOfItems).contains(sender.tag) else { return }
        representation.selectItem(at: sender.tag); displayChanged()
    }
    @objc func selectColoring(_ sender: NSMenuItem) {
        guard hasStructure, (0..<coloring.numberOfItems).contains(sender.tag) else { return }
        coloring.selectItem(at: sender.tag); displayChanged()
    }
    @objc func selectChain(_ sender: NSMenuItem) {
        guard hasStructure, chains.isEnabled, (0..<chains.numberOfItems).contains(sender.tag) else { return }
        chains.selectItem(at: sender.tag); displayChanged()
    }
    @objc func toggleWaterFromMenu(_ sender: Any?) { guard hasStructure else { return }; water.state = water.state == .on ? .off : .on; displayChanged() }
    @objc func toggleHydrogensFromMenu(_ sender: Any?) { guard hasStructure else { return }; hydrogen.state = hydrogen.state == .on ? .off : .on; displayChanged() }
    @objc func toggleRockFromMenu(_ sender: Any?) {
        guard hasStructure, rock.isEnabled else { return }
        rock.state = rock.state == .on ? .off : .on; toggleRock()
    }

    /// Renders the current view at 2x its point size. Falls back to a plain view snapshot without a Metal device.
    func renderCurrentImage() -> (image: NSImage, png: Data)? {
        guard hasStructure, let scene = sceneView.scene else { return nil }
        let size = ImageExport.pixelSize(forViewSize: sceneView.bounds.size)
        guard let image = ImageExport.render(scene: scene, pointOfView: sceneView.pointOfView, pixelSize: size) ?? Optional(sceneView.snapshot()),
              let png = ImageExport.pngData(from: image) else { return nil }
        return (image, png)
    }
    @objc func copy(_ sender: Any?) {
        guard let rendered = renderCurrentImage() else { NSSound.beep(); return }
        if !ImageExport.copy(image: rendered.image, png: rendered.png) { NSSound.beep() }
    }
    /// Writes the 2x PNG of the current view to a location the user already chose.
    func writePNG(to url: URL) throws {
        guard let rendered = renderCurrentImage() else { throw CocoaError(.fileWriteUnknown) }
        try rendered.png.write(to: url)
    }
    @objc func exportPNG(_ sender: Any?) {
        guard hasStructure, let window = view.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.title = "Export as PNG"
        panel.message = "Saves the current view as a 2× PNG image."
        panel.nameFieldStringValue = ImageExport.defaultFileName(forTitle: molecule?.title)
        panel.beginSheetModal(for: window) { [weak self, weak window] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do { try self.writePNG(to: url) } catch {
                guard let window else { return }
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let ready = hasStructure
        switch item.action {
        case #selector(selectRepresentation(_:)): item.state = item.tag == representation.indexOfSelectedItem ? .on : .off; return ready
        case #selector(selectColoring(_:)): item.state = item.tag == coloring.indexOfSelectedItem ? .on : .off; return ready
        case #selector(selectChain(_:)): item.state = item.tag == chains.indexOfSelectedItem ? .on : .off; return ready && chains.isEnabled
        case #selector(toggleWaterFromMenu(_:)): item.state = water.state; return ready
        case #selector(toggleHydrogensFromMenu(_:)): item.state = hydrogen.state; return ready
        case #selector(toggleRockFromMenu(_:)): item.state = rock.state; return ready && rock.isEnabled
        case #selector(focusAtom), #selector(clearSelection): return !selected.isEmpty
        case #selector(resetCamera), #selector(copy(_:)), #selector(exportPNG(_:)): return ready
        default:
            for addOn in addOns { if let answer = addOn.validate(item) { return answer } }
            return true
        }
    }
    private func render(preserveView: Bool, completion: @escaping (Error?) -> Void = { _ in }) {
        guard let molecule else { return }
        let wantedRock = rock.state == .on
        stopRock(); cancellation.cancel(); worker.cancelAllOperations()
        let token = BuildCancellation(); cancellation = token
        let ticket = UUID(); renderGeneration = ticket
        let oldCamera = preserveView ? sceneView.pointOfView?.presentation.simdWorldTransform : nil
        let oldTarget = sceneView.defaultCameraController.target
        let oldRotation = preserveView ? built?.moleculeRoot.simdOrientation : nil
        var options = DisplayOptions(representation: Representation(rawValue: representation.indexOfSelectedItem) ?? .automatic,
                                     coloring: Coloring(rawValue: coloring.indexOfSelectedItem) ?? .element,
                                     filter: AtomFilter(chain: (1...chainValues.count).contains(chains.indexOfSelectedItem) ? chainValues[chains.indexOfSelectedItem-1] : nil,
                                                        showWater: water.state == .on, showHydrogen: hydrogen.state == .on))
        addOns.forEach { $0.adjust(&options) }
        displayOptions = options
        detail.stringValue = "Preparing view…"; rock.isEnabled = false
        worker.addOperation { [weak self] in
            let result = MoleculeSceneBuilder.build(molecule, options: options, cancellation: token)
            DispatchQueue.main.async {
                guard let self, self.renderGeneration == ticket, let result else { completion(CocoaError(.userCancelled)); return }
                self.built = result
                if let oldRotation { result.moleculeRoot.simdOrientation = oldRotation }
                let camera = SCNNode(); camera.camera = SCNCamera()
                camera.camera?.fieldOfView = 45; camera.camera?.projectionDirection = .vertical
                camera.camera?.zNear = 0.01; camera.camera?.zFar = Double(max(simd_length(result.halfExtent)*20,100))
                self.view.layoutSubtreeIfNeeded()
                let aspect = Float(max(self.sceneView.bounds.width,1)/max(self.sceneView.bounds.height,1))
                let half = result.halfExtent
                let fit = max(half.y+1.5,(half.x+1.5)/max(aspect,0.25))/tan(Float.pi/8)
                self.initialCamera = SCNVector3(0,0,fit*1.12+half.z+2)
                camera.position = self.initialCamera
                if let oldCamera { camera.simdWorldTransform = oldCamera }
                result.scene.rootNode.addChildNode(camera); self.camera = camera
                self.sceneView.scene = result.scene; self.sceneView.pointOfView = camera
                self.sceneView.defaultCameraController.pointOfView = camera
                self.sceneView.defaultCameraController.target = oldCamera == nil ? SCNVector3Zero : oldTarget
                self.detail.stringValue = result.summary + (self.compactChrome ? "" : " · LOCAL")
                self.countLabel.stringValue = result.summary.components(separatedBy: " · ").first ?? ""; self.view.needsLayout = true
                self.note.stringValue = self.compactChrome
                    ? ([result.summary] + [result.legend] + molecule.notes).filter { !$0.isEmpty }.joined(separator: " · ")
                    : result.legend + "\nDrag to orient · Scroll to zoom · " + molecule.notes.joined(separator: " ")
                self.note.toolTip = self.note.stringValue
                self.controls.forEach { $0.isEnabled = true }
                let hasContent = !result.visible.isEmpty || options.addOnDrawsContent
                self.rock.isEnabled = hasContent
                self.chains.isEnabled = self.chainValues.count > 1
                let visible = Set(result.visible).union(options.hidden); self.selected.removeAll { !visible.contains($0) }
                self.updateSelection()
                self.addOns.forEach { $0.sceneDidRebuild() }
                if !hasContent { self.inspector.stringValue = "No atoms match these filters. Enable Water / Hydrogens or choose another chain." }
                if wantedRock && hasContent { self.rock.state = .on; self.startRock() }
                completion(nil)
            }
        }
    }

    @objc private func toggleRock() { if rock.state == .on { startRock() } else { stopRock() } }
    private func startRock() {
        guard let root = built?.moleculeRoot, let camera = sceneView.pointOfView else { return }
        root.removeAction(forKey: "rock")
        let base = root.simdOrientation
        let axis = simd_normalize(camera.presentation.simdWorldUp)
        // One transform changes per frame. Atom geometry is never rebuilt by rocking.
        let motion = SCNAction.customAction(duration: 8) { node, elapsed in
            node.simdOrientation = simd_quatf(angle: Inspection.rockAngle(elapsed: Double(elapsed)), axis: axis) * base
        }
        root.runAction(.repeatForever(motion), forKey: "rock")
        sceneView.isPlaying = true
        setRockTitle("Stop rocking"); rock.state = .on
    }
    private func stopRock() {
        if let root = built?.moleculeRoot, root.action(forKey: "rock") != nil {
            let pose = root.presentation.simdOrientation
            root.removeAction(forKey: "rock"); root.simdOrientation = pose
        }
        sceneView.isPlaying = false
        setRockTitle("Rock"); rock.state = .off
    }
    /// The compact bar shows only the symbol; the title still names the button for VoiceOver.
    private func setRockTitle(_ title: String) {
        if compactChrome { rock.title = ""; rock.setAccessibilityLabel(title) } else { rock.title = title }
    }
    @objc func resetCamera() {
        stopRock()
        guard let camera else { return }
        built?.moleculeRoot.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0,1,0))
        sceneView.defaultCameraController.stopInertia()
        camera.position = initialCamera; camera.eulerAngles = SCNVector3Zero
        sceneView.pointOfView = camera; sceneView.defaultCameraController.pointOfView = camera
        sceneView.defaultCameraController.target = SCNVector3Zero
    }
    @objc func clearSelection() { selected = []; updateSelection() }
    @objc func focusAtom() {
        guard let i = selected.last, let molecule else { return }
        focusCamera(on: molecule.atoms[i].position, distance: 12)
    }
    /// Points the camera at a position in the structure's own coordinates from the given distance (Å),
    /// keeping the current viewing direction.
    func focusCamera(on point: SIMD3<Float>, distance: Float) {
        guard let built, let camera = sceneView.pointOfView else { return }
        stopRock()
        let world = built.moleculeRoot.simdConvertPosition(point-built.center, to: nil)
        let direction = simd_normalize(camera.presentation.simdWorldFront)
        camera.simdWorldPosition = world-direction*distance
        sceneView.defaultCameraController.target = SCNVector3(world)
        sceneView.defaultCameraController.pointOfView = camera
    }
    private func pickAtom(at point: NSPoint) {
        guard let built, let molecule, let pov = sceneView.pointOfView, let camera = pov.camera else { return }
        var picked: Int?
        // For detailed spheres, respect the actual visible front surface.
        if let hit = sceneView.hitTest(point, options: [.categoryBitMask: 1, .searchMode: SCNHitTestSearchMode.closest.rawValue]).first,
           let name = hit.node.name, name.hasPrefix("atom:"), let i = Int(name.dropFirst(5)) { picked = i }
        if picked == nil {
            // Point/line/trace views: project in a single linear pass, only on a click.
            // No per-frame picking or per-atom SceneKit calls for large structures.
            let projection = simd_float4x4(camera.projectionTransform(withViewportSize: sceneView.bounds.size))
            let matrix = projection * simd_inverse(pov.presentation.simdWorldTransform) * built.moleculeRoot.presentation.simdWorldTransform
            let width = Float(sceneView.bounds.width), height = Float(sceneView.bounds.height)
            let px = Float(point.x), py = Float(sceneView.isFlipped ? sceneView.bounds.height-point.y : point.y)
            var best: Float = 14*14, depth = Float.greatestFiniteMagnitude
            for i in built.visible {
                let p = molecule.atoms[i].position-built.center
                let clip = matrix * SIMD4(p.x,p.y,p.z,1)
                guard clip.w > 0 else { continue }
                let ndc = SIMD3(clip.x,clip.y,clip.z)/clip.w
                guard ndc.z >= -1 && ndc.z <= 1 else { continue }
                let x = (ndc.x+1)*width/2, y = (ndc.y+1)*height/2
                let d = (x-px)*(x-px)+(y-py)*(y-py)
                if d < best-0.1 || (abs(d-best) < 0.1 && ndc.z < depth) { best = d; depth = ndc.z; picked = i }
            }
        }
        guard let i = picked else { return }
        selected = [i]
        updateSelection()
        for addOn in addOns where addOn.atomPicked(i) { break }
    }
    /// Atom name, residue and chain, e.g. "CA · THR 1 · chain A".
    static func identity(of i: Int, in molecule: Molecule) -> String {
        let a = molecule.atoms[i]
        return [a.name.isEmpty ? "\(a.element) #\(i+1)" : a.name, a.residueName + (a.residueID.isEmpty ? "" : " \(a.residueID)"), a.chain.isEmpty ? "" : "chain \(a.chain)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Replaces the inspector line under the structure (add-ons use it for their own status).
    func setInspectorText(_ text: String) { inspector.stringValue = text; inspector.toolTip = text }
    /// Adds controls to the end of the first (only, when compact) control row, after a little extra space.
    func appendToControlRow(_ views: [NSView]) {
        _ = view
        if compactChrome { appendToBar(views); return }
        guard let row = topStack.arrangedSubviews.compactMap({ $0 as? NSStackView }).first else { addAccessoryRow(views); return }
        if compactChrome, let last = row.arrangedSubviews.last { row.setCustomSpacing(18, after: last) }
        for v in views {
            if compactChrome { (v as? NSControl)?.controlSize = .small; (v as? NSControl)?.font = .systemFont(ofSize: NSFont.smallSystemFontSize) }
            row.addArrangedSubview(v)
        }
    }
    /// Adds choices after the standard ones in the Style popup and returns the index of the first. Add-ons read
    /// `styleIndex` in `adjust` to see whether one of theirs is chosen (the standard drawing then uses Auto).
    func addStyleChoices(_ titles: [String]) -> Int { let first = representation.numberOfItems; titles.forEach(representation.addItem(withTitle:)); return first }
    /// Adds choices after the standard ones in the Color popup and returns the index of the first.
    func addColorChoices(_ titles: [String]) -> Int { let first = coloring.numberOfItems; titles.forEach(coloring.addItem(withTitle:)); return first }
    var styleIndex: Int { representation.indexOfSelectedItem }
    var colorIndex: Int { coloring.indexOfSelectedItem }
    /// Rebuilds the scene with the current controls, keeping the camera.
    func refreshDisplay() { guard molecule != nil else { return }; render(preserveView: true) }
    /// Selects atoms as if clicked (the last one is described), optionally moving the camera to `focusOn`.
    /// Add-ons are not told, so this never starts a measurement.
    func select(_ indices: [Int], focusOn: Int? = nil) {
        guard let molecule else { return }
        selected = indices.filter { molecule.atoms.indices.contains($0) }
        if let focusOn, molecule.atoms.indices.contains(focusOn) { selected.removeAll { $0 == focusOn }; selected.append(focusOn) }
        updateSelection()
        if focusOn != nil { focusAtom() }
    }
    var selectedAtoms: [Int] { selected }
    /// Adds a full-width view between the structure and the inspector line.
    func addBottomAccessory(_ accessory: NSView) {
        _ = view
        let stack: NSStackView
        if let existing = bottomAccessories { stack = existing } else {
            stack = NSStackView(); stack.orientation = .vertical; stack.spacing = 4; stack.alignment = .leading
            stack.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(stack)
            sceneBottom?.isActive = false
            NSLayoutConstraint.activate([
                sceneView.bottomAnchor.constraint(equalTo: stack.topAnchor, constant: -4),
                stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12), stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
                stack.bottomAnchor.constraint(equalTo: inspector.topAnchor, constant: -6)
            ])
            bottomAccessories = stack
        }
        stack.addArrangedSubview(accessory)
        accessory.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    /// Everything needed to put the window back the way it looks now (controls, camera and structure rotation).
    func currentDisplayState() -> ViewerDisplayState? {
        guard hasStructure, let pov = sceneView.pointOfView, let root = built?.moleculeRoot else { return nil }
        let t = pov.presentation.simdWorldTransform, q = root.presentation.simdOrientation, target = sceneView.defaultCameraController.target
        let chainIndex = chains.indexOfSelectedItem
        return ViewerDisplayState(style: representation.indexOfSelectedItem, color: coloring.indexOfSelectedItem,
                                  chain: chainIndex >= 1 && chainIndex <= chainValues.count ? chainValues[chainIndex-1] : nil,
                                  water: water.state == .on, hydrogens: hydrogen.state == .on,
                                  camera: [t.columns.0, t.columns.1, t.columns.2, t.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] },
                                  rotation: [q.imag.x, q.imag.y, q.imag.z, q.real], target: [Float(target.x), Float(target.y), Float(target.z)])
    }
    /// Restores a state from `currentDisplayState`. Values that do not fit this structure fall back to defaults.
    func apply(_ state: ViewerDisplayState, completion: @escaping (Error?) -> Void = { _ in }) {
        guard molecule != nil else { completion(CocoaError(.featureUnsupported)); return }
        representation.selectItem(at: (0..<representation.numberOfItems).contains(state.style) ? state.style : 0)
        coloring.selectItem(at: (0..<coloring.numberOfItems).contains(state.color) ? state.color : 0)
        chains.selectItem(at: state.chain.flatMap { chainValues.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        water.state = state.water ? .on : .off; hydrogen.state = state.hydrogens ? .on : .off
        render(preserveView: false) { [weak self] error in
            guard let self, error == nil, let camera = self.camera, let root = self.built?.moleculeRoot else { completion(error); return }
            if state.camera.count == 16, state.camera.allSatisfy(\.isFinite) {
                let c = state.camera
                camera.simdWorldTransform = simd_float4x4(SIMD4(c[0],c[1],c[2],c[3]), SIMD4(c[4],c[5],c[6],c[7]), SIMD4(c[8],c[9],c[10],c[11]), SIMD4(c[12],c[13],c[14],c[15]))
            }
            if state.rotation.count == 4, state.rotation.allSatisfy(\.isFinite) {
                root.simdOrientation = simd_normalize(simd_quatf(ix: state.rotation[0], iy: state.rotation[1], iz: state.rotation[2], r: state.rotation[3]))
            }
            if state.target.count == 3, state.target.allSatisfy(\.isFinite) {
                self.sceneView.defaultCameraController.target = SCNVector3(state.target[0], state.target[1], state.target[2])
            }
            self.sceneView.defaultCameraController.pointOfView = camera
            completion(nil)
        }
    }
    /// Adds a group of tool controls: in app windows, to the compact bar; otherwise (Quick Look's layout) as a row of its own.
    func appendToToolRow(_ views: [NSView]) {
        _ = view
        guard compactChrome else { addAccessoryRow(views); return }
        appendToBar(views)
    }
    /// Adds a row of controls under the built-in rows. Add-on controls manage their own enabled state.
    func addAccessoryRow(_ views: [NSView]) {
        _ = view
        if compactChrome { appendToBar(views); return }
        let row = NSStackView(views: views); row.spacing = compactChrome ? 8 : 10
        if compactChrome { for v in views { (v as? NSControl)?.controlSize = .small; (v as? NSControl)?.font = .systemFont(ofSize: NSFont.smallSystemFontSize) } }
        addOnRows.append(row)
        topStack.addArrangedSubview(row)
    }
    // MARK: Compact bar (app windows)

    private func buildBar() {
        bar.wantsLayer = true; bar.layer?.backgroundColor = Self.barColor.cgColor
        bar.setAccessibilityElement(false)
        let line = NSView(); line.wantsLayer = true; line.layer?.backgroundColor = NSColor(white: 1, alpha: 0.09).cgColor
        // Water and Hydrogens become toggle buttons (same on/off state as the checkboxes in Quick Look's layout).
        rock.setButtonType(.pushOnPushOff); setRockTitle("Rock")
        for control in [representation, coloring, chains, water, hydrogen, rock, focus, clear, reset] as [NSControl] { Self.styleForBar(control) }
        water.toolTip = "Show water molecules"; hydrogen.toolTip = "Show hydrogen atoms"
        Self.symbol(rock, "arrow.left.and.right.circle", tip: "Rock: swing gently ±20°. Click again or drag to stop.")
        Self.symbol(focus, "scope", tip: "Focus on the selected atom")
        Self.symbol(clear, "xmark.circle", tip: "Clear the selection")
        Self.symbol(reset, "arrow.counterclockwise", tip: "Reset the view")
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular); countLabel.textColor = NSColor(white: 0.62, alpha: 1)
        countLabel.alignment = .right; countLabel.lineBreakMode = .byTruncatingTail
        countLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        barStack.orientation = .horizontal; barStack.alignment = .centerY; barStack.spacing = 4
        barStack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 12)
        barStack.detachesHiddenViews = true
        for v in [representation, coloring, chains] as [NSView] { barStack.addArrangedSubview(v) }
        barStack.addArrangedSubview(Self.barSeparator())
        for v in [water, hydrogen] as [NSView] { barStack.addArrangedSubview(v) }
        barStack.addArrangedSubview(Self.barSeparator())
        for v in [rock, focus, clear, reset] as [NSView] { barStack.addArrangedSubview(v) }
        barStack.addArrangedSubview(countLabel)
        barStack.setCustomSpacing(12, after: reset)
        for v in [bar, barStack, line] { v.translatesAutoresizingMaskIntoConstraints = false }
        bar.addSubview(barStack); bar.addSubview(line); view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: 34),
            barStack.leadingAnchor.constraint(equalTo: bar.leadingAnchor), barStack.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            barStack.topAnchor.constraint(equalTo: bar.topAnchor), barStack.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: bar.leadingAnchor), line.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bar.bottomAnchor), line.heightAnchor.constraint(equalToConstant: 1),
        ])
    }
    /// Adds a group of controls to the bar, after a separator and before the atom count.
    private func appendToBar(_ views: [NSView]) {
        guard !views.isEmpty else { return }
        let at = barStack.arrangedSubviews.firstIndex(of: countLabel) ?? barStack.arrangedSubviews.count
        if let previous = barStack.arrangedSubviews[..<at].last { barStack.setCustomSpacing(4, after: previous) }
        let group = [Self.barSeparator()] + views
        for (k, v) in group.enumerated() {
            if let control = v as? NSControl { Self.styleForBar(control) }
            if let field = v as? NSTextField, !field.isEditable { field.font = .systemFont(ofSize: 11); field.textColor = NSColor(white: 0.62, alpha: 1) }
            barStack.insertArrangedSubview(v, at: at + k)
        }
        if let last = views.last { barStack.setCustomSpacing(12, after: last) }
    }
    /// The narrowest the window can be with every bar control visible (the atom count may hide).
    var minimumBarWidth: CGFloat {
        _ = view
        guard compactChrome else { return 0 }
        let shown = countLabel.isHidden
        countLabel.isHidden = true; barStack.layoutSubtreeIfNeeded()
        barFixedWidth = barStack.fittingSize.width
        countLabel.isHidden = shown
        return barFixedWidth
    }
    /// Small toolbar-style control for the compact bar.
    static func styleForBar(_ control: NSControl) {
        control.controlSize = .small
        control.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        guard let button = control as? NSButton else { return }
        if #available(macOS 14.0, *) { button.bezelStyle = .toolbar } else { button.bezelStyle = .texturedRounded }
    }
    /// Shows a symbol instead of the title (the title stays for VoiceOver and menus) with a tooltip.
    static func symbol(_ button: NSButton, _ name: String, tip: String? = nil) {
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: button.title) {
            button.image = image; button.imagePosition = .imageOnly
        }
        button.toolTip = tip ?? button.title
    }
    private static func barSeparator() -> NSView {
        let line = NSView(); line.wantsLayer = true; line.layer?.backgroundColor = NSColor(white: 1, alpha: 0.14).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([line.widthAnchor.constraint(equalToConstant: 1), line.heightAnchor.constraint(equalToConstant: 16)])
        return line
    }
    private func updateSelection() {
        annotations.removeFromParentNode(); annotations.childNodes.forEach { $0.removeFromParentNode() }
        focus.isEnabled = !selected.isEmpty; clear.isEnabled = !selected.isEmpty
        guard let molecule, let built, let i = selected.last else {
            inspector.stringValue = addOns.lazy.compactMap { $0.idleHint }.first ?? "Click an atom for identity, residue, occupancy, and B-factor."
            return
        }
        let a = molecule.atoms[i]
        var text = Self.identity(of: i, in: molecule) + " · " + a.element
        if let occupancy = a.occupancy { text += String(format: " · occ %.2f",occupancy) }
        if let b = a.bFactor { text += String(format: " · B %.2f",b) }
        text += String(format: "\nXYZ %.3f, %.3f, %.3f Å",a.position.x,a.position.y,a.position.z)
        inspector.stringValue = text; inspector.toolTip = text
        let material = SCNMaterial(); material.diffuse.contents = NSColor.systemYellow; material.lightingModel = .constant
        for index in selected {
            let geometry = SCNSphere(radius: 0.48); geometry.segmentCount = 12; geometry.materials = [material]
            let node = SCNNode(geometry: geometry); node.simdPosition = molecule.atoms[index].position-built.center; node.categoryBitMask = 2
            annotations.addChildNode(node)
        }
        built.moleculeRoot.addChildNode(annotations)
    }
}

/// A snapshot of a viewer's controls and camera, for restoring a view later.
struct ViewerDisplayState: Codable, Equatable {
    var style: Int
    var color: Int
    var chain: String?
    var water: Bool
    var hydrogens: Bool
    /// World transform of the camera, column-major.
    var camera: [Float]
    /// Structure rotation quaternion (x, y, z, w).
    var rotation: [Float]
    var target: [Float]
}
