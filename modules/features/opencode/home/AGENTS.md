# Global OpenCode Contract

## No Python; use Nix tooling

- Do not use Python. Never invoke `python`, `python3`, `pip`, `uv`, `pytest`, or run or write `.py` scripts unless the user explicitly asks for Python in that session.
- Reach for Nix tooling first: `nix eval`, `nix run nixpkgs#<tool>`, `nix shell nixpkgs#<tool>`, `nix develop`, `nix-instantiate`, `nix fmt`, and Nix-packaged CLIs.
- Need a helper script? Prefer shell (`bash`) with standard CLI tools (`rg`, `jq`, `sed`, `awk`) or a Nix expression. If Python looks like the obvious choice, find a Nix-packaged tool or another language instead.

Project `AGENTS.md` files add repo-specific rules. This global contract applies to every session.

## Shell and structured data

- Prefer the `nushell` MCP server for shell and structured-data work when it is
  available: use its `evaluate` tool to run commands, `command_help` to inspect
  a command, and `list_commands` to discover native commands.
- Let Nushell parse data directly (`from json`, `from csv`, `where`, `select`,
  `get`) instead of piping through external text tools.
- Run Nushell pipelines uncapped the first time. When a response notes that its
  output was truncated, slice the saved result by its `history_index` in
  `$history`.
- Fall back to the regular shell tool for interactive processes or when Nushell
  cannot express the job.

## Cloudflare

When interacting with Cloudflare, use the cf CLI unless the project has a Wrangler configuration file.

<!-- CODEGRAPH_START -->
## CodeGraph

In repositories indexed by CodeGraph (a `.codegraph/` directory exists at the repo root), reach for it BEFORE grep/find or reading files when you need to understand or locate code:

- **MCP tool** (when available): `codegraph_explore` answers most code questions in one call — the relevant symbols' verbatim source plus the call paths between them, including dynamic-dispatch hops grep can't follow. Name a file or symbol in the query to read its current line-numbered source. If it's listed but deferred, load it by name via tool search.
- **Shell** (always works): `codegraph explore "<symbol names or question>"` prints the same output.

If there is no `.codegraph/` directory, skip CodeGraph entirely — indexing is the user's decision.
OpenCode puts the MCP server's key in front of each tool's name, so it lists this tool as `codegraph_codegraph_explore` where other agents list `codegraph_explore`; if the server is registered under another key, that key replaces the first `codegraph_`.
<!-- CODEGRAPH_END -->
