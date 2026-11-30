#!/bin/bash
# mediaremote-adapter 를 고정한 커밋에서 받아 .build/adapter/ 에 framework 와 .pl 을 만든다.
set -euo pipefail
cd "$(dirname "$0")/.."

ADAPTER_REPO="https://github.com/ungive/mediaremote-adapter.git"
ADAPTER_SHA="9e9dcbe4f05e322a35e818c256b3e960c3a74f28"

out="$(pwd)/.build/adapter"
src="$(pwd)/.build/adapter-src"

if [[ -x "$out/MediaRemoteAdapterTestClient" && -f "$out/.sha" && "$(cat "$out/.sha")" == "$ADAPTER_SHA" ]]; then
    echo "adapter $ADAPTER_SHA 이미 빌드됨: $out"
    exit 0
fi

command -v cmake >/dev/null || { echo "cmake 가 필요하다: brew install cmake" >&2; exit 1; }

rm -rf "$src" "$out"
mkdir -p "$src" "$out"
git -C "$src" init -q
git -C "$src" fetch -q --depth 1 "$ADAPTER_REPO" "$ADAPTER_SHA"
git -C "$src" checkout -q FETCH_HEAD
[[ "$(git -C "$src" rev-parse HEAD)" == "$ADAPTER_SHA" ]] || { echo "SHA 불일치" >&2; exit 1; }

cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$src/build" >/dev/null

cp -R "$src/build/MediaRemoteAdapter.framework" "$out/"
cp "$src/build/MediaRemoteAdapterTestClient" "$out/"
cp "$src/bin/mediaremote-adapter.pl" "$out/"
echo "$ADAPTER_SHA" >"$out/.sha"
echo "adapter 빌드 완료: $out"
