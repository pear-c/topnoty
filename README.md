# TopNoty

노치 영역에서 지금 재생 중인 음악을 보여 주고, Claude Code 의 권한 승인 요청을 받아 허용·거부할 수 있는 macOS 메뉴바 앱입니다.

<!-- 스크린샷 자리: docs/mockup 을 실제 화면으로 교체 -->

macOS 14 이상 · Apple Silicon / Intel 둘 다 됩니다.

## 설치

개발자 계정이 없어 Apple 공증을 받지 않았습니다. 그래서 처음 한 번은 직접 열기를 허락해야 합니다.

1. [Releases](https://github.com/pear-c/topnoty/releases) 에서 `TopNoty-x.y.z.zip` 을 받아 풉니다.
2. `TopNoty.app` 을 `/Applications` 로 옮깁니다. (Claude Code hook 이 이 경로를 가리키니 먼저 옮기세요.)
3. 앱을 한 번 엽니다. «확인되지 않은 개발자» 류의 경고가 뜨면 닫습니다.
4. **시스템 설정 → 개인정보 보호 및 보안** 을 열고 아래쪽 보안 항목에서 TopNoty 옆 **그래도 열기** 를 눌러 암호나 Touch ID 로 확인합니다.
   - macOS 14 는 Finder 에서 앱을 우클릭 → **열기** 로도 됩니다. macOS 15 부터는 위 설정 화면 방식만 됩니다.
   - 공식 안내: [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/mh40616/mac) · [Open an app by overriding security settings](https://support.apple.com/guide/mac-help/mh40617/mac)

터미널이 편하면 격리 속성만 지워도 됩니다.

```sh
xattr -dr com.apple.quarantine /Applications/TopNoty.app
```

## Claude Code hook

설정 창의 hook 항목에서 설치하면 `~/.claude/settings.json` 에 TopNoty 항목만 더합니다. 고치기 전에 사본을 남기고, 다른 설정은 건드리지 않습니다. 같은 항목에서 제거하면 자기 항목만 뺍니다.

앱이 꺼져 있거나 응답이 없으면 hook 은 아무것도 하지 않고 Claude Code 의 평소 승인 창이 뜹니다.

## 소스에서 빌드

Command Line Tools 와 `cmake` 가 필요합니다. Xcode 는 필요 없습니다.

```sh
git clone https://github.com/pear-c/topnoty.git
cd topnoty
scripts/test.sh
scripts/bundle.sh 0.1.0   # .build/TopNoty.app, .build/TopNoty-0.1.0.zip
```

`bundle.sh` 는 universal(arm64 + x86_64)로 빌드하고 ad-hoc 서명합니다. arm64 만 필요하면 `TOPNOTY_ARCH=arm64 scripts/bundle.sh 0.1.0`.

## 제거

1. 설정 창에서 hook 을 제거합니다. **앱을 지우기 전에** 하세요. 이미 지웠다면 `~/.claude/settings.json` 의 `hooks` 에서 명령이 `topnoty-hook` 으로 끝나는 항목을 직접 지우면 됩니다.
2. 앱을 종료하고 `/Applications/TopNoty.app` 을 휴지통으로 옮깁니다.

## 알려진 한계

- 재생 중인 곡 정보는 macOS 의 비공개 API(MediaRemote)를 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) 로 우회해서 읽습니다. macOS 업데이트로 언제든 깨질 수 있습니다.
- 공증하지 않았고 서명이 ad-hoc 이라, 새 버전을 받을 때마다 «그래도 열기» 를 다시 해야 합니다.

## 라이선스

MIT. 번들에 들어 있는 서드파티 라이선스는 [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).
