# UFO Cow
![Uploading UFO의 소를 납치하는 빛줄기.gif…]()


맥 데스크탑을 걸어 다니는 작은 소예요. 소를 클릭하면 시스템 상태와 자주 쓰는 단축키를 보고, 드래그하면 들어 올릴 수 있어요. 가끔 UFO가 찾아와 짧은 이야기나 시스템 알림을 전해요.

## 다운로드

[최신 릴리스](https://github.com/soqhomore/ufo-cow/releases/latest)에서 Apple Silicon용 ZIP을 받아 압축을 풀고 UFOCow 앱을 응용 프로그램 폴더로 옮겨 열어요. macOS 13 이상이 필요해요. 이 빌드는 로컬 서명을 사용하며 Apple 공증을 받지 않았어요.

## 사용법

- 소를 클릭하면 카드가 열려요. **내 상태**와 **단축키 현황** 중 마지막으로 본 탭을 기억해요.
- 단축키 탭의 톱니바퀴에서 앱과 기능별로 찾아보고, 카드에 표시할 키를 고르거나 직접 추가할 수 있어요.
- 메뉴 막대의 UFO Cow 메뉴에서 방문을 일시 정지하거나 앱을 종료할 수 있어요.

## 소스에서 실행

macOS와 Xcode Command Line Tools가 필요해요. 프로젝트 폴더에서 실행해요.

```sh
bash scripts/test.sh
bash scripts/build-app.sh
open dist/UFOCow.app
```

앱에 포함된 조선일보 글꼴은 원본 형태로 사용해요. [글꼴 배포 안내와 사용 조건](https://event.chosun.com/100/100font.html)
