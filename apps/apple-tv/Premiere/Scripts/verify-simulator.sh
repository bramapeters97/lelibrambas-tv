#!/bin/bash
# Run only the synthetic suite. Live network verification is a separate scheme.
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:-iPhone 18 Pro}"
output="../BuildArtifacts/Premiere"
mkdir -p "$output"
run=$(mktemp -d "$output/Simulator.XXXXXX")
echo "Results in $run"
status=0
xcodebuild test -project Premiere.xcodeproj -scheme Premiere \
    -destination "platform=iOS Simulator,name=$device" \
    -resultBundlePath "$run/Premiere.xcresult" \
    -parallel-testing-enabled NO -configuration Debug \
    SWIFT_TREAT_WARNINGS_AS_ERRORS=YES || status=$?
if [[ -f "$run/Premiere.xcresult/Info.plist" ]]; then
    xcrun xcresulttool get test-results summary --path "$run/Premiere.xcresult" > "$run/Summary.json"
    if [[ -s "$run/Summary.json" ]]; then
        ./Scripts/export-screenshots.sh "$run/Premiere.xcresult" "$run/Screenshots"
    fi
fi
exit "$status"
