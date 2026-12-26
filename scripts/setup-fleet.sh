#!/usr/bin/env sh
# fleet-orchestrator: detect all AI harnesses on the system, check/install the
# `remote-agents` MCP server into each one found + deploy the skill.
#
# Usage:
#   setup-fleet.sh check     — audit only (default)
#   setup-fleet.sh install   — audit and INSTALL into everything found
#
# Connection parameters (relay/room/token), in priority order:
#   1. an existing `remote-agents` entry in the opencode config
#   2. FLEET_RELAY / FLEET_ROOM / FLEET_TOKEN environment variables
#
# Client ids mirror `remote-agent install-mcp --client <id>` (install_mcp.rs):
#   claude-desktop, claude-code, cursor, cline, roo, kilo, windsurf, zed,
#   opencode, continue, goose  + manual integration for codex and gemini.

set -u
MODE="${1:-check}"
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_SRC="$(dirname "$SELF_DIR")"          # skill root (SKILL.md, templates/)
SKILL_NAME="fleet-orchestrator"
TOOL="remote-agent"
OS="$(uname -s 2>/dev/null || echo unknown)"   # Linux / Darwin / ...

ok(){ printf '  [ok]   %s\n' "$1"; }
warn(){ printf '  [warn] %s\n' "$1"; }
fail(){ printf '  [FAIL] %s\n' "$1"; }
skip(){ printf '  [-]    %s\n' "$1"; }

echo "== fleet-orchestrator setup ($MODE, $OS) =="

# ---------------------------------------------------------------- 1. CLI
if command -v "$TOOL" >/dev/null 2>&1; then
  VER=$("$TOOL" --version 2>/dev/null || echo 'unknown')
  ok "CLI '$TOOL': $VER"
else
  fail "CLI '$TOOL' not found in PATH. Install with: npm i -g remote-agents"
  echo "         (https://www.npmjs.com/package/remote-agents)"
  exit 1
fi
command -v npm >/dev/null 2>&1 || warn "npm not found — CLI updates will be unavailable"
command -v python3 >/dev/null 2>&1 || warn "python3 not found — config parsing/merging will be limited"
command -v tmux >/dev/null 2>&1 || warn "tmux not found — pane_* (live sessions) won't work; brew install tmux (macOS) / apt install tmux"

# ------------------------------------- 2. config paths (Linux vs macOS)
XDG="${XDG_CONFIG_HOME:-$HOME/.config}"
LAPP="$HOME/Library/Application Support"     # macOS equivalent
if [ "$OS" = "Darwin" ]; then
  OC_CFG="$XDG/opencode/opencode.json"       # opencode keeps its config in ~/.config on macOS too
  ZED_DIR="$XDG/zed"
  VS_BASE="$LAPP/Code/User/globalStorage"
  CLAUDE_DESK_DIR="$LAPP/Claude"
else
  OC_CFG="$XDG/opencode/opencode.json"
  ZED_DIR="$XDG/zed"
  VS_BASE="$XDG/Code/User/globalStorage"
  CLAUDE_DESK_DIR="$XDG/Claude"
fi

# ------------------------------------- 3. connection parameters
RELAY="${FLEET_RELAY:-}"; ROOM="${FLEET_ROOM:-}"; TOKEN="${FLEET_TOKEN:-}"
if [ -f "$OC_CFG" ] && command -v python3 >/dev/null 2>&1; then
  PARSED=$(python3 - "$OC_CFG" <<'PY' 2>/dev/null
import json,sys
try:
    d=json.load(open(sys.argv[1]))
    e=d.get("mcp",{}).get("remote-agents") or {}
    argv=e.get("command",[])
    if not argv: sys.exit(0)
    def f(flag):
        try: return argv[argv.index(flag)+1]
        except (ValueError,IndexError): return ""
    print(argv[0]); print(f("--relay")); print(f("--room")); print(f("--token"))
except Exception: pass
PY
)
  [ -z "$RELAY" ] && RELAY=$(printf '%s\n' "$PARSED" | sed -n 2p)
  [ -z "$ROOM" ]  && ROOM=$(printf '%s\n' "$PARSED" | sed -n 3p)
  [ -z "$TOKEN" ] && TOKEN=$(printf '%s\n' "$PARSED" | sed -n 4p)
fi
# Optional: point FLEET_BIN at a newer local build that knows install-mcp.
FLEET_BIN="${FLEET_BIN:-}"
if [ -n "$FLEET_BIN" ] && [ -x "$FLEET_BIN" ] && "$FLEET_BIN" --help 2>/dev/null | grep -qs 'install-mcp'; then
  TOOL="$FLEET_BIN"
  ok "binary with install-mcp: $TOOL"
fi
if [ -n "$RELAY" ] && [ -n "$ROOM" ] && [ -n "$TOKEN" ]; then
  ok "connection: room=$ROOM @ $RELAY"
else
  warn "no complete relay/room/token set — installation into NEW harnesses will be skipped."
  warn "Set FLEET_RELAY, FLEET_ROOM, FLEET_TOKEN or register remote-agents in the opencode config."
fi

# ------------------------------------- 4. harness detection + status/install
has(){ [ -e "$1" ] || [ -d "$1" ]; }

do_install_mcp(){
  # $1 = client id, $2 = human name
  if [ "$MODE" != install ]; then return 1; fi
  if [ -z "$RELAY" ] || [ -z "$ROOM" ] || [ -z "$TOKEN" ]; then
    warn "$2: installation skipped — no relay/room/token"; return 1
  fi
  "$TOOL" install-mcp --client "$1" --relay "$RELAY" --room "$ROOM" --token "$TOKEN" >/dev/null 2>&1
}

# --- opencode (canonical source of parameters)
OC_DIR="$(dirname "$OC_CFG")"
if has "$OC_DIR"; then
  if [ -f "$OC_CFG" ] && grep -qs 'remote-agents' "$OC_CFG"; then
    ok "opencode — MCP registered ($OC_CFG)"
  else
    fail "opencode — MCP NOT registered in $OC_CFG"
    do_install_mcp opencode "opencode" && ok "opencode — installed via install-mcp"
  fi
else skip "opencode — not found"; fi

# --- clients supported by install-mcp (except zed — JSONC, handled below)
for pair in \
  "claude-desktop|$CLAUDE_DESK_DIR|Claude Desktop" \
  "cursor|$HOME/.cursor|Cursor" \
  "windsurf|$HOME/.codeium|Windsurf" \
  "cline|$VS_BASE/saoudrizwan.claude-dev|Cline (VS Code)" \
  "roo|$VS_BASE/rooveterinaryinc.roo-cline|Roo Code (VS Code)" \
  "kilo|$VS_BASE/kilocode.kilo-code|Kilo Code (VS Code)" \
  "goose|$XDG/goose|Goose" \
  "continue|$HOME/.continue|Continue"
do
  ID="${pair%%|*}"; REST="${pair#*|}"; DIR="${REST%%|*}"; NAME="${REST#*|}"
  if ! has "$DIR"; then skip "$NAME — not found"; continue; fi
  CFG=$(find "$DIR" -maxdepth 4 \( -name '*mcp*.json' -o -name 'claude_desktop_config.json' -o -name 'config.yaml' \) 2>/dev/null | head -1)
  if [ -n "$CFG" ] && grep -qs 'remote-agents' "$CFG"; then
    ok "$NAME — MCP registered ($CFG)"
  else
    fail "$NAME — MCP not found in $DIR"
    if do_install_mcp "$ID" "$NAME"; then ok "$NAME — installed (install-mcp)"
    elif [ "$MODE" = install ]; then
      warn "$NAME — see: $TOOL install-mcp --client $ID (YAML clients get a snippet)"
    fi
  fi
done

# --- Zed (settings.json is JSONC: install-mcp can't parse it, we merge ourselves)
if has "$ZED_DIR"; then
  ZCFG="$ZED_DIR/settings.json"
  if [ -f "$ZCFG" ] && grep -qs 'remote-agents' "$ZCFG"; then
    ok "Zed — MCP registered ($ZCFG)"
  else
    fail "Zed — MCP not found in $ZED_DIR"
    if [ "$MODE" = install ] && command -v python3 >/dev/null 2>&1 \
       && [ -n "$RELAY" ] && [ -n "$ROOM" ] && [ -n "$TOKEN" ]; then
      cp "$ZCFG" "$ZCFG.bak-fleet" 2>/dev/null
      python3 - "$ZCFG" "$TOOL" "$RELAY" "$ROOM" "$TOKEN" <<'PY' \
        && ok "Zed — context_servers.remote-agents added (backup: settings.json.bak-fleet)" \
        || warn "Zed — failed; add context_servers.remote-agents to settings.json manually"
import json,re,sys
p,t,relay,room,token=sys.argv[1:6]
s=open(p).read() if __import__('os').path.exists(p) else ''
stripped=re.sub(r'//[^\n]*','',re.sub(r'/\*.*?\*/','',s,flags=re.S))
stripped=re.sub(r',\s*([}\]])',r'\1',stripped)
d=json.loads(stripped) if stripped.strip() else {}
d.setdefault("context_servers",{})["remote-agents"]={
 "source":"custom","command":t,"args":["mcp","--relay",relay,"--room",room,"--token",token],"env":{}}
json.dump(d,open(p,"w"),indent=2)
PY
    fi
  fi
else skip "Zed — not found"; fi

# --- Claude Code (config ~/.claude.json; skills ~/.claude/skills)
CL_DIR="$HOME/.claude"; CL_JSON="$HOME/.claude.json"
if has "$CL_DIR" || command -v claude >/dev/null 2>&1; then
  if [ -f "$CL_JSON" ] && grep -qs 'remote-agents' "$CL_JSON"; then
    ok "Claude Code — MCP registered ($CL_JSON)"
  else
    fail "Claude Code — MCP not found in $CL_JSON"
    if [ "$MODE" = install ]; then
      if command -v claude >/dev/null 2>&1 && [ -n "$RELAY" ] && [ -n "$ROOM" ] && [ -n "$TOKEN" ]; then
        claude mcp add remote-agents -- "$TOOL" mcp --relay "$RELAY" --room "$ROOM" --token "$TOKEN" >/dev/null 2>&1 \
          && ok "Claude Code — installed (claude mcp add)" \
          || { do_install_mcp claude-code "Claude Code" && ok "Claude Code — installed (.mcp.json in cwd)"; }
      else do_install_mcp claude-code "Claude Code" && ok "Claude Code — installed (.mcp.json in cwd)"; fi
    fi
  fi
else skip "Claude Code — not found"; fi

# --- Codex CLI (TOML config, unknown to install-mcp)
CX_DIR="$HOME/.codex"; CX_CFG="$CX_DIR/config.toml"
if has "$CX_DIR" || command -v codex >/dev/null 2>&1; then
  if grep -qs 'remote-agents' "$CX_CFG" 2>/dev/null; then
    ok "Codex — MCP registered ($CX_CFG)"
  else
    fail "Codex — MCP not found in $CX_CFG"
    if [ "$MODE" = install ] && [ -n "$RELAY" ] && [ -n "$ROOM" ] && [ -n "$TOKEN" ]; then
      if [ ! -f "$CX_CFG" ]; then mkdir -p "$CX_DIR" && : > "$CX_CFG"; fi
      if grep -qs '^\[mcp_servers.remote-agents\]' "$CX_CFG"; then
        skip "Codex — section already exists, not touching"
      else
        cat >> "$CX_CFG" <<EOF

[mcp_servers.remote-agents]
command = "$TOOL"
args = ["mcp", "--relay", "$RELAY", "--room", "$ROOM", "--token", "$TOKEN"]
EOF
        ok "Codex — [mcp_servers.remote-agents] section added to $CX_CFG"
      fi
    fi
  fi
else skip "Codex — not found"; fi

# --- Gemini CLI (settings.json, mcpServers; unknown to install-mcp)
GM_DIR="$HOME/.gemini"; GM_CFG="$GM_DIR/settings.json"
if has "$GM_DIR" || command -v gemini >/dev/null 2>&1; then
  if grep -qs 'remote-agents' "$GM_CFG" 2>/dev/null; then
    ok "Gemini CLI — MCP registered ($GM_CFG)"
  else
    fail "Gemini CLI — MCP not found in $GM_CFG"
    if [ "$MODE" = install ] && command -v python3 >/dev/null 2>&1 \
       && [ -n "$RELAY" ] && [ -n "$ROOM" ] && [ -n "$TOKEN" ]; then
      python3 - "$GM_CFG" "$TOOL" "$RELAY" "$ROOM" "$TOKEN" <<'PY' \
        && ok "Gemini CLI — mcpServers.remote-agents added" \
        || warn "Gemini CLI — failed; add mcpServers.remote-agents manually"
import json,os,sys
p,t,relay,room,token=sys.argv[1:6]
os.makedirs(os.path.dirname(p),exist_ok=True)
d=json.load(open(p)) if os.path.exists(p) and open(p).read().strip() else {}
d.setdefault("mcpServers",{})["remote-agents"]={
 "command":t,"args":["mcp","--relay",relay,"--room",room,"--token",token]}
json.dump(d,open(p,"w"),indent=2)
PY
    fi
  fi
else skip "Gemini CLI — not found"; fi

# ------------------------------------- 5. skill deployment
install_skill_to(){
  # $1 = target skills dir
  has "$1" || return 0
  [ "$MODE" = install ] || return 0
  mkdir -p "$1/$SKILL_NAME" \
    && cp -r "$SKILL_SRC/SKILL.md" "$SKILL_SRC/templates" "$SKILL_SRC/references" "$SKILL_SRC/scripts" "$1/$SKILL_NAME/" 2>/dev/null \
    && printf '  [ok]   skill deployed to %s/%s\n' "$1" "$SKILL_NAME"
}
case "$MODE" in
  install)
    install_skill_to "$XDG/opencode/skills"
    install_skill_to "$HOME/.claude/skills"
    install_skill_to "$HOME/.codex/skills"
    install_skill_to "$HOME/.cursor/skills"
    ;;
  *)
    for D in "$XDG/opencode/skills" "$HOME/.claude/skills" "$HOME/.codex/skills" "$HOME/.cursor/skills"; do
      if [ -e "$D/$SKILL_NAME" ]; then ok "skill installed: $D/$SKILL_NAME"
      elif [ -d "$D" ]; then skip "skill not in $D (installed by 'install')"
      fi
    done
    ;;
esac

echo "== setup: done ($MODE) =="
[ "$MODE" = install ] && echo "Restart the affected CLIs so they pick up the new MCP server."
