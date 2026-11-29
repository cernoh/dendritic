---
type: architecture
title: The feature aspect model
description: The one rule that governs modules/features — a feature is active exactly when its exported flake-parts module is in an imports list — and the scoping, publishing and documentation boundaries that follow from it.
tags: [nix, flake-parts, dendritic, features, nixos-modules]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-b27fbce24aadd00a36ac738e
    resource: repo://modules/features/_template/default.nix
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-2d6b106ed13ed4cd9783980b
    resource: repo://modules/features/dux/default.nix
  - id: openwiki-source-66fddfc67d5023d3126ccea7
    resource: repo://modules/features/fish/default.nix
  - id: openwiki-source-85d3cdb9780c9d4d0c7f0dd2
    resource: repo://modules/features/herdr-web-ui/default.nix
  - id: openwiki-source-503dec22be5de40884ddca5f
    resource: repo://modules/features/herdr-web/default.nix
  - id: openwiki-source-0526cf4b4b9a88f494be2156
    resource: repo://modules/features/herdr/default.nix
  - id: openwiki-source-01560466c7110f4b24314a7c
    resource: repo://modules/features/mango/default.nix
  - id: openwiki-source-ae6dabd7f5ab0229c252aa63
    resource: repo://modules/features/programming/default.nix
  - id: openwiki-source-862e508a124d3ab33d781876
    resource: repo://modules/parts.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The feature aspect model

`modules/features/AGENTS.md` states the governing rule in five words: **import =
enable**. There is no feature-defines-its-own-flag pattern anywhere in this tree.
A feature is active because its exported `flake-parts` module is in somebody's
`imports` list, and inactive because it is not. A directory that exists but whose
module nobody imports contributes nothing to any configuration — it is still
built and exported, it just reaches no host.

## Which module flavour a feature exports

The scope of the thing decides the output:

| Scope | Output | Example |
| --- | --- | --- |
| daemon, `environment.systemPackages`, a NixOS option | `flake.nixosModules.<name>` | `herdr-web`, `diskHealth` |
| dotfiles, `programs.*`, a user unit | `flake.homeManagerModules.<name>` | `fish`, `nvf` |
| both | both outputs from one file | `stylix`, `flatpak` |
| a bundle of the suite | one output per file in the directory, plus a bundle output | `dux` → `dms`, `dms-greeter`, `dsearch`, `dcalendar` |

`import-tree` registers each `*.nix` file separately, so a directory may export
several modules and a host may still import one piece alone. Names are derived
from the export, not the directory: `features/dux/greeter.nix` exports
`flake.nixosModules.dms-greeter`, because that is the upstream option namespace it
configures.

## A host-scoped feature carries its own home-manager half

The most consequential consequence of "import = enable" is what happens to a
feature that has both a system half and a user half but should only exist on one
host. Listing the user half in `system/home-manager`'s all-host set would put its
service and its derivation closure into every host's system — which is exactly
what happened to the two herdr bridges.

The pattern that avoids it: the feature's **NixOS** module injects the matching
home-manager module through `home-manager.sharedModules`, so importing the NixOS
module is the whole enable switch and the other host never sees the service, the
package, or the closure.

`features/herdr/default.nix` is the clearest example, because its daemon has no
NixOS half at all:

```nix
flake.nixosModules.herdr = _: {
  config.home-manager.sharedModules = [ self.homeManagerModules.herdr ];
};
```

The exported NixOS module exists only to hand over the user module. `herdr-web`,
`herdr-web-ui` and `wayfinder-dashboard` use the same shape with real system
content beside it (the tailnet publishing unit), and gate their assertions with
`lib.optionals cfg.tailscaleServe.enable [ … ]` so that importing the module
alone does not demand that `services.tailscale` is enabled on that host.

Two supporting contracts follow from the same reasoning:

**A user-scoped service carries an explicit `PATH`.** `systemd.user.services.*`
starts with systemd's compiled-in search path, which excludes
`/run/current-system/sw/bin`. `herdr` declares `git`, `curl` and `coreutils` in
its `Service.Environment` through `lib.makeBinPath`; `herdr-web` adds `herdr`,
`zoxide`, `find` and `ss`; `wayfinder-dashboard` adds `gh`, `herdr` and Pi. The
`herdr` case is the cautionary one: the daemon was originally spawned by whichever
client attached first, and a daemon without `git` on `PATH` fails every
`herdr worktree` operation with `No such file or directory (os error 2)`.

**A loopback service reaches the tailnet through an opt-in option.** Each bridge
declares `services.<name>.tailscaleServe` on its NixOS module and reads the port
and bind address back from the home-manager service, so a change cannot make the
proxy and the listener disagree. The unit is a oneshot (`tailscale serve --bg`
writes the mapping, `ExecStop` removes it with `tailscale serve --https=<port>
off`), and each bridge keeps its own loopback/tailnet port pair — 7930/17930,
7317/17317, 8787/18787 — published independently.

## Machine facts arrive as options, not as forks

A feature that exists on both hosts but behaves differently per machine declares a
`dendritic.<feature>` option set, and each host assigns it from its own
`hosts/<HOST>/_<feature>-settings.nix`. `mango` is the reference: it declares
`dendritic.mango.{monitorRule,extraEnv,extraBinds,gaps,borderWidth,xkbRulesLayout}`.
An undeclared key in a host's `_<feature>-settings.nix` is a hard eval error, not
a warning, which is what keeps the two files honest. A module that declares
`options` must put its configuration under an explicit `config` attribute, because
`imports` stays a module key at the top level.

A shell's compositor keys are the inverse case: `features/mango` names no
application and opens its `bind` list through `dendritic.mango.extraBinds`, and
each shell feature advertises its own keys. Keys are exclusive — a duplicate fails
`mango -c -p`, which is the build.

## Live-editable config is an out-of-store symlink

`fish`, `ghostty`, `niri`, `nvf`, `omp`, `opencode`, `pi-coding-agent` and
`noctalia` link their config trees back into this checkout with
`mkOutOfStoreSymlink`, so an edit in the repo is live without a rebuild. Two
consequences are contract, not detail:

- A shell startup hook must name its binary, never a store path. Nothing
  re-renders an out-of-store symlink on a switch, so a baked `/nix/store/…` in a
  ported `direnv hook fish` line survives only until that closure is collected —
  and then kills every shell at startup.
- Because the agent trees (`features/omp/home`,
  `features/pi-coding-agent/home/agent`) are linked the same way, each carries a
  nested `.gitignore` that is the single list of runtime paths which must never be
  committed.

## Publishing a reusable value

A feature that another feature must read publishes the value at its part's **top
level**, as data:

- `self.scheme` from `features/scheme` — the whole palette and its derived
  documents.
- `self.fonts.marathon` from `features/programming` — four package **names**
  (`oswald`, `jetbrains-mono`, `orbitron`, `source-serif`), consumed as
  `map (name: pkgs.${name}) self.fonts.marathon`.
- `flake.flatpakPackages` from `features/flatpak` — the per-host app-id lists.

Three rules make that work. The output must be declared in `parts.nix` as
`options.flake.<name>`, because an undeclared output attr is unique and
non-mergeable. It cannot be set from inside `perSystem`, whose option set holds
only flake-parts' predeclared outputs, so a custom attr there fails with
``option `perSystem.<sys>.fonts' does not exist`` even when declared. And
per-system content is published as names rather than derivations, so the value
never captures one system's `pkgs`.

## The boundaries that decide whether a feature needs a child document

`modules/features/AGENTS.md` is the table of contents: one bullet per feature whose
reasoning does not fit in the module header, plus a `Child DOX Index` line for
each feature that owns its own `AGENTS.md`.

A child document appears when the directory owns contracts a reader would otherwise
have to rediscover — `dux/` (upstream option names, the `package` default, the
runtime-theming chain), `fish/` (the `mkForce`'d out-of-store config and the
binaries its hooks run), `funes/` (the pinned binary plus the two companions it
cannot work without), `hoard/`, `nix-crab/`, `noctalia/`, `nixpc-desktop/`, `omp/`,
`pi-coding-agent/`, `pi-bolt/`, `pi-titler/`, `wayfinder-dashboard/`,
`computer-use/`.

Most features carry no `AGENTS.md` at all: `herdr`, `mango`, `scheme`, `stylix`,
`ghostty`, `flatpak`, `niri`, `nvf`, `programming` and the rest keep their
reasoning in `AGENTS.md`'s feature bullets and their own module headers, which is
the intended shape and not an omission.

A directory with no `*.nix` file contributes no module at all, because import-tree
imports files rather than directories. The Steam stack is not an example of a
feature directory in use either way: it lives in `features/nix-crab/`, because a
package option has exactly one owner and nix-crab owns `programs.steam`.
