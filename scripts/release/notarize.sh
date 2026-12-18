#!/usr/bin/env bash
# アプリまたは DMG を公証し、チケットを添付（staple）します。
#
# 使い方: notarize.sh <FocusMode.app または .dmg>
# 必要な環境変数（App Store Connect API キー）: ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "使い方: $0 <.app または .dmg>" >&2
  exit 2
fi
: "${ASC_KEY_PATH:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"

target="$1"
submission="$target"

# アプリはそのまま送れないため zip にする
if [[ "$target" == *.app ]]; then
  submission="$(mktemp -d)/$(basename "$target").zip"
  ditto -c -k --keepParent "$target" "$submission"
fi

xcrun notarytool submit "$submission" \
  --key "$ASC_KEY_PATH" \
  --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" \
  --wait \
  --timeout 30m

xcrun stapler staple "$target"
xcrun stapler validate "$target"
