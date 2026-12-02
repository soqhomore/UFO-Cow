# build-app.sh와 test.sh가 source하는 공통 설정.
# SwiftPM 대신 swiftc를 직접 호출한다. 이유는 README의 '빌드 방식' 참고.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/.build"
ARCH="$(uname -m)"
DEPLOYMENT_TARGET="13.0"
SWIFTC="$(xcrun --find swiftc)"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

SWIFT_FLAGS=(-swift-version 5 -sdk "$SDK_PATH" -target "$ARCH-apple-macos$DEPLOYMENT_TARGET")

# Command Line Tools 16.x 일부 설치본에는 usr/include/swift/module.modulemap(구버전 잔재)과
# bridging.modulemap이 둘 다 SwiftBridging 모듈을 정의해 Foundation부터 빌드가 깨진다.
# 시스템 파일을 고치지 않고, 빌드할 때만 VFS 오버레이로 구버전 파일을 빈 파일처럼 보이게 한다.
SWIFT_INCLUDE="$(cd "$(dirname "$SWIFTC")/../include/swift" 2>/dev/null && pwd || true)"
if [[ -n "$SWIFT_INCLUDE" && -f "$SWIFT_INCLUDE/module.modulemap" && -f "$SWIFT_INCLUDE/bridging.modulemap" ]]; then
  mkdir -p "$BUILD_DIR"
  : > "$BUILD_DIR/empty.modulemap"
  cat > "$BUILD_DIR/clt-overlay.yaml" <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [
  { "type": "directory", "name": "$SWIFT_INCLUDE",
    "contents": [ { "type": "file", "name": "module.modulemap",
                    "external-contents": "$BUILD_DIR/empty.modulemap" } ] } ] }
EOF
  SWIFT_FLAGS+=(-vfsoverlay "$BUILD_DIR/clt-overlay.yaml")
fi

# 경로에 공백이 있어도 깨지지 않도록 배열로 모은다. (macOS 기본 bash 3.2에는 mapfile이 없다)
collect_swift() {
  local dir="$1" f
  while IFS= read -r f; do printf '%s\n' "$f"; done < <(find "$dir" -name '*.swift' | sort)
}

CORE_SOURCES=()
while IFS= read -r f; do CORE_SOURCES+=("$f"); done < <(collect_swift "$ROOT/Sources/UFOCow/Core")
APP_SOURCES=()
while IFS= read -r f; do APP_SOURCES+=("$f"); done < <(collect_swift "$ROOT/Sources/UFOCow")
TEST_SOURCES=()
while IFS= read -r f; do TEST_SOURCES+=("$f"); done < <(collect_swift "$ROOT/Tests")
