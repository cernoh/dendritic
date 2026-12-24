# vinegar - Roblox Studio on NIXPC

## Purpose
Install [Vinegar](https://vinegarhq.org/Vinegar/) (`pkgs.vinegar`, patched with upstream's `exec <program>` command) for Roblox Studio. The `gaming` bundle imports `flake.nixosModules.vinegar`, so importing that bundle is the enable switch on NIXPC. The patched CLI is what makes `vinegar exec StudioMCP.exe --stdio` work as the MCP server command for Roblox Studio's built-in MCP server.

## Ownership
- `default.nix` - the `overlays.vinegar` overlay and the NixOS module.
- `_vinegar-exec.patch` - upstream commit `35ba034d14dbc40f8128db09176e206dab1999df` ("feat(main): add 'exec <prog>' syntax"), applied to nixpkgs' Vinegar 1.9.4 source.
- MCP client entries live in `modules/features/opencode/home/opencode.json` and `modules/features/pi-coding-agent/home/agent/mcp.json`. Those features own the client config files; this feature owns the binary they call.

## Local Contracts
- **x86_64-linux only.** `pkgs.vinegar.meta.platforms` is `[ "x86_64-linux" ]`. The arch guard keeps the package off ASAHI even if the module is imported on the wrong host. Do not add it to a shared host list or move it out of `gaming`.
- **The `exec` patch is required on nixpkgs 1.9.4.** The release has no `exec` subcommand, and `vinegar exec StudioMCP.exe --stdio` is the supported MCP entry point. Upstream added `exec` in commit `35ba034` (2026-12-01) and the patch introduces no new Go module dependencies, so `vendorHash` stays unchanged. Drop `_vinegar-exec.patch` and the overlay only after the host's nixpkgs ships Vinegar at or past that commit (or the next upstream release containing it).
- **`vinegar exec` resolves the deployment itself.** The patched command uses Vinegar's configured Wine root and prefix, sets its working directory to the newest `~/.local/share/vinegar/versions/version-*`, and runs `StudioMCP.exe` with the remaining arguments. The prefix and `StudioMCP.exe` exist only after the user launches Studio through Vinegar once. A missing prefix exits non-zero before spawning Wine.
- **Native Vinegar, never Flatpak Vinegar, for Studio MCP.** Vinegar's Flatpak sandbox hangs Studio on the WebSocket upgrade when an MCP client connects (`vinegarhq/vinegar#1013`); the nixpkgs build is native and is the build this feature installs. Do not switch Studio to `org.vinegarhq.Vinegar` in flatpak.
- **No Nix-owned config.** Vinegar owns `~/.config/vinegar/config.toml`, its prefixes and the Studio installation under `~/.local/share/vinegar`. The one-time toggle is in Studio: Assistant menu, Manage MCP Servers, then Enable Studio as MCP server. Do not create or rewrite any of those files in Nix.
- **The MCP server name is shared across clients.** `features/opencode` registers `roblox-studio` with `["vinegar", "exec", "StudioMCP.exe", "--stdio"]`; `features/pi-coding-agent` registers the same command at `/run/current-system/sw/bin/vinegar`. Changing the executable or arguments here means updating both config files and their `AGENTS.md` contracts together.

## Work Guidance
- Build the patched package after any `nixpkgs` bump: `nix build --impure --no-link --print-out-paths .#nixosConfigurations.NIXPC.pkgs.vinegar`. If the patch fails to apply, compare `cmd/vinegar/main.go` in the new source with upstream commit `35ba034`; if the `exec` subcommand is already present, remove the overlay and patch.
- Verify the patched entry point without a Studio install: `vinegar exec /nonexistent` must reach the missing-prefix error, not an unknown-command help screen. A real MCP handshake needs a running Studio on NIXPC and the Studio MCP toggle enabled.
- Never run Vinegar's Flatpak install, AppImage or upstream self-update. The nixpkgs package is the only channel; update it by bumping `nixpkgs`.

## Verification
```sh
nix-instantiate --parse modules/features/vinegar/default.nix
nix build --impure --no-link --print-out-paths .#nixosConfigurations.NIXPC.pkgs.vinegar
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.environment.systemPackages' --apply 'ps: map (p: p.name or "") ps'
jq . modules/features/opencode/home/opencode.json
jq . modules/features/pi-coding-agent/home/agent/mcp.json
nix flake check --impure
```
The build proves the Go patch compiles with nixpkgs' Vinegar 1.9.4, not that a Studio session accepts MCP connections. The runtime check needs Studio running on NIXPC with its MCP server enabled: start an agent session and confirm `roblox-studio` appears with Studio's tools.

## Child DOX Index
None.
