# Global OpenCode Contract

## No Python; use Nix tooling

- Do not use Python. Never invoke `python`, `python3`, `pip`, `uv`, `pytest`, or run or write `.py` scripts unless the user explicitly asks for Python in that session.
- Reach for Nix tooling first: `nix eval`, `nix run nixpkgs#<tool>`, `nix shell nixpkgs#<tool>`, `nix develop`, `nix-instantiate`, `nix fmt`, and Nix-packaged CLIs.
- Need a helper script? Prefer shell (`bash`) with standard CLI tools (`rg`, `jq`, `sed`, `awk`) or a Nix expression. If Python looks like the obvious choice, find a Nix-packaged tool or another language instead.

Project `AGENTS.md` files add repo-specific rules. This global contract applies to every session.

## Cloudflare

When interacting with Cloudflare, use the cf CLI unless the project has a Wrangler configuration file.
