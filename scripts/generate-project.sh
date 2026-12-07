#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --spec project.yml

# Xcode 26 uses PlugIns/ for the single-target watchOS companion. Older
# XcodeGen versions generate the legacy Watch/ copy phase. Only adjust that
# specific phase on the newer toolchain; fixed XcodeGen output is untouched.
major="$(xcodebuild -version | sed -n '1s/^Xcode \([0-9]*\).*$/\1/p')"
if [[ "${major:-0}" -ge 26 ]]; then
  python3 - <<'PY'
import pathlib
import re

path = pathlib.Path("Aphelion.xcodeproj/project.pbxproj")
text = path.read_text()
pattern = r'(isa = PBXCopyFilesBuildPhase;\s*)dstPath = "\$\(CONTENTS_FOLDER_PATH\)/Watch";(\s*)dstSubfolderSpec = 16;'
result = re.sub(pattern, r'\1dstPath = "";\2dstSubfolderSpec = 13;', text)
if result != text:
    path.write_text(result)
PY
fi
