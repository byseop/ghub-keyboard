# G Hub Keyboard

키보드의 아무 키로 **Logitech G HUB 매크로**를 실행하는 작은 Windows 프로그램입니다. ([macOS 판(베타)](#macos-판-베타)도 있습니다)
마우스 버튼에만 걸 수 있던 G HUB 매크로를, 로지텍이 아닌 일반 키보드의 키로도 실행할 수 있습니다.

> **비공식 도구입니다.** Logitech과 관계없으며, Logitech이 만들거나 보증한 프로그램이 아닙니다.
> "Logitech", "G HUB"는 Logitech의 상표입니다.

[English](#english)

![G Hub Keyboard 실행 화면](docs/screenshot.png)

## 특징

- G HUB에 만들어 둔 매크로 목록을 **자동으로 불러와서** 고르기만 하면 됩니다
- **키와 매크로를 여러 개 짝지어 등록**할 수 있고, 키마다 독립적으로 동작해서 **여러 매크로를 동시에** 쓸 수 있습니다
- 게임 프로필의 매크로는 **그 게임 창이 앞에 있을 때만** 실행됩니다 (다른 창에서는 원래 키로 동작)
- 트리거 키를 누르면 매크로 시작, 떼면 멈춤. **마우스 버튼에 할당한 것과 똑같이** 동작합니다
  - 누르고 있는 동안 반복 / 토글 / 한 번 실행 등 G HUB의 매크로 설정이 그대로 적용됩니다
- Lua 스크립트나 G HUB 설정 변경이 필요 없습니다
- 새 버전이 나오면 창 하단에 알려 줍니다
- 설치 없이 exe 파일 하나(약 40KB)로 실행됩니다

## 사용법

1. [Releases](../../releases)에서 zip을 받아 압축을 풀고, `GHubKeyboard.exe`를 **`C:\Program Files\GHubKeyboard\` 같은 관리자 전용 폴더**에 넣습니다 (아래 "보안 권장 사항" 참고)
2. G HUB가 켜져 있는 상태에서 `GHubKeyboard.exe`를 실행합니다 (관리자 권한 확인 창이 뜹니다)
3. 창에 **● G Hub 연결됨**이 표시되는지 확인합니다
4. **추가**를 누르고 게임 프로필과 매크로를 고른 뒤, **키 지정**을 눌러 트리거로 쓸 키를 누릅니다
5. 필요한 만큼 반복해서 키와 매크로를 등록합니다 (한 키에는 매크로 하나만 연결할 수 있습니다)
6. 등록한 키를 누르면 매크로가 실행됩니다. 여러 키를 동시에 눌러도 각각 실행됩니다

각 줄 앞의 체크박스로 지우지 않고 잠시 **끄고 켤** 수 있습니다. 꺼 둔 키는 매크로를 실행하지 않고 원래 키로 동작합니다.
목록의 줄을 두 번 클릭하면 수정, Delete 키나 **삭제**로 지울 수 있습니다.
G HUB에서 매크로를 새로 만들었다면 **새로고침**을 누르세요.
v1.0.0에서 쓰던 설정은 목록의 첫 줄로 자동으로 옮겨집니다.

### 옵션

- **트리거 키의 원래 입력 막기**: 체크하면 트리거 키가 다른 프로그램에 전달되지 않고 매크로 실행에만 쓰입니다.
  Ctrl / Shift / Alt는 매크로가 내보내는 키와 겹칠 수 있어서 막을 수 없습니다.
  매크로가 트리거 키와 같은 키를 누르는 경우에도 이 옵션은 끄세요 (켜 두면 매크로가 바로 멈출 수 있습니다)
- **게임 프로필의 매크로는 그 게임 창이 앞에 있을 때만 실행** (기본으로 켜짐): 예를 들어 MyGame 프로필의 매크로는
  `MyGame.exe` 창이 맨 앞에 있을 때만 실행되고, 다른 창에서는 그 키가 원래대로 동작합니다.
  G HUB에 직접 추가한 게임처럼 실행 파일 경로가 있는 프로필에 적용되며, 데스크톱 프로필의 매크로는 항상 실행됩니다.
  게임에서 키를 누른 채 다른 창으로 바꿔도, 키를 떼면 매크로는 정상적으로 멈춥니다

## 동작 원리

- 매크로 목록은 G HUB 설정 파일(`%LOCALAPPDATA%\LGHUB\settings.db`)을 **읽기만** 해서 가져옵니다
- 매크로 실행은 G HUB 앱이 내부적으로 쓰는 로컬 통신(`ws://localhost:9010`)으로
  G HUB 에이전트에 매크로 시작/멈춤(`/macro/playback`)을 요청합니다
- 그래서 키 입력은 G HUB가 내보내며, 마우스 버튼으로 실행한 것과 구분되지 않습니다
- 트리거 키가 매크로가 누르는 키와 같아도(예: Ctrl로 Ctrl 연타 매크로 실행) 동작하도록,
  G HUB 가상 키보드에서 나온 입력과 실제 키보드 입력을 구분합니다

## 알아두실 점

- **G HUB 업데이트 후 동작하지 않을 수 있습니다.** 공개 API가 아닌 G HUB 내부 통신을 사용하기 때문입니다
- **관리자 권한이 필요한 이유**: 게임이 관리자 권한으로 실행 중이면, 일반 권한 프로그램은 그 게임 위에서 누른 키를 감지할 수 없습니다
- **키보드 감지에 대해**: 트리거 키를 감지하기 위해 전체 키보드 입력을 확인합니다.
  키 입력을 **저장하거나 외부로 전송하지 않습니다.** 소스 코드에서 직접 확인할 수 있습니다
- **통신하는 곳**
  - 내 PC의 G HUB(`localhost:9010`): 매크로 실행
  - GitHub API(`api.github.com`): 시작할 때 최신 릴리스 **버전 번호만** 확인합니다. 새 버전이 있으면 창 하단에 알림 링크가 뜨고, 다운로드는 직접 합니다.
    이때 GitHub에는 일반 웹 접속처럼 IP 주소가 보입니다. **시작할 때 새 버전 확인**을 끄면 GitHub에 접속하지 않습니다
- **백신 / SmartScreen 경고**: 서명되지 않은 exe가 키보드 감지와 관리자 권한을 쓰기 때문에 경고가 뜰 수 있습니다.
  불안하면 아래 방법으로 직접 빌드해서 사용하세요
- 설정은 레지스트리 `HKEY_CURRENT_USER\Software\GHubKeyboard`에 저장됩니다

## 보안 권장 사항

이 프로그램은 관리자 권한으로 실행됩니다. 그래서 **일반 사용자도 파일을 넣을 수 있는 폴더**(다운로드, 바탕화면 등)에서
실행하면, 같은 PC의 악성 프로그램이 exe 옆에 가짜 파일(`.dll`, `GHubKeyboard.exe.config` 등)을 심어
관리자 권한을 얻는 데 악용할 수 있습니다.

- `C:\Program Files\GHubKeyboard\`처럼 **관리자만 쓸 수 있는 폴더에 넣고 실행**하는 것을 권장합니다
- 프로그램 자체도 DLL을 System32에서만 불러오고, 관리자 권한으로 사용자 폴더에 파일을 쓰지 않도록 만들어져 있습니다

## macOS 판 (베타)

`mac/` 폴더에 같은 기능의 macOS 앱이 있습니다. 메뉴 막대에 상주하며, 창을 닫아도 계속 동작합니다.

1. 아래처럼 직접 빌드하거나 Releases의 `GHubKeyboard-mac-v<버전>.zip`을 받아, `GHubKeyboard.app`을 `응용 프로그램` 폴더에 넣습니다
2. G HUB가 켜져 있는 상태에서 앱을 실행합니다
3. 처음 실행하면 **손쉬운 사용** 권한을 묻습니다.
   **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 G Hub Keyboard를 켜면 바로 동작합니다 (키 입력 감지와 트리거 키 입력 막기에 필요)
4. 사용법은 Windows 판과 같습니다

Windows 판과 다른 점:

- 관리자 권한이 필요 없습니다. 대신 **손쉬운 사용** 권한이 필요합니다
- 설정은 `~/Library/Preferences/io.github.byseop.ghubkeyboard.plist`에 저장되고, 매크로 목록은 `~/Library/Application Support/lghub/settings.db`에서 읽습니다
- 게임 프로필의 매크로는 G HUB에 등록된 경로의 `.app`이 맨 앞에 있을 때만 실행됩니다
- **내 매크로**: 로지텍 기기가 없으면 G HUB에서 매크로를 새로 만들 수 없어서, 이 앱 안에서 직접 매크로를 만들 수 있게 했습니다.
  G HUB 매크로처럼 **키 누름 / 키 뗌 / 딜레이(ms)** 를 순서대로 만듭니다. **● 녹화**를 누르고 키를 치면 실제 누름·뗌과 그 사이의 딜레이가
  그대로 기록되고, 하나씩 추가하거나 딜레이 값을 고칠 수도 있습니다.
  종류(한 번 실행 / 누르고 있는 동안 반복 / 토글)를 고르고 저장하면 **추가** 창의 **내 매크로** 프로필에서 고를 수 있습니다.
  **적용할 앱**을 고르면 그 앱이 맨 앞에 있을 때만 실행되고, 다른 앱에서는 트리거 키가 평소처럼 입력됩니다
  (지금 켜져 있는 앱 중에서 고르거나 **다른 앱 선택…**으로 `.app`을 고릅니다).
  매크로를 멈추거나 끝났을 때 눌린 채로 남은 키는 자동으로 뗍니다.
  내 매크로는 G HUB를 거치지 않고 이 앱이 직접 키를 입력하므로 G HUB가 꺼져 있어도 동작합니다
- **G HUB 기본 매크로도 목록에 보이기**: G HUB에 기본으로 들어 있는 Copy, Paste 같은 단축키 매크로도 고를 수 있습니다
- Apple 개발자 서명이 없어서 처음 실행할 때 "열 수 없음" 경고가 뜰 수 있습니다.
  **시스템 설정 → 개인정보 보호 및 보안**의 **그래도 열기**를 누르거나, 직접 빌드해서 사용하세요
- 앱을 새 버전으로 바꾼 뒤 목록에 켜져 있는데도 권한이 적용되지 않으면(서명이 바뀌어 macOS가 다른 앱으로 보는 경우),
  **손쉬운 사용** 목록에서 G Hub Keyboard를 선택해 **[−]** 로 지운 뒤 앱을 다시 실행하고 권한을 새로 켜세요 (껐다 켜기로는 해결되지 않습니다)
- 트리거 키가 매크로가 누르는 키와 같아도 동작하도록 G HUB가 보낸 가상 입력은 무시합니다.
  단, G HUB의 HID 드라이버 확장 프로그램을 승인한 경우에는 G HUB 입력이 실제 키보드 입력처럼 들어올 수 있으니,
  매크로가 누르는 키와 다른 키를 트리거로 쓰세요

빌드에는 Xcode 또는 Command Line Tools(`xcode-select --install`)의 Swift 컴파일러가 필요합니다.

```bash
mac/build.sh            # mac/build/GHubKeyboard.app 생성
mac/build.sh release    # Apple Silicon + Intel 유니버설 앱과 배포용 mac/dist/GHubKeyboard-mac-v<버전>.zip 생성
```

직접 빌드할 때마다 손쉬운 사용 권한을 다시 켜기 번거롭다면, 키체인에 `GHubKeyboard Local Signing`이라는 이름의
자체 서명 코드 서명 인증서를 만들어 두세요. `build.sh`가 그 인증서로 서명해서, 다시 빌드해도 권한이 유지됩니다
(다른 인증서를 쓰려면 `SIGN_IDENTITY` 환경 변수로 지정).

요구 사항: macOS 13 이상, Logitech G HUB (실행 중이어야 함)

## 주의

게임에서 매크로 사용은 **게임 이용약관에 따라 제재 대상**이 될 수 있습니다.
이 프로그램 사용에 따른 모든 책임은 사용자에게 있습니다.

## 직접 빌드하기

Windows에 기본으로 들어 있는 .NET Framework 4.x 컴파일러를 사용하므로 Visual Studio가 필요 없습니다.

```bat
build.bat            :: bin\GHubKeyboard.exe 생성
build.bat release    :: 배포용 dist\GHubKeyboard-v<버전>.zip 까지 생성
```

## 요구 사항

- Windows 10 / 11
- Logitech G HUB (실행 중이어야 함)
- .NET Framework 4.5 이상 (Windows 10/11에 기본 포함)

## 만든 사람

지금 할인 중인 스팀 게임을 한국어·원화로 모아 보는 사이트도 운영하고 있습니다 → **[gamer4.info](https://gamer4.info)**

## 라이선스

[MIT](LICENSE)

---

## English

A small Windows tool that triggers **Logitech G HUB macros with any keyboard key**, including keys on non-Logitech keyboards.

> **Unofficial.** Not affiliated with or endorsed by Logitech. "Logitech" and "G HUB" are trademarks of Logitech.

The UI is in Korean. See the screenshot above.

### Features

- Automatically lists the macros you created in G HUB, per game profile
- Map **multiple keys to multiple macros**; each key works independently, so several macros can run at once
- Macros from a game profile only run while **that game's window is in front** (enabled by default; Desktop-profile macros always run).
  This applies to profiles that have an executable path in G HUB, such as games you added yourself
- Press the trigger key to start the macro and release it to stop, exactly like a mouse button assignment
  (repeat while held / toggle / play once settings are respected)
- No Lua scripts and no changes to your G HUB setup
- Shows a notice at the bottom when a new version is released
- Single ~40 KB executable, no installation

### Usage

1. Download the zip from [Releases](../../releases), extract it, and put `GHubKeyboard.exe` in an **admin-only folder**
   such as `C:\Program Files\GHubKeyboard\` (it runs elevated; running it from Downloads/Desktop allows DLL/config planting by other software)
2. With G HUB running, start `GHubKeyboard.exe` (it asks for administrator rights)
3. Check that it shows **● G Hub 연결됨** (connected)
4. Click **추가** (add), pick a game profile and a macro, click **키 지정** (set key) and press the key you want to use
5. Repeat for as many key/macro pairs as you need (one macro per key). Use the checkbox on each row to turn a mapping off without deleting it
6. Press a mapped key to run its macro; pressing several keys runs several macros

### How it works

- Reads (read-only) the macro list from `%LOCALAPPDATA%\LGHUB\settings.db`
- Sends macro START/STOP requests (`/macro/playback`) to the G HUB agent over the local websocket
  (`ws://localhost:9010`) that the G HUB app itself uses
- Distinguishes the G HUB virtual keyboard from your real keyboard, so the trigger key can be the same key the macro presses

### Notes

- **May break after a G HUB update**, since it relies on G HUB's internal, undocumented interface
- Administrator rights are needed to detect key presses while an elevated game is in the foreground
- The keyboard hook is only used to detect the trigger key. Keystrokes are **never stored or sent anywhere**
- Network connections: G HUB on `localhost:9010` (macro playback), and `api.github.com` once at startup to check
  the latest release **version number only** (shown as a link at the bottom; nothing is downloaded; GitHub sees your IP like any web request).
  Uncheck **시작할 때 새 버전 확인** (check for updates on startup) to disable it
- Settings are stored in the registry under `HKEY_CURRENT_USER\Software\GHubKeyboard`
- Antivirus / SmartScreen may warn because it is an unsigned executable using a keyboard hook. You can build it yourself (see below)
- Using macros in games may violate the game's terms of service. **Use at your own risk.**

### Build

Uses the C# compiler included with Windows (.NET Framework 4.x). No Visual Studio needed.

```bat
build.bat            :: builds bin\GHubKeyboard.exe
build.bat release    :: also creates dist\GHubKeyboard-v<version>.zip
```

### macOS (beta)

A macOS version with the same features lives in `mac/`. It stays in the menu bar and keeps running when the window is closed.

- Requires macOS 13+ and G HUB running. No administrator rights; instead it needs **Accessibility** permission
  (System Settings → Privacy & Security → Accessibility) to detect and block the trigger keys
- Reads macros from `~/Library/Application Support/lghub/settings.db`; settings are stored in `~/Library/Preferences/io.github.byseop.ghubkeyboard.plist`
- Game-profile macros run only while the profile's `.app` is in front
- **내 매크로** (my macros): G HUB cannot create new macros without a Logitech device, so you can build macros inside the app instead —
  a G HUB-style sequence of key down / key up / delay (ms). Click **● 녹화** (record) and type to capture real presses, releases and delays,
  or add and edit steps by hand. Played once / while held / as a toggle; keys left pressed are released when the macro stops.
  Pick a target app (**적용할 앱**) to run a macro only while that app is in front.
  The app sends the keys itself, so they work even when G HUB is not running. Pick them from the **내 매크로** profile in the add dialog
- **G HUB 기본 매크로도 목록에 보이기** (show G HUB built-in macros) lets you pick built-in shortcut macros such as Copy/Paste
- Not signed with an Apple Developer ID: use **Open Anyway** in Privacy & Security on first launch. If the Accessibility entry is on but
  stops applying after an update (macOS sees a differently signed app as a new app), remove it with **[−]**, relaunch the app
  and grant the permission again (toggling it off and on does not help)
- If you approved G HUB's HID driver extension, G HUB's keystrokes may look like real keyboard input, so use a trigger key the macro does not press
- Build with the Swift compiler from Xcode or the Command Line Tools:

```bash
mac/build.sh            # builds mac/build/GHubKeyboard.app
mac/build.sh release    # universal (Apple Silicon + Intel) app and mac/dist/GHubKeyboard-mac-v<version>.zip
```

### Author

I also run **[gamer4.info](https://gamer4.info)**, a Korean site listing Steam games currently on sale (prices in KRW).

### License

[MIT](LICENSE)
