#!/usr/bin/env bash
# Homebrew cask（Casks/focusmode.rb）の内容を標準出力に書き出します。
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "使い方: $0 <バージョン> <DMG の SHA-256>" >&2
  exit 2
fi

version="$1"
sha256="$2"

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "バージョンは 1.2.3 の形式にしてください: $version" >&2
  exit 2
fi
if [[ ! "$sha256" =~ ^[0-9a-f]{64}$ ]]; then
  echo "SHA-256 は小文字 64 桁の 16 進数にしてください: $sha256" >&2
  exit 2
fi

cat <<CASK
cask "focusmode" do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/ShinyaAzuma/focusmode/releases/download/v#{version}/focusmode-#{version}.dmg"
  name "focusmode"
  desc "Block distracting websites during focus sessions"
  homepage "https://github.com/ShinyaAzuma/focusmode"

  depends_on macos: ">= :sequoia"

  app "FocusMode.app"

  uninstall quit: "io.github.shinyaazuma.focusmode"

  zap trash: "~/Library/Preferences/io.github.shinyaazuma.focusmode.plist"

  caveats <<~EOS
    通信フィルタを使うには、FocusMode.app を起動して「通信フィルタを有効にする」を押し、
    システム設定で機能拡張を許可してください。
    アンインストールしても機能拡張は残るため、先に Finder で FocusMode.app をゴミ箱に入れて
    機能拡張を取り除いてください。
  EOS
end
CASK
