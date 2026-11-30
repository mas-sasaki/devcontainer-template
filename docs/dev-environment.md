# 開発環境構築ガイドライン

このテンプレートの開発環境の構成方針をまとめる。各プロジェクトへファイルをコピーし、プロジェクトに合わせて調整して使う(手順は README.md)。

## 全体像

「**Dev Container(土台) + Nix/devenv(ツールチェーン) + direnv(自動ロード)**」の 3 層構成。

```
Dev Container (Docker)        … OS・ユーザー・ネットワークの土台
  └─ Nix + devenv             … 言語ランタイム / CLI ツールを宣言的に固定
       └─ direnv              … ディレクトリ移動時に devenv 環境を自動ロード
```

役割分担:

| 層 | 責務 | 管理ファイル |
| --- | --- | --- |
| Dev Container | OS, ユーザー, ボリューム, Nix 本体のインストール | `.devcontainer/Dockerfile`, `.devcontainer/devcontainer.json` |
| devenv | 言語(Node/Python)・ツール(gcloud, tofu, gh…)のバージョン固定 | `devenv.nix`, `devenv.yaml`, `devenv.lock` |
| direnv | シェル入室時の環境自動有効化 | `.envrc` |

**なぜ Dev Container の中で Nix を使うのか**: Dockerfile だけでツールを固定すると、バージョン変更のたびにイメージ再ビルドが必要で、ロックも効かない。ツール管理を devenv に寄せることで、`devenv.lock` による厳密な再現性と、`devenv.nix` を編集するだけの差分更新を両立させている。Dockerfile は「Nix が動く最小の土台」に徹する。

## 各ファイルの役割とポイント

### `.devcontainer/Dockerfile`

- ベース: `mcr.microsoft.com/devcontainers/base:ubuntu-24.04`(バージョン固定。unversioned タグは prod で使わない)
- Nix は **Determinate Systems installer** で `--init none`(デーモン自動起動なし)でインストール。
- **Apple Silicon 対応の要点**: `--platform=amd64` エミュレーション下では seccomp BPF がロードできないため、Nix 設定で以下を必須にしている:
  - `filter-syscalls = false`
  - `sandbox = false`
- `trusted-users = root vscode` を登録(vscode を trusted user にすることで、実行時の substituter 追加が許可される)。
- **並列ダウンロード数を増やす**(初回起動と `--rm` 再作成を高速化):
  - `http-connections = 128`
  - `max-substitution-jobs = 32`
- **バイナリキャッシュ(`devenv.cachix.org`)はグローバル設定に書かない**。devenv が実行時に自前でキャッシュ(substituter + trusted key)を追加するため、Dockerfile 側でも登録すると **二重登録**になり、シェル入室(direnv → devenv)のたびに次の警告が出る:
  ```
  warning: Substituter 'https://devenv.cachix.org' is already present in the substituters list
  ```
  vscode が trusted user なら devenv の実行時追加が有効になるので、**キャッシュは devenv に一元管理させる**(single source of truth)。
- **ビルド時に `devenv build` で /nix ストアをウォームアップ**。パッケージをイメージに焼き込むことで、`--rm` によるコンテナ使い捨て運用でも起動が速い。
- direnv フックは **bash と zsh の両方**に入れる(vscode のログインシェルは bash、対話は zsh のため)。starship の init も同様に両方へ入れる。
- **starship を Nix profile に導入し、direnv フックの後に `starship init` を呼ぶ**。順序は「theme → direnv hook → starship init」で、starship の PROMPT が最終的に有効になる。starship 起動失敗時は `devcontainers-fixed.zsh-theme` の PROMPT がフォールバック。
- **direnv の環境差分ログを抑止する**。direnv はディレクトリ入室のたびに `direnv: export +VAR ...` という差分を出力してノイズになる。`~/.config/direnv/direnv.toml` に以下を置いて黙らせる:
  ```toml
  [global]
  hide_env_diff = true
  ```
  なお `DIRENV_LOG_FORMAT=""`(空文字)は効かない — direnv (2.37) は空値を「デフォルト書式を使う」と解釈するため抑止されない。`hide_env_diff` を使うのが正解。
- `TZ=Asia/Tokyo` / `LANG=en_US.UTF-8` / `CLAUDE_CONFIG_DIR` を設定。

### `.devcontainer/devcontainer.json`

- `--rm` で**コンテナは使い捨て**。永続化が必要なものは名前付きボリュームに退避する:
  - `~/.config/gcloud`(gcloud 認証)
  - `~/.claude`(Claude Code の設定・認証)
  - `~/.codex`(Codex CLI の設定・認証)
- `postStartCommand`: `--init none` のため nix-daemon を毎回起動する。
- `postCreateCommand`: ボリュームの所有者を vscode に修正し、`direnv allow` を実行。
- `updateRemoteUserUID: true` でホストとの UID を合わせ、マウントの権限問題を回避。

### `devenv.nix` — ツールチェーン定義(ここを編集して環境を育てる)

```nix
{ pkgs, ... }:
{
  packages = [
    # 全プロジェクト共通の標準構成(消さない)
    pkgs.gh pkgs.git pkgs.jq pkgs.duckdb pkgs.go-task
    pkgs.opentofu pkgs.terragrunt pkgs.google-cloud-sdk
    (pkgs.claude-code.overrideAttrs (_: { doInstallCheck = false; }))
    pkgs.codex
    # プロジェクト固有のツールはここに追記する
  ];
  scripts.terraform.exec = ''exec tofu "$@"'';
  languages.javascript = { enable = true; package = pkgs.nodejs_22; };
  languages.python = { enable = true; uv.enable = true; };
  env = { TZ = "Asia/Tokyo"; TG_TF_PATH = "tofu"; TERRAGRUNT_TFPATH = "tofu"; };
}
```

- **ツールを増やすときは `packages` に追記** → `direnv reload`(または再入室)で反映。
- 言語ランタイムは `languages.*` で有効化しバージョンをピン留めする。
- Python パッケージ管理は **uv** を採用。
- terragrunt が OpenTofu(`tofu`)を使うよう、`scripts.terraform` で `terraform` を `tofu` にすげ替える。env var (`TG_TF_PATH` / `TERRAGRUNT_TFPATH`) も belt-and-suspenders で残す。
- lazygit / delta などの個人 devex ツールは共通コアには含めない。VS Code 拡張または各自の dotfiles 側で入れる。
- **`enterShell`** で起動時アップデート通知を仕込んでいる(下記)。

### 起動時アップデート通知(`enterShell` + `.devcontainer/devenv-update-check.sh`)

devenv 管理パッケージに**新しいリリース版**が出たら、シェル入室時に `devenv update` を促す仕組み。**CI 不要**で、`devenv.nix` に載っているので他プロジェクトにもコピーで伝播する。

**「タグが切られた更新のみ」を検知する仕組み**:
- 判定は「lock の日数」ではなく **nixpkgs のパッケージ `version` 属性**で行う。nixpkgs の version は*リリースされた版*なので、これ自体が「タグ付き更新のみ」を意味し、`rolling` ブランチのコミット churn では鳴らない。
- **現在版** = `devenv.lock` の `nodes."nixpkgs-src".locked.rev`(固定 rev)での version / **最新版** = `github:NixOS/nixpkgs/nixpkgs-unstable`(HEAD)での version。両者が違うパッケージ = `devenv update` で実際に入る更新。
- 全パッケージを `nix eval` で均一に扱う(upstream リポジトリ別のタグ取得は gcloud 等で破綻するため不採用)。監視対象は `.devcontainer/devenv-update-check.sh` の `PKGS` 配列に列挙し、**`devenv.nix` の `packages` / `languages` と同期**させる。
- rolling は unstable を追随するため多少のタイミング差はあり得る(upstream の版がまだ rolling に取り込まれていない数日程度)。判定は version 比較なので実害は「少し早めに気づく」程度。

**うるさくしない / 放置したら強める**:
- 通知は**状態が変わった時だけ**出す。新しい更新が現れた時に一度、以降は同じ更新を放置した日数が段階を上げた時にだけ再通知(それ以外は無音)。`devenv update` で解消すれば状態リセット。
- 放置日数(その更新集合を最初に検知した日からの経過)で段階を上げる: `0日〜` 🆕 info → `7日〜` ⚠ 推奨 → `21日〜` ⛔ 強。閾値は `THRESHOLD_DAYS_WARN` / `THRESHOLD_DAYS_STRONG` で調整可。

**入室をブロックしない**:
- 重い `nix eval` は **1日1回・バックグラウンド**(`setsid ... &`)で実行しキャッシュに書く。入室時の表示はキャッシュを読むだけで `eval` しない。初回は結果が出るのは次回入室以降。

**状態ファイル**(永続ボリューム `~/.claude/.cache/` 上。`--rm` 再作成をまたいで保持され重複通知を防ぐ):
- `devenv-update-last-check`(mtime = 最後に確認した時刻。1日1回ガード)
- `devenv-updates.json`(`{first_seen, set_hash, set}`)
- `devenv-update-shown`(最後に通知した `set_hash:tier`)

**制御用の環境変数**:
- `DEVENV_UPDATE_CHECK=off` … 完全無効化 / `=force` … 日次ガードを無視して再チェック(テスト用)
- `THRESHOLD_DAYS_WARN`(既定 7)/ `THRESHOLD_DAYS_STRONG`(既定 21)

**前提・トレードオフ**: 再チェック(`--refresh`)は `nix eval` で最新 nixpkgs を取得するため**ネットワークが要る**(1日1回・バックグラウンドなので入室は止まらない)。オフライン時は既存キャッシュを保持して静かに失敗する。

**(任意)CI アドオン**: GitHub Actions がある環境では、週次 `schedule` で `devenv update` を実行し変更された `devenv.lock` を PR 化(`peter-evans/create-pull-request` 等)する方式でも代替できる。テンプレートには含めていない(必要なプロジェクトで追加する)。

### `devenv.yaml`

- nixpkgs は `cachix/devenv-nixpkgs/rolling` を入力に使用。
- `allowUnfree: true` … `claude-code` / `google-cloud-sdk` は unfree ライセンスのため必須。

### `devenv.lock`

- 依存の厳密なバージョンを固定。**必ず git 管理する**(再現性の要)。

### `.envrc`

- `use devenv` により、ディレクトリ入室時に devenv 環境を direnv が自動ロード。
- direnv は Dockerfile 内でグローバル無効化はせず、`postCreateCommand` の `direnv allow` で許可する。

### `.gitattributes`

- `* text=auto eol=lf` で**全テキストを LF に統一**。Windows チェックアウト時の CRLF 変換が `.envrc` / `.nix` / シェルスクリプトを壊すのを防ぐ(混在チーム向け必須設定)。

### `.gitignore`

- devenv 生成物(`.devenv/`, `.direnv/`, `devenv.local.nix` 等)は無視。
- **`devenv.nix` / `devenv.yaml` / `devenv.lock` は追跡する**。
- Python / Terraform / Terragrunt / OS 固有ファイルを網羅的に除外。

### `.claude/settings.json`

- Claude Code の権限ガード。秘匿情報(`.env*`, `~/.ssh`, `~/.config/gcloud` 等)の読み取りと、`sudo` / `curl` / `git push --force` 等の危険コマンドを deny。
- `.gitignore` で `.claude/*` は無視しつつ `settings.json` のみ追跡している。

### `.devcontainer/devcontainers-fixed.zsh-theme`

- `docker exec` 時のターミナル行折り返しを修正するためのカスタム zsh テーマ。

## プロジェクトへの導入

手順は README.md の「プロジェクトへの導入」を参照。

## 設計上の判断メモ(踏襲すべき勘所)

- **コンテナは使い捨て・状態はボリュームへ**: `--rm` 前提。認証情報など消えては困るものだけ名前付きボリュームに逃がす。
- **ツール管理は Nix/devenv に一元化**: Dockerfile では極力ツールを入れない。バージョン更新は `devenv.nix` の差分で完結させる。
- **Apple Silicon(amd64 エミュレーション)を明示サポート**: `sandbox=false` / `filter-syscalls=false` は省略不可。
- **bash と zsh の両方に direnv フック**を入れる。
- **バイナリキャッシュは devenv に一元管理させる**: グローバル nix 設定に `devenv.cachix.org` を重複登録しない(「already present」警告の原因)。
- **direnv の環境差分ログは `hide_env_diff = true` で抑止**する(`DIRENV_LOG_FORMAT=""` は効かない)。
- **terraform シムは `scripts.terraform` で行う**: env var のみだと直接 `terraform` を叩くコードが壊れる。
- **アップデート通知は nixpkgs の `version` 比較で「タグ付き更新のみ」に**: rolling の rev 差分や lock の日数ではなく、パッケージのリリース版差分で判定。監視対象は `devenv.nix` と `.devcontainer/devenv-update-check.sh` の `PKGS` を同期させる。
- **起動時の重い処理はバックグラウンド + 日次ガード + キャッシュ表示**で入室をブロックしない。通知は「状態が変わった時だけ + 放置でエスカレーション」でノイズを避ける。
- **LF 統一**をリポジトリ作成時から徹底する。
