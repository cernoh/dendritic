---
type: architecture
title: Dendritic registration and the parts tree
description: How flake.nix assembles the whole configuration with no manifest by handing ./modules to import-tree, what modules/parts.nix declares and why, and the contracts that decide whether a file becomes a module at all.
tags: [nix, flake-parts, import-tree, dendritic, registration]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-3eda5d2b85501c78fc0ba02d
    resource: repo://flake.nix
  - id: openwiki-source-34f402ae0f1d9fedbb5d1c0a
    resource: repo://modules/AGENTS.md
  - id: openwiki-source-b27fbce24aadd00a36ac738e
    resource: repo://modules/features/_template/default.nix
  - id: openwiki-source-1e4a14418eac8636f49b162d
    resource: repo://modules/features/flatpak/default.nix
  - id: openwiki-source-fbd89a513674a97ff0741147
    resource: repo://modules/features/nvf/default.nix
  - id: openwiki-source-ae6dabd7f5ab0229c252aa63
    resource: repo://modules/features/programming/default.nix
  - id: openwiki-source-591bbccfa2cb4751ab0aa0af
    resource: repo://modules/hosts/NIXPC/default.nix
  - id: openwiki-source-862e508a124d3ab33d781876
    resource: repo://modules/parts.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Dendritic registration and the parts tree

There is no manifest. `flake.nix` ends with

```nix
outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
```

so `./modules` is walked, and every `*.nix` file underneath it is imported as a
flake-parts module. A new directory becomes part of the configuration by
existing; nothing lists it. The cost is symmetric: one parse error anywhere in
that tree breaks the entire flake, not just the file.

## What import-tree skips

A path containing `/_` is not imported, which is what makes the leading
underscore a working convention for non-module files. Every such file is loaded
explicitly by the module that owns it:

| Shape | Example | Imported by |
| --- | --- | --- |
| `_languages.nix`, `_keymaps.nix` — plain attrsets, not modules | `features/nvf/_languages.nix` | `features/nvf/default.nix` via `import ./_languages.nix` |
| `_<name>.pkg.nix` — a derivation built from a pinned flake input | `features/pi-coding-agent/_codegraph-bundle.pkg.nix` | the feature's own `perSystem` |
| `_<feature>-settings.nix` — per-host machine facts | `hosts/NIXPC/_mango-settings.nix` | the host config module |
| `_link.nix` — facts shared by two halves | `system/distributed-builds/_link.nix` | `builder.nix` and `client.nix` |
| `features/_template/` — the cookiecutter | `_template/default.nix` | nothing; the `_` is why copying it and renaming is the only registration step |

`features/_template/default.nix` documents the whole companion set in its header:
the `_<name>.pkg.nix` file for a derivation from a pinned input, `home/` for
config reached through an out-of-store symlink, and the
`dendritic.<name>.*`-plus-`_<name>-settings.nix` pair for a feature that behaves
differently per machine.

## parts.nix: the plumbing every module assumes

`modules/parts.nix` is the one file whose job is flake-parts itself.

It sets `config.systems` to `x86_64-linux`, `x86_64-darwin`, `aarch64-linux` and
`aarch64-darwin`, and it declares four `options.flake.*` outputs that flake-parts
does not predeclare:

| Option | Type | Publishes |
| --- | --- | --- |
| `homeManagerModules` | `lazyAttrsOf raw` | every HM feature module |
| `fonts` | `lazyAttrsOf raw`, default `{ }` | `fonts.marathon` from `programming` |
| `flatpakPackages` | `lazyAttrsOf (listOf str)`, default `{ }` | `common`/`nixpc`/`asahi` app-id lists |
| `nixosHardwareProfiles` | `lazyAttrsOf raw`, default `{ }` | the nixos-hardware registry |

The declaration is load-bearing, not decoration. flake-parts predeclares
mergeable options for the NixOS-flavoured outputs (`flake.nixosModules` and
friends) but not for home-manager ones, and an *undeclared* output attr becomes a
unique, non-mergeable option — so two files that each define
`flake.homeManagerModules.<name>` collide with "defined multiple times". The same
reason covers values a feature publishes for another feature to read
(`flake.fonts.marathon`, `flake.flatpakPackages`, `flake.scheme`).

`parts.nix` also sets `config.debug = true`, which exposes the flake-parts option
trees (`debug.options`, `currentSystem.options`). nil evaluates this flake
directly, so `flake.*` and per-system option completion depend on it; the
outputs are pure eval results and add no build step. The formatter is
`perSystem.formatter = pkgs.nixfmt` — nixfmt 1.x *is* the RFC-style formatter, and
the retired `nixfmt-rfc-style` alias prints a deprecation warning on every eval.

## The contracts that decide whether a module works

**`self` inside an exported module is not the flake-parts closure.** Writing

```nix
flake.nixosModules.foo = { self, pkgs, ... }: { imports = [ self.nixosModules.bar ]; }
```

shadows the outer closure with the module system's `self` and evaluates to
`infinite recursion encountered`. A module declares only what it really needs
(`{ pkgs, lib, ... }`) and lets `self` be captured from the file's own
flake-parts lambda, the way `features/flatpak/default.nix` does with
`{ inputs, self, ... }:`.

**An untracked module is invisible.** The flake is a git source, so a brand-new
`features/<name>/default.nix` does not appear in `self.nixosModules` until git
knows about it — `git add -N` is enough. The symptom is
`attribute '<name>' missing` on an eval that should work.

**Custom outputs belong at the part's top level, never inside `perSystem`.**
`perSystem` only knows flake-parts' predeclared per-system outputs, so a
`flake.fonts` or `flake.flatpakPackages` definition written there does not exist.

**Publish names, not derivations.** `flake.fonts.marathon` holds the four family
names (`oswald`, `jetbrains-mono`, `orbitron`, `source-serif`) and consumers do
`map (name: pkgs.${name}) self.fonts.marathon`. A derivation in that attr would
capture one system's `pkgs` and be wrong in every other system's closure.

**`nixosModules` is the value layer.** Features export
`flake.nixosModules.<name>` / `flake.homeManagerModules.<name>` and hosts,
bundles and other features compose them by name through `self.nixosModules.<name>`
and `self.homeManagerModules.<name>` — never by relative path, because
import-tree has already imported every top-level module.

## Consequences a reader should expect

- The flake evaluates impurely by design: `nix flake check --impure` and
  `nix run .#verify` are required because `hardwareFromMachine` reads
  `/etc/nixos/hardware-configuration.nix`, and a live socket under the tree (the
  pi messaging broker) makes a plain `path:` fetch fail with
  `file '…/broker.sock' has an unsupported type`.
- `flake.nix:nixConfig` and `modules/system/core/nix-settings.nix` carry the same
  substituter and public-key lists and must stay in sync by hand; nothing
  enforces it.
- The four systems in `config.systems` are what `perSystem`-defined packages
  exist for. A package with no build for a listed system (libghostty-vt on
  `x86_64-darwin`) is offered conditionally through `lib.optionalAttrs` rather
  than removed.
