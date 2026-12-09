#!/usr/bin/env python3
"""Check shipped entitlements and obvious runtime network/process APIs.
This is a regression check, not a proof or full security audit.
"""
from pathlib import Path
import plistlib, subprocess, sys, re
root = Path(__file__).resolve().parent.parent
allowed = {
 'App.entitlements': {'com.apple.security.app-sandbox':True, 'com.apple.security.files.user-selected.read-write':True},
 'QuickLook.entitlements': {'com.apple.security.app-sandbox':True}
}
for name, expected in allowed.items():
    assert plistlib.loads((root/'Resources'/name).read_bytes()) == expected, name
pattern = re.compile(r'\b(URLSession|URLRequest|NWConnection|NWListener|WKWebView|WebView|Process|socket|connect|CFHTTPMessage|NSAppleScript)\b|https?://')
for path in (root/'Sources').rglob('*.swift'):
    # A scene-description attribute name (outputs:surface.connect) is text in an exported file, not a network call.
    assert not pattern.search(path.read_text().replace('outputs:surface.connect', '')), f'Unexpected network/process reference: {path}'
if len(sys.argv) > 1:
    app = Path(sys.argv[1])
    for binary, key in [(app, 'App.entitlements'),(app/'Contents/PlugIns/PDBPeekQuickLook.appex','QuickLook.entitlements')]:
        result = subprocess.run(['codesign','-d','--entitlements',':-',str(binary)],capture_output=True,check=True)
        entitlements = plistlib.loads(result.stdout)
        # Development team/application identifiers may be added by signing tools.
        for k,v in allowed[key].items(): assert entitlements.get(k) == v, f'{binary}: {k}'
        assert not any(k.startswith('com.apple.security.network.') or k.startswith('com.apple.security.temporary-exception.') for k in entitlements), str(binary)
        assert entitlements.get('com.apple.security.app-sandbox') is True, f'{binary}: sandbox must be on'
        assert 'com.apple.security.get-task-allow' not in entitlements, f'{binary}: get-task-allow must not ship'
    assert (app/'Contents/Resources/PrivacyInfo.xcprivacy').is_file(), 'missing app privacy manifest'
    assert (app/'Contents/Resources/1CRN.pdb').is_file() and (app/'Contents/Resources/ethanol.xyz').is_file(), 'missing bundled sample molecules'
    ext_ents = plistlib.loads(subprocess.run(['codesign','-d','--entitlements',':-',str(app/'Contents/PlugIns/PDBPeekQuickLook.appex')],capture_output=True,check=True).stdout)
    assert not any(k.startswith('com.apple.security.files.') for k in ext_ents), 'the Quick Look extension must not have file entitlements'
    assert (app/'Contents/PlugIns/PDBPeekQuickLook.appex/Contents/Resources/PrivacyInfo.xcprivacy').is_file(), 'missing extension privacy manifest'
    info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
    assert info['CFBundleIdentifier'] == 'com.lospalmos.pdbpeek' and info['NSHumanReadableCopyright'] == 'Copyright (c) 2026 Los Palmos LLC'
    ext = plistlib.loads((app/'Contents/PlugIns/PDBPeekQuickLook.appex/Contents/Info.plist').read_bytes())
    assert ext['CFBundleIdentifier'] == 'com.lospalmos.pdbpeek.quicklook'
    assert set(ext['NSExtension']['NSExtensionAttributes']['QLSupportedContentTypes']) == {t['UTTypeIdentifier'] for t in info['UTImportedTypeDeclarations']}
print('Privacy regression checks passed: sandbox enabled, no network entitlements, no flagged runtime APIs.')
