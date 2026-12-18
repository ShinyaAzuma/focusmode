source "$(dirname "$0")/lib.sh"
script="$REPO_ROOT/scripts/release/make-dmg.sh"

work="$(mktemp -d)"
mountpoint="$work/mnt"
cleanup() {
  hdiutil detach "$mountpoint" -quiet >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

# 中身のないアプリのバンドルを用意する
mkdir -p "$work/FocusMode.app/Contents/MacOS"
echo "dummy" > "$work/FocusMode.app/Contents/MacOS/FocusMode"

"$script" "$work/FocusMode.app" "$work/out/focusmode-1.2.3.dmg"
assert_eq "0" "$?" "DMG を作れる"

mkdir -p "$mountpoint"
hdiutil attach "$work/out/focusmode-1.2.3.dmg" -nobrowse -readonly -mountpoint "$mountpoint" -quiet
assert_eq "dummy" "$(cat "$mountpoint/FocusMode.app/Contents/MacOS/FocusMode")" "アプリが入っている"
assert_eq "/Applications" "$(readlink "$mountpoint/Applications")" "アプリケーションフォルダへのリンクがある"
assert_eq "FocusMode.app Applications" "$(ls "$mountpoint" | sort -r | tr '\n' ' ' | sed 's/ $//')" "余計なファイルがない"

assert_fails "アプリがなければ失敗する" "$script" "$work/Missing.app" "$work/out/x.dmg"
assert_fails "出力先がすでにあれば失敗する" "$script" "$work/FocusMode.app" "$work/out/focusmode-1.2.3.dmg"

finish
