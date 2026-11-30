{ pkgs, ... }:

{
  # 開発シェルで利用可能にするツール群。
  # 共通コア(gh/git/jq/task/コーディングエージェント)は残し、言語・クラウド・IaC は
  # プロジェクトに合わせて足し引きする(使わないものは消してよい)。
  # 変更したら .devcontainer/devenv-update-check.sh の PKGS も同じ内容に揃えること。
  packages = [
    # --- 共通コア -------------------------------------------------------------
    pkgs.gh                 # GitHub CLI
    pkgs.git                # devenv 側で明示的にピン留め (base image のとバージョンを揃える)
    pkgs.jq                 # JSON クエリ
    pkgs.go-task            # `task` バイナリ (Taskfile)
    # claude-code は nixpkgs の versionCheckPhase が `claude --version` の
    # 出力照合に失敗するため installCheck をスキップする (2025-11 頃から発生)。
    (pkgs.claude-code.overrideAttrs (_: { doInstallCheck = false; }))
    # OpenAI Codex CLI (codex-rs / Rust バイナリ)。claude-code と併用する。
    # nixpkgs 由来なので curl|sh でのインストールは不要 (サプライチェーン検証は
    # nixpkgs 側)。もし pkgs.codex が未解決なら nixpkgs が古い → `devenv update`。
    # versionCheck で build が失敗する場合は claude-code 同様に
    # `(pkgs.codex.overrideAttrs (_: { doInstallCheck = false; }))` へ差し替える。
    pkgs.codex

    # --- プロジェクトに応じて選ぶ ------------------------------------------------
    pkgs.duckdb             # 軽量分析 DB
    pkgs.google-cloud-sdk   # gcloud (Google Cloud を使う場合)
    pkgs.opentofu           # `tofu` (terraform の置換。IaC を使う場合)
    pkgs.terragrunt         # (terragrunt を使う場合。下の scripts.terraform / env とセット)
  ];

  # terragrunt は既定で `terraform` バイナリを exec する。OpenTofu の `tofu` を
  # `terraform` として見せるシムを用意する (env var 方式より堅牢で、直接
  # `terraform` を叩く CLI/スクリプトも透過的に tofu に流せる)。
  # IaC を使わないプロジェクトでは opentofu / terragrunt と一緒に消してよい。
  scripts.terraform.exec = ''
    exec tofu "$@"
  '';

  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_22; # LTS を明示ピン
  };

  languages.python = {
    enable = true;
    uv.enable = true;
  };

  env = {
    TZ = "Asia/Tokyo";
    # scripts.terraform シムがあれば不要だが、terragrunt が内部で明示的に
    # TG_TF_PATH を見るケースに備えて belt-and-suspenders で残す。
    TG_TF_PATH = "tofu";
    TERRAGRUNT_TFPATH = "tofu";
  };

  # 起動時アップデート通知(詳細は docs/dev-environment.md)。
  # 重い nix eval は 1日1回・バックグラウンドで実行し入室をブロックしない。
  # 表示はキャッシュ済み結果のみを読むので軽量。DEVENV_UPDATE_CHECK=off で無効化。
  enterShell = ''
    ( setsid bash "$DEVENV_ROOT/.devcontainer/devenv-update-check.sh" --refresh >/dev/null 2>&1 & ) 2>/dev/null || true
    bash "$DEVENV_ROOT/.devcontainer/devenv-update-check.sh" || true
  '';
}
