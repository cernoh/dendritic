# pi-coding-agent — Pi and its local model gateway

## Purpose
Install `pkgs.pi-coding-agent` as `pi` and keep its configuration tree
(`home/agent`, symlinked to `~/.pi/agent`) in this checkout. `features/pi-bolt`
is the second runtime over the same tree; nothing Pi-specific is duplicated
there. Headroom proxy is disabled; requests go directly to the upstream
gateway.

Pi has exactly two plugins: the to-do plugin (`@juicesharp/rpiv-todo`) and the
subagent plugin (`pi-subagents`). No local extensions are loaded. The CodeGraph
MCP server (`codegraph serve --mcp`) is registered in `home/agent/mcp.json`.

## Ownership
- `default.nix` — flake-parts module: `flake.nixosModules.pi-coding-agent`
  (system packages `pi` and `nodejs`, the HM injection for
  `config.dendritic.userName`, the `pi` PATH shim, the `piTheme` activation
  entry) and an empty `flake.homeManagerModules.pi-coding-agent` that nothing
  imports.
- `_headroom-proxy.nix` — retained but **not imported**: the disabled venv
  repair and `headroom-proxy` user unit. `default.nix` deliberately omits it.
- `home/` — the out-of-store config tree (`~/.pi` → this directory). Its
  contracts — the two-plugin set, `settings.json`, MCP, and Headroom disabled —
  belong to `home/agent/AGENTS.md`.

## Local Contracts
- **Only two plugins.** `home/agent/settings.json` lists
  `npm:@juicesharp/rpiv-todo` and `npm:pi-subagents` in `packages`; no other
  npm package, local extension file, or package-manager patch is loaded.
  `home/agent/npm/package.json` pins their install set, and `settings.json`
  lists packages unversioned. Update from the repo path: bump the range in
  `npm/package.json` and run `npm install --omit=dev --legacy-peer-deps` in
  `modules/features/pi-coding-agent/home/agent/npm`. Do not run
  `pi update --extensions`; it walks the symlinked path and corrupts the lock.
- **Headroom proxy is disabled.** `default.nix` does not import
  `_headroom-proxy.nix`; `models.json` routes `opencode-go` directly to
  `https://opencode.ai/inference/go/openai/v1`; no `headroom-proxy` unit or
  user service runs. The old module's interpreter-repair/unit code remains in
  the checkout only as a re-enable reference. Re-enabling it previously hit
  missing `libstdc++`/`libz` for uv wheels in Nix builds; do not turn it back on
  without fixing that runtime linkage first.
- **`~/.pi` is an out-of-store symlink; `~/.local/bin/pi` is not.** The tree is
  live-editable, but the shim is a store copy so a forgotten `git add` fails
  the build instead of dangling `pi` at the prompt.
- **The theme activation lives in the NixOS half.** `flake.homeManagerModules.pi-coding-agent`
  is exported but imported nowhere; `home.activation.piTheme` reaches the user
  through `home-manager.users.<name>`, and its dag comes from
  `inputs.home-manager.lib.hm.dag` because a NixOS module's `lib` has no `hm`.
  It writes `~/.pi/agent/themes/sepia.json` from `self.scheme.pi`, which is now
  the *override* rather than the live theme: `home/agent/settings.json` sets
  `"theme": "system"`, so the TUI takes its palette from the terminal's own
  colors and follows a wallpaper change without a rebuild. Keep the activation
  — `/theme sepia` is the way back to the nix palette, and the file is the only
  copy of it.

## Work Guidance
- Settings, MCP, and runtime contracts: see `home/agent/AGENTS.md` before
  editing `home/`.
- Keep Headroom disabled. If re-enabling, `_headroom-proxy.nix` must stay
  aligned with the uv install layout and expose the Nix shared libraries the
  uv wheels need before any unit is imported.
- `home/agent` is gitignored for runtime state (sessions, caches, logs, browser
  profiles); never commit generated files from it.

## Verification
- `nix-instantiate --parse modules/features/pi-coding-agent/default.nix`
- `nix-instantiate --parse modules/features/pi-coding-agent/_headroom-proxy.nix`
- `jq -r '.packages[]' modules/features/pi-coding-agent/home/agent/settings.json`
  — must list only `npm:@juicesharp/rpiv-todo` and `npm:pi-subagents`.
- `jq -r '.providers["opencode-go"].baseUrl' modules/features/pi-coding-agent/home/agent/models.json`
  — must be `https://opencode.ai/inference/go/openai/v1`, not the 8788 proxy.
- `systemctl --user is-active headroom-proxy` — must be unknown/not active.
- `nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.systemd.user.services.headroom-proxy'`
  — must be absent/null, not the old unit.

## Child DOX Index
- `home/agent/` — the tracked `~/.pi/agent` tree: the two-plugin set, `mcp.json`,
  global instructions, Headroom disabled → `home/agent/AGENTS.md`
