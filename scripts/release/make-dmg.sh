#!/usr/bin/env bash
# アプリと「アプリケーション」フォルダへのリンクを入れた DMG を作ります。
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "使い方: $0 <FocusMode.app> <出力する .dmg>" >&2
  exit 2
fi

app="$1"
output="$2"

if [[ ! -d "$app" || "$app" != *.app ]]; then
  echo "アプリが見つかりません: $app" >&2
  exit 1
fi
if [[ -e "$output" ]]; then
  echo "出力先がすでにあります: $output" >&2
  exit 1
fi

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

# 署名を壊さないよう、拡張属性やリソースフォークも含めてコピーする
ditto "$app" "$staging/$(basename "$app")"
ln -s /Applications "$staging/Applications"

mkdir -p "$(dirname "$output")"
hdiutil create \
  -volname "focusmode" \
  -srcfolder "$staging" \
  -fs HFS+ \
  -format UDZO \
  -quiet \
  "$output"

echo "$output"
