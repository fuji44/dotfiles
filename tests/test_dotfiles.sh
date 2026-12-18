#!/usr/bin/env bash
# 隔離された一時 HOME ディレクトリを使って install.sh / uninstall.sh の挙動を検証する。
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_DIR="$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)"

TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

PASS_COUNT=0

fail() {
  printf '❌ FAIL: %s\n' "$1" >&2
  exit 1
}

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '✅ PASS: %s\n' "$1"
}

assert_symlink_target() {
  local link_path
  local expected_target
  local actual_target

  link_path="$1"
  expected_target="$2"
  [ -L "$link_path" ] || fail "シンボリックリンクが存在しません: $link_path"
  actual_target="$(readlink "$link_path")"
  [ "$actual_target" = "$expected_target" ] || fail "リンク先が一致しません: $link_path (期待: $expected_target, 実際: $actual_target)"
}

assert_regular_file() {
  local path
  path="$1"
  if [ ! -f "$path" ] || [ -L "$path" ]; then
    fail "通常ファイルではありません: $path"
  fi
}

assert_absent() {
  local path
  path="$1"
  if [ -e "$path" ] || [ -L "$path" ]; then
    fail "存在しないはずのパスが存在します: $path"
  fi
}

count_backups() {
  local base_path
  local count
  local entry

  base_path="$1"
  count=0
  for entry in "${base_path}.bak_"*; do
    if [ -e "$entry" ] || [ -L "$entry" ]; then
      count=$((count + 1))
    fi
  done
  printf '%s\n' "$count"
}

run_in_env() {
  local test_home
  local xdg_dir

  test_home="$1"
  xdg_dir="$2"
  shift 2

  (
    export HOME="$test_home"
    if [ -n "$xdg_dir" ]; then
      export XDG_CONFIG_HOME="$xdg_dir"
    else
      unset XDG_CONFIG_HOME || true
    fi
    "$@" >/dev/null
  )
}

test_fresh_install_and_idempotency() {
  local h
  h="$TEST_ROOT/fresh"
  mkdir -p "$h"

  run_in_env "$h" "" "$REPO_DIR/install.sh"

  assert_symlink_target "$h/.config/git/config" "$REPO_DIR/config/git/config"
  assert_symlink_target "$h/.config/git/ignore" "$REPO_DIR/config/git/ignore"
  assert_regular_file "$h/.gitconfig"
  assert_symlink_target "$h/.gemini/GEMINI.md" "$REPO_DIR/ai/common_instructions.md"
  assert_symlink_target "$h/.claude/CLAUDE.md" "$REPO_DIR/ai/common_instructions.md"

  # 2 回目実行してもバックアップが作られず冪等に成功する
  run_in_env "$h" "" "$REPO_DIR/install.sh"
  [ "$(count_backups "$h/.config/git/config")" -eq 0 ] || fail "再実行で不要なバックアップが作られました"
  [ "$(count_backups "$h/.gemini/GEMINI.md")" -eq 0 ] || fail "再実行で不要なバックアップが作られました"

  pass "新規インストールと冪等性"
}

test_custom_xdg_config_home() {
  local h
  local custom_xdg
  h="$TEST_ROOT/custom_xdg"
  custom_xdg="$h/xdg-cfg"
  mkdir -p "$h"

  run_in_env "$h" "$custom_xdg" "$REPO_DIR/install.sh"

  assert_symlink_target "$custom_xdg/git/config" "$REPO_DIR/config/git/config"
  assert_symlink_target "$custom_xdg/git/ignore" "$REPO_DIR/config/git/ignore"
  assert_absent "$h/.config/git/config"
  assert_regular_file "$h/.gitconfig"

  run_in_env "$h" "$custom_xdg" "$REPO_DIR/uninstall.sh"

  assert_absent "$custom_xdg/git/config"
  assert_absent "$custom_xdg/git/ignore"
  assert_absent "$custom_xdg/git"
  assert_regular_file "$h/.gitconfig"

  pass "カスタム XDG_CONFIG_HOME の展開と解除"
}

test_backup_restore_and_ensure_preservation() {
  local h
  h="$TEST_ROOT/backup"
  mkdir -p "$h/.config/git" "$h/.gemini"

  printf 'existing-git-config\n' > "$h/.config/git/config"
  ln -s "$h/other-instructions.md" "$h/.gemini/GEMINI.md"
  printf '[user]\n\tname = Example\n' > "$h/.gitconfig"

  run_in_env "$h" "" "$REPO_DIR/install.sh"

  assert_symlink_target "$h/.config/git/config" "$REPO_DIR/config/git/config"
  assert_symlink_target "$h/.gemini/GEMINI.md" "$REPO_DIR/ai/common_instructions.md"
  [ "$(count_backups "$h/.config/git/config")" -eq 1 ] || fail "既存ファイルのバックアップが作られていません"
  [ "$(count_backups "$h/.gemini/GEMINI.md")" -eq 1 ] || fail "既存別先リンクのバックアップが作られていません"
  [ "$(cat "$h/.gitconfig")" = "$(printf '[user]\n\tname = Example')" ] || fail "既存の .gitconfig の内容が書き換わりました"

  run_in_env "$h" "" "$REPO_DIR/uninstall.sh"

  assert_regular_file "$h/.config/git/config"
  [ "$(cat "$h/.config/git/config")" = "existing-git-config" ] || fail "復元された config の内容が一致しません"
  assert_symlink_target "$h/.gemini/GEMINI.md" "$h/other-instructions.md"
  [ "$(count_backups "$h/.config/git/config")" -eq 0 ] || fail "復元後にバックアップが残っています"
  [ "$(count_backups "$h/.gemini/GEMINI.md")" -eq 0 ] || fail "復元後にバックアップが残っています"

  pass "既存実ファイル・別先リンクの退避復元と ensure の既存保護"
}

test_same_second_backup_collision() {
  local h
  h="$TEST_ROOT/collision"
  mkdir -p "$h/.config/git"

  printf 'first\n' > "$h/.config/git/config"
  run_in_env "$h" "" "$REPO_DIR/install.sh"

  # 同一秒内に別ファイルで上書き再インストールした場合も既存バックアップを潰さない
  rm "$h/.config/git/config"
  printf 'second\n' > "$h/.config/git/config"
  run_in_env "$h" "" "$REPO_DIR/install.sh"

  [ "$(count_backups "$h/.config/git/config")" -eq 2 ] || fail "連続バックアップで退避先が衝突しました"

  run_in_env "$h" "" "$REPO_DIR/uninstall.sh"
  assert_regular_file "$h/.config/git/config"
  [ "$(cat "$h/.config/git/config")" = "second" ] || fail "最新のバックアップが復元されませんでした"
  [ "$(count_backups "$h/.config/git/config")" -eq 1 ] || fail "1 世代前のバックアップが失われました"

  pass "同一秒内のバックアップ連番退避と最新世代の復元"
}

test_ownership_check_and_uninstall_cleanup() {
  local h
  h="$TEST_ROOT/ownership"
  mkdir -p "$h/.claude" "$h/.gemini"

  ln -s "$h/external-claude.md" "$h/.claude/CLAUDE.md"
  printf 'keep-me\n' > "$h/.gemini/keep.txt"

  # 管理外リンクは uninstall で消されない
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh"
  assert_symlink_target "$h/.claude/CLAUDE.md" "$h/external-claude.md"

  # 次に通常インストール・アンインストールを行い空ディレクトリ掃除の境界を確認する
  rm "$h/.claude/CLAUDE.md"
  run_in_env "$h" "" "$REPO_DIR/install.sh"
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh"
  # 冪等性: 2 回目の uninstall も終了 0
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh"

  assert_absent "$h/.config/git"
  assert_absent "$h/.claude"
  # 他ファイルがある .gemini は消されず残る
  [ -d "$h/.gemini" ] || fail "他ファイルを含むディレクトリが削除されました"
  assert_regular_file "$h/.gemini/keep.txt"
  assert_regular_file "$h/.gitconfig"

  pass "管理外リンク保護・空ディレクトリ掃除・uninstall 冪等性"
}

test_dry_run_and_cli_flags() {
  local h
  h="$TEST_ROOT/dry_run"
  mkdir -p "$h"

  run_in_env "$h" "" "$REPO_DIR/install.sh" --dry-run
  run_in_env "$h" "" "$REPO_DIR/install.sh" -n
  assert_absent "$h/.config"
  assert_absent "$h/.gitconfig"
  assert_absent "$h/.gemini"
  assert_absent "$h/.claude"

  # 実インストール後に uninstall --dry-run / -n が何も消さないこと
  run_in_env "$h" "" "$REPO_DIR/install.sh"
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh" --dry-run
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh" -n

  assert_symlink_target "$h/.config/git/config" "$REPO_DIR/config/git/config"
  assert_symlink_target "$h/.config/git/ignore" "$REPO_DIR/config/git/ignore"
  assert_regular_file "$h/.gitconfig"
  assert_symlink_target "$h/.gemini/GEMINI.md" "$REPO_DIR/ai/common_instructions.md"
  assert_symlink_target "$h/.claude/CLAUDE.md" "$REPO_DIR/ai/common_instructions.md"

  # ヘルプと異常系フラグ
  run_in_env "$h" "" "$REPO_DIR/install.sh" --help
  run_in_env "$h" "" "$REPO_DIR/uninstall.sh" -h

  if run_in_env "$h" "" "$REPO_DIR/install.sh" --unknown 2>/dev/null; then
    fail "未知のオプションがエラーになりませんでした"
  fi
  if run_in_env "$h" "" "$REPO_DIR/install.sh" extra-arg 2>/dev/null; then
    fail "余分な引数がエラーになりませんでした"
  fi
  if run_in_env "$h" "" "$REPO_DIR/scripts/dotfiles.sh" 2>/dev/null; then
    fail "アクション未指定がエラーになりませんでした"
  fi
  if run_in_env "$h" "" "$REPO_DIR/scripts/dotfiles.sh" invalid 2>/dev/null; then
    fail "未知のアクションがエラーになりませんでした"
  fi

  pass "--dry-run / -n・ヘルプ・不正引数の検査"
}

main() {
  test_fresh_install_and_idempotency
  test_custom_xdg_config_home
  test_backup_restore_and_ensure_preservation
  test_same_second_backup_collision
  test_ownership_check_and_uninstall_cleanup
  test_dry_run_and_cli_flags

  printf '🎉 全 %s 件のテストが成功しました\n' "$PASS_COUNT"
}

main "$@"
