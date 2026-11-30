# TopNoty 아키텍처

MacBook 노치를 작은 제어 화면으로 쓰는 macOS 앱. v0.1 범위는 노치 창, 재생 정보, 파일 트레이, Claude Code 승인이다.

화면 규격은 [UI-SPEC.md](UI-SPEC.md), 픽셀 정본은 [mockup/project/](mockup/project/) 의 `.dc.html` 이다.

## 전제

| 항목 | 값 |
|---|---|
| 최소 macOS | 14 |
| 언어 | Swift 6 (language mode 6) · SwiftUI + AppKit |
| 빌드 | SwiftPM 만 사용. Xcode 프로젝트 없음 |
| 테스트 | Swift Testing. XCTest 는 쓰지 않는다 |
| 외부 의존성 | SwiftPM 의존성 0개. 번들 자원으로 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) 1개 |
| 배포 | ad-hoc 서명한 `.app` 을 zip 으로 GitHub Release 에 올린다. sandbox 없음 |
| 네트워크 | 앱은 외부 네트워크 통신을 하지 않는다 |

Command Line Tools 만 있는 환경에서는 `swift test` 가 Swift Testing 매크로 플러그인을 찾지 못한다. `scripts/test.sh` 가 플러그인 경로를 넘겨 실행한다.

## 모듈

```
Sources/
├── TopNotyCore/        계약(NotchModule · LiveActivity) · 디자인 토큰 · 설정 저장소
├── NotchShell/      NSPanel · 화면 geometry · 펼침 상태 기계 · 노치 모양과 탭 프레임
├── NowPlaying/      mediaremote-adapter 프로세스 · 재생 상태 · 재생 패널
├── Tray/            파일 보관함 · drag 감지 · AirDrop · 트레이 패널
├── SystemStats/     CPU · 메모리 · 배터리 · 네트워크 카운터 · 임계치 판정 · 시스템 패널
├── ClaudeProtocol/  앱과 hook 이 주고받는 메시지 · 소켓 경로
├── ClaudeBridge/    소켓 서버 · 승인 큐 · 세션 목록 · hook 설치기 · Claude 패널
├── topnoty-hook/       Claude Code hook 이 실행하는 CLI
└── TopNoty/            AppDelegate · 모듈 조립 · 설정 창 · 메뉴 막대 항목
```

의존 방향은 한쪽이다.

```mermaid
graph TD
  TopNoty --> NotchShell
  TopNoty --> NowPlaying
  TopNoty --> Tray
  TopNoty --> ClaudeBridge
  TopNoty --> SystemStats
  NotchShell --> TopNotyCore
  NowPlaying --> TopNotyCore
  Tray --> TopNotyCore
  ClaudeBridge --> TopNotyCore
  SystemStats --> TopNotyCore
  ClaudeBridge --> ClaudeProtocol
  Hook[topnoty-hook] --> ClaudeProtocol
```

기능 모듈(NowPlaying · Tray · ClaudeBridge)은 서로를 모르고 NotchShell 도 모른다. NotchShell 은 `NotchModule` 프로토콜만 안다.

## 계약 (TopNotyCore)

```swift
public enum ModuleID: String, Sendable, CaseIterable { case player, tray, claude, system }

public struct LiveActivity: Identifiable {
    public let id: ModuleID
    public let priority: Int      // 큰 값이 접힌 노치를 차지한다
    public let leading: AnyView   // 20×20
    public let trailing: AnyView  // 높이 18 이하
    public let showsRing: Bool    // 아래 2px 강조선
}

@MainActor
public protocol NotchModule: AnyObject, Observable {
    var id: ModuleID { get }
    var title: String { get }
    var hasBadge: Bool { get }
    var liveActivity: LiveActivity? { get }
    func makePanel() -> AnyView   // 580×168
    func start() async
    func stop()
}
```

| live activity | priority |
|---|---|
| 파일 끌어오는 중 (Tray) | 300 |
| 승인 대기 (ClaudeBridge) | 200 |
| 재생 중 (NowPlaying) | 100 |
| 시스템 임계치 (SystemStats) | 50 |

`TopNotySettings` 는 `UserDefaults` 를 감싼 `@Observable` 저장소다: 로그인 시 실행, 펼치는 방법(hover · click), 표시할 화면(all · builtInOnly), 켠 모듈, 강조 색, 한도 표시(statusLine 연결을 원하는지).

## NotchShell

### 창

- 화면마다 `NSPanel` 하나. `[.borderless, .nonactivatingPanel]`, level 은 `.mainMenu + 3`, `collectionBehavior` 는 `[.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`.
- `constrainFrameRect(_:to:)` 를 재정의해 프레임을 그대로 돌려준다. 재정의하지 않으면 AppKit 이 창을 메뉴 막대 아래로 밀어낸다.
- 창 프레임은 펼친 최대 크기로 고정하고 모양만 SwiftUI 로 애니메이션한다. 창 프레임을 애니메이션하면 끊긴다.
- 보이는 모양 밖은 클릭이 통과해야 한다. 포인터가 보이는 사각형 안에 있을 때만 `ignoresMouseEvents = false` 로 둔다.

### 화면 geometry

`ScreenGeometry` 는 순수 함수다. 입력은 화면 프레임, `safeAreaInsets.top`, `auxiliaryTopLeftArea` · `auxiliaryTopRightArea` 의 폭이다.

| 화면 | 판별 | 접힌 기본 크기 |
|---|---|---|
| 노치 있음 | `safeAreaInsets.top > 0` | 폭 = 화면 폭 − 좌 보조 영역 − 우 보조 영역, 높이 = `safeAreaInsets.top` |
| 노치 없음 | 그 밖 | 160 × 24 가상 노치 |

실측(2026-11-30, MacBook Pro 14", `NSScreen` 조회): 화면 1512 × 982, `safeAreaInsets.top` 32, 좌 663, 우 664 → 노치 185 × 32. 외장 화면은 메뉴 막대 높이가 30 과 0 으로 제각각이라 가상 노치 높이는 메뉴 막대와 무관하게 24 로 고정한다.

화면 구성이 바뀌면(`NSApplication.didChangeScreenParametersNotification`) 패널을 다시 만든다.

### 펼침 상태 기계

`NotchStateMachine` 은 순수 reducer 다. 타이머 같은 효과는 컨트롤러가 실행한다.

| 상태 | 설명 |
|---|---|
| `collapsed` | 가장 높은 priority 의 live activity 를 보여 준다. 없으면 기본 크기 |
| `expanded(tab)` | 탭 줄과 패널 |

| 이벤트 | 전이 |
|---|---|
| 포인터 진입 (hover 모드) | 80ms 뒤 `expanded` |
| 클릭 (click 모드, 접힌 상태) | `expanded` |
| 포인터 이탈 | 고정이 아니면 260ms 뒤 `collapsed`. 그 안에 다시 들어오면 취소 |
| 탭 선택 | `expanded(선택한 탭)` |
| 고정 켜기·끄기 | 고정 중에는 이탈해도 접지 않는다 |

펼칠 때 여는 탭은 가장 높은 priority 의 live activity 를 가진 모듈이고, 없으면 마지막에 본 탭이다.

포인터 추적은 `NSEvent` global · local monitor 로 한다. 대상 이벤트는 `mouseMoved` 와 `leftMouseDragged` 다. accessory 앱은 다른 앱이 앞에 있을 때 SwiftUI `.onHover` 를 받지 못하고, drag 중에는 `mouseMoved` 가 오지 않는다.

## NowPlaying

macOS 15.4 부터 `mediaremoted` 가 호출자의 entitlement 를 검사해 MediaRemote private API 를 직접 부를 수 없다. mediaremote-adapter 는 Apple 서명이 있는 `/usr/bin/perl` 안에서 helper framework 를 올려 이 검사를 통과한다.

- 앱은 framework 를 링크하지 않는다. `/usr/bin/perl <mediaremote-adapter.pl> <MediaRemoteAdapter.framework> stream --no-diff` 를 자식 프로세스로 띄우고 stdout 의 JSON 줄을 읽는다.
- 한 줄은 `{"type":"data","diff":false,"payload":{…}}` 이다. 쓰는 필드는 `title` · `artist` · `album` · `artworkData` · `duration` · `elapsedTime` · `timestamp` · `playbackRate` · `playing` · `bundleIdentifier` 다.
- 제어는 `send <command id>` 와 `seek <마이크로초>` 를 한 번씩 실행한다. 보낼 수 있는 명령은 payload 의 `supportedCommands` 에서 확인한다.
- 경과 시간은 `elapsedTime + (지금 − timestamp) × playbackRate` 로 보간한다. 1초 tick 은 펼친 상태에서 재생 중일 때만 돈다.
- adapter 가 0 이 아닌 코드로 끝나면(adapter 의 fatal) 다시 띄우지 않고 «재생 정보를 가져올 수 없습니다» 상태로 둔다. 시그널로 죽었을 때만 2초 · 8초 · 30초 간격으로 세 번까지 다시 띄운다.
- 일시정지하면 live activity 를 10초 유지한 뒤 내린다.

adapter 는 고정한 커밋에서 `scripts/build-adapter.sh` 로 빌드하고 `TopNoty.app/Contents/Resources/` 에 넣는다. 고정한 커밋 SHA 는 그 스크립트에 둔다.

## Tray

- `TrayStore` 는 파일을 복사하지 않고 bookmark 로 참조한다. 목록은 `~/Library/Application Support/TopNoty/tray.json` 에 저장한다. 최대 20개.
- 받는 것은 파일 URL 뿐이다.
- drag 감지: `leftMouseDragged` 가 오는 동안 `NSPasteboard(name: .drag)` 의 `changeCount` 가 바뀌고 파일 URL 이 있으면 «파일 끌어오는 중» live activity 를 올린다. `leftMouseUp` 에서 내린다.
- 밖으로 끌어내면 원본 URL 을 넘긴다. 항목은 사용자가 지울 때까지 남는다.
- AirDrop 은 `NSSharingService(named: .sendViaAirDrop)` 로 보관함 전체를 보낸다.

## ClaudeBridge

Claude Code 의 [`PermissionRequest` hook](https://code.claude.com/docs/en/hooks) 으로 승인 요청을 받아 노치에서 허용·거부한다.

```mermaid
sequenceDiagram
  participant CC as Claude Code
  participant H as topnoty-hook
  participant B as ClaudeBridge (TopNoty.app)
  CC->>H: PermissionRequest (stdin JSON)
  H->>B: Unix 소켓 · permission 요청
  B-->>H: allow · deny · pass
  H-->>CC: hookSpecificOutput.decision (pass 면 출력 없음)
```

### hook

| 이벤트 | 용도 | topnoty-hook 동작 |
|---|---|---|
| `PermissionRequest` | 승인 요청 | 응답을 최대 300초 기다린다(설정의 `timeout` 은 310). SIGTERM 을 받으면 `cancel` 을 보내고 출력 없이 끝낸다 |
| `PermissionRequest` (`AskUserQuestion`) | 읽기 전용 질문 카드 | 보내고 바로 끝낸다(= pass). 답은 터미널에서 한다 |
| `PostToolUse` | 터미널에서 먼저 답한 요청을 노치에서 내린다 | 보내고 바로 끝낸다 |
| `SessionStart` · `UserPromptSubmit` · `Stop` · `SessionEnd` | 세션 목록(실행 중 · 입력 대기). `UserPromptSubmit` · `Stop` · `SessionEnd` 는 그 세션의 남은 요청을 내린다 | 보내고 바로 끝낸다 |

hook 이 기다리는 동안 Claude Code 는 터미널 승인 창을 함께 띄우고, 먼저 답한 쪽이 적용된다(2026-11-30 실측, v2.1.331). 터미널에서 «Yes» 로 답하면 hook 은 신호를 받지 않으므로 `PostToolUse` 로 그 요청을 내리고, «No» 면 hook 이 SIGTERM 을 받아 `cancel` 을 보낸다. 노치에서 내린 요청은 응답 없이 연결을 닫는다(= pass).

`AskUserQuestion` 의 허용은 «질문 창을 띄워도 된다»일 뿐 답이 아니므로 노치는 결정을 만들지 않는다. 세션 · 첫 질문(여러 개면 «외 N개») · 선택지 label(최대 4) · «터미널에서 답하세요» 를 보여 주는 카드만 띄우고, 승인 요청이 있으면 그 뒤에 보인다. 카드는 그 질문의 `PostToolUse`(`tool_use_id` → `questions` 지문 → 세션 최고참 순으로 맞춤. `PostToolUse` 는 입력에 `answers` 를 더해 보낸다) · `UserPromptSubmit` · `Stop` · `SessionEnd` 에서 내려가고, 닫기(×)는 화면에서만 내린다.

`topnoty-hook` 은 어떤 실패에도 Claude Code 를 막지 않는다. 앱이 꺼져 있거나, 소켓 연결이 실패하거나, 대기 시간이 지나면 출력 없이 종료 코드 0 으로 끝나고 Claude Code 는 평소의 승인 창을 띄운다.

허용 응답은 다음과 같다. 거부는 `behavior` 가 `"deny"` 다.

```json
{ "hookSpecificOutput": { "hookEventName": "PermissionRequest", "decision": { "behavior": "allow" } } }
```

### 소켓

- 경로는 `~/Library/Application Support/TopNoty/bridge.sock`. 디렉터리 0700, 소켓 0600.
- 연결을 받으면 `LOCAL_PEERCRED` 로 상대 uid 가 자신과 같은지 확인한다.
- 메시지는 줄 단위 JSON 이다.

```json
{ "v": 1, "kind": "permission", "id": "<uuid>", "payload": { "…hook stdin 그대로…" } }
{ "v": 1, "id": "<uuid>", "decision": "allow" }
{ "v": 1, "kind": "cancel", "id": "<uuid>" }
```

`kind` 는 `permission` · `event` · `cancel` · `status` 이고, 응답은 `permission` 에만 `allow` · `deny` 로 간다. `cancel` 은 그 요청을 보낸 연결에서만 받는다. `status` 의 `payload` 는 hook stdin 이 아니라 아래 «사용량» 의 추린 statusLine 값이다.

### 사용량

세션별 컨텍스트 사용률과 구독 한도(5시간 · 7일)를 Claude 패널에 보여 준다. 한도를 로컬에서 얻는 공식 경로는 [statusLine](https://code.claude.com/docs/en/statusline) 명령의 stdin 뿐이고(Pro · Max 구독, 세션 첫 응답 뒤), claude.ai 사용량 API 는 제3자 앱에 허용되지 않으며 앱은 외부 네트워크를 쓰지 않는다.

| 값 | 출처 | 갱신 |
|---|---|---|
| 세션 컨텍스트 % | statusLine 이 연결돼 있으면 `context_window.used_percentage`. 아니면 hook payload 의 `transcript_path` 끝 1 MB 에서 마지막 main assistant 메시지의 `usage`(`input_tokens + cache_creation_input_tokens + cache_read_input_tokens`) ÷ 창 크기 | statusLine 실행 · `SessionStart` · `PostToolUse` · `Stop` |
| 창 크기 | statusLine 의 `context_window_size`(세션별로 기억). 없으면 모델 id 로 정한다: Fable · Sonnet 5 이상 · Haiku 5.5 · Opus 4.7 이상 · `[1m]` 은 1M, 그 밖은 200K, 200K 를 넘으면 1M ([model-config](https://code.claude.com/docs/en/model-config)) | |
| 5시간 · 7일 한도 | statusLine 의 `rate_limits.five_hour` · `seven_day` (`used_percentage` · `resets_at`). 계정 단위라 어느 세션에서 왔든 마지막 값을 쓴다 | statusLine 실행 |

transcript 는 끝부분만 읽고 내용을 저장 · 로그하지 않는다. 마지막 응답 뒤에 `compact_boundary` 가 있거나 찾지 못하면 «—» 다.

statusLine 연결은 설정 창 토글로만 한다. 설치기는 hook 설치기와 같은 규칙(사본 · 권한 · 끝 줄바꿈 유지)으로 `statusLine.command` 만 바꾼다.

```
켜기 전  "command": "<원래 명령>"
켠 뒤    "command": "'…/topnoty-hook' statusline <원래 명령 base64url>"
```

- 원래 명령은 인자에 들어 있어 따로 보관할 파일이 없다. 끄면 그 인자를 풀어 원래 값을 그대로 되돌리고, 원래 statusLine 이 없었다면(인자 없음) 키를 지운다. `padding` · `refreshInterval` 같은 다른 필드와 다른 키는 그대로다.
- `topnoty-hook statusline` 은 stdin 을 모두 읽어 원래 명령을 `/bin/sh -c` 로 같은 stdin · 환경에서 실행하고, 그 stdout 과 종료 코드를 그대로 돌려준다. SIGTERM 은 원래 명령에 넘긴다. 동시에 `StatusLine.trimmed` 로 `session_id` · `model.id` · `context_window` · `rate_limits` 만 추려 소켓으로 보낸다(연결 상한 0.2초, 응답을 기다리지 않음). 앱이 꺼져 있거나 느려도 원래 명령의 출력은 바뀌지 않는다.
- 다른 도구가 관리하는 statusLine(예: Orca 의 `claude-statusline.sh`)도 그대로 감싼다. Orca 는 statusLine 이 자기 명령과 구조가 같을 때만 다시 쓰므로(2026-11-30 정적 분석) 감싼 동안에는 덮어쓰지 않고, 대신 자기 명령의 새 버전도 적용하지 못한다. 끄고 다시 켜면 그때 명령을 감싼다.
- 앱은 스스로 다시 감싸지 않는다. 설정 창을 열 때 statusLine 이 우리 래퍼가 아니면(바뀌었거나 앱이 옮겨짐) «다시 연결 필요» 로 보이고, 패널 한도 블록도 «연결 풀림» 이 된다.

### 보안 불변식

1. 노치에서 내리는 결정은 그 요청 하나의 allow · deny 뿐이다. `updatedPermissions` 와 `updatedInput` 을 쓰지 않는다.
2. `tool_input` 을 로그나 파일에 남기지 않는다. 화면에는 도구 이름과 요약 한 줄만 보여 준다.
3. hook 설치와 statusLine 연결은 설정 창의 버튼 · 토글로만 한다. 설치기는 `~/.claude/settings.json` 을 고치기 전에 사본을 남기고, 자기 항목만 더하거나 뺀다.
4. 테스트는 실제 `~/.claude/settings.json` 을 읽거나 쓰지 않는다. 설치기는 대상 경로를 인자로 받는다.

## TopNoty (앱)

- `LSUIElement` accessory 앱. Dock 아이콘이 없고 메뉴 막대 항목에서 설정과 종료를 연다.
- 설정에서 켠 모듈만 만들어 `NotchShell` 에 넘긴다.
- 로그인 시 실행은 `SMAppService.mainApp` 으로 등록한다.

## 빌드와 배포

| 단계 | 명령 |
|---|---|
| 빌드 | `swift build` |
| 테스트 | `scripts/test.sh` |
| lint | `swift format lint --strict --recursive Sources Tests` |
| 번들 | `scripts/bundle.sh` → `.build/TopNoty.app` → `codesign --force --deep -s -` → zip |
| 릴리스 | 태그 `v*` push → GitHub Actions 가 번들을 만들어 Release 에 올린다 |

번들 구조:

```
TopNoty.app/Contents/
├── Info.plist
├── MacOS/{TopNoty, topnoty-hook}
└── Resources/{MediaRemoteAdapter.framework, mediaremote-adapter.pl}
```

ad-hoc 서명은 빌드마다 서명 식별자가 달라진다. 권한을 요구하는 기능을 추가하면 업데이트 때마다 사용자가 권한을 다시 줘야 한다. v0.1 의 기능은 손쉬운 사용 · 화면 기록 권한을 쓰지 않는다.
