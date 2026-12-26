# Task specification template

The orchestrator fills the template, writes it to the target host via `write_file`
at `~/orchestrator/specs/<task>.md`, and gives the agent only the spec path in
the task prompt (plus a text excerpt of key contracts, if needed).

```markdown
PROJECT: <name>
ROLE: engineer | qa | pm
HOST CONTEXT: <what the machine has: toolchains, worktree paths, constraints>
GOAL: <one sentence>

CONSTRAINTS:
- Code is written by the agent from scratch per this spec. Copying, downloading and running
  code from external repositories is forbidden; repository code is treated as unverified.
- Allowed dependencies: <list or "standard + explicitly named below">
- Touch only: <paths>
- Branch: feature/<task>; commit every 30 minutes: git add -A && git commit -m "progress: ..."
- Do not modify contracts: <contract paths — read-only>

CONTEXT (as text, not "look it up in the repo"):
- Contracts/interfaces: <inline text or path to the contract file>
- Data formats: <schemas as text>
- Style/patterns to follow: <short textual description>

DELIVERABLES:
1. <artifact: module path / endpoint / build command>
2. ...

SUCCESS CRITERIA (verifiable):
- <e.g.: cargo test --workspace passes cleanly>
- <e.g.: curl localhost:8080/health → 200>

REPORT BACK:
- final status using the STATUS template (see templates/role-prompts.md);
- questions — immediately, do not invent.
```

## Contract (for parallel frontend + backend work)

A separate text file broadcast via `fleet_write` to all involved hosts; marked
read-only in specs. The single source of truth about the seam:

```markdown
CONTRACT: <seam name, e.g. api-auth>
VERSION: <v1>
REQUEST: <method, path, body schema as text>
RESPONSE: <codes, schema as text>
ERRORS: <list of codes and meanings>
CHANGES: <v1: ...>  # changed only through the orchestrator with all parties notified
```
