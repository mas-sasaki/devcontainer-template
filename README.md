# backlog-mcp

Backlog 向け MCP サーバーの雛形。

## 開発環境の起動

このディレクトリ (`mcps/backlog/`) を VS Code で開き、
コマンドパレットから **Reopen in Container** を実行してください。
DevContainer が Nix + devenv + direnv を含む環境で立ち上がり、
Python (uv) / gcloud / terragrunt などが使える状態になります。

ローカルに devenv + direnv が入っている場合は、代わりに
`direnv allow` を実行するだけで同じ devenv シェルに入れます。
