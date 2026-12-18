#!/usr/bin/env bash
# Git のタグ（v1.2.3 や refs/tags/v1.2.3）からバージョン（1.2.3）を取り出します。
# 正式版の X.Y.Z 形式だけを受け付けます。
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "使い方: $0 <タグ>" >&2
  exit 2
fi

tag="${1#refs/tags/}"
if [[ ! "$tag" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  echo "タグは v1.2.3 の形式にしてください: $1" >&2
  exit 2
fi

echo "${BASH_REMATCH[1]}"
