# fuji44's dotfiles

個人の開発環境設定（dotfiles）を最小構成・外部ツール非依存で管理・展開するためのリポジトリです。

## プロジェクト概要

このリポジトリは、外部アプリや言語ランタイムに依存しない設定の配置だけを担い、ツール自体の導入管理は分離しています。管理対象は次の 2 系統に絞っています。

- Git のグローバル共通設定（XDG Base Directory 準拠: `$XDG_CONFIG_HOME/git/config`, `$XDG_CONFIG_HOME/git/ignore`）
- AI アシスタント向けの共通指示書（[ai/common_instructions.md](ai/common_instructions.md)）

配置先は [manifest.txt](manifest.txt) で一元管理し、[install.sh](install.sh) と [uninstall.sh](uninstall.sh) の双方で同じ定義を参照します。実行には POSIX `sh` と基本コマンドのみを使用し、`git` コマンドを含む外部ツールには依存しません。

## クイックスタート

### インストール

[manifest.txt](manifest.txt) に従ってシンボリックリンクの作成と必要な実ファイルの確保を行います。既存の実ファイルや別先へのリンクがある場合は `.bak_YYYYMMDD_HHMMSS` へ退避してから置き換えます。

```sh
./install.sh
```

変更を加えずに実行予定だけを確認したい場合は `--dry-run`（`-n`）を指定します。

```sh
./install.sh --dry-run
```

#### Git 設定の分離と `~/.gitconfig` の確保

Git の仕様上、`$XDG_CONFIG_HOME/git/config` が存在していても `~/.gitconfig` が無いと、`git config --global` 実行時に XDG 側（＝このリポジトリ内のリンク先）へ環境固有値が書き込まれます。これを防ぐため、`manifest.txt` の `ensure` により `~/.gitconfig` が未存在の場合のみ空の実ファイルを作成します。

Git は `$XDG_CONFIG_HOME/git/config` の後に `~/.gitconfig` を読み込むため、ホスト固有の設定や認証情報は環境側の `~/.gitconfig` で安全に上書き・共存できます。

### アンインストール

このリポジトリ配下を指しているシンボリックリンクのみを解除し、最新のバックアップがあれば復元します。管理外のリンクや、`ensure` で確保した環境固有ファイル（`~/.gitconfig`）には触れず残します。

```sh
./uninstall.sh
```

削除・復元の予定を事前確認する場合は `--dry-run`（`-n`）を使用します。

```sh
./uninstall.sh --dry-run
```

## プロジェクト構成

```text
.
├── .editorconfig                      # エディタ設定
├── .github/
│   └── workflows/
│       ├── check-instructions.yml     # push・PR での共通指示書の大きさ検査
│       └── test-dotfiles.yml          # push・PR での構文検査と配置テスト
├── AGENTS.md                          # AI エージェント向け作業ガイドライン
├── README.md                          # このファイル
├── ai/
│   ├── check_instructions_size.sh     # 共通指示書の大きさの検査
│   └── common_instructions.md         # 全プロジェクト共通の AI 指示書
├── config/
│   └── git/
│       ├── config                     # Git 共通設定（$XDG_CONFIG_HOME/git/config）
│       └── ignore                     # Git グローバル無視設定（$XDG_CONFIG_HOME/git/ignore）
├── install.sh                         # インストール入口（POSIX sh）
├── manifest.txt                       # 配置マニフェスト（install / uninstall 共通の正本）
├── scripts/
│   └── dotfiles.sh                    # 配置・解除の共通実装（POSIX sh）
├── tests/
│   └── test_dotfiles.sh               # 隔離 HOME での自動テスト
└── uninstall.sh                       # アンインストール入口（POSIX sh）
```

## 開発と検証

### 構文検査とテスト

シェルスクリプトの変更後は POSIX `sh` の構文チェックと、一時ディレクトリを `$HOME` に使った隔離テストを実行します。

```sh
sh -n install.sh uninstall.sh scripts/dotfiles.sh tests/test_dotfiles.sh
sh tests/test_dotfiles.sh
```

### AI 共通指示書の検査

[ai/common_instructions.md](ai/common_instructions.md) を編集した際は、各ツールの上限内に収まっているか検査します。

```sh
./ai/check_instructions_size.sh
```
