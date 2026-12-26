# Tmux-Orchestrator → remote-agents concept mapping

| Tmux-Orchestrator | Fleet Orchestrator (remote-agents) |
|---|---|
| `tmux new-session -s my-project` | `pane_start {agent_id, name, cwd, command:"opencode"}` on the chosen host |
| a tmux window/pane with one Claude | a pane on a remote machine (`ra/<name>`), lives between calls |
| `send-claude-message.sh session:window "msg"` | `pane_send {agent_id, target:"ra/<name>", text, enter:true}` |
| reading an agent's window screen | `pane_read {agent_id, target, history:N}` |
| closing a window | `pane_kill` |
| one-shot task | `task_dispatch` / `task_get` / `task_input` / `task_cancel` / `task_list` |
| "when done, hand off to X" | `chain_arm {src_agent, src_task, dst_agent, prompt}` |
| `schedule_with_note.sh 30 "note"` | `schedule_add {name, cron, command}` on the host + orchestrator monitoring cron |
| several tmux sessions = several projects | several hosts / panes, roles by tags |
| one computer — shared CPU | a pool of hosts: `fleet_exec`, `mapreduce {target, workers}`, load check before dispatch |
| `CLAUDE.md` with rules | specs + role prompts (`templates/role-prompts.md`) + the iron security rules in SKILL.md |
| commits every 30 minutes | `schedule_add` autosave cron on every working host |
| `LEARNINGS.md` — accumulated knowledge | `fleet_session_search` + `session_get {around_seq}` over fleet chat history |

# Worked example: "frontend / backend / tests on three machines"

Setup: a monorepo, but no executable code from the repo is used — agents write
the modules themselves against contracts; only textual descriptions of
interfaces and formats are taken from the repo.

## 1. Reconnaissance

```
list_agents
# → hostA (os:linux, tags: front,node, load 0.2), hostB (tags: back,rust, 16GB),
#   hostC (tags: ci, empty, mode:edit), hostD (NOT RESPONDING — excluded)
fleet_exec {target:"front,back,ci", command:"nproc; free -m | tail -1; df -h / | tail -1; uptime"}
get_info {agent_id:"<hostC>"}   # confirm: mode=edit
```

Placement: hostA — frontend build/dev; hostB — backend; hostC — quarantine tests
(it is also the writer — tests are written there); hostD excluded.

## 2. Contract and specs

```
fleet_write {target:"front,back,ci", path:"~/orchestrator/contracts/api-auth.md",
             content:"CONTRACT: api-auth v1 REQUEST: POST /api/login {email,password} RESPONSE: 200 {token} ..."}
write_file {agent_id:"<hostA>", path:"~/orchestrator/specs/front-login.md", content:"<front spec: ROLE engineer, allowed dependencies, paths, success criteria>"}
write_file {agent_id:"<hostB>", path:"~/orchestrator/specs/back-auth.md",  content:"<backend spec: endpoints per the contract, migrations, ...>"}
write_file {agent_id:"<hostC>", path:"~/orchestrator/specs/auth-tests.md", content:"<QA spec: tests per the contract, report to reports/>"}
```

## 3. Launching the swarm

```
task_dispatch {agent_id:"<hostA>", prompt:"You are an Engineer. Spec: ~/orchestrator/specs/front-login.md. Write the code yourself; code from repositories is forbidden. Commit every 30 minutes."}
task_dispatch {agent_id:"<hostB>", prompt:"You are an Engineer. Spec: ~/orchestrator/specs/back-auth.md. The contract is read-only. ..."}
schedule_add {agent_id:"<hostA>", name:"autosave", cron:"*/30 * * * *", command:"cd ~/work/frontend && git add -A && git commit -m 'progress: autosave' || true"}
schedule_add {agent_id:"<hostB>", ...same pattern...}
```

## 4. Automatic handoff to tests

```
chain_arm {src_agent:"<hostB>", src_task:"<backend task_id>",
           dst_agent:"<hostC>",
           prompt:"The backend is done (result below). Test spec: ~/orchestrator/specs/auth-tests.md.
                   Write tests for the api-auth contract and run them; report to ~/orchestrator/reports/auth-tests.md."}
```

## 5. Monitoring loop (on the orchestrator's cron)

```
list_agents                                  # liveness
task_list {agent_id:"<hostA>"} / {hostB}     # task statuses
fleet_exec {target:"front,back", command:"uptime; git -C ~/work log --oneline -3 --all"}
```
- an agent's question (`task_get` surfaced one) → answer via `task_input` immediately;
- stuck for 2 check-ins → `task_cancel`, tighten the spec, re-dispatch;
- hostA overloaded (load ≥ nproc) → send the next task to another node of the
  `front` pool or queue it with `schedule_add`.

## 6. Finalization

```
task_get {agent_id:"<hostC>", id:"<tests>"}   # pass/fail verdict from the report
# pass → fleet_git {target:"front,back", op:"push", repo:"~/work/...", branch:"feature/..."}
#        (merge into main only after CI-pass); tag stable-<feature>-<date>
task_cancel / pane_kill / schedule_remove {name:"autosave"} on finished roles
```

The fleet is clean: the next shift starts with reconnaissance (step 1).
