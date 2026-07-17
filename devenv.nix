{ pkgs, ... }:

{
  # MCP サーバー開発用の devenv (Python)。
  # data-king をベースに Node.js と matplotlib 関連の env を落とした構成。
  packages = [
    pkgs.gh                 # GitHub CLI
    pkgs.git                # devenv 側で明示的にピン留め (base image のとバージョンを揃える)
    pkgs.jq                 # JSON クエリ
    pkgs.duckdb             # 軽量分析 DB
    pkgs.go-task            # `task` バイナリ (Taskfile)
    pkgs.opentofu           # `tofu` (terraform の置換)
    pkgs.terragrunt
    pkgs.google-cloud-sdk   # gcloud
    # claude-code は nixpkgs の versionCheckPhase が `claude --version` の
    # 出力照合に失敗するため installCheck をスキップする (2025-11 頃から発生)。
    (pkgs.claude-code.overrideAttrs (_: { doInstallCheck = false; }))
  ];

  # terragrunt は既定で `terraform` バイナリを exec するため、OpenTofu の `tofu` を
  # `terraform` として見せるシムを用意する (env var 方式より堅牢で、直接
  # `terraform` を叩く CLI/スクリプトも透過的に tofu に流せる)。
  scripts.terraform.exec = ''
    exec tofu "$@"
  '';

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

  # 起動時アップデート通知(詳細は data-king/docs/guidelines/dev-environment.md)。
  # 重い nix eval は 1日1回・バックグラウンドで実行し入室をブロックしない。
  # 表示はキャッシュ済み結果のみを読むので軽量。DEVENV_UPDATE_CHECK=off で無効化。
  enterShell = ''
    ( setsid bash "$DEVENV_ROOT/.devcontainer/devenv-update-check.sh" --refresh >/dev/null 2>&1 & ) 2>/dev/null || true
    bash "$DEVENV_ROOT/.devcontainer/devenv-update-check.sh" || true
  '';
}
