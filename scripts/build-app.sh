#!/usr/bin/env bash
# dist/UFOCow.app 생성: 실행 파일 + Info.plist + 리소스. 로컬 실행용 ad-hoc 서명.
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"

SPRITES="$ROOT/Sources/UFOCow/Resources/Sprites"
if [[ ! -f "$SPRITES/cow_body.png" ]]; then
  echo "임시 스프라이트가 없어 생성합니다 (Python 3 + Pillow 필요)"
  python3 "$ROOT/scripts/make-placeholder-sprites.py"
fi

APP="$ROOT/dist/UFOCow.app"
STAGING="$(mktemp -d "$BUILD_DIR/package.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
STAGED_APP="$STAGING/UFOCow.app"
CONTENTS="$STAGED_APP/Contents"
ICONSET="$BUILD_DIR/UFOCow.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ROOT/AppIcon/UFOCOW-Appicon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  retina=$((size * 2))
  sips -z "$retina" "$retina" "$ROOT/AppIcon/UFOCOW-Appicon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
python3 - "$ICONSET" "$BUILD_DIR/UFOCow.icns" <<'PYICON'
from pathlib import Path
from struct import pack
import sys

iconset, output = map(Path, sys.argv[1:])
chunks = []
for size, standard, retina in [(16, b"icp4", b"ic11"), (32, b"icp5", b"ic12"),
                               (128, b"ic07", b"ic13"), (256, b"ic08", b"ic14"),
                               (512, b"ic09", b"ic10")]:
    for suffix, kind in [("", standard), ("@2x", retina)]:
        png = (iconset / f"icon_{size}x{size}{suffix}.png").read_bytes()
        chunks.append(pack(">4sI", kind, len(png) + 8) + png)
body = b"".join(chunks)
output.write_bytes(pack(">4sI", b"icns", len(body) + 8) + body)
PYICON
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$BUILD_DIR"

echo "컴파일 ($ARCH, macOS $DEPLOYMENT_TARGET+)"
"$SWIFTC" "${SWIFT_FLAGS[@]}" -parse-as-library -O \
  "${APP_SOURCES[@]}" \
  -o "$CONTENTS/MacOS/UFOCow"

cp "$ROOT/Sources/UFOCow/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$BUILD_DIR/UFOCow.icns" "$CONTENTS/Resources/UFOCow.icns"
cp -R "$SPRITES" "$CONTENTS/Resources/Sprites"
cp -R "$ROOT/Sources/UFOCow/Resources/TMI" "$CONTENTS/Resources/TMI"
# 조선일보 글꼴(조선로고체·굵은고딕·굴림체). Info.plist의 ATSApplicationFontsPath로 앱 안에서만 등록된다.
cp -R "$ROOT/Sources/UFOCow/Resources/Fonts" "$CONTENTS/Resources/Fonts"

codesign --force --sign - "$STAGED_APP" >/dev/null
codesign --verify --strict "$STAGED_APP"
mkdir -p "$ROOT/dist"
# Finder에는 아이콘과 서명이 모두 준비된 번들만 노출한다.
if [[ -e "$APP" ]]; then mv "$APP" "$STAGING/previous.app"; fi
if ! mv "$STAGED_APP" "$APP"; then
  if [[ -e "$STAGING/previous.app" ]]; then mv "$STAGING/previous.app" "$APP"; fi
  exit 1
fi
touch "$APP"
echo "완료: $APP"
