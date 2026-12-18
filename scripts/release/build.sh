#!/usr/bin/env bash
# Developer ID で署名したアプリをアーカイブして書き出します。
#
# 使い方: build.sh <バージョン> <ビルド番号> <出力ディレクトリ>
# 必要な環境変数: TEAM_ID, APP_PROFILE_NAME, FILTER_PROFILE_NAME
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "使い方: $0 <バージョン> <ビルド番号> <出力ディレクトリ>" >&2
  exit 2
fi
: "${TEAM_ID:?}" "${APP_PROFILE_NAME:?}" "${FILTER_PROFILE_NAME:?}"

version="$1"
build_number="$2"
output="$3"
archive="$output/FocusMode.xcarchive"
export_options="$output/ExportOptions.plist"

cd "$(dirname "$0")/../.."
xcodegen generate

xcodebuild \
  -project FocusMode.xcodeproj \
  -scheme FocusMode \
  -configuration Release \
  -archivePath "$archive" \
  archive \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" \
  FOCUSMODE_APP_PROFILE="$APP_PROFILE_NAME" \
  FOCUSMODE_FILTER_PROFILE="$FILTER_PROFILE_NAME" \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$build_number"

# Developer ID で書き出すと、Network Extension の entitlement が *-systemextension に置き換わる
cat > "$export_options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>developer-id</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>signingStyle</key>
  <string>manual</string>
  <key>signingCertificate</key>
  <string>Developer ID Application</string>
  <key>provisioningProfiles</key>
  <dict>
    <key>io.github.shinyaazuma.focusmode</key>
    <string>${APP_PROFILE_NAME}</string>
    <key>io.github.shinyaazuma.focusmode.filter</key>
    <string>${FILTER_PROFILE_NAME}</string>
  </dict>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -archivePath "$archive" -exportPath "$output" -exportOptionsPlist "$export_options"

app="$output/FocusMode.app"
extension="$app/Contents/Library/SystemExtensions/io.github.shinyaazuma.focusmode.filter.systemextension"
codesign --verify --deep --strict --verbose=2 "$app"

# 配布用の entitlement になっているかを確かめる（なっていないと、利用者の Mac で拡張が動かない）
for target in "$app" "$extension"; do
  entitlements="$(codesign -d --entitlements :- "$target" 2>/dev/null)"
  if [[ "$entitlements" != *content-filter-provider-systemextension* ]]; then
    echo "配布用の entitlement（content-filter-provider-systemextension）がありません: $target" >&2
    exit 1
  fi
done

echo "$app"
