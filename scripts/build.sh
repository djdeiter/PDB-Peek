#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build dist
swift test
xcodebuild -project PDBPeek.xcodeproj -scheme PDBPeek -configuration Release \
  -derivedDataPath build/DerivedData ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
APP="build/DerivedData/Build/Products/Release/PDB Peek.app"
codesign --verify --deep --strict "$APP"
python3 scripts/audit-privacy.py "$APP"
ditto "$APP" "dist/PDB Peek.app"
ditto -c -k --sequesterRsrc --keepParent "dist/PDB Peek.app" "dist/PDB-Peek-1.0-local.zip"
printf '\nLocal, ad-hoc signed build: dist/PDB Peek.app\n'
