# nushell — secondary shell and MCP server

## Purpose
Nushell as the secondary interactive shell on both hosts, with live-editable
config in this checkout and its built-in `nu --mcp` server registered for the
coding agents.

## Ownership
- `default.nix` — `flake.homeManagerModules.nushell`: enables
  `programs.nushell`, symlinks `config.nu`, `env.nu` and `functions.nu`
  out-of-store, and installs the shell's companion binaries (`bat`, `eza`,
  `fzf`, `lazygit`).
- `home/.config/nushell/` — the tracked config tree (`config.nu`, `env.nu`,
  `functions.nu`), live-editable without a rebuild.
- Consumers own their MCP registrations: `features/opencode/home/opencode.json`,
  `features/pi-coding-agent/home/agent/mcp.json` and `features/omp/default.nix`
  (`ompMcp`).

## Local Contracts
- **MCP is enabled in the nixpkgs build; no in-tree compile override.** Nixpkgs'
  `nushell` 0.117.0 builds with `withDefaultFeatures = true`
  (`buildFeatures` and `buildNoDefaultFeatures` are empty in the derivation),
  and upstream's `Cargo.toml` default feature list includes `mcp`. The resulting
  `/nix/store/…-nushell-0.117.0/bin/nu` answers `--help` with `--mcp` and
  initializes as `nushell-mcp-server` 0.117.0 over stdio. If a future nixpkgs
  or upstream bump drops `mcp` from the defaults, override the package with
  `additionalFeatures = p: p ++ [ "mcp" ]` in `default.nix` and re-run the
  initialize probe below.
- **The MCP server is `nu --mcp` over stdio.** It exposes `evaluate`,
  `command_help` and `list_commands`. `evaluate` runs arbitrary Nushell and
  external commands, so it is equivalent to shell access; any permission guard
  must judge `nushell_evaluate` explicitly. Verified 2026-12-29 via
  `initialize` + `tools/list`, `opencode mcp list` / `pi mcp list` showing
  3 connected tools, and an OpenCode `evaluate` call returning `2` for `1 + 1`.
  OpenCode's global contract (`features/opencode/home/AGENTS.md`) directs
  agents to prefer this server for shell and structured-data work.
- **The server loads the user config at startup.** Keep `config.nu`, `env.nu`
  and `functions.nu` parse-clean under `nu --ide-check`; a parse error prints on
  every MCP server start. `path extension` no longer exists in Nushell 0.117, so
  `ex` derives the compound extension with
  `path basename | split row "." | skip 1 | str join "."`.
- **All config files are live-editable checkout symlinks.** `default.nix`
  `mkForce`s `config.nu` and `env.nu` over Home Manager's rendered text;
  `functions.nu` is a direct symlink. Rebuild only when changing `default.nix`
  or package selection.

## Work Guidance
- Change shell behavior in `home/.config/nushell/*.nu`; check with
  `nu --ide-check` and exercise the function or startup path directly.
- Keep the `nushell` MCP server entries in OpenCode, Pi and OMP aligned with
  `nu --mcp`; use `pi mcp add` for Pi, never hand-edit its `mcp.json`.
- The config's direnv hook currently bakes a store path; update it together
  with the direnv pin when bumping the flake lock.

## Verification
- `nix-instantiate --parse modules/features/nushell/default.nix`
- `printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"probe","version":"0"}}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' | timeout 5 nu --mcp | jq -r 'select(.id==2) | .result.tools[].name'` — prints `command_help`, `evaluate`, `list_commands`.
- `nu --no-config-file --ide-check 10 modules/features/nushell/home/.config/nushell/config.nu` and the same for `functions.nu` — no `"severity":"Error"` diagnostics.
- `pi mcp list` — prints `nushell: connected, 3 tools (codemode, global)`.
- `opencode reload && opencode mcp list` — prints `nushell connected`.

## Child DOX Index
- None.
