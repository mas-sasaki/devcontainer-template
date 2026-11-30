#!/usr/bin/env bash
# devenv パッケージの起動時アップデート通知
#
# devenv 管理パッケージ(devenv.nix の packages / languages)について、
# 「今ピンしている版 < nixpkgs 上の最新リリース版」の更新がある時だけ通知する。
# nixpkgs の version 属性はリリースされた版なので、これ自体が「タグ付き更新のみ」
# を意味し、rolling ブランチのコミット churn では鳴らない。
#
# 2 モード:
#   --refresh : nix eval で版差分を確認しキャッシュに書く(重い / 1日1回 / バックグラウンド想定)
#   (既定)   : キャッシュを読んで、状態が変わった時だけ通知(軽い / eval しない / 入室時)
#
# 環境変数:
#   DEVENV_UPDATE_CHECK   off=無効 / force=日次ガード無視 / (未設定)=通常
#   THRESHOLD_DAYS_WARN   放置何日で ⚠ 推奨に上げるか (既定 7)
#   THRESHOLD_DAYS_STRONG 放置何日で ⛔ 強に上げるか   (既定 21)
#
# 状態は永続ボリューム上の ~/.claude/.cache/ に置く(--rm 再作成をまたいで保持)。
set -uo pipefail

[ "${DEVENV_UPDATE_CHECK:-}" = "off" ] && exit 0

# nixpkgs 属性名(devenv.nix の packages / languages と同期させること)
# cacert は devenv.nix から pkgs.* 直接参照されない推移依存のため、自動抽出には
# 乗らない。TLS ルート証明書バンドルであり CA 侵害対応上重要なため明示的に監視対象
# に加えている(2026-10 eMudhra/emSign ルート CA 侵害対応時に追加)。
PKGS=(gh git jq duckdb go-task opentofu terragrunt google-cloud-sdk claude-code codex nodejs_22 python3 uv cacert)

SYSTEM="x86_64-linux"
ROOT="${DEVENV_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
LOCK="$ROOT/devenv.lock"

CACHE_DIR="${HOME}/.claude/.cache"
LAST_CHECK="$CACHE_DIR/devenv-update-last-check"
UPDATES_JSON="$CACHE_DIR/devenv-updates.json"
SHOWN="$CACHE_DIR/devenv-update-shown"

WARN_DAYS="${THRESHOLD_DAYS_WARN:-7}"
STRONG_DAYS="${THRESHOLD_DAYS_STRONG:-21}"

mkdir -p "$CACHE_DIR" 2>/dev/null || exit 0

# nixpkgs の指定 flakeref から各パッケージの version を JSON で取り出す。
# 存在しない/評価できない属性は null(tryEval)。build はせず version 文字列のみ評価。
eval_versions() {
  local flakeref="$1" names_nix
  names_nix="[ $(printf '"%s" ' "${PKGS[@]}") ]"
  nix eval --json --impure --no-warn-dirty --expr "
    let
      pkgs = (builtins.getFlake \"${flakeref}\").legacyPackages.${SYSTEM};
      ver = name:
        let r = builtins.tryEval (pkgs.\${name}.version or null);
        in if r.success then r.value else null;
    in builtins.listToAttrs (map (n: { name = n; value = ver n; }) ${names_nix})
  " 2>/dev/null
}

refresh() {
  # 日次ガード(force 時は無視)
  if [ "${DEVENV_UPDATE_CHECK:-}" != "force" ] && [ -f "$LAST_CHECK" ]; then
    local now mtime age
    now=$(date +%s); mtime=$(stat -c %Y "$LAST_CHECK" 2>/dev/null || echo 0)
    age=$(( now - mtime ))
    [ "$age" -lt 86400 ] && exit 0
  fi

  local rev cur new
  rev=$(python3 -c "import json,sys; print(json.load(open('$LOCK'))['nodes']['nixpkgs-src']['locked']['rev'])" 2>/dev/null)
  [ -z "$rev" ] && exit 0

  cur=$(eval_versions "github:NixOS/nixpkgs/${rev}")
  new=$(eval_versions "github:NixOS/nixpkgs/nixpkgs-unstable")

  # どちらか取得失敗(オフライン等)なら既存キャッシュを保持。日次ガードだけは立てて
  # 毎回 eval を叩かないようにする。
  touch "$LAST_CHECK" 2>/dev/null

  if [ -z "$cur" ] || [ -z "$new" ]; then
    exit 0
  fi

  CUR_JSON="$cur" NEW_JSON="$new" UPDATES_JSON="$UPDATES_JSON" python3 <<'PY'
import json, os, time, hashlib

cur = json.loads(os.environ["CUR_JSON"])
new = json.loads(os.environ["NEW_JSON"])
path = os.environ["UPDATES_JSON"]

def vkey(v):
    # 先頭の数字ドット列を数値タプル化。パースできない分は文字列比較にフォールバック。
    import re
    m = re.match(r"^\D*(\d+(?:\.\d+)*)", v or "")
    if not m:
        return None
    return tuple(int(x) for x in m.group(1).split("."))

pending = {}
for name, frm in cur.items():
    to = new.get(name)
    if not frm or not to or frm == to:
        continue
    fk, tk = vkey(frm), vkey(to)
    newer = (fk is not None and tk is not None and tk > fk) or (fk is None or tk is None)
    if newer:
        pending[name] = {"from": frm, "to": to}

if not pending:
    try:
        os.remove(path)
    except FileNotFoundError:
        pass
    raise SystemExit(0)

set_hash = hashlib.sha256(
    json.dumps(pending, sort_keys=True).encode()
).hexdigest()[:12]

first_seen = int(time.time())
try:
    old = json.load(open(path))
    if old.get("set_hash") == set_hash:
        first_seen = old.get("first_seen", first_seen)  # 放置カウンタを継続
except (FileNotFoundError, ValueError):
    pass

json.dump(
    {"first_seen": first_seen, "set_hash": set_hash, "set": pending},
    open(path, "w"),
)
PY
  exit 0
}

display() {
  [ -f "$UPDATES_JSON" ] || exit 0
  UPDATES_JSON="$UPDATES_JSON" SHOWN="$SHOWN" WARN_DAYS="$WARN_DAYS" \
    STRONG_DAYS="$STRONG_DAYS" python3 <<'PY'
import json, os, time

path = os.environ["UPDATES_JSON"]
shown_path = os.environ["SHOWN"]
warn_days = int(os.environ["WARN_DAYS"])
strong_days = int(os.environ["STRONG_DAYS"])

try:
    data = json.load(open(path))
except (FileNotFoundError, ValueError):
    raise SystemExit(0)

pending = data.get("set") or {}
if not pending:
    raise SystemExit(0)

set_hash = data.get("set_hash", "")
days = (time.time() - data.get("first_seen", time.time())) / 86400
tier = 2 if days >= strong_days else 1 if days >= warn_days else 0

# 同じ更新集合を同じ(以上の)段階で既に通知済みなら黙る
try:
    prev_hash, prev_tier = open(shown_path).read().strip().split(":")
    if prev_hash == set_hash and int(prev_tier) >= tier:
        raise SystemExit(0)
except (FileNotFoundError, ValueError):
    pass

items = ", ".join(f"{n} {v['from']}→{v['to']}" for n, v in sorted(pending.items()))

if tier == 0:
    head = "🆕 devenv: パッケージ更新があります / updates available"
    tail = "`devenv update` で更新し、devenv.lock をコミットしてください。"
elif tier == 1:
    head = f"⚠  devenv: 更新を{int(days)}日未対応です / pending for {int(days)} days"
    tail = "そろそろ `devenv update` を実行してください。"
else:
    head = f"⛔ devenv: 更新を{int(days)}日放置しています / stale for {int(days)} days"
    tail = "依存が古いままです。`devenv update` を実行してください。"

import sys
print(f"\n{head}\n   {items}\n   {tail}\n", file=sys.stderr)

open(shown_path, "w").write(f"{set_hash}:{tier}")
PY
  exit 0
}

case "${1:-}" in
  --refresh) refresh ;;
  *)         display ;;
esac
