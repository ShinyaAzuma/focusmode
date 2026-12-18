#!/usr/bin/env bash
# CI で、Developer ID の証明書とプロビジョニングプロファイルを一時的なキーチェーンに取り込みます。
#
# 必要な環境変数（GitHub Actions のシークレットから渡す）:
#   DEVELOPER_ID_P12_BASE64    Developer ID Application 証明書（.p12）を base64 にしたもの
#   DEVELOPER_ID_P12_PASSWORD  .p12 のパスワード
#   APP_PROFILE_BASE64         アプリ用の Developer ID プロビジョニングプロファイルを base64 にしたもの
#   FILTER_PROFILE_BASE64      拡張用の Developer ID プロビジョニングプロファイルを base64 にしたもの
#   RUNNER_TEMP                作業用ディレクトリ（GitHub Actions が設定する）
#
# GITHUB_ENV があれば、後続のステップ用に APP_PROFILE_NAME / FILTER_PROFILE_NAME / SIGNING_KEYCHAIN を書き出します。
set -euo pipefail

: "${DEVELOPER_ID_P12_BASE64:?}" "${DEVELOPER_ID_P12_PASSWORD:?}"
: "${APP_PROFILE_BASE64:?}" "${FILTER_PROFILE_BASE64:?}" "${RUNNER_TEMP:?}"

keychain="$RUNNER_TEMP/focusmode-signing.keychain-db"
keychain_password="$(uuidgen)"
certificate="$RUNNER_TEMP/developer-id.p12"

echo "$DEVELOPER_ID_P12_BASE64" | base64 --decode > "$certificate"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$certificate" -k "$keychain" -P "$DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" >/dev/null
# 既存のキーチェーンに加えて検索対象にする
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
rm -f "$certificate"

# プロファイルを Xcode が探す場所に置き、名前を返す
install_profile() {
  local encoded="$1"
  local file="$RUNNER_TEMP/profile-$(uuidgen).provisionprofile"
  echo "$encoded" | base64 --decode > "$file"

  local plist uuid name
  plist="$(security cms -D -i "$file")"
  uuid="$(plutil -extract UUID raw - <<<"$plist")"
  name="$(plutil -extract Name raw - <<<"$plist")"

  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    mkdir -p "$dir"
    cp "$file" "$dir/$uuid.provisionprofile"
  done
  rm -f "$file"
  echo "$name"
}

app_profile_name="$(install_profile "$APP_PROFILE_BASE64")"
filter_profile_name="$(install_profile "$FILTER_PROFILE_BASE64")"
echo "取り込んだプロファイル: $app_profile_name / $filter_profile_name"

if [[ -n "${GITHUB_ENV:-}" ]]; then
  {
    echo "APP_PROFILE_NAME=$app_profile_name"
    echo "FILTER_PROFILE_NAME=$filter_profile_name"
    echo "SIGNING_KEYCHAIN=$keychain"
  } >> "$GITHUB_ENV"
fi
