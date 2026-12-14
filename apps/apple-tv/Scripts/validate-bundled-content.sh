#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

bundle_path=""
if [[ "${1:-}" == "--bundle" ]]; then
  bundle_path="${2:-}"
  [[ -n "$bundle_path" ]] || fail "Usage: $0 [--bundle /path/to/LeliBrambasTV.app]"
elif [[ $# -gt 0 ]]; then
  fail "Usage: $0 [--bundle /path/to/LeliBrambasTV.app]"
fi

catalogue="$APPLE_TV_ROOT/TVApp/Base.lproj/Assets.xcassets"
intro_jingle="$REPOSITORY_ROOT/apps/tv/assets/lelibrambas-plus-magical-app-launch-universal-192k.mp3"
native_intro_jingle="$catalogue/LaunchJingle.dataset/lelibrambas-plus-magical-app-launch-universal-192k.mp3"

[[ -f "$catalogue/RibbonEmblem.imageset/Contents.json" ]] || fail "The MyPremierePlus emblem is missing."
[[ -f "$intro_jingle" ]] || fail "Official introduction jingle is missing: $intro_jingle"
[[ -f "$native_intro_jingle" ]] || fail "Native introduction jingle data asset is missing: $native_intro_jingle"
cmp -s "$intro_jingle" "$native_intro_jingle" \
  || fail "Native introduction jingle differs from the web viewer source."

if grep -R -n -E 'media_catalog|BundledCatalogLoader|FallbackCatalogLoader|generic_cinema_2|Resources/artwork' \
  "$APPLE_TV_ROOT/TVApp" "$APPLE_TV_ROOT/project.yml"; then
  fail "The tvOS production target still references a local catalogue or poster fallback."
fi

if [[ -n "$bundle_path" ]]; then
  [[ -d "$bundle_path" ]] || fail "App bundle does not exist: $bundle_path"
  [[ ! -e "$bundle_path/media_catalog.json" ]] || fail "Built app unexpectedly contains media_catalog.json."
  [[ ! -e "$bundle_path/artwork" ]] || fail "Built app unexpectedly contains a local poster artwork directory."
  [[ ! -e "$bundle_path/lelibrambas-studios.png" ]] || fail "The retired logo is still bundled."
  [[ -f "$bundle_path/Assets.car" ]] || fail "Built app is missing the compiled asset catalogue."
  [[ -f "$bundle_path/lake.jpg" ]] || fail "Built app is missing the welcome backdrop."
  [[ "$(plutil -extract CFBundleDisplayName raw "$bundle_path/Info.plist")" == MyPremierePlus ]] \
    || fail "Unexpected tvOS display name."
fi

log "API-only catalogue configuration, branding, and introduction jingle validation passed."
