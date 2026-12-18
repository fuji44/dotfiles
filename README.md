# dotfiles

POSIX `sh` のみで動作する個人用 dotfiles です。ツールの導入は扱わず、設定ファイルの配置だけを管理します。

配置対象は [manifest.txt](manifest.txt) で定義しています。

## 使い方

```sh
./install.sh
./uninstall.sh
```

- 変更せずに予定だけ確認する場合は `-n`（`--dry-run`）を付けます。
- 既存のファイルやリンクは `.bak_*` へ退避し、アンインストール時に復元します。
