<p align="center">
  <img src="Resources/logo.png" width="128" alt="PDB Peek logo">
</p>

<h1 align="center">PDB Peek</h1>

<p align="center">Preview molecular structures in Finder with Quick Look, and open them in a small, native 3D viewer.</p>

<p align="center">
  <img src="docs/images/screenshot.png" width="800" alt="Crambin in the PDB Peek viewer">
</p>

## What it does

- **Quick Look:** select a structure file in Finder and press the space bar.
- **Formats:** PDB, mmCIF, XYZ, MOL, SDF and MOL2.
- **Styles:** ball and stick, space filling, backbone, lines and points.
- **Colors:** by element, chain or residue rainbow.
- **Navigate:** rotate, zoom, rock and reset the view. Click an atom to see its details.
- **Export:** save or copy a PNG of the current view.

## Privacy

PDB Peek is sandboxed and uses no network. It reads the files you open and writes the PNGs you save.

## Install

Download **PDB-Peek-1.0.zip** from the [latest release](https://github.com/djdeiter/PDB-Peek/releases/latest), unzip it, and move **PDB Peek.app** to your Applications folder.

Or install with Homebrew:

```bash
brew install --cask djdeiter/tap/pdb-peek
```

## Requirements

macOS 13 Ventura or later (Apple silicon or Intel).

## License

[MIT](LICENSE) · Copyright (c) 2026 Los Palmos LLC
