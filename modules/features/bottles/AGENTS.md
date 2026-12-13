# bottles — Bottles Wineprefix manager on NIXPC

## Purpose

Installs [Bottles](https://usebottles.com/) (the Wineprefix manager for
non-Steam Windows games/apps) from nixpkgs. The `gaming` bundle injects
this home-manager module through `home-manager.sharedModules` beside
`gamingTools`; NIXPC imports `gaming`, ASAHI does not, so importing that
bundle is the only enable switch (`../AGENTS.md`). A GUI app the user
launches — no daemon, no system option, no Nix-owned config.

## Ownership

- `default.nix` — the home-manager module (`home.packages = [ pkgs.bottles ]`)
  and the rationale for the nixpkgs channel. Nothing else.

## Local Contracts

- **nixpkgs is the install channel; there is no pin to bump.** `pkgs.bottles`
  in this host's nixpkgs (67.7 in the NIXPC closure when this feature
  landed) is a `buildFHSEnv`
  wrapper with `multiArch = true` around `bottles-unwrapped`, including the
  vkBasalt/lsfg-vk toggle libraries upstream ships. That wrapper already
  gives Bottles the 32-bit Wine libraries it needs, so the AppImage/flatpak
  repack pattern used by `wfhelper`/`helium` would duplicate it. Do not add
  a `_bottles.pkg.nix`, a flake input, or an overlay, and do not re-export
  the package as `self.packages.bottles` — the name is nixpkgs' own, and a
  same-named package elsewhere is a different app (`hoard` in
  `../AGENTS.md`). Currency is the host's nixpkgs: after a nixpkgs bump,
  confirm `bottles` still builds before trusting it.
- **NIXPC only, by the bundle, not by the package.** nixpkgs builds
  `bottles` on more than x86_64-linux, but Wine gaming is this host's
  concern: the feature reaches a host only through `attrs/gaming`'s
  home-manager injection, and ASAHI never imports `gaming`. Do not "fix"
  that by also listing the module in the all-host HM set.
- **No Nix-owned state or config.** Prefixes, runners/components Bottles
  downloads, and its settings live in the user's home (prefixes under
  `~/.local/share/bottles`) and are created/rewritten by the app at
  runtime. No `home.file`, no `xdg.configFile`, no out-of-store symlink —
  a store-owned config would fight the app's own writes, the same reason
  every config-owning switch stays off for `nix-crab` (see the `nix-crab`
  bullet in `../AGENTS.md`). Wine/winetricks/proton prerequisites the
  `gaming` bundle already provides stay theirs (`gaming-tools`,
  `nix-crab`); Bottles' own runner downloads are a user action in the GUI.

## Work Guidance

- Install changes are nixpkgs lock bumps, not edits here — this file
  should stay a one-package `home.packages` list. If a future Bottles
  genuinely needs a setting pinned, declare it as an option per
  `../AGENTS.md` ("Declare tunable knobs as options") rather than
  hard-coding a config file the app rewrites.
- Do not run any Bottles self-install/upgrade path outside Nix; the
  experimental Flatpak is refused for the same reason as in `../AGENTS.md`'s
  `flatpak` bullet (the remote/arch matrix is not this host's channel).
- The cited version is the host closure's, verified with
  `nix eval --impure --raw '.#nixosConfigurations.NIXPC.pkgs.bottles.version'`
  — do not assume the `flake.lock` nixpkgs node is what the host eval
  resolves (at landing they disagreed: lock node standalone 67.4, host
  closure 67.7).

## Verification

```sh
nix-instantiate --parse modules/features/bottles/default.nix
nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.packages' \
  --apply 'ps: builtins.filter (p: (p.pname or p.name or "") == "bottles") ps'
nix eval --impure --json '.#nixosConfigurations.ASAHI.config.home-manager.users.da.home.packages' \
  --apply 'ps: builtins.filter (p: (p.pname or p.name or "") == "bottles") ps'  # must be [ ]
nix flake check --impure
```

The evals prove `bottles` is in NIXPC's home-manager closure and absent
from ASAHI's; the parse and flake check prove the module and the host
still evaluate. Nothing here proves the GUI launches or a prefix runs a
game — those need a running session on NIXPC.

## Child DOX Index

None.
