#!/usr/bin/env bash
# 빌드한 앱 실행.
#   ./scripts/run-app.sh            Finder에서 연 것처럼 실행
#   ./scripts/run-app.sh --soak 20  데모 20회 연속 재생 후 누적 오차를 검사하고 종료 (터미널에 결과 출력)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/UFOCow.app"

if [[ ! -d "$APP" ]]; then
  echo "$APP 가 없습니다. 먼저 ./scripts/build-app.sh 를 실행하세요." >&2
  exit 1
fi

if [[ "${1:-}" == "--soak" ]]; then
  exec "$APP/Contents/MacOS/UFOCow" "$@"
fi
open "$APP"
