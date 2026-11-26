#!/bin/sh
# Compiles the platform-neutral code with the Command Line Tools and runs the logic and GPU checks
# (Shaders.metal is compiled at runtime on the Mac's GPU). Works without Xcode.
# Set CROQUIS_PREVIEW_DIR=/some/folder to also write preview PNGs.
set -e
cd "$(dirname "$0")/.."
WORK="${TMPDIR:-/tmp}"
OUT="$WORK/croquis-logic-check"
rm -f "$OUT"
EXTRA=""
# Some Command Line Tools installs ship two module maps that both define SwiftBridging; hide one.
CLT_SWIFT=/Library/Developer/CommandLineTools/usr/include/swift
if [ -f "$CLT_SWIFT/bridging.modulemap" ] && grep -q SwiftBridging "$CLT_SWIFT/module.modulemap" 2>/dev/null; then
  : > "$WORK/croquis-empty.modulemap"
  printf '{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "file", "name": "%s/bridging.modulemap", "external-contents": "%s/croquis-empty.modulemap" } ] }\n' "$CLT_SWIFT" "$WORK" > "$WORK/croquis-overlay.yaml"
  EXTRA="-vfsoverlay $WORK/croquis-overlay.yaml -Xcc -ivfsoverlay -Xcc $WORK/croquis-overlay.yaml"
fi
# shellcheck disable=SC2086
swiftc -O $EXTRA -o "$OUT" \
  CroquisMe/Logic/*.swift CroquisMe/Rendering/*.swift CroquisMe/Vision/*.swift CroquisMe/Generation/*.swift \
  CroquisMe/Engine/*.swift \
  Scripts/LogicCheck/main.swift 2>&1 | grep -E "error|warning: unre" || true
test -x "$OUT"
"$OUT" CroquisMe/Resources/comfyui_croquis_workflow_api.json CroquisMe/Engine/Shaders.metal
