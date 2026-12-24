# attrs — machine-class bundles

## Purpose
Composable NixOS module bundles that group system modules + feature sets by machine class. Hosts import one `attrs` bundle plus host-specific extras, instead of listing every system module individually.

## Ownership
- `desktop/` — core desktop base: `core` + `network` + `audio` + `homeManager` + `act` + `waylandBase` + `computerUse` + `stylix` + `nautilus`, `allowUnfree = true`, shared `environment.systemPackages` (CLI tools, `obsidian`, `ffmpeg`, `tailscale`, `cachix`, `jj`, etc.; see `desktop/default.nix:42`). The two theming/file-manager features live here rather than on a host, because both desktop hosts want them and neither is host-specific.
- `gaming/` — Steam bundle (`programs.steam` + compat), `programs.gamemode`, the NIXPC-only `sober` (Roblox Player Flathub app, x86_64-only), `vinegar` (Roblox Studio via patched nixpkgs Vinegar with the `exec` command for StudioMCP), `hoard` game-save client/daemon, and `wfhelper` (pinned Warframe companion AppImage plus the host-wide ptrace sysctl its in-game features need) — imported by `NIXPC`. It also injects `homeManagerModules.gamingTools` and `homeManagerModules.bottles` (Bottles' nixpkgs multiArch FHS wrapper as a home package) through `home-manager.sharedModules`, so the bundle is the single enable switch for lutris/mangohud/gamescope/wine/winetricks/vulkan diagnostics and the Bottles prefix manager; ASAHI never imports it.
- `programming/` — system-side dev tools (HM side is `features/programming`); also injects the home-manager-only `t3code` feature (`programs.t3code`, server disabled so the desktop spawns its own backend) through `home-manager.sharedModules`, so importing the bundle is the enable switch.

## Local Contracts
- **Bundles are plain `nixosModule`s, not `moduleWithSystem`:** `desktop/default.nix:10` is intentionally plain so `pkgs` is the NixOS configured `pkgs` (honours `nixpkgs.config.allowUnfree`). `moduleWithSystem`'s `pkgs` is the raw `perSystem` set and would refuse unfree packages during eval.
- **Composition is via `self.nixosModules`:** bundles `imports = with self.nixosModules; [ core network audio homeManager … ]`.
- **`docker` comes through `act`:** `desktop → act → docker` provides the daemon. Hosts needing `mcpContainers` must not re-import `docker` (would duplicate `extraGroups`).
- **Runtimes/LSPs are not in `desktop`:** language runtimes (`jdk`, `python3`, `nodejs`, `deno`, `bun`) are per-project via `direnv` (`features/programming`); LSPs are inside `nvf`. Keeps `desktop` lean.
- **Naming:** `flake.nixosModules.<bundleName>` — `desktop`, `gaming`, `programming`.
- **`desktop` owns the nixpkgs overlay list:** `flake.overlays.herdr` (defined in `desktop/default.nix`) is applied via `nixpkgs.overlays` there, so every desktop host gets the herdr link fix without host edits. It forces lld for the herdr Rust link step because binutils 2.46 fails on the overlapping FDEs in the zig-built `libghostty-vt`; the flag goes in `env.NIX_RUSTFLAGS` (the nixpkgs rustc wrapper appends only `NIX_RUSTFLAGS`; `RUSTFLAGS` never reaches the rustc invocation for the binary). Delete the overlay once nixpkgs herdr links without it.

## Work Guidance
- New bundle: create `attrs/<name>/default.nix` exporting `flake.nixosModules.<name>`; compose from `self.nixosModules` entries.
- Prefer adding a feature to the bundle over adding it to every host — hosts should stay short (bundle + a few host-specific modules).
- Keep `desktop`'s `environment.systemPackages` sorted and commented by role when it grows.

## Verification
- `nix-instantiate --parse modules/attrs/<name>/default.nix`
- `nix eval .#nixosConfigurations.<HOST>.config.environment.systemPackages --impure` — spot-check bundle contents via host eval.
