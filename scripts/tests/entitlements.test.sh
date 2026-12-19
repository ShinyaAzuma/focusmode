source "$(dirname "$0")/lib.sh"
project="$REPO_ROOT/project.yml"

# Network Extension の entitlement のキーは com.apple.developer.networking.networkextension
# （networking. を抜かした com.apple.developer.networkextension は存在せず、署名に失敗する）
correct="$(grep -c 'com\.apple\.developer\.networking\.networkextension:' "$project")"
wrong="$(grep -c 'com\.apple\.developer\.networkextension:' "$project")"

assert_eq "2" "$correct" "アプリと拡張の両方に正しいキーで Network Extension を指定している"
assert_eq "0" "$wrong" "存在しないキー（com.apple.developer.networkextension）を使っていない"

finish
