---
type: overview
title: Quickstart
description: What this repository is, the five contracts to hold before touching anything, the cheapest orientation and verification commands, and a routing table from each kind of question to the page that answers it.
tags: [nix, dendritic, flake-parts, nixos, overview]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-3eda5d2b85501c78fc0ba02d
    resource: repo://flake.nix
  - id: openwiki-source-34f402ae0f1d9fedbb5d1c0a
    resource: repo://modules/AGENTS.md
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-5cc5365d8f31f06441eec910
    resource: repo://modules/features/fish/home/.config/fish/functions/nom-switch.fish
  - id: openwiki-source-52a11cc189a6e3225571c65b
    resource: repo://modules/features/pi-coding-agent/default.nix
  - id: openwiki-source-b7565230ee09d4b3bac1d5c7
    resource: repo://modules/features/pi-coding-agent/home/agent/.gitignore
  - id: openwiki-source-5a80c464db59cd1d5e468ccc
    resource: repo://modules/features/scheme/default.nix
  - id: openwiki-source-49357b40191329bd3e64fffb
    resource: repo://modules/hosts/AGENTS.md
  - id: openwiki-source-3a02c8cfdf0bc4108d3c61ba
    resource: repo://modules/hosts/ASAHI/asahiConfiguration.nix
  - id: openwiki-source-162d00e7b81e09a7b5413b00
    resource: repo://modules/system/core/user.nix
  - id: openwiki-source-48dcf257eb7693f2d80a6ca8
    resource: repo://modules/verify.nix
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Quickstart

`dendritic` is a dendritic-pattern master flake: it produces
`nixosConfigurations.NIXPC` (`x86_64-linux`) and `nixosConfigurations.ASAHI`
(`aarch64-linux`), and re-exports `overlays`, `packages`, `checks` and
`apps`. It replaced a `~/.config/home-manager-v3` tree.

| Host | System | Desktop | Notes |
| --- | --- | --- | --- |
| `NIXPC` | x86_64-linux | MangoWM + Dux shell | NVIDIA RTX 3050, gaming stack, the herdr daemon and its two bridges, Wayfinder Relay, pi-titler, Pi-Bolt |
| `ASAHI` | aarch64-linux | MangoWM (default) + Niri + Dux shell | Apple Silicon via `nixos-apple-silicon`, builds everything locally |

## Five contracts to hold before editing anything

**1. There is no manifest.** `flake.nix` hands `./modules` to `import-tree`, and
every `*.nix` file below it becomes a flake-parts module. A new directory is
registered by existing; a parse error anywhere breaks the whole flake; a path
containing `/_` is skipped and imported explicitly by its owner. A brand-new file
is invisible until `git add -N`, because the flake is a git source.
→ `/openwiki/architecture/dendritic-registration.md`

**2. Import is enable.** A feature is active exactly when its exported module is
in an `imports` list. There is no `enable` flag anywhere. A feature that must reach
only one host ships its home-manager half from its own NixOS module through
`home-manager.sharedModules`, so one import is the whole switch.
→ `/openwiki/architecture/feature-aspect-model.md`

**3. One colour source.** `modules/features/scheme` publishes `flake.scheme`, and
every themed feature reads `self.scheme` instead of writing a hex. GTK, Qt,
MangoWM, the terminal and the Pi TUI are the documented exception: they follow the
Dux shell's wallpaper-derived matugen palette at runtime.
→ `/openwiki/architecture/color-source-and-theming.md`

**4. Some config trees are live symlinks into this checkout.** `~/.pi`,
`~/.pi/agent`, parts of `~/.config/fish`, `~/.config/niri/config.kdl` and the omp
home tree point back here, so an edit is live without a rebuild — and the programs
reading them write runtime state into a git-owned directory. The nested
`.gitignore` files are the single list of what stays out of git, and a live
`pi-sessions/messaging/broker.sock` makes `nix eval` fail with
`has an unsupported type`.
→ `/openwiki/operations/runtime-state-and-repo-hygiene.md`

**5. `--impure` is mandatory for anything that touches a host.** Each host's first
module is `(self.lib.hardwareFromMachine "<system>")`, which imports
`/etc/nixos/hardware-configuration.nix`. Under a pure evaluation it substitutes a
placeholder root filesystem instead — evaluation still succeeds, the deploy would
be wrong.
→ `/openwiki/architecture/host-composition.md`, `/openwiki/workflows/rebuild-and-deploy.md`

## Orientation: the cheapest useful commands

```sh
# what a host evaluates to
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.system.build.toplevel.drvPath

# the colour source, in full
nix eval --impure --json .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.dank-material-shell

# which nixos-hardware profiles the registry will apply
nix eval --impure --raw .#nixosHardwareProfiles --apply builtins.attrNames
```

`config.dendritic.userName` is the login name to read in any home-manager path —
`davr` on NIXPC, `da` on ASAHI.

## Verification: climb only as far as you need

| Rung | Command | Proves |
| --- | --- | --- |
| parse | `nix-instantiate --parse <file>` | the file parses (and therefore that the flake parses) |
| eval | `nix eval .#nixosConfigurations.<HOST>.config.<option> --impure` | the option resolves to what you expect |
| artifact | read the rendered file or store path | the *content* is right |
| ladder | `nix flake check --impure` / `nix run .#verify -- --host <HOST>` | the whole tree evaluates, formats, and finds its hardware |

`nix run .#verify` is the same four gates as `nix flake check` but outside the
sandbox, which is the only place the hardware gate can see a real
`/etc/nixos/hardware-configuration.nix`. The sandboxed `verify-eval-pure` and
`verify-hardware` checks stub themselves out on purpose.
→ `/openwiki/testing/verification-ladder.md`

An eval proves an option path resolved. It does not prove a prebuilt binary
executes, a wrapper finds its interpreter, or an extension sends the right bytes —
those need `/openwiki/testing/subsystem-probes.md`.

## Deploy

```sh
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#NIXPC
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#ASAHI
```

or `nom-switch [host]` / `nh-switch [host]` from the `fish` feature, which render
the build through `nix-output-monitor`. On ASAHI, an `asahi` input bump builds the
bootchain locally and only takes effect at reboot.
→ `/openwiki/workflows/rebuild-and-deploy.md`

## Routing table

| If the question is… | Read |
| --- | --- |
| how does a file become part of the flake, and what does `parts.nix` declare | `/openwiki/architecture/dendritic-registration.md` |
| how does a host become a system, and why is `hardwareFromMachine` first | `/openwiki/architecture/host-composition.md` |
| what does "import is enable" mean in practice | `/openwiki/architecture/feature-aspect-model.md` |
| what is a bundle, and what lives in `modules/system` | `/openwiki/architecture/bundles-and-system-modules.md` |
| where does a colour come from, and why is stylix not colouring GTK | `/openwiki/architecture/color-source-and-theming.md` |
| should this input follow nixpkgs, and what does the bump PR verify | `/openwiki/architecture/flake-inputs-and-pinning.md` |
| I want to add a feature / a host / change a deploy | `/openwiki/workflows/…` |
| runtime state in git, a broken `nix eval`, a credential file | `/openwiki/operations/runtime-state-and-repo-hygiene.md` |
| the herdr daemon, the two bridges, agent panes | `/openwiki/operations/herdr-daemon-and-agent-fleet.md` |
| ports, units, `tailscale serve`, the Headroom proxy | `/openwiki/operations/local-services-and-tailnet-publishing.md` |
| pi's configuration tree, extensions, `npm/patches` | `/openwiki/integrations/pi-runtime-tree.md` |
| Pi-Bolt, its ELF rules, the herdr identity workaround | `/openwiki/integrations/pi-bolt-and-herdr-identity.md` |
| the title model on 8080 | `/openwiki/integrations/pi-titler.md` |
| funes memory, the scanner shim | `/openwiki/integrations/funes-memory.md` |
| the mobile Wayfinder queue | `/openwiki/integrations/wayfinder-dashboard.md` |
| the shell, the compositor, the compositor keys | `/openwiki/integrations/dux-shell-and-mango.md` |
| Steam, `nix-crab`, hoard, Flatpak | `/openwiki/integrations/gaming-steam-stack.md` |
| which gates run, and what each failure means | `/openwiki/testing/verification-ladder.md`, `/openwiki/testing/subsystem-probes.md` |

## Where the rules themselves live

This wiki describes the mechanics. The binding contracts are the DOX documents in
the repository: `AGENTS.md` at the root, then `modules/AGENTS.md`,
`modules/attrs/AGENTS.md`, `modules/features/AGENTS.md`, `modules/features/*/AGENTS.md`,
`modules/hosts/AGENTS.md`, `modules/system/AGENTS.md`,
`modules/system/hardware-profiles/AGENTS.md` and `.github/AGENTS.md`. Read the
nearest one before editing its subtree — a child document owns local detail, a
parent supplies repo-wide rules, and a child may not weaken DOX.
