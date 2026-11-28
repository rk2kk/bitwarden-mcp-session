# bitwarden-mcp-session

ヘッドレス環境や複数のターミナル／エージェントセッション間で `@bitwarden/mcp-server` の Bitwarden セッション（`BW_SESSION`）を安全に共有するためのラッパースクリプト＆ドキュメント集です。

---

## 概要

`@bitwarden/mcp-server` を Linux（特に SSH 接続先、コンテナ、ヘッドレス環境、またはターミナル外から起動される MCP クライアント）で運用すると、次の 2 つの問題が発生します。

1. **MCP ツール経由でロック解除できない**: MCP クライアントから `unlock` ツールを呼んでも、Linux のヘッドレス／非 GUI 環境ではパスワードダイアログが開けず失敗したり、タイムアウト等で `Tool execution interrupted` のような中断エラーになる。
2. **別ターミナルの `BW_SESSION` が MCP サーバーに届かない**: ユーザーが手元のターミナルで `bw unlock` を実行して `export BW_SESSION=...` しても、すでに起動している MCP サーバープロセスや別のシェルセッションには環境変数が引き継がれない。

本リポジトリは、`bw` CLI の薄いラッパー（`bw-with-session`）と `tmpfs` 上のユーザー限定ランタイムファイル（`/run/user/$UID/bw-session`, パーミッション `0600`）を組み合わせることで、**MCP 設定ファイルに秘密情報を書かず、かつロック解除後の MCP サーバー再起動も不要な運用**を実現します。

---

## 根本原因の解説

`@bitwarden/mcp-server` の実装仕様により、以下の 3 点が組み合わさって問題が起きます。

1. **MCP サーバープロセスへ `BW_SESSION` が渡らない**
   MCP サーバー（OpenCode / Antigravity / Claude Desktop 等）はクライアント本体から子プロセスとして起動されます。後から別ターミナルで `export BW_SESSION=...` を設定しても、既存の親プロセスや MCP サーバーの `process.env` には反映されません。
2. **Linux 版 `unlock` フローの GUI ダイアログ依存**
   `@bitwarden/mcp-server` の Linux 向け `unlock` は、`DISPLAY` と `WAYLAND_DISPLAY` の両方が未設定だとヘッドレスエラーとなり、設定されていても `zenity` または `kdialog` の起動に依存します。非 GUI 環境・SSH セッション・コンテナ・ダイアログツール未導入環境ではロック解除が完了せず、`Tool execution interrupted` などの失敗原因になります。
3. **`buildBwChildEnv` が `XDG_RUNTIME_DIR` を子プロセスに渡さない**
   `@bitwarden/mcp-server` はセキュリティ対策（`/proc/<pid>/environ` 等への不要な環境変数露出の防止）として、`buildBwChildEnv()` で `bw` 子プロセスへ渡す環境変数を最小限のホワイトリスト（`PATH`, `HOME`, `BITWARDENCLI_APPDATA_DIR`, プロキシ設定など）に限定しています。このホワイトリストに `XDG_RUNTIME_DIR` は含まれないため、子プロセス側では `$XDG_RUNTIME_DIR` が未設定になります。そのため、`bw-with-session` では `${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bw-session` へフォールバックしてセッションファイルを読み込む設計にしています。

---

## アーキテクチャ

```mermaid
flowchart LR
    U["ユーザー (ターミナル)"] -->|"bw_unlock (source bw-unlock.sh)"| BWU["bw unlock --raw"]
    BWU -->|"umask 077 / chmod 600"| SF["/run/user/$UID/bw-session<br/>(tmpfs, 0600)"]
    MCP["@bitwarden/mcp-server"] -->|"BW_CLI_PATH 経由で起動<br/>(buildBwChildEnv で XDG_RUNTIME_DIR なし)"| WR["bw-with-session"]
    SF -->|"BW_SESSION 未設定時に読み込み"| WR
    WR -->|"exec bw ... (BW_SESSION を export)"| CLI["実際の bw CLI"]
    U2["ターミナル / スクリプト"] -->|"BW_SUDO_ITEM 指定"| BWS["bw-sudo"]
    SF -->|"BW_SESSION 未設定時に読み込み"| BWS
    BWS -->|"bw get password | sudo -S"| SUDO["sudo"]
```

---

## 同梱ファイル一覧

| パス | 役割 |
| :--- | :--- |
| `scripts/bw-with-session` | `BW_CLI_PATH` に指定する `bw` ラッパー。`BW_SESSION` 未設定時にランタイムファイルから読み込んで実際の `bw` を `exec` する。 |
| `scripts/bw-unlock.sh` | `source` 用ヘルパー。`bw unlock --raw` の結果を現在のシェルと `/run/user/$UID/bw-session`（`0600`）に保存し、`bw status` を表示する。 |
| `scripts/bw-lock.sh` | `source` 用ヘルパー。セッションファイルを削除し、`BW_SESSION` を `unset` したうえで `bw lock` を実行する。 |
| `scripts/bw-sudo` | 汎用 `sudo -S` ラッパー。`BW_SUDO_ITEM` で指定した Bitwarden アイテムのパスワードをパイプ経由で `sudo -S` へ渡す。 |
| `install.sh` | `~/.local/bin` と `~/.local/share` へ非破壊配置し、シェル設定への追記内容を表示するインストーラー。 |
| `examples/opencode.json` | OpenCode 向け `mcp.servers.bitwarden` 設定例。 |
| `examples/antigravity-mcp_config.json` | Antigravity / Claude Desktop 向け `mcpServers.bitwarden` 設定例。 |

---

## 導入手順

### 1. スクリプトの配置

#### 方法 A: `install.sh` を使う（推奨）

```sh
git clone https://github.com/rk2kk/bitwarden-mcp-session.git
cd bitwarden-mcp-session
./install.sh
```

`install.sh` は以下を行います（`~/.bashrc` や `~/.profile` は自動変更しません）：

- `$HOME/.local/bin/bw-with-session`（パーミッション `0700`）
- `$HOME/.local/bin/bw-sudo`（パーミッション `0700`）
- `$HOME/.local/share/bw-unlock.sh`（パーミッション `0644`）
- `$HOME/.local/share/bw-lock.sh`（パーミッション `0644`）

#### 方法 B: 手動で配置する

```sh
install -d -m 700 "$HOME/.local/bin"
install -d -m 755 "$HOME/.local/share"
install -m 700 scripts/bw-with-session "$HOME/.local/bin/bw-with-session"
install -m 700 scripts/bw-sudo "$HOME/.local/bin/bw-sudo"
install -m 644 scripts/bw-unlock.sh "$HOME/.local/share/bw-unlock.sh"
install -m 644 scripts/bw-lock.sh "$HOME/.local/share/bw-lock.sh"
```

### 2. `~/.bashrc` または `~/.profile` へエイリアスを追加

`bw-unlock.sh` と `bw-lock.sh` は現在のシェル環境変数 `BW_SESSION` を更新・破棄するため、必ず `source` で読み込みます。以下を `~/.bashrc`（または `~/.profile` / `~/.zshrc`）に追記してください。

```sh
alias bw_unlock='source "$HOME/.local/share/bw-unlock.sh"'
alias bw_lock='source "$HOME/.local/share/bw-lock.sh"'
```

反映します：

```sh
source ~/.bashrc
```

---

## MCP クライアント別設定例

MCP クライアント側の設定で環境変数 `BW_CLI_PATH` に `/home/<your-user>/.local/bin/bw-with-session`（`<your-user>` はご自身のユーザー名に置換）を指定してください。設定ファイル内では `$HOME` 展開されないクライアントが多いため、**絶対パス**での記述を推奨します。

### OpenCode（`"environment"` を使用）

[examples/opencode.json](examples/opencode.json):

```json
{
  "mcp": {
    "servers": {
      "bitwarden": {
        "type": "local",
        "command": [
          "npx",
          "-y",
          "@bitwarden/mcp-server"
        ],
        "environment": {
          "BW_CLI_PATH": "/home/<your-user>/.local/bin/bw-with-session"
        }
      }
    }
  }
}
```

### Antigravity / Claude Desktop（`"env"` を使用）

[examples/antigravity-mcp_config.json](examples/antigravity-mcp_config.json):

```json
{
  "mcpServers": {
    "bitwarden": {
      "command": "npx",
      "args": [
        "-y",
        "@bitwarden/mcp-server"
      ],
      "env": {
        "BW_CLI_PATH": "/home/<your-user>/.local/bin/bw-with-session"
      }
    }
  }
}
```

> **初回のみ MCP クライアント／MCP サーバーの再起動が必要です**
> `@bitwarden/mcp-server` は起動時に `BW_CLI_PATH` を読み取り、解決結果をプロセス内にキャッシュします。設定を追加・変更した初回のみ MCP サーバーを再起動してください。

---

## 日常の運用手順

### Vault のロック解除とロック

1. 任意のターミナルでロック解除します（マスターパスワードを対話入力）：

   ```sh
   bw_unlock
   ```

   現在のシェルに `BW_SESSION` が設定され、同時に `/run/user/$UID/bw-session` が `0600` で作成されます。

2. **MCP サーバーの再起動は不要**です。`@bitwarden/mcp-server` がツール実行のたびに `bw-with-session` を呼び出し、最新の `/run/user/$UID/bw-session` を読み込むため、即座に Vault 操作が利用可能になります。

3. 作業終了時はロックします：

   ```sh
   bw_lock
   ```

   セッションファイルが削除され、`BW_SESSION` が破棄され、`bw lock` が実行されます。

### 汎用 `bw-sudo` の使い方

`bw-sudo` は、`BW_SESSION`（未設定時はセッションファイルへフォールバック）を使って Bitwarden Vault からパスワードを取得し、`sudo -S` の標準入力へ直接パイプするラッパーです。

対象アイテムはハードコードせず、環境変数 **`BW_SUDO_ITEM`** にアイテム ID（UUID）またはアイテム名を指定します。

```sh
export BW_SUDO_ITEM="<your-sudo-item-id-or-name>"
bw-sudo apt update
```

1 回限りで指定する場合：

```sh
BW_SUDO_ITEM="<your-sudo-item-id-or-name>" bw-sudo systemctl status ssh
```

- `BW_SUDO_ITEM` が未設定の場合はエラーメッセージを表示して終了します。
- 取得したパスワードはディスクやログには書き込まれません。

---

## セキュリティ設計

- **設定ファイルに秘密を書かない**: `opencode.json` や `mcp_config.json` に `BW_SESSION` やパスワードを記載しないため、設定ファイルを dotfiles 等で管理しても秘密が漏洩しません。
- **メモリ上の `tmpfs` 領域 + パーミッション `0600`**: `/run/user/$UID` は多くの Linux ディストリビューションでユーザー専用の `tmpfs`（RAM 上）としてマウントされます。`bw-unlock.sh` は `umask 077` と `chmod 600` を併用し、他ユーザーがファイルを作成時も含めて読み取れないようにします。
- **OS 再起動で自動消去**: `tmpfs` 上にあるため、マシン再起動やセッション終了時に永続ストレージへ残らず消去されます。
- **実行ファイルの保護と再帰防止**: `install.sh` は `bw-with-session` と `bw-sudo` を `0700` でインストールします。また `bw-with-session` は探索中のパスが自分自身（シンボリックリンクを含む）を指している場合にスキップし、無限再帰を防止します。

---

## トラブルシューティング

### `BW_CLI_PATH` を設定したのに反映されない／従来の `bw` が呼ばれる
- `@bitwarden/mcp-server` は `resolveBwInvocation()` の解決結果をプロセス単位でキャッシュします。設定変更後、**初回のみ MCP クライアント（または MCP サーバー）を完全に再起動**してください。一度 `bw-with-session` を使う状態で起動した後は、日常の `bw_unlock` / `bw_lock` で再起動は不要になります。

### `bw-with-session: could not locate the real 'bw' binary` が出る
- `$HOME/.local/bin/bw` や `PATH` 上に実体の `bw` が見つからない状態です。実行可能な `bw` の絶対パスを `BW_BIN` 環境変数に指定してください（MCP 設定の `env` / `environment` にも追加できます）。

```json
"BW_CLI_PATH": "/home/<your-user>/.local/bin/bw-with-session",
"BW_BIN": "/home/<your-user>/.local/bin/bw"
```

### `/run/user/$UID` が存在しない／書き込めない
- 非 systemd 環境や一部コンテナでは `/run/user/$UID` が自動作成されないことがあります。その場合は `XDG_RUNTIME_DIR` にパーミッション `700` の専用ディレクトリ（例: `tmpfs` マウント先など）を設定するか、手動でユーザー所有・`0700` のランタイムディレクトリを用意してください。
- 注意：`@bitwarden/mcp-server` の `buildBwChildEnv` は `XDG_RUNTIME_DIR` を子プロセスに渡さないため、カスタムパスを使う場合は `bw-with-session` 側が参照するフォールバックパス `/run/user/$(id -u)/bw-session` と一致している必要があります。

### `BW_SUDO_ITEM is not set` が出る
- `bw-sudo` は汎用化のためアイテム ID／名前を内蔵していません。`export BW_SUDO_ITEM="<your-sudo-item-id-or-name>"` を設定してから実行してください。

---

## ライセンス

[MIT License](LICENSE) (c) 2026 rk2kk
