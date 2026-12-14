#!/bin/bash
# Export only named synthetic UI attachments, never raw screen recordings or logs.
set -euo pipefail
result="${1:?Provide a Premiere synthetic test result bundle}"
out="${2:?Supply a new screenshot folder path}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun xcresulttool export attachments --path "$result" --output-path "$tmp/attachments" >/dev/null
python3 - "$tmp/attachments" "$out" <<'PY'
import json, re, shutil, sys
from pathlib import Path
source, output = map(Path, sys.argv[1:])
output.mkdir(parents=True, exist_ok=False)
for test in json.loads((source / 'manifest.json').read_text()):
    if not test['testIdentifier'].startswith(('PremiereFlow/', 'AdminFlow/', 'OfflineFlow/', 'ChannelFlow/', 'SoundtrackFlow/')):
        continue
    for file in test['attachments']:
        label = re.fullmatch(r'(\d{2}-[a-zA-Z]+)_\d+_[0-9a-fA-F-]+\.png', file['suggestedHumanReadableName'])
        if label:
            path = source / Path(file['exportedFileName']).name
            if path.read_bytes()[:8] != b'\x89PNG\r\n\x1a\n':
                raise ValueError('Expected a PNG screenshot')
            shutil.copyfile(path, output / (label[1] + '.png'))
count = len(list(output.glob('*.png')))
print(f'{count} synthetic screenshots in {output}')
if not count:
    raise SystemExit('No matching screenshots found')
PY
