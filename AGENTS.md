# fleet-orchestrator

Swarm orchestrator for AI agents across distributed machines via the
`remote-agents` MCP server. An adaptation of the Tmux-Orchestrator methodology
onto a peer-to-peer fleet: spawn agents on remote hosts, assign tasks via written
specs, balance load by machine context (frontend / backend / tests on different
hosts), monitor progress, chain tasks, and self-install into all detected AI
harnesses.

Install: `npx skills add 47-ronn/fleet-orchestrator -g -y -a opencode -s '*' --copy`
