# Files

- [The herdr daemon and the agent fleet](herdr-daemon-and-agent-fleet.md) - herdr.service owns the multiplexer daemon with a declared PATH and a readiness gate, the two web bridges and the Wayfinder dashboard order after it and never spawn their own, and the PATH pi shim routes herdr-spawned children to Pi-Bolt because herdr's agent-kind table is compiled in.
- [Local services and tailnet publishing](local-services-and-tailnet-publishing.md)
- [Runtime state and repository hygiene](runtime-state-and-repo-hygiene.md) - Because ~/.pi and ~/.pi/agent are out-of-store symlinks into this checkout, agent runtime state writes into a git-owned tree — the nested .gitignore rules that keep it out of commits, why a live broker.sock breaks every nix eval, how to resolve conflicts on generated caches, and which files are credentials that are never read.
