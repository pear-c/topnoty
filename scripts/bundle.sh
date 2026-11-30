#!/bin/bash
# TopNoty.app 을 조립해 ad-hoc 서명하고 zip 으로 묶는다.
# 사용: scripts/bundle.sh [버전]   (버전 생략 시 GITHUB_REF_NAME 의 v 접두를 뗀 값, 그것도 없으면 0.0.0-dev)
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-${GITHUB_REF_NAME:-0.0.0-dev}}"
version="${version#v}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]] || { echo "버전 형식이 아니다: $version" >&2; exit 1; }

arch_flags=(--arch arm64 --arch x86_64)
if [[ "${TOPNOTY_ARCH:-universal}" == "arm64" ]]; then arch_flags=(--arch arm64); fi

scripts/build-adapter.sh
swift build -c release "${arch_flags[@]}"
bin="$(swift build -c release "${arch_flags[@]}" --show-bin-path)"
adapter=".build/adapter"

app=".build/TopNoty.app"
zip=".build/TopNoty-$version.zip"
rm -rf "$app" "$zip"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

cp Resources/Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleShortVersionString $version" \
    -c "Set :CFBundleVersion $version" \
    "$app/Contents/Info.plist"

cp "$bin/TopNoty" "$bin/topnoty-hook" "$app/Contents/MacOS/"
cp -R "$adapter/MediaRemoteAdapter.framework" "$adapter/mediaremote-adapter.pl" "$app/Contents/Resources/"

codesign --force --deep -s - "$app"
codesign --verify --deep --strict "$app"

ditto -c -k --keepParent "$app" "$zip"
echo "번들: $app"
echo "zip : $zip"
