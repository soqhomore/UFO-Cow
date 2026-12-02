#!/usr/bin/env bash
# Core 로직 테스트. swift-testing을 SwiftPM 없이 직접 링크해 실행한다.
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"

TESTING_FW=""
for candidate in \
  "$(xcode-select -p)/Library/Developer/Frameworks" \
  "$(xcode-select -p)/Platforms/MacOSX.platform/Developer/Library/Frameworks"; do
  if [[ -d "$candidate/Testing.framework" ]]; then TESTING_FW="$candidate"; break; fi
done
if [[ -z "$TESTING_FW" ]]; then
  echo "Testing.framework를 찾지 못했습니다. Xcode 또는 Command Line Tools 16 이상이 필요합니다." >&2
  exit 1
fi

mkdir -p "$BUILD_DIR"
RUNNER="$BUILD_DIR/TestRunner.swift"
cat > "$RUNNER" <<'EOF'
import Testing
@main struct TestRunner {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
EOF

"$SWIFTC" "${SWIFT_FLAGS[@]}" -parse-as-library -Onone \
  -F "$TESTING_FW" -Xlinker -rpath -Xlinker "$TESTING_FW" \
  "${CORE_SOURCES[@]}" "${TEST_SOURCES[@]}" "$RUNNER" \
  -o "$BUILD_DIR/UFOCowTests"

"$BUILD_DIR/UFOCowTests" "$@"
