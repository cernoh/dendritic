---
type: workflow
title: Adding a feature
description: The end-to-end recipe for a new modules/features directory — copy the template, rename, export the right module flavour, keep derivations and data behind the underscore, symlink live config out of store, import it from a real consumer, add the table rows, and run the rungs that prove it.
tags: [nix, workflow, features, dendritic, template]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-8037e2358a2c4f9b2c722a11
    resource: repo://AGENTS.md
  - id: openwiki-source-34f402ae0f1d9fedbb5d1c0a
    resource: repo://modules/AGENTS.md
  - id: openwiki-source-3159b00315fe7d66005a40db
    resource: repo://modules/features/_template/AGENTS.md
  - id: openwiki-source-b27fbce24aadd00a36ac738e
    resource: repo://modules/features/_template/default.nix
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-0526cf4b4b9a88f494be2156
    resource: repo://modules/features/herdr/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Adding a feature

The rule this recipe serves is one line from `modules/features/AGENTS.md`: a
feature is active exactly when its exported module is in an `imports` list. So a
new feature is three things — a directory, at least one exported module, and an
import line somewhere that actually reaches a host.

## 1. Copy the template and rename it

```sh
cp -r modules/features/_template modules/features/<name>
```

The leading `_` is why `import-tree` skips `_template`, so **the rename is the
only step that registers the file**. `_template/default.nix` says the same thing
in its header, and it is a four-file scaffold: a `default.nix` skeleton, an
`AGENTS.md` scaffold, both module halves stubbed, and a `let name = "<name>"` binding
that is meant to be the single definition of the name in exports, option prefixes
and any `~/.config/<name>` path.

Inside `default.nix`, replace `<name>` everywhere and delete the half you do not
need:

```nix
flake.homeManagerModules.${name} = { pkgs, lib, config, ... }: { … };   # delete for a system-only feature
flake.nixosModules.${name} = moduleWithSystem ({ self', pkgs, ... }: { … });  # delete for a user-level feature
```

## 2. Pick the module flavour by scope

| What the feature is | Export |
| --- | --- |
| a daemon, `environment.systemPackages`, a NixOS option | `flake.nixosModules.<name>` |
| dotfiles, `programs.*`, a user unit | `flake.homeManagerModules.<name>` |
| both, and only one host should get it | `flake.nixosModules.<name>` that injects the HM half through `home-manager.sharedModules` |

`moduleWithSystem` is only needed when the module reaches this repo's own
per-system packages (`self'.packages.<name>`, `inputs'.<x>`); its `pkgs` is the
raw per-system set, so a module that needs the *configured* NixOS `pkgs` (for
`allowUnfree`, for example) should be plain.

The third row is the shape to reach for when the feature must not reach both
hosts. `herdr` is the minimal version — a NixOS module whose whole body is
`config.home-manager.sharedModules = [ self.homeManagerModules.herdr ];`.

## 3. Keep non-module files behind the underscore

`import-tree` imports every `*.nix` file, so anything that is not a module is
named `_…` and imported explicitly:

| File | Purpose |
| --- | --- |
| `_<name>.pkg.nix` | a derivation from a pinned flake input; `default.nix` `callPackage`s it and exposes it as `perSystem.packages.<name>` |
| `_languages.nix`, `_keymaps.nix` | plain attrsets consumed by the feature's own module |
| `_<feature>-settings.nix` (in a host) | per-machine facts assigned to the feature's `dendritic.<name>` options |

Pinned input in `flake.nix`, derivation in `_<name>.pkg.nix`, `perSystem` in
`default.nix`:

```nix
perSystem = { pkgs, ... }: {
  packages.<name> = import ./_<name>.pkg.nix { inherit pkgs; src = inputs.<input>; };
};
```

Two hazards specific to a prebuilt binary live in
`_funes.pkg.nix` and `_pi-bolt.pkg.nix` — read those before packaging one, because
"the build succeeded" does not mean the binary executes.

## 4. Symlink live-editable config instead of copying it

Config the user edits must stay in the checkout:

```nix
xdg.configFile."<app>".source =
  config.lib.file.mkOutOfStoreSymlink
    "${self}/modules/features/${name}/home";
```

The consequences are already load-bearing elsewhere in this repo, so plan for them
at creation time:

- A shell startup hook in that config must name its binary, never a store path —
  nothing re-renders an out-of-store symlink on a switch.
- If the app writes runtime state, the feature's `home/` needs its own
  `.gitignore`, because the target is a git-owned directory. See
  `/openwiki/operations/runtime-state-and-repo-hygiene.md`.
- If the config is a static file that cannot read nix values (a `config.kdl`, a
  Luau plugin), it keeps a copy of any palette and names the source file to sync.

## 5. Import it from the best-fitting consumer, never inline it

The import line is the enable switch, so it belongs in the narrowest consumer that
should have the feature:

| Consumer | Use when |
| --- | --- |
| `modules/attrs/<bundle>` | every machine of that class wants it (`desktop`, `gaming`, `programming`) |
| `modules/system/<concern>` | it is part of a cross-host concern another module already owns (e.g. `audio` imports `easyeffects`) |
| `modules/hosts/<HOST>/default.nix` | only that machine should have it |
| another feature's `imports` | the two are inseparable (`nvf` imports `leetcode`) |

Never inline a feature into an existing module or host preset: the dendritic rule
in `modules/features/AGENTS.md` requires its own folder, its own `default.nix`,
and a link from a real consumer.

If the feature behaves differently per machine, declare `dendritic.<name>.*`
options and let each host assign them from `_<name>-settings.nix`; an undeclared
key there is a hard eval error, which is the point.

## 6. Add the register rows

Three places record a feature, and a change that touches only some of them is
incomplete:

- `modules/features/AGENTS.md` — the **Feature table** bullet, and a bullet of
  its own if the feature has reasoning that does not fit in a module header.
- `README.md` — the **Features** table, one row: `| <name> | what importing it
  enables |`.
- `modules/features/<name>/AGENTS.md` — only when the directory owns contracts of
  its own; a copy of the parent's rules goes stale the moment one of them changes.
  When you add one, also add its line to the parent's **Child DOX Index**.

## 7. Prove it

Each rung answers a different question, and the first one is nearly free:

```sh
nix-instantiate --parse modules/features/<name>/default.nix
git add -N modules/features/<name>          # otherwise the module is invisible to eval
nix eval .#nixosConfigurations.NIXPC.config.<option> --impure
nix run .#verify -- --host NIXPC
```

Three failure modes have a specific meaning:

- `attribute '<name>' missing` on an eval that should work means the file is not
  tracked yet — the flake is a git source, so an untracked module does not exist.
- `infinite recursion encountered` means an exported module declared `self` as a
  lambda argument, shadowing the flake-parts closure.
- `option 'perSystem.<sys>.<x>' does not exist` means a custom flake output was
  defined inside `perSystem` instead of at the part's top level.

If the feature touches the pi extension set, also run
`npm run patch:check` in `modules/features/pi-coding-agent/home/agent/npm` — a
dependency-adding install can finish without the root `postinstall`, leaving every
local patch unapplied.

An eval proves the option path resolved and the host still builds; it does not
prove a service starts, a prebuilt binary executes, or a bridge binds. Those need
the probes in `/openwiki/testing/subsystem-probes.md`.

## Worked shape of a minimal feature

A system-only feature that installs one package from a pinned input and runs a
user service:

```
modules/features/<name>/
  default.nix            # perSystem.packages.<name> + flake.nixosModules.<name>
  _<name>.pkg.nix        # the pinned derivation (skipped by import-tree)
```

with `default.nix` exporting a `moduleWithSystem` NixOS module that puts
`self'.packages.<name>` in `environment.systemPackages` and declares a
`systemd.user.services.<name>` carrying an explicit
`Service.Environment.PATH` — systemd's compiled-in path has none of the binaries a
user service runs.
