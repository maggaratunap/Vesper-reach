#!/usr/bin/env bash
set -euo pipefail
archive=$(mktemp -t vesper-reach-XXXXXX.zip)
trap 'rm -f "$archive"' EXIT
cat package/part-00 package/part-01 package/part-02 package/part-03 > "$archive"
printf '%s  %s\n' '891ea8f37c30304dfbffec0b817d3986021566e1386492abccc84e820dba2d8d' "$archive" | sha256sum -c -
if command -v unzip >/dev/null; then unzip -q -o "$archive"; else python3 -m zipfile -e "$archive" .; fi
test -s dist/index.html && test -s dist/vr.js && test -s dist/assets/tree.glb
