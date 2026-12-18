# テスト用の小さなアサーション集です。各 *.test.sh から source して使います。
set -uo pipefail

FAILURES=0
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

assert_eq() {
  local expected="$1" actual="$2" message="$3"
  if [[ "$expected" == "$actual" ]]; then
    echo "  ok: $message"
  else
    echo "  NG: $message"
    echo "    期待: $expected"
    echo "    実際: $actual"
    FAILURES=$((FAILURES + 1))
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" message="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "  ok: $message"
  else
    echo "  NG: ${message}（「${needle}」が含まれていない）"
    FAILURES=$((FAILURES + 1))
  fi
}

# コマンドが失敗（終了コード 0 以外）することを確かめる
assert_fails() {
  local message="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "  NG: ${message}（成功してしまった）"
    FAILURES=$((FAILURES + 1))
  else
    echo "  ok: $message"
  fi
}

finish() {
  if [[ "$FAILURES" -gt 0 ]]; then
    echo "$FAILURES 件失敗しました"
    exit 1
  fi
}
