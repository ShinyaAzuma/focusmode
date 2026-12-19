source "$(dirname "$0")/lib.sh"
project="$REPO_ROOT/project.yml"

# リリースでは build.sh が MARKETING_VERSION と CURRENT_PROJECT_VERSION を渡す。
# Info.plist がこれを使わないと版が 1.0 (1) に固定され、
# アプリを更新しても動いている System Extension が置き換わらない
short="$(grep -c 'CFBundleShortVersionString: \$(MARKETING_VERSION)' "$project")"
build="$(grep -c 'CFBundleVersion: \$(CURRENT_PROJECT_VERSION)' "$project")"

assert_eq "2" "$short" "アプリと拡張の両方で CFBundleShortVersionString に MARKETING_VERSION を使う"
assert_eq "2" "$build" "アプリと拡張の両方で CFBundleVersion に CURRENT_PROJECT_VERSION を使う"

finish
