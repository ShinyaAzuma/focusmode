source "$(dirname "$0")/lib.sh"
script="$REPO_ROOT/scripts/release/version-from-tag.sh"

assert_eq "1.2.3" "$("$script" v1.2.3)" "v を外したバージョンを返す"
assert_eq "0.1.0" "$("$script" refs/tags/v0.1.0)" "refs/tags/ 付きでも読み取る"
assert_fails "v で始まらないタグは失敗する" "$script" 1.2.3
assert_fails "数字 3 つでないタグは失敗する" "$script" v1.2
assert_fails "プレリリース表記は失敗する" "$script" v1.2.3-beta.1
assert_fails "引数がなければ失敗する" "$script"

finish
