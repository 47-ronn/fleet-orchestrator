<#
.SYNOPSIS
  fleet-orchestrator setup for Windows (PowerShell 5.1+ / pwsh).
  Linux/macOS — use setup-fleet.sh.

.DESCRIPTION
  Detects every AI harness on the system and checks/installs the
  `remote-agents` MCP server into each one found + deploys the skill.
  Client ids mirror `remote-agent install-mcp --client <id>`.

.EXAMPLE
  .\setup-fleet.ps1 check     # audit only (default)
  .\setup-fleet.ps1 install   # audit and install into everything found
#>
param(
  [ValidateSet('check','install')]
  [string]$Mode = 'check'
)

$ErrorActionPreference = 'Continue'
$SelfDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SkillSrc = Split-Path -Parent $SelfDir          # skill root
$SkillName = 'fleet-orchestrator'
$Tool = 'remote-agent'

# --- paths (Windows): opencode/zed/goose keep configs in %APPDATA%, VS Code too
$AppData = $env:APPDATA
$Targets = [ordered]@{
  'opencode'       = @{ Dir = "$AppData\opencode";                         Cfg = "$AppData\opencode\opencode.json" }
  'claude-desktop' = @{ Dir = "$AppData\Claude";                           Cfg = "$AppData\Claude\claude_desktop_config.json" }
  'claude-code'    = @{ Dir = "$env:USERPROFILE\.claude";                  Cfg = "$env:USERPROFILE\.claude.json" }
  'cursor'         = @{ Dir = "$env:USERPROFILE\.cursor";                  Cfg = "$env:USERPROFILE\.cursor\mcp.json" }
  'windsurf'       = @{ Dir = "$env:USERPROFILE\.codeium\windsurf";        Cfg = "$env:USERPROFILE\.codeium\windsurf\mcp_config.json" }
  'zed'            = @{ Dir = "$AppData\Zed";                              Cfg = "$AppData\Zed\settings.json" }
  'cline'          = @{ Dir = "$AppData\Code\User\globalStorage\saoudrizwan.claude-dev";        Cfg = "$AppData\Code\User\globalStorage\saoudrizwan.claude-dev\settings\cline_mcp_settings.json" }
  'roo'            = @{ Dir = "$AppData\Code\User\globalStorage\rooveterinaryinc.roo-cline";    Cfg = "$AppData\Code\User\globalStorage\rooveterinaryinc.roo-cline\settings\mcp_settings.json" }
  'kilo'           = @{ Dir = "$AppData\Code\User\globalStorage\kilocode.kilo-code";            Cfg = "$AppData\Code\User\globalStorage\kilocode.kilo-code\settings\mcp_settings.json" }
  'codex'          = @{ Dir = "$env:USERPROFILE\.codex";                   Cfg = "$env:USERPROFILE\.codex\config.toml" }
  'gemini'         = @{ Dir = "$env:USERPROFILE\.gemini";                  Cfg = "$env:USERPROFILE\.gemini\settings.json" }
  'goose'          = @{ Dir = "$env:USERPROFILE\.config\goose";            Cfg = "$env:USERPROFILE\.config\goose\config.yaml" }
  'continue'       = @{ Dir = "$env:USERPROFILE\.continue";                Cfg = "$env:USERPROFILE\.continue\config.yaml" }
}

function Ok($m)   { Write-Host "  [ok]   $m" }
function Warn($m) { Write-Host "  [warn] $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "  [FAIL] $m" -ForegroundColor Red }
function Skip($m) { Write-Host "  [-]    $m" -ForegroundColor DarkGray }

Write-Host "== fleet-orchestrator setup ($Mode, Windows) =="

# ---------------------------------------------------------------- 1. CLI
$ToolCmd = Get-Command $Tool -ErrorAction SilentlyContinue
if ($ToolCmd) {
  $ver = (& $ToolCmd.Source --version 2>$null)
  if (-not $ver) { $ver = 'unknown' }
  Ok "CLI '$Tool': $ver"
} else {
  Fail "CLI '$Tool' not found in PATH. Install with: npm i -g remote-agents (https://www.npmjs.com/package/remote-agents)"
  exit 1
}
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Warn "npm not found" }

# Optional: point FLEET_BIN at a newer local build that knows install-mcp.
$FleetBin = $env:FLEET_BIN
if ($FleetBin -and (Test-Path $FleetBin) -and (& $FleetBin --help 2>$null | Select-String -Quiet 'install-mcp')) {
  $Tool = $FleetBin
  Ok "binary with install-mcp: $Tool"
}

# ------------------------------------- 2. connection parameters
$Relay = $env:FLEET_RELAY; $Room = $env:FLEET_ROOM; $Token = $env:FLEET_TOKEN
$OcCfg = $Targets['opencode'].Cfg
if ((Test-Path $OcCfg) -and -not $Relay) {
  try {
    $oc = Get-Content $OcCfg -Raw | ConvertFrom-Json
    $e = $oc.mcp.'remote-agents'
    if ($e -and $e.command) {
      $argv = @($e.command)
      for ($i=0; $i -lt $argv.Count; $i++) {
        switch ($argv[$i]) {
          '--relay' { if (-not $Relay) { $Relay = $argv[$i+1] } }
          '--room'  { if (-not $Room)  { $Room  = $argv[$i+1] } }
          '--token' { if (-not $Token) { $Token = $argv[$i+1] } }
        }
      }
    }
  } catch { Warn "failed to parse $OcCfg : $_" }
}
if ($Relay -and $Room -and $Token) { Ok "connection: room=$Room @ $Relay" }
else { Warn "no relay/room/token set (FLEET_RELAY/FLEET_ROOM/FLEET_TOKEN) — installation into NEW harnesses will be skipped" }

function Install-Mcp([string]$Id, [string]$Name) {
  if ($Mode -ne 'install') { return $false }
  if (-not ($Relay -and $Room -and $Token)) { Warn "$Name : installation skipped — no relay/room/token"; return $false }
  & $Tool install-mcp --client $Id --relay $Relay --room $Room --token $Token 2>$null | Out-Null
  return ($LASTEXITCODE -eq 0)
}

# ------------------------------------- 3. harnesses
foreach ($id in $Targets.Keys) {
  $t = $Targets[$id]
  $name = ($id -replace '-', ' ')
  if (-not (Test-Path $t.Dir)) { Skip "$name — not found"; continue }

  if ($t.Cfg -and (Test-Path $t.Cfg) -and (Select-String -Path $t.Cfg -Pattern 'remote-agents' -Quiet)) {
    Ok "$name — MCP registered ($($t.Cfg))"
    continue
  }

  Fail "$name — MCP not found in $($t.Dir)"
  if (Install-Mcp $id $name) { Ok "$name — installed (install-mcp)"; continue }

  if ($Mode -ne 'install') { continue }

  # Manual integrations for clients install-mcp doesn't know / can't parse
  switch ($id) {
    'codex' {
      if ($Relay -and $Room -and $Token) {
        if (-not (Test-Path $t.Cfg)) { New-Item -ItemType File -Path $t.Cfg -Force | Out-Null }
        $entry = @"

[mcp_servers.remote-agents]
command = "$Tool"
args = ["mcp", "--relay", "$Relay", "--room", "$Room", "--token", "$Token"]
"@
        Add-Content -Path $t.Cfg -Value $entry -Encoding utf8
        Ok "Codex — [mcp_servers.remote-agents] section added to $($t.Cfg)"
      }
    }
    { $_ -in 'gemini','claude-desktop' } {
      if ($Relay -and $Room -and $Token) {
        try {
          $cfg = if (Test-Path $t.Cfg) { Get-Content $t.Cfg -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
          $entry = [pscustomobject]@{ command = $Tool; args = @('mcp','--relay',$Relay,'--room',$Room,'--token',$Token) }
          if ($id -eq 'gemini') {
            if (-not $cfg.PSObject.Properties['mcpServers']) {
              $cfg | Add-Member -NotePropertyName 'mcpServers' -NotePropertyValue ([pscustomobject]@{})
            }
            $cfg.mcpServers | Add-Member -NotePropertyName 'remote-agents' -NotePropertyValue $entry -Force
          } else {
            $cfg | Add-Member -NotePropertyName 'mcpServers' -NotePropertyValue ([pscustomobject]@{'remote-agents'=$entry}) -Force
          }
          $cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $t.Cfg -Encoding utf8
          Ok "$name — mcpServers.remote-agents added to $($t.Cfg)"
        } catch { Warn "$name — failed: $_" }
      }
    }
    'claude-code' {
      if (Get-Command claude -ErrorAction SilentlyContinue) {
        & claude mcp add remote-agents -- $Tool mcp --relay $Relay --room $Room --token $Token 2>$null
        if ($LASTEXITCODE -eq 0) { Ok "Claude Code — installed (claude mcp add)" }
        else { Warn "Claude Code — failed; add mcpServers to $($t.Cfg) manually" }
      } else { Warn "claude CLI not found — add mcpServers to $($t.Cfg) manually" }
    }
    'zed' {
      # settings.json is JSONC; strip comments before parsing
      if ($Relay -and $Room -and $Token) {
        try {
          $raw = if (Test-Path $t.Cfg) { Get-Content $t.Cfg -Raw } else { '' }
          Copy-Item $t.Cfg "$($t.Cfg).bak-fleet" -ErrorAction SilentlyContinue
          $clean = $raw -replace '(?s)/\*.*?\*/','' -replace '(?m)^\s*//.*$','' -replace ',(\s*[}\]])','$1'
          $cfg = if ($clean.Trim()) { $clean | ConvertFrom-Json } else { [pscustomobject]@{} }
          $entry = [pscustomobject]@{ source='custom'; command=$Tool; args=@('mcp','--relay',$Relay,'--room',$Room,'--token',$Token); env=[pscustomobject]@{} }
          if ($cfg.PSObject.Properties['context_servers']) {
            $cfg.context_servers | Add-Member -NotePropertyName 'remote-agents' -NotePropertyValue $entry -Force
          } else {
            $cfg | Add-Member -NotePropertyName 'context_servers' -NotePropertyValue ([pscustomobject]@{'remote-agents'=$entry}) -Force
          }
          $cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $t.Cfg -Encoding utf8
          Ok "Zed — context_servers.remote-agents added (backup: settings.json.bak-fleet)"
        } catch { Warn "Zed — failed: $_" }
      }
    }
    default { Warn "$name — see: $Tool install-mcp --client $id" }
  }
}

# ------------------------------------- 4. skill deployment
$SkillDirs = @(
  "$env:USERPROFILE\.config\opencode\skills",
  "$env:USERPROFILE\.claude\skills",
  "$env:USERPROFILE\.codex\skills",
  "$env:USERPROFILE\.cursor\skills"
)
if ($Mode -eq 'install') {
  foreach ($d in $SkillDirs) {
    if (-not (Test-Path (Split-Path $d))) { continue }
    $dst = Join-Path $d $SkillName
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    foreach ($item in @('SKILL.md','templates','references','scripts')) {
      $src = Join-Path $SkillSrc $item
      if (Test-Path $src) { Copy-Item $src $dst -Recurse -Force }
    }
    Ok "skill deployed to $dst"
  }
} else {
  foreach ($d in $SkillDirs) {
    if (Test-Path (Join-Path $d $SkillName)) { Ok "skill installed: $(Join-Path $d $SkillName)" }
    elseif (Test-Path $d) { Skip "skill not in $d (installed by 'install')" }
  }
}

Write-Host "== setup: done ($Mode) =="
if ($Mode -eq 'install') { Write-Host "Restart the affected CLIs so they pick up the new MCP server." }
