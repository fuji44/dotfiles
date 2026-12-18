#!/usr/bin/env bash
# manifest.txt を正本として、dotfiles の配置（install）と解除（uninstall）を実行する。
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
DOTFILES_DIR="$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)"
MANIFEST_FILE="$DOTFILES_DIR/manifest.txt"

ACTION=""
DRY_RUN=0

usage() {
  cat <<'EOF'
使い方:
  install.sh [-n | --dry-run] [-h | --help]
  uninstall.sh [-n | --dry-run] [-h | --help]
  scripts/dotfiles.sh <install|uninstall> [-n | --dry-run] [-h | --help]

オプション:
  -n, --dry-run  ファイルを変更せず実行予定のみ表示する
  -h, --help     このヘルプを表示する
EOF
}

log_info() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] %s\n' "$1"
  else
    printf '%s\n' "$1"
  fi
}

log_error() {
  printf '❌ %s\n' "$1" >&2
}

# 末尾のスラッシュを除いたホームディレクトリを返す（"/" 単体は空文字ではなく "/"）
normalized_home() {
  case "$HOME" in
    /) printf '/\n' ;;
    *) printf '%s\n' "${HOME%/}" ;;
  esac
}

# 展開先パスの先頭 ~ と $XDG_CONFIG_HOME を展開する
expand_dest_path() {
  local raw
  local home_dir
  local xdg_config
  local prefix

  raw="$1"
  home_dir="$(normalized_home)"
  xdg_config="${XDG_CONFIG_HOME:-$home_dir/.config}"
  case "$xdg_config" in
    /) ;;
    *) xdg_config="${xdg_config%/}" ;;
  esac

  prefix="\$XDG_CONFIG_HOME/"
  case "$raw" in
    "$prefix"*)
      printf '%s/%s\n' "$xdg_config" "${raw#"$prefix"}"
      return 0
      ;;
  esac

  if [ "$raw" = "\$XDG_CONFIG_HOME" ]; then
    printf '%s\n' "$xdg_config"
    return 0
  fi

  # チルダ展開ではなく、manifest.txt の先頭リテラル "~/" を比較・除去するために使う
  # shellcheck disable=SC2088
  prefix='~/'
  case "$raw" in
    "$prefix"*)
      if [ "$home_dir" = "/" ]; then
        printf '/%s\n' "${raw#"$prefix"}"
      else
        printf '%s/%s\n' "$home_dir" "${raw#"$prefix"}"
      fi
      return 0
      ;;
  esac

  if [ "$raw" = '~' ]; then
    printf '%s\n' "$home_dir"
    return 0
  fi

  case "$raw" in
    /*)
      printf '%s\n' "$raw"
      return 0
      ;;
  esac

  log_error "展開先パスは ~, \$XDG_CONFIG_HOME, または絶対パスで指定してください: $raw"
  return 1
}

# 既存ファイル・リンクを退避するための重複しないバックアップパスを返す
make_backup_path() {
  local dst
  local base
  local candidate
  local seq
  local suffix

  dst="$1"
  base="${dst}.bak_$(date +%Y%m%d_%H%M%S)"
  candidate="$base"
  seq=1
  while [ -e "$candidate" ] || [ -L "$candidate" ]; do
    if [ "$seq" -lt 10 ]; then
      suffix="0$seq"
    else
      suffix="$seq"
    fi
    candidate="${base}_${suffix}"
    seq=$((seq + 1))
  done
  printf '%s\n' "$candidate"
}

# 最新のバックアップパスを返す（無ければ何も出力しない）
find_latest_backup() {
  local dst
  dst="$1"
  (
    LC_ALL=C
    export LC_ALL
    latest=""
    for candidate in "${dst}.bak_"*; do
      if [ -e "$candidate" ] || [ -L "$candidate" ]; then
        latest="$candidate"
      fi
    done
    if [ -n "$latest" ]; then
      printf '%s\n' "$latest"
    fi
  )
}

# ディレクトリが空（第2引数指定時はそのパスを除外して空）なら 0 を返す
is_dir_empty() {
  local dir
  local ignore
  local entry

  dir="$1"
  ignore="${2:-}"
  [ -d "$dir" ] || return 1
  for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
    if [ -n "$ignore" ] && [ "$entry" = "$ignore" ]; then
      continue
    fi
    if [ -e "$entry" ] || [ -L "$entry" ]; then
      return 1
    fi
  done
  return 0
}

ensure_parent_dir() {
  local parent
  parent="$1"
  if [ ! -d "$parent" ]; then
    if [ "$DRY_RUN" -eq 0 ]; then
      mkdir -p -- "$parent"
    fi
    log_info "📁 ディレクトリ作成: $parent"
  fi
}

install_link() {
  local rel_src
  local dst
  local src
  local parent
  local backup

  rel_src="$1"
  dst="$2"
  src="$DOTFILES_DIR/$rel_src"

  if [ ! -e "$src" ]; then
    log_error "リンク元が存在しません: $src"
    return 1
  fi

  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    return 0
  fi

  parent="$(dirname -- "$dst")"
  ensure_parent_dir "$parent"

  if [ -e "$dst" ] || [ -L "$dst" ]; then
    backup="$(make_backup_path "$dst")"
    if [ "$DRY_RUN" -eq 0 ]; then
      mv -- "$dst" "$backup"
    fi
    log_info "📦 バックアップ: $dst → $backup"
  fi

  if [ "$DRY_RUN" -eq 0 ]; then
    ln -s -- "$src" "$dst"
  fi
  log_info "🔗 リンク作成: $dst → $src"
}

uninstall_link() {
  local rel_src
  local dst
  local src
  local current
  local backup
  local parent
  local home_dir

  rel_src="$1"
  dst="$2"
  src="$DOTFILES_DIR/$rel_src"

  if [ ! -L "$dst" ]; then
    return 0
  fi

  current="$(readlink "$dst")"
  if [ "$current" != "$src" ]; then
    log_info "⏭️  スキップ（管理外リンク）: $dst → $current"
    return 0
  fi

  if [ "$DRY_RUN" -eq 0 ]; then
    rm -- "$dst"
  fi
  log_info "🗑️  リンク解除: $dst"

  backup="$(find_latest_backup "$dst")"
  if [ -n "$backup" ]; then
    if [ "$DRY_RUN" -eq 0 ]; then
      mv -- "$backup" "$dst"
    fi
    log_info "🔄 バックアップ復元: $backup → $dst"
    return 0
  fi

  parent="$(dirname -- "$dst")"
  home_dir="$(normalized_home)"
  if [ "$parent" != "$home_dir" ] && [ "$parent" != "/" ]; then
    if [ "$DRY_RUN" -eq 0 ]; then
      if is_dir_empty "$parent"; then
        rmdir -- "$parent"
        log_info "📁 空ディレクトリ削除: $parent"
      fi
    else
      if is_dir_empty "$parent" "$dst"; then
        log_info "📁 空ディレクトリ削除: $parent"
      fi
    fi
  fi
}

install_ensure() {
  local dst
  local parent

  dst="$1"
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    return 0
  fi

  parent="$(dirname -- "$dst")"
  ensure_parent_dir "$parent"

  if [ "$DRY_RUN" -eq 0 ]; then
    : > "$dst"
  fi
  log_info "📄 空ファイル作成: $dst"
}

process_entry() {
  local kind
  local rel_src
  local raw_dst
  local dst

  kind="$1"
  rel_src="$2"
  raw_dst="$3"
  dst="$(expand_dest_path "$raw_dst")"

  case "$kind" in
    link)
      if [ "$ACTION" = "install" ]; then
        install_link "$rel_src" "$dst"
      else
        uninstall_link "$rel_src" "$dst"
      fi
      ;;
    ensure)
      if [ "$ACTION" = "install" ]; then
        install_ensure "$dst"
      fi
      ;;
    *)
      log_error "未知の操作種別です: $kind"
      return 1
      ;;
  esac
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -n|--dry-run)
        DRY_RUN=1
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      --)
        shift
        while [ "$#" -gt 0 ]; do
          if [ -z "$ACTION" ]; then
            ACTION="$1"
          else
            log_error "余分な引数です: $1"
            usage >&2
            exit 1
          fi
          shift
        done
        break
        ;;
      -*)
        log_error "未知のオプションです: $1"
        usage >&2
        exit 1
        ;;
      *)
        if [ -z "$ACTION" ]; then
          ACTION="$1"
        else
          log_error "余分な引数です: $1"
          usage >&2
          exit 1
        fi
        ;;
    esac
    shift
  done

  case "$ACTION" in
    install|uninstall)
      ;;
    "")
      log_error "アクション（install または uninstall）を指定してください"
      usage >&2
      exit 1
      ;;
    *)
      log_error "未知のアクションです: $ACTION"
      usage >&2
      exit 1
      ;;
  esac
}

main() {
  local line_no
  local kind
  local rel_src
  local raw_dst
  local extra

  parse_args "$@"

  if [ -z "${HOME:-}" ]; then
    log_error "環境変数 HOME が設定されていません"
    exit 1
  fi

  if [ ! -f "$MANIFEST_FILE" ]; then
    log_error "マニフェストが見つかりません: $MANIFEST_FILE"
    exit 1
  fi

  if [ "$ACTION" = "install" ]; then
    log_info "🔗 dotfiles のインストールを開始します..."
  else
    log_info "🧹 dotfiles のアンインストールを開始します..."
  fi

  line_no=0
  while IFS=' 	' read -r kind rel_src raw_dst extra || [ -n "${kind:-}" ]; do
    line_no=$((line_no + 1))
    case "${kind:-}" in
      ''|'#'*)
        continue
        ;;
    esac

    if [ -z "${rel_src:-}" ] || [ -z "${raw_dst:-}" ] || [ -n "${extra:-}" ]; then
      log_error "manifest.txt の ${line_no} 行目の書式が不正です"
      exit 1
    fi

    process_entry "$kind" "$rel_src" "$raw_dst"
  done < "$MANIFEST_FILE"

  if [ "$ACTION" = "install" ]; then
    log_info "✅ インストール完了!"
  else
    log_info "✅ アンインストール完了!"
  fi
}

main "$@"
