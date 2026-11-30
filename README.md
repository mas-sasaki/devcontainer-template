# devcontainer-template

VS Code の Dev Container で、Nix(devenv)+ direnv のツールチェーンと Claude Code / Codex CLI をそのまま使える開発環境のテンプレート。各プロジェクトのリポジトリへファイルをコピーし、プロジェクトに合わせて調整して使う。

```
Dev Container (Docker)   … OS・ユーザー・ボリュームの土台(使い捨て)
  └─ Nix + devenv        … 言語ランタイム / CLI ツールを devenv.lock で固定
       └─ direnv         … ディレクトリに入ると devenv 環境を自動で読み込む
```

構成の詳しい理由と設計判断は [docs/dev-environment.md](docs/dev-environment.md) を参照。

## 入っているもの

| ファイル | 役割 | プロジェクトごとの調整 |
| --- | --- | --- |
| `.devcontainer/Dockerfile` | Nix・devenv・direnv・starship の土台。ビルド時に devenv をウォームアップ | 基本そのまま |
| `.devcontainer/devcontainer.json` | コンテナ使い捨て(`--rm`)。gcloud / Claude / Codex の認証だけボリュームに残す | VS Code 拡張、ポート |
| `.devcontainer/devenv-update-check.sh` | ツールの新しいリリースをシェル入室時に知らせる | `devenv.nix` に足したツールを `PKGS` にも足す |
| `.devcontainer/devcontainers-fixed.zsh-theme` | ターミナルの折り返しずれの修正 | そのまま |
| `devenv.nix` | ツールと言語の定義(ここを編集して環境を育てる) | 標準構成は消さず、プロジェクト固有のツールを末尾に追記 |
| `devenv.yaml` / `devenv.lock` | nixpkgs の入力と、バージョンの固定 | lock は `devenv update` で更新 |
| `.envrc` | `use devenv`(direnv の自動読み込み) | そのまま |
| `.claude/settings.json` | Claude Code に秘密情報の読み取りや危険なコマンドを禁止する | 必要に応じて禁止項目を追加 |
| `.gitattributes` | 改行を LF に統一(`.envrc` やシェルスクリプトの破損を防ぐ) | 既存があればマージ |
| `.gitignore` | devenv の生成物、`.claude/*`(settings.json 以外)など | 既存があればマージ |
| `Taskfile.yml` | `task` の雛形 | プロジェクトのタスクを追加 |
| `docs/dev-environment.md` | 構成の説明と設計判断 | そのまま |

`devenv.nix` の標準構成(全プロジェクト共通。インフラは Google Cloud + OpenTofu/terragrunt で揃えるので消さない):

- ツール: gh、git、jq、duckdb、go-task、OpenTofu(`terraform` コマンドでも呼べる)、terragrunt、gcloud
- コーディングエージェント: Claude Code、Codex CLI
- 言語: Python(uv)、Node.js 22

## プロジェクトへの導入

### 方法 1: Claude Code に任せる

プロジェクトのリポジトリで Claude Code を起動し、次のプロンプトを貼る。Claude がテンプレートを取り込み、プロジェクトに合わせて調整して、変更内容を報告する(コミットはしない)。

```text
このリポジトリに、https://github.com/mas-sasaki/devcontainer-template の開発環境(Dev Container + Nix/devenv + direnv)を導入し、このプロジェクトに合わせて調整してください。

## 進め方
1. テンプレートを一時ディレクトリに clone し、README.md と docs/dev-environment.md を読んで構成を理解してください。
2. このリポジトリを調べ、使っている言語・パッケージ管理・クラウド・IaC・タスクランナーを一覧にしてください(pyproject.toml、package.json、go.mod、*.tf、Taskfile.yml、Makefile、CI の設定など)。調べた結果を報告し、次に進んでよいか私に確認してください。
3. 次のファイルをテンプレートからコピーしてください。すでにあるファイルは上書きせず、差分を見せて、どうマージするか提案してください。
   - .devcontainer/(Dockerfile、devcontainer.json、devenv-update-check.sh、devcontainers-fixed.zsh-theme)
   - devenv.nix、devenv.yaml、devenv.lock、.envrc
   - .claude/settings.json、docs/dev-environment.md
   - .gitattributes、.gitignore(既存がある場合は必要な行だけ追記)
4. このプロジェクトに合わせて調整してください。
   - devenv.nix: テンプレートの標準構成(gh、git、jq、duckdb、go-task、OpenTofu、terragrunt、gcloud、Claude Code、Codex、Python、Node.js)は全プロジェクト共通なので消さないでください。このプロジェクトに必要で足りないツール・言語だけを末尾に追記してください。
   - .devcontainer/devenv-update-check.sh: devenv.nix に追記したツールを PKGS にも足してください。
   - .devcontainer/devcontainer.json: ボリュームは消さないでください。プロジェクトで使う VS Code 拡張と、必要ならポートを足してください。
   - .gitignore: このプロジェクトの言語・ツールの生成物を足す。
5. 変更したファイルと、それぞれ何を変えたかを一覧で報告してください。

## 守ること
- コミット・push はしないでください。
- .env など秘密情報のファイルは読まないでください。
- Dockerfile の Nix の設定(sandbox = false、filter-syscalls = false、trusted-users など)は Apple Silicon で動かすために必要なので変えないでください。
```

導入後は VS Code で **Dev Containers: Reopen in Container** を実行し、コンテナの中で動作を確認する(下の「初回起動」)。

### 方法 2: 手でコピーする

```bash
git clone --depth 1 https://github.com/mas-sasaki/devcontainer-template.git /tmp/devcontainer-template
T=/tmp/devcontainer-template

cd <プロジェクトのリポジトリ>
mkdir -p .claude docs
cp -R "$T/.devcontainer" .
cp "$T/.envrc" "$T/devenv.nix" "$T/devenv.yaml" "$T/devenv.lock" .
cp "$T/.claude/settings.json" .claude/
cp "$T/docs/dev-environment.md" docs/
# .gitattributes / .gitignore / Taskfile.yml は、既存があれば上書きせずに中身をマージする
```

そのあと「入っているもの」の表の「プロジェクトごとの調整」に沿って、`devenv.nix` と `devenv-update-check.sh` の `PKGS` を揃える。

### 配置してすぐ起動できる条件

ファイルを置いただけで、追加の設定なしに **Reopen in Container** で起動できる。コンテナ名・ボリューム名はフォルダ名から自動で決まるので、書き換える値はない。ただし次を満たしていること。

- **リポジトリのルートに置く**: Dockerfile はビルドの起点(`.devcontainer` の1つ上)から `devenv.nix` / `devenv.yaml` をコピーする。サブディレクトリに置く場合は、そのディレクトリを VS Code で開く。
- **`devenv.lock` も一緒に置く**: 無いと初回に最新の nixpkgs で lock が作られ、ほかのプロジェクトとバージョンがずれる。
- **Docker で amd64 のコンテナを動かせる**: コンテナは `linux/amd64` で動く。Apple Silicon の Mac では、OrbStack か Docker Desktop の Rosetta による x86/amd64 エミュレーションを有効にしておく。
- **初回は時間がかかる**: イメージのビルドと Nix のダウンロードがある。2回目以降はイメージとボリュームが残るので速い。

`.gitignore` などのマージや、プロジェクト固有のツールの追加(下の「導入後にプロジェクトごとにやること」)は、起動したあとに進めてよい。

## 導入後にプロジェクトごとにやること

コピーした時点で、標準構成(gcloud・OpenTofu・terragrunt・Python・Node.js など)が入った Dev Container として起動できる。標準構成は全プロジェクト共通なので消さない。そのうえで次を確認して、プロジェクトに合わせる。

### 必ずやること

- [ ] **`.gitignore` / `.gitattributes` をマージする**: 既存のファイルがあれば上書きせず、テンプレートの devenv・`.claude` まわりの行と `* text=auto eol=lf` を足す。
- [ ] **既存の `.envrc` があればマージする**: テンプレートの `.envrc` は `use devenv` で devenv を読み込む。プロジェクトに独自の `.envrc` がある場合は、その内容を残したまま 2 行を先頭に足す。
- [ ] **言語のバージョンを合わせる**: CI や本番と同じバージョンにする(例: `languages.python.version = "3.13";`、Node.js は `pkgs.nodejs_22` などを選ぶ)。Python は uv を使うので `.python-version` も揃える。
- [ ] **プロジェクト固有のツールを足す**: 標準構成に無いものだけ `devenv.nix` の `packages` 末尾(または `languages.*`)に追記し、同じ名前を `devenv-update-check.sh` の `PKGS` にも足す(nixpkgs の属性名で書く)。足さないと、そのツールの新しいリリースが出ても知らせが出ない。
- [ ] **コンテナで開いて動作を確認する**: Reopen in Container → `direnv status` で devenv が読み込まれていること、プロジェクトのテスト・ビルドが通ることを確認する。
- [ ] **`devenv.lock` をコミットする**: `devenv.nix` を変えると lock も変わることがある。lock は必ず git で管理する(全員が同じバージョンになる)。

### プロジェクトに応じてやること

- [ ] **`CLAUDE.md` を作る**: Claude Code で `/init` を実行し、プロジェクトの構成・テストの実行方法・守ってほしいルール(触ってはいけないディレクトリ、レビューの手順など)を書く。
- [ ] **`.claude/settings.json` に禁止項目を足す**: プロジェクト固有の秘密情報の置き場所(例: `Read(./secrets/**)`)、本番に影響するコマンド(デプロイ・DB 操作など)を `deny` に追加する。
- [ ] **VS Code 拡張を足す**: `devcontainer.json` の `customizations.vscode.extensions` に、言語の拡張(Python、ESLint、Terraform など)を追加する。
- [ ] **ポートを開ける**: Web アプリやローカルサーバーを動かすなら、`devcontainer.json` に `"forwardPorts": [8000]` などを追加する。
- [ ] **Google Cloud の既定のプロジェクトを決める**: コンテナの中で `gcloud config set project <開発用プロジェクト>` を実行する。gcloud の認証はリポジトリ(フォルダ名)ごとのボリュームに保存されるので、プロジェクトごとにログインが必要。
- [ ] **環境変数の雛形を用意する**: 秘密情報を `.env` で扱うなら、値を入れない `.env.example` をコミットし、`.env` 自体は `.gitignore` に入っていることを確認する(`.claude/settings.json` で Claude からも読めないようにしてある)。
- [ ] **`Taskfile.yml` にタスクを足す**: `test` / `lint` / `run` など、よく使うコマンドを `task` で呼べるようにする。
- [ ] **古いツール管理を片付ける**: `.tool-versions`(asdf)、`.nvmrc`、pyenv の設定など、別の方法でバージョンを管理していたファイルがあれば、`devenv.nix` に寄せて削除するか、バージョンを揃える。
- [ ] **CI のバージョンを揃える**: CI は Dev Container を使わないことが多い。CI で使う言語・ツールのバージョンを `devenv.nix` と揃える。
- [ ] **プロジェクトの README に起動手順を書く**: 「VS Code で開いて Reopen in Container」「初回ログイン」の手順を、チームの人向けに1段落で書いておく。

## 初回起動

1. VS Code でリポジトリを開き、**Dev Containers: Reopen in Container** を実行する。初回はイメージのビルドと Nix のダウンロードで時間がかかる。
2. コンテナの中のターミナルで `claude` を起動してログインする(ログイン情報はボリュームに残るので、コンテナを作り直しても消えない)。
3. 必要に応じて、**VS Code のターミナルで**次を実行する。
   ```bash
   gh auth login && gh auth setup-git     # GitHub(コンテナからの git push にも必要)
   gcloud auth login                      # Google Cloud(gcloud コマンド用)
   gcloud auth application-default login  # Google Cloud(terraform / SDK 用)
   ```

> Claude Code の画面で `! gcloud auth login` のように実行すると、確認コードの入力を受け付けられずに止まる(`EOFError`)。ブラウザでのログインが要るコマンドは VS Code のターミナルで実行する。

## 運用のポイント

- **ツールを増やす**: `devenv.nix` の `packages` に追記し、`devenv-update-check.sh` の `PKGS` にも同じ名前を足す。`direnv reload` で反映される。
- **バージョンを上げる**: `devenv update` で `devenv.lock` を更新してコミットする。新しいリリースが出るとシェル入室時に知らせが出る(`DEVENV_UPDATE_CHECK=off` で止められる)。
- **コンテナは使い捨て**: 残るのはリポジトリの中身と、gcloud・Claude・Codex の認証(ボリューム)だけ。ホームディレクトリに入れたものは作り直すと消える。
- **テンプレートの更新を取り込む**: 各プロジェクトはコピーを持つので、テンプレート側が更新されたら差分を見て必要な部分だけ取り込む(Claude に「devcontainer-template の最新版との差分を見て、取り込むべき変更を提案して」と頼むとよい)。
