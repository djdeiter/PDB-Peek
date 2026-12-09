<p align="center">
  <img src="Resources/logo.svg" width="128" alt="PDB Peek logo">
</p>

# PDB Peek

A free, open-source molecular viewer for macOS. Select a PDB file in Finder, press the **space bar**, and explore its structure in 3D. No account, file upload, analytics, or app-initiated network connections.

PDB Peek includes a native **Quick Look extension** and a standalone viewer. It uses Swift, AppKit, and SceneKit, with no third-party runtime dependencies.

## How it works

1. Put **PDB Peek.app** in **Applications** and open it once.
2. Select a supported molecular file in Finder.
3. Press **space** to preview. Click **Rock** for a smooth ±20° back-and-forth swing over eight seconds. Click again or drag the structure to stop; dragging also lets you orient it manually. Scroll to zoom, and use **Reset view** to return to the starting angle.

The app can be closed after installation; macOS loads its extension when needed. You can also open files directly in PDB Peek or drop them onto its small drop box.

This adds molecular previews to **Finder Quick Look**. It does not modify Apple's Preview app, install a background agent, or force itself to become your default editor. It does not generate Finder icon thumbnails.

If a preview does not appear, enable **PDB Peek** in **System Settings → General → Login Items & Extensions → Quick Look** on macOS 15 or later. On older macOS versions, search Settings for **Extensions**. Apple documents this setting in its [Login Items & Extensions guide](https://support.apple.com/guide/mac-help/mtusr003/mac). Another installed extension may compete for the same file type; disable that extension if necessary, then close and reopen the preview.

## Supported files

| Format | Extensions | Initial support |
| --- | --- | --- |
| Protein Data Bank | `.pdb`, `.ent` | ATOM/HETATM coordinates, first model, blank/A/1 alternate locations, CONECT plus estimated nearby bonds |
| Macromolecular CIF | `.cif`, `.mmcif` | First Cartesian `_atom_site` loop and model; quoted/multiline values and arbitrary column order |
| XYZ | `.xyz` | First frame; coordinates interpreted as angstroms |
| MDL MOL / SDF | `.mol`, `.sdf` | V2000; first molecule; explicit bonds |
| Tripos MOL2 | `.mol2` | First molecule; atom types and explicit bonds |

## Menus, export and samples

- **Standard Mac menus:** App (About, Services, Hide, Quit), File (Open, Open Recent, Close, Export as PNG), Edit, View (style, color, chain, water, hydrogens, rock, reset, full screen), Window, and Help. View, Copy and Export items are disabled when no structure is open.
- **Export as PNG** (⇧⌘E) saves the current view at 2x the window's point size through a Save panel. **Copy** (⌘C) puts the same image on the clipboard as an image and PNG.
- **Samples:** Help > Open Sample (Crambin) opens the bundled crambin structure (PDB entry 1CRN, 327 atoms, from the RCSB Protein Data Bank, public domain CC0); Help > Open Sample (Ethanol) opens a tiny illustrative molecule. Samples are read from the app bundle and are not added to Open Recent.
- **Help** (⌘?) opens a short in-app guide.

## Inspection tools

- **Rock:** smooth back-and-forth movement around the current viewing axis. No directional step buttons; no animation runs while stopped.
- **Views:** Auto, ball-and-stick, approximate space filling, backbone trace, lines, and points.
- **Colors:** element, chain, and residue-order rainbow. Missing metadata is gray.
- **Filters:** choose a chain, hide waters, or hide hydrogens.
- **Inspect:** click an atom for its identity, residue, coordinates, occupancy, and B-factor where available.
- **Focus atom / Clear / Reset view:** inspect a local area and return to the whole structure.

Display changes preserve the current camera. Auto uses ball-and-stick through 1,500 visible atoms, then backbone traces when available or batched points otherwise. Detailed spheres are capped at 4,000 visible atoms. Large line sets use batched geometry; the line display caps at 200,000 bonds. File limits remain **32 MiB** and **100,000 atoms**. Parsing and scene construction run off the UI thread. Picking runs only on a click, and rocking changes one transform rather than rebuilding atom geometry.

Backbone is a C-alpha/phosphate trace, not a secondary-structure cartoon. It avoids joining different chains, PDB TER segments, duplicate residues, and large spatial gaps. Space-filling radii and distance-inferred bonds are illustrative, not calibrated chemical assignments. Explicit bond orders are drawn as single sticks. V3000, fractional-coordinate CIF, later trajectory frames, compressed files, surfaces, density maps, structural alignment, and coordinate editing are not implemented. This is a lightweight inspection app, not a replacement for Coot's refinement tools or the full PyMOL toolset.

## Privacy by construction

- The app and extension are **sandboxed**.
- Neither has an incoming or outgoing **network entitlement**.
- The app requests only **read/write access to user-selected files**: it reads files you open and writes the PNG you export through the Save panel. The Quick Look extension has the sandbox only; Quick Look supplies its preview file.
- No telemetry SDKs, account system, web views, remote scripts, updater, crash-reporting service, shell commands, or external molecular renderer.
- No application-managed history, structure cache, or modified copies of opened molecules.
- Parsing and rendering happen on your Mac. There is no PDB-ID lookup or automatic structure download.

These claims concern PDB Peek's code and entitlements. macOS may perform its own signing checks, create system caches, or download a file you selected from iCloud or another file provider. Finder's own Share button is also controlled by macOS. PDB Peek does not disable those operating-system features.

You can inspect the [app entitlements](Resources/App.entitlements), [extension entitlements](Resources/QuickLook.entitlements), and [runtime source](Sources). The included [privacy regression check](scripts/audit-privacy.py) verifies the expected sandbox settings and flags obvious network/process APIs. It is not a substitute for an independent security audit.

## Requirements

- macOS **13 Ventura or later**.
- Apple Silicon or Intel Mac. The build script produces a universal binary.
- Building requires full **Xcode 15 or later** with its command-line tools selected; the initial build was verified with Xcode 26.

## Build from source

```bash
git clone https://github.com/djdeiter/PDB-Peek.git
cd PDB-Peek
./scripts/build.sh
open "dist/PDB Peek.app"
```

The script runs parser tests, builds both architectures, checks signatures and entitlements, and writes:

- `dist/PDB Peek.app`
- `dist/PDB-Peek-1.0-local.zip`

No package manager, third-party package resolution, or network service is needed to compile the checked-out source. The local build uses an **ad-hoc signature**, so it is intended for local testing rather than frictionless public distribution. Do not disable Gatekeeper globally to install a build. Maintainers should publish a signed, notarized disk image using the [release instructions](docs/RELEASING.md).

Alternatively, open `PDBPeek.xcodeproj` in Xcode and select the **PDBPeek** scheme.

The vector logo and the app icon asset catalog (`Resources/Assets.xcassets`, used by the Xcode project) are checked in. To regenerate the catalog from `Resources/logo.png`:

```bash
swift scripts/make-appiconset.swift Resources/logo.png Resources/Assets.xcassets
```

`scripts/make-icon.swift` and `Resources/AppIcon.icns` are the older .icns path and are no longer used by the project.

## Development and testing

```bash
swift test
swift run molecule-check /path/to/structure.pdb
python3 scripts/audit-privacy.py "dist/PDB Peek.app"
```

The parser tests cover the supported format families, alternate locations and models, invalid coordinates, malformed records, bond indexing, spatial bond inference, and bounded large/dense structures. GitHub Actions builds the universal app and uploads a **local test build**, not a notarized release.

The first local verification also opened an RCSB **1CRN** PDB in Finder Quick Look, exercised the rendering controls, confirmed that its PDB and mmCIF versions each parse to 327 atoms, and previewed all six format families plus large/invalid input. See [validation notes](docs/VALIDATION.md) for remaining checks. macOS 13/14 and Intel runtime behavior still need testing on those systems.

## Project layout

- `Sources/MoleculeCore` — local parsers, molecular data, bounded bond inference.
- `Sources/Viewer` — shared native 3D view.
- `Sources/App` — drop box, file opening, drag and drop.
- `Sources/QuickLook` — Finder preview extension.
- `Sources/MoleculeCheck` — optional command-line parser check.
- `Resources` — file types, entitlements, sample molecule, logo, and app icon.
- `scripts` — build, privacy checks, project/icon generation, and notarized release packaging.

## Contributing

Bug reports, format fixtures, accessibility improvements, and compatibility testing are welcome. Include your macOS version, file format, and a minimal public or synthetic example. **Do not upload confidential molecular structures to public issues.** Keep runtime behavior offline and avoid adding telemetry or unnecessary dependencies.

## License

Copyright (c) 2026 Los Palmos LLC. [MIT](LICENSE), as selected in this repository. Free to use, modify, and redistribute under that license. Original logo artwork is included under the same license.
