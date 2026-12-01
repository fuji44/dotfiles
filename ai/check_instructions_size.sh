#!/usr/bin/env bash
# 共通指示書が、読み込む側で切り詰められたり守られにくくなったりしない大きさに収まっているかを検査する。
# 引数を省くと作業ツリーの ai/common_instructions.md を、引数があればそのファイルを測る。
# 標準入力を測るときは引数に - を渡す。上限を超えたら終了コード 1 を返す。
set -eu
set -o pipefail

# 1 ファイルとして切り詰められずに読み込まれる大きさ（UTF-8 のバイト数）に、追記の余地を残した上限
readonly max_bytes=22000
# 指示が守られやすい長さとして保つ行数の上限（この値を含まない）
readonly max_lines=200

check_instructions_size() {
  local src="$1"
  local content
  if [ "$src" = "-" ]; then
    content="$(cat; printf x)"
  else
    content="$(cat "$src"; printf x)"
  fi
  # 末尾の改行を保つために足した x を外す
  content="${content%x}"

  local bytes lines
  bytes="$(printf '%s' "$content" | LC_ALL=C wc -c | tr -d ' ')"
  lines="$(printf '%s' "$content" | wc -l | tr -d ' ')"

  local failed=0
  if [ "$bytes" -gt "$max_bytes" ]; then
    echo "❌ 共通指示書が ${bytes} バイトで、上限（${max_bytes} バイト以下）に収まっていません" >&2
    failed=1
  fi
  if [ "$lines" -ge "$max_lines" ]; then
    echo "❌ 共通指示書が ${lines} 行で、上限（${max_lines} 行未満）に収まっていません" >&2
    failed=1
  fi
  if [ "$failed" -ne 0 ]; then
    echo "💡 具体例や内訳を知識基盤やスキルへ移して、常時読み込まれる量を減らしてください" >&2
    return 1
  fi
  echo "✅ 共通指示書: ${bytes}/${max_bytes} バイト, ${lines}/${max_lines} 行"
}

main() {
  local repo_root
  repo_root="$(cd "$(dirname "$0")/.." && pwd)"
  check_instructions_size "${1:-$repo_root/ai/common_instructions.md}"
}

main "$@"
