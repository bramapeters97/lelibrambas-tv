#!/bin/bash
# This offline structural check does not contact Apple or validate distribution signing.
set -euo pipefail

archive="${1:?Pass a Premiere Release .xcarchive}"
project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$archive/Products/Applications/Premiere.app"
dsym="$archive/dSYMs/Premiere.app.dSYM/Contents/Resources/DWARF/Premiere"
for resource in "$archive/Info.plist" "$app/Info.plist" "$app/PrivacyInfo.xcprivacy"; do
    plutil -lint "$resource"
done
test -s "$app/Assets.car"
xcrun assetutil --info "$app/Assets.car" | python3 -c 'import json, sys; assert any(a.get("Name") == "RibbonIcon" and a.get("PixelWidth") == a.get("PixelHeight") == 1024 and a.get("Opaque") for a in json.load(sys.stdin)), "Expected a 1024px opaque app icon"'
xcrun assetutil --info "$app/Assets.car" | python3 -c '
import json, sys
images = {entry.get("Name") for entry in json.load(sys.stdin) if entry.get("Name", "").startswith("Stock")}
assert images == {"StockGarden", "StockLake", "StockMountains", "StockCinema", "StockCoast"}, images
print("All five local cover scenes are compiled into the asset catalogue.")
'
test -s "$app/RibbonIcon60x60@2x.png"
test -s "$app/RibbonIcon76x76@2x~ipad.png"
test -s "$dsym"
uuid=$(xcrun dwarfdump --uuid "$app/Premiere" | awk '{ print $2 }')
test -n "$uuid"
test "$uuid" = "$(xcrun dwarfdump --uuid "$dsym" | awk '{ print $2 }')"
if strings "$app/Premiere" | grep -E 'The Lantern Archive|--reset-fixtures|--seed-library|--slow-retry|--missing-clip|unavailable-fixture|archive-16x9|--download-port|--scenic-fixtures|--preview-music|--test-arrival|--offline|--ui-testing|PremiereTests-|LELIBRAMBAS_MOVIES_API_URL' >/dev/null; then
    echo "Unexpected Debug content in Release executable" >&2
    exit 1
fi

python3 - "$app" "$archive" "$project" <<'PY'
import plistlib, sys
from pathlib import Path
app, archive, project = map(Path, sys.argv[1:])
def read(file):
    return plistlib.loads(file.read_bytes())
info = read(app / "Info.plist")
metadata = read(archive / "Info.plist")["ApplicationProperties"]
manifest = read(app / "PrivacyInfo.xcprivacy")
assert info["CFBundleIdentifier"] == "com.lelibrambas.plus.premiere"
for field in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
    assert info[field] == metadata[field], field
    print(field, info[field])
assert info["UIDeviceFamily"] == [1, 2]
assert info["CFBundleDisplayName"] == info["CFBundleName"] == "MyPremierePlus"
assert info["UILaunchScreen"]["UIImageName"] == "RibbonLaunch"
assert len(info["UISupportedInterfaceOrientations~ipad"]) == 4
assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
assert info["UIBackgroundModes"] == ["audio"]
assert info["UILaunchScreen"]["UIColorName"] == "PremiereInk"
assert info["UIUserInterfaceStyle"] == "Dark"
assert info["MinimumOSVersion"] == "18.0"
assert not info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads")
assert manifest["NSPrivacyTracking"] is False
assert not manifest["NSPrivacyTrackingDomains"]
assert not manifest["NSPrivacyCollectedDataTypes"]
assert "arm64" in metadata["Architectures"]
assert not manifest["NSPrivacyAccessedAPITypes"]
jingle = project.parent / "TVApp/Base.lproj/Assets.xcassets/LaunchJingle.dataset/lelibrambas-plus-magical-app-launch-universal-192k.mp3"
scores = project.parent / "Packages/LeliBrambasCore/Sources/LeliBrambasCore/Scores"
index = read(scores / "ScoreIndex.plist")
assert len(index) == 11 and "original" in index
names = set(index) - {"original"}
assert {path.stem for path in app.rglob("*.m4a")} == names
for name, data in index.items():
    assert 0 < data["duration"] < 5.95 and len(data["levels"]) == 52, name
for path in scores.iterdir():
    assert path.name == "ScoreIndex.plist" or path.suffix == ".m4a"
    assert (app / "Scores" / path.name).read_bytes() == path.read_bytes()
print("Ten local scores and their waveform data match the source.")
fonts = sorted((project / "App/Fonts").glob("*.ttf"))
assert len(fonts) == 10, "Expected the ten bundled typefaces"
assert sorted(info["UIAppFonts"]) == [f.name for f in fonts], "Incorrect UIAppFonts registration"
assert list(app.rglob("*.mp3")) == [app / jingle.name], "Unexpected or missing launch audio"
assert sorted(app.rglob("*.ttf")) == [app / f.name for f in fonts], "Unexpected or missing font"
licenses = [font.with_name(f"license-{font.stem}.txt") for font in fonts]
for source in [jingle, *fonts, *licenses]:
    bundled = app / source.name
    if not bundled.is_file() or source.read_bytes() != bundled.read_bytes():
        sys.exit(f"Missing or modified resource: {source.name}")
print("Launch audio, fonts and font licences match their sources.")
for f in app.rglob("*"):
    if f.suffix.lower() in {".wav", ".sf2", ".sfz", ".caf", ".aiff", ".flac", ".mp4", ".mov", ".m3u8", ".jpg", ".jpeg", ".json", ".env", ".pem", ".key", ".p8", ".p12", ".xcconfig", ".xctest"}:
        sys.exit("Unexpected Release resource " + f.name)
print("Local archive checks passed. Distribution signing and Apple validation are separate.")
PY
