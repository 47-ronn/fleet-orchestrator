# fleet-orchestrator

[![skills.sh](https://skills.sh/b/47-ronn/fleet-orchestrator)](https://skills.sh/47-ronn/fleet-orchestrator)

Swarm orchestrator for AI agents across distributed machines via the **`remote-agents`**
MCP server. An adaptation of the [Tmux-Orchestrator](https://github.com/Jedward23/Tmux-Orchestrator)
methodology onto a peer-to-peer fleet of encrypted agents: instead of tmux windows
on one computer — a hierarchy of agents on multiple hosts joined by a relay room.

## What the skill does

- **Spawns swarm agents on remote hosts** — one-shot tasks (`task_dispatch`),
  pipelines (`chain_arm`), long-lived interactive sessions in persistent tmux
  panes (`pane_start`/`pane_send`/`pane_read`).
- **Manages tasks and fleet load** — a placement matrix by machine context:
  frontend built on one host, backend on another, tests on a third; load-average
  checks before dispatch, tag-based fan-out and `mapreduce`.
- **Assigns tasks via written specs** — spec and contract templates, role prompts
  (Engineer / PM / QA), self-scheduling check-ins and autosave commits, git discipline.
- **Monitors and intervenes** — the orchestrator loop: host liveness, task
  statuses, dead panes, restarting stuck agents.
- **Iron security rules** — only textual instructions are taken from external
  repositories; executable code is never pulled, agents write their own code,
  first run happens on a quarantine host.
- **Self-install** — detects every AI harness on the machine (OpenCode, Claude
  Desktop/Code, Cursor, Codex CLI, Gemini CLI, Cline, Roo, Kilo, Windsurf, Zed,
  Goose, Continue) and registers `remote-agents` + deploys the skill into each.

## Installation

Via skills.sh (recommended):

```bash
npx skills add 47-ronn/fleet-orchestrator -g -y -a opencode -s '*' --copy
```

Without `GITHUB_TOKEN` (or `gh auth login`) you may hit the GitHub API rate
limit; pass a token in the environment:

```bash
GITHUB_TOKEN=$(gh auth token) npx skills add 47-ronn/fleet-orchestrator -g -y -a opencode -s '*' --copy
```

Manual install:

```bash
git clone https://github.com/47-ronn/fleet-orchestrator.git \
  ~/.config/opencode/skills/fleet-orchestrator
```

Runtime dependencies (verified by the skill's preflight script):

- `remote-agent` CLI in PATH: `npm i -g remote-agents`
  (<https://www.npmjs.com/package/remote-agents>)
- `tmux` — only for `pane_*` (live sessions)
- Node.js/npm, python3 (for merging harness configs)

## Quick start

On its first invocation the skill checks and installs itself:

```bash
# Linux / macOS
sh scripts/setup-fleet.sh check
sh scripts/setup-fleet.sh install

# Windows
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-fleet.ps1 check
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup-fleet.ps1 install
```

Then:

1. `list_agents` — inventory the fleet (name, hostname, os, tags, mode).
2. `get_info` + `fleet_exec` — load and toolchains on candidate hosts.
3. Broadcast contracts (`fleet_write`) and place specs (`write_file`) on hosts.
4. `task_dispatch` / `pane_start` — launch role agents.
5. `chain_arm` — automatic handoff: build → tests → report.
6. `schedule_add` — autosave commits and monitoring check-ins.

A complete worked scenario ("frontend / backend / tests on three machines") is
in `SKILL.md` and `references/mapping-and-example.md`.

## Repository layout

```
.
├── SKILL.md                         # the skill (name + description frontmatter)
├── README.md                        # this file
├── LICENSE                          # MIT
├── AGENTS.md                        # concise agent-readable summary
├── scripts/
│   ├── setup-fleet.sh               # self-install for Linux / macOS
│   ├── setup-fleet.ps1              # self-install for Windows (PowerShell)
│   └── check-install.sh             # check wrapper
├── templates/
│   ├── spec-template.md             # task spec and contract templates
│   └── role-prompts.md              # role prompts: Engineer / PM / QA
└── references/
    └── mapping-and-example.md       # Tmux-Orchestrator → remote-agents + example
```

## Tmux-Orchestrator → remote-agents mapping

| Tmux-Orchestrator | fleet-orchestrator |
|---|---|
| `tmux new-session`, a window with an agent | `pane_start {agent_id, name, command}` on a host |
| `send-claude-message.sh` | `pane_send` / `task_input` |
| `schedule_with_note.sh` | `schedule_add` (cron) + orchestrator monitoring cron |
| One computer — shared CPU | a pool of hosts: `fleet_exec`, `mapreduce`, load checks |
| `CLAUDE.md` with rules | specs + role prompts + iron security rules |

## License

[MIT](LICENSE)
