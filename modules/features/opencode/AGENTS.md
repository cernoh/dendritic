# opencode — OpenCode config tree

## Purpose

Owns the OpenCode CLI config tree (`home/`), exposed out-of-store at
`~/.config/opencode` so edits are live without a rebuild, plus the `browse`,
`codegraph`, `cua-driver`, `nushell`, `photocraft`, `roblox-studio`, `rea` and
`cloudflare` MCP servers in `home/opencode.json`, and the vendored `cua-driver`
agent skill pack in `home/skills/cua-driver/`.

No OpenCode plugins or local extensions are configured: `home/opencode.json`
has no `plugins` key, `home/cli.json` has no `plugins` entry, and
`home/tui.jsonc` is empty.

## Ownership

- `default.nix` — `flake.homeManagerModules.opencode`: out-of-store symlink
  plus the `opencode` package from nixpkgs and the pinned `browse` binary
  (`packages.browse` from `_browse.pkg.nix`, installed into the same profile
  so the MCP entry's bare `browse` resolves — see the `browse` bullet below).
- `home/` — the live config tree (agents, commands, skills, MCP,
  `opencode.json`). Runtime state (`node_modules/`, caches) stays untracked.
  `home/skills/cua-driver/` is the pinned upstream skill pack for the
  computer-use MCP server (features/computer-use owns the pinned driver
  binary; this feature owns the config and skill that name it — bump both with
  the same `cua-driver-rs-v<version>` tag).
- `home/AGENTS.md` — the global OpenCode instruction file, loaded for every
  session at `~/.config/opencode/AGENTS.md`; bans Python unless the user
  explicitly asks for it and directs agents to Nix tooling first.

## Local Contracts

- **Global instructions ban Python and prefer Nix tooling.**
  `home/AGENTS.md` is the global OpenCode contract loaded into every session.
  It forbids `python`/`python3`/`pip`/`uv`/`pytest` and `.py` scripts unless
  the user explicitly asks for Python in that session, and directs agents to
  `nix eval`/`nix run`/`nix shell`/`nix develop`/`nix-instantiate`/`nix fmt`,
  shell CLI tools, or Nix expressions instead. It also directs agents to prefer
  the `nushell` MCP server for shell and structured-data work when available
  (`evaluate`, `command_help`, `list_commands`), running pipelines uncapped and
  slicing `$history` by `history_index` after truncation. Keep the rules
  session-wide rather than duplicating them in per-project or per-agent prompts.

- **Credentials come from the environment, never the tracked config.**
  `CLOUDFLARE_ACCOUNT_ID` / `CLOUDFLARE_API_TOKEN` must be set in the
  environment the OpenCode background service starts from (today: the user
  systemd environment). Never put `accountId`/`apiToken` options in
  `opencode.json` — this tree is git-tracked.

- **`browse` drives the user's real Helium through its extension.** The binary
  is Nix-packaged and pinned (`_browse.pkg.nix`, 0.4.0; installed into the
  home profile by `default.nix`), NOT the upstream installer copy at
  `~/.local/bin/browse` and never installer-managed. Why: the installer
  binary is a generic-linux ELF (PT_INTERP `/lib64/ld-linux-x86-64.so.2`)
  that cannot exec on NixOS at all, its self-updater replaces the file with a
  fresh generic copy, and an in-place patchelf bakes a store glibc path that a
  rebuild + GC collects. The store derivation puts the binary in the
  generation closure with the interpreter/rpath baked in, and the MCP entry
  sets `OPENCODE_BROWSER_AUTO_UPDATE=off` so it never self-replaces; currency
  is a pin bump in `_browse.pkg.nix` (recipe in that file's header: manifest
  at `https://anoma.ly/release/browse/cli/stable.json`, version + per-arch
  hashes together). The command is the bare `browse` (`pool: true`, `cwd:
  /home/davr`): the background service's PATH includes the HM profile
  (`~/.nix-profile/bin`). The relay starts on demand; the paired browser is
  Helium on NIXPC (extension "OpenCode Browse",
  `mfnicocicmmlkpjnaffgihfjhdgjkdjg`, profile
  `~/.config/net.imput.helium`).
- **`codegraph` is the local code knowledge graph MCP server.** features/codegraph
  installs the pinned `codegraph` CLI on the system PATH on both hosts;
  `home/opencode.json` registers `codegraph serve --mcp` under
  `mcp.servers.codegraph` with `codemode: false` so `codegraph_explore` stays
  on the native tool list. The marker-fenced `<!-- CODEGRAPH_START -->` block
  in `home/AGENTS.md` points subagents at the tool and the `codegraph explore`
  CLI; keep it untouched except for the upstream installer's own block.
- **`cua-driver` is the computer-use MCP server + vendored skill pack.**
  `home/opencode.json` registers `cua-driver` under `mcp.servers` as the bare
  `cua-driver mcp` command: features/computer-use's Nix package puts the
  pinned 0.85.0 binary on PATH (`/run/current-system/sw/bin`, which the
  background service's PATH includes) — never an absolute
  `~/.local/share/cua-driver` path, and never the old npm/activation copy. The
  entry sets `DISPLAY=:0` and `WAYLAND_DISPLAY=wayland-0` because the
  background service can be started without the graphical session environment;
  update that block if a host's compositor socket name differs. On Linux
  `cua-driver mcp` owns its runtime embedded (no separate daemon) and 0.85.0
  exposes the packed MCP surface (`apps`, `computer`, `browser`, `recording`).
  The skill pack is vendored verbatim from
  `cua-driver-rs-v0.85.0-skills.tar.gz` (MIT) into `home/skills/cua-driver/`
  instead of running `cua-driver skills install` (which writes through the
  out-of-store symlink and fetches at runtime). Bump the skill pack together
  with `features/computer-use/_cua-driver.pkg.nix`.
- **`nushell` is Nushell's built-in MCP server through features/nushell.**
  `home/opencode.json` registers `nushell` under `mcp.servers` as the bare
  `nu --mcp` command; the background service PATH resolves `nu` from the home
  profile installed by `features/nushell` (`programs.nushell`). Nixpkgs'
  `nushell` 0.117.0 builds Cargo's default features, which include `mcp`, so
  no in-tree compile override is needed. The server exposes `evaluate`,
  `command_help` and `list_commands`. See `features/nushell/AGENTS.md`.
- **`photocraft` is PhotoCraft's headless MCP server through features/photocraft.**
  `home/opencode.json` registers `photocraft` under `mcp.servers` as the bare
  `photocraft-cli mcp --headless --automation-read-root /home/davr
  --automation-write-root /home/davr` command. `--headless` is explicit because
  agent services and T3 run without a GUI session, and equal read/write roots
  at the user's home let agents open, edit and save images in place anywhere
  under home. `features/photocraft` owns the binary and is NIXPC-only, so ASAHI
  reports this entry failed like `roblox-studio`.
- **`roblox-studio` is Roblox Studio's built-in MCP server through the TuxBlox feature.**
  `home/opencode.json` registers `roblox-studio` under `mcp.servers` as the
  bare `tuxblox-studio-mcp` command. `features/tuxblox` installs that wrapper on
  NIXPC only, so the command fails on ASAHI, where the shared config ships but
  no TuxBlox wrapper exists. TuxBlox must have Roblox Studio installed, Studio
  must be open with a place loaded, and Studio as MCP server must be enabled
  there. The entry is owned here because this feature owns the config tree; the
  wrapper and Flatpak pin are owned by `features/tuxblox`
  (`features/tuxblox/AGENTS.md`).

## Work Guidance

- Keep the config tree plugin-free. Do not add a `plugins` key to
  `home/opencode.json` or `home/cli.json`, and do not add local plugin files.
- `opencode reload` picks up config edits in the running service.

## Verification

- `jq . modules/features/opencode/home/opencode.json` — config parses and has
  no `plugins` key.
- `jq . modules/features/opencode/home/cli.json` — config parses and has no
  `plugins` key. `jq . modules/features/opencode/home/tui.jsonc` — parses.
- `opencode mcp list` — must show the configured servers connected (run
  `opencode reload` first if the service has not picked up an edited config);
  `nushell` exposes 3 tools (`evaluate`, `command_help`, `list_commands`) and
  an OpenCode Code Mode call to `evaluate` with `1 + 1` returns `output` `2`;
  `roblox-studio` connects when Studio is open under TuxBlox with its MCP
  server enabled on NIXPC (see `features/tuxblox/AGENTS.md`). `command -v
  cua-driver` resolves under `/run/current-system/sw/bin`; `browse status` must
  show the extension connected (Helium on NIXPC, profile
  `~/.config/net.imput.helium`). The binary must be the Nix-packaged one:
  `command -v browse` resolves under `~/.nix-profile/bin`, `browse --version`
  reports the pin in `_browse.pkg.nix`, and `readelf -l` on it shows the store
  glibc interpreter — never `/lib64/ld-linux-x86-64.so.2`.
- `opencode plugin list` — must list no plugins (run `opencode reload` first).

## Child DOX Index

- None.
