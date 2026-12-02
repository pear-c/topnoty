# TopNoty

노치 영역에서 지금 재생 중인 음악을 보여 주고, Claude Code 의 권한 승인 요청을 받아 허용·거부할 수 있는 macOS 메뉴바 앱입니다.

<!-- 스크린샷 자리: docs/mockup 을 실제 화면으로 교체 -->

macOS 14 이상 · Apple Silicon / Intel 둘 다 됩니다.

## 설치

개발자 계정이 없어 Apple 공증을 받지 않았습니다. 그래서 처음 한 번은 직접 열기를 허락해야 합니다.

1. [Releases](https://github.com/pear-c/topnoty/releases) 에서 `TopNoty-x.y.z.zip` 을 받아 풉니다.
2. 옮기기 전에, 압축을 푼 자리에서 격리 속성부터 지웁니다.

   ```sh
   xattr -dr com.apple.quarantine ~/Downloads/TopNoty.app
   ```

   번들 안의 `topnoty-hook` 이 격리 상태면 Claude Code 가 hook 을 부를 때마다 macOS 가 차단하고 경고 창을 띄웁니다. hook 을 이미 설치했다면 격리된 앱이 `/Applications` 에 들어가는 순간부터 그 창이 뜰 수 있으니 이 순서를 지키세요.
   격리 속성이 남아 있으면 설정 창이 설치를 막고 같은 명령을 알려 줍니다.
3. `TopNoty.app` 을 `/Applications` 로 옮깁니다. (Claude Code hook 이 이 경로를 가리킵니다.)
4. 앱을 엽니다.

업데이트할 때도 같습니다. 메뉴 막대에서 TopNoty 를 종료하고, 새 앱의 격리 속성을 지운 뒤 `/Applications` 의 앱과 바꿉니다. hook 은 다시 설치하지 않아도 됩니다.

대안으로 앱을 열었을 때 뜨는 경고를 닫고 **시스템 설정 → 개인정보 보호 및 보안** 아래쪽 보안 항목의 **그래도 열기** 를 눌러도 됩니다. 암호나 Touch ID 로 확인합니다.

- macOS 14 는 Finder 에서 앱을 우클릭 → **열기** 로도 됩니다. macOS 15 부터는 설정 화면 방식만 됩니다.
- 공식 안내: [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/mh40616/mac) · [Open an app by overriding security settings](https://support.apple.com/guide/mac-help/mh40617/mac)
- ⚠️ 이 방식만으로 hook 이 차단 없이 도는지는 확인하지 못했습니다. hook 기능을 쓸 거라면 위의 `xattr` 가 필요할 수 있습니다.

## Claude Code hook

설정 창의 hook 항목에서 설치하면 `~/.claude/settings.json` 에 TopNoty 항목만 더합니다. 고치기 전에 사본을 남기고, 다른 설정은 건드리지 않습니다. 같은 항목에서 제거하면 자기 항목만 뺍니다.

앱이 꺼져 있거나 응답이 없으면 hook 은 아무것도 하지 않고 Claude Code 의 평소 승인 창이 뜹니다.

설정 창의 «한도 표시 (statusLine 연결)» 를 켜면 Claude 패널에 5시간 · 7일 사용 한도가 보입니다(Pro · Max 구독). 기존 statusLine 명령은 감싸서 그대로 함께 실행되고, 끄면 원래 값으로 돌아갑니다. 한도는 터미널에서 실행한 Claude Code 세션에서만 들어옵니다. 앱이나 채팅 화면에서 연 세션은 [statusLine](https://code.claude.com/docs/en/statusline) 을 실행하지 않아 한도가 비어 있습니다.

## 소스에서 빌드

Command Line Tools 와 `cmake` 가 필요합니다. Xcode 는 필요 없습니다.
Swift 6.1 이상이 필요합니다(Xcode 16.4 의 Swift 6.1.2 와 Command Line Tools 의 Swift 6.4 에서 확인).

```sh
git clone https://github.com/pear-c/topnoty.git
cd topnoty
scripts/test.sh
scripts/bundle.sh 0.1.0   # .build/TopNoty.app, .build/TopNoty-0.1.0.zip
```

`bundle.sh` 는 universal(arm64 + x86_64)로 빌드하고 ad-hoc 서명합니다. arm64 만 필요하면 `TOPNOTY_ARCH=arm64 scripts/bundle.sh 0.1.0`.

## 제거

1. 설정 창에서 hook 을 제거합니다. **앱을 지우기 전에** 하세요. 이미 지웠다면 `~/.claude/settings.json` 의 `hooks` 에서 TopNoty 의 `topnoty-hook` 실행 파일을 가리키는 항목을 직접 지우면 됩니다.
2. 앱을 종료하고 `/Applications/TopNoty.app` 을 휴지통으로 옮깁니다.
3. `~/Library/Application Support/TopNoty` 폴더를 지웁니다.

설정이 꼬였다면 `~/.claude/` 에 남은 `settings.json.topnoty-backup-<날짜-시각>` 사본으로 복원할 수 있습니다. hook 을 설치하거나 제거해 설정이 바뀔 때마다 고치기 전 상태가 이 이름으로 저장되고, 설정 창이 사본 경로를 알려 줍니다.

## 알려진 한계

- 재생 중인 곡 정보는 macOS 의 비공개 API(MediaRemote)를 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) 로 우회해서 읽습니다. macOS 업데이트로 언제든 깨질 수 있습니다.
- 공증하지 않았고 서명이 ad-hoc 이라, 새 버전을 받을 때마다 «그래도 열기» 를 다시 해야 합니다.

## 라이선스

MIT. 번들에 들어 있는 서드파티 라이선스는 [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).
