source "$(dirname "$0")/lib.sh"
script="$REPO_ROOT/scripts/release/render-cask.sh"
sha="$(printf 'a%.0s' {1..64})"

cask="$("$script" 1.2.3 "$sha")"
assert_contains "$cask" 'cask "focusmode" do' "cask の名前"
assert_contains "$cask" 'version "1.2.3"' "バージョン"
assert_contains "$cask" "sha256 \"$sha\"" "SHA-256"
assert_contains "$cask" 'url "https://github.com/ShinyaAzuma/focusmode/releases/download/v#{version}/focusmode-#{version}.dmg"' "ダウンロード URL"
assert_contains "$cask" 'depends_on macos: ">= :sequoia"' "macOS 15 以降"
assert_contains "$cask" 'app "FocusMode.app"' "インストールするアプリ"

# 動く ruby がある環境（CI など）でだけ構文を確かめる
if ruby -e 'exit 0' >/dev/null 2>&1; then
  if ruby -c <<<"$cask" >/dev/null 2>&1; then
    echo "  ok: Ruby として正しい構文"
  else
    echo "  NG: Ruby として正しい構文ではない"
    FAILURES=$((FAILURES + 1))
  fi
fi

assert_fails "バージョンが不正なら失敗する" "$script" 1.2 "$sha"
assert_fails "SHA-256 が 64 桁の 16 進数でなければ失敗する" "$script" 1.2.3 abc
assert_fails "SHA-256 に大文字が混ざっていれば失敗する" "$script" 1.2.3 "$(printf 'A%.0s' {1..64})"
assert_fails "引数が足りなければ失敗する" "$script" 1.2.3

finish
