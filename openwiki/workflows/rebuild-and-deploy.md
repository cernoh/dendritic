---
type: workflow
title: Rebuild and deploy
description: How a change reaches a machine — the exact nixos-rebuild invocation, why --impure is mandatory, the three helper functions (nom-switch, nh-switch, nixpc-switch), the hardware-configuration.nix boundary that keeps root and boot out of the repo, and what the ASAHI bootchain costs on every bump.
tags: [nix, workflow, deploy, nixos-rebuild, asahi, rescue]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-ded9d6213b28e10174fc5754
    resource: repo://modules/features/fish/home/.config/fish/functions/nh-switch.fish
  - id: openwiki-source-5cc5365d8f31f06441eec910
    resource: repo://modules/features/fish/home/.config/fish/functions/nom-switch.fish
  - id: openwiki-source-49357b40191329bd3e64fffb
    resource: repo://modules/hosts/AGENTS.md
  - id: openwiki-source-3a02c8cfdf0bc4108d3c61ba
    resource: repo://modules/hosts/ASAHI/asahiConfiguration.nix
  - id: openwiki-source-e276b4caec88a1a06a8ee3dd
    resource: repo://modules/hosts/ASAHI/RESCUE.md
  - id: openwiki-source-5c3f0cc33609cbaed45f1238
    resource: repo://modules/system/core/boot.nix
  - id: openwiki-source-d1b4730ef8d0fd5363c52092
    resource: repo://modules/system/core/default.nix
  - id: openwiki-source-c278c0f7d45f488c94ac0b26
    resource: repo://modules/system/core/nix-settings.nix
  - id: openwiki-source-af0ebe924a8b106438cc646b
    resource: repo://modules/system/drivers/asahi.nix
  - id: openwiki-source-23775c3de52f3ab95a13cb8b
    resource: repo://README.md
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Rebuild and deploy

## The command

```sh
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#NIXPC
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#ASAHI
```

`NH_FLAKE` is not set in every shell, so the flake path is passed explicitly.

**`--impure` is not optional.** Every host's first module is
`(self.lib.hardwareFromMachine "<system>")`, which imports
`/etc/nixos/hardware-configuration.nix` — the file that supplies the real
`fileSystems."/"` by-uuid, the swap devices and the machine's
`nixpkgs.hostPlatform`. Under a pure evaluation that file is not consumed, the
placeholder branch wins, and you switch to a generation whose root filesystem is
`/dev/disk/by-label/nixos`. Nothing warns you at the switch; the failure appears
at the next boot.

The consequence is the boundary this repo is built around: **root and boot come
from the machine, never from the repository.** `modules/system/core` deliberately
does not import the hardware file — hosts wire it themselves through
`hardwareFromMachine`, and off-machine (CI, the other host, a sandbox) the same
function substitutes a placeholder root filesystem and raises a `warnings` entry.
Evaluation still succeeds; deployment only happens from the machine.

## The three helpers

`features/fish` ships three functions in
`modules/features/fish/home/.config/fish/functions/`.

### `nom-switch [host]` — the same switch through nix-output-monitor

```fish
nom-switch          # the local host
nom-switch ASAHI    # a named host
```

Four details in that function are load-bearing:

- `|&`, not `|`. nix writes its internal-json log to **stderr** and nom reads it
  from there; without the `&` nom sees nothing.
- The pipeline ends in nom, so the rebuild's exit status is `$pipestatus[1]`,
  never `$status`.
- `sudo -v` is primed first, because sudo's password prompt goes to stderr, which
  the pipe captures — an unprimed prompt would hang invisibly.
- A `nix run nixpkgs#nix-output-monitor --` fallback covers the first switch after
  the function becomes live, when `nom` is not yet on `PATH`.

### `nh-switch [host] [extra args]` — via `nh os switch`

```fish
nh-switch            # this machine
nh-switch NIXPC --dry
nh-switch ASAHI -- --update
```

`nh` is a thin wrapper over `nix build` of
`.#nixosConfigurations.<HOST>.config.system.build.toplevel` plus activation, and
it never looks inside the flake, so the flake-parts layout is irrelevant to it.
What it does **not** do is add `--impure`, which is why the function passes it.

Three further rules from the function's own header:

- It checks `$repo/modules/hosts/$host` exists before evaluating, because a typo
  otherwise costs a multi-minute evaluation before it fails. Tab completion comes
  from the same directory, so a new host needs no edit here.
- It runs as the normal user, **never under `sudo`**: `nh` elevates only for the
  activation step and panics when run as root unless given
  `--bypass-root-check`. `sudo -v` is primed instead, and skipped entirely for
  `--dry`/`-n` so a dry run stays unattended.
- A leading `--` in the extra arguments is stripped, because `nh` forwards a
  literal `--` plus what follows to `nix build` as `EXTRA_ARGS`, where a
  pass-through `--dry` fails deep in the build instead of at the nh layer.

### `nixpc-switch` — the plain invocation

`nixpc-switch` is the two-line function: `cd ~/.config/dendritic` then
`sudo nixos-rebuild switch --impure --flake .#NIXPC`. It exists for the case where
nom and nh are both unwanted.

## Before the switch

`nix run .#verify -- --host <HOST>` is the pre-deploy gate, and on the machine it
is the only place the hardware gate is real: it asserts that `config.warnings` is
empty, that the root device is not the placeholder, and that
`nixpkgs.hostPlatform.system` matches the host. See
`/openwiki/testing/verification-ladder.md`.

Two churn sources are worth checking before a long build:

- A **live `pi-sessions/messaging/broker.sock`** makes the flake source copy fail
  with `has an unsupported type`. Evaluate with
  `git+file:///home/davr/.config/dendritic` instead, or stop the broker.
  See `/openwiki/operations/runtime-state-and-repo-hygiene.md`.
- An **unpushed working tree** is not an error but is a hazard: the flake copies
  tracked files, so an untracked new module is invisible and the switch silently
  builds the old configuration.

## What ASAHI costs

**ASAHI builds everything locally, by force.** `asahiConfiguration.nix` sets
`nix.buildMachines` and `nix.settings.builders` to empty with `lib.mkForce`; the
distributed link's client half is retired. The Mac already advertises
`big-parallel` through nixpkgs' default `nix.settings.system-features`, which is
the only feature gate that mattered, so `linux-asahi` / `uboot-asahi` / `m1n1`
build on the Mac whether or not NIXPC exists.

**The bootchain is uncached.** `nixos-apple-silicon.cachix.org` covers most of
that host's packages but publishes no cache for the kernel, U-Boot or m1n1, so
every `asahi` input bump rebuilds roughly four heavy derivations on the machine.
Plan for it rather than being surprised by it.

**A bootchain bump only takes effect at reboot.** The switch writes the new
payload to the ESP; the running kernel stays. `drivers/asahi.nix` flags
`/run/reboot-required`, and ASAHI runs a one-shot
`systemd.user.services.asahi-reboot-notify` at graphical login that surfaces it
with `notify-send --urgency critical`. Related stateVersion detail: ASAHI's
`system.stateVersion` is `25.11` while the shared default is `25.05`, because
stateVersion must never move backwards.

### Recovering a bad bootchain

`modules/hosts/ASAHI/RESCUE.md` is the runbook. Two facts from it are worth
knowing before you need it:

- The **ESP payload is only reinstalled by a `switch`**, never by
  `nixos-rebuild --rollback` or by picking an older generation in systemd-boot.
  So after a rollback you still have to run
  `sudo /run/current-system/bin/switch-to-configuration switch` from the
  generation you want, and only then reboot.
- `modules/system/core/boot.nix` pins `efi.canTouchEfiVariables = false` on
  aarch64, because U-Boot does not implement EFI variable writes. The chain
  (m1n1 stage 1 → U-Boot → stage 2 on the ESP) is managed by the asahi tooling,
  not by `bootctl`.

## NIXPC specifics

The x86 host has no bootchain ceremony, but two facts shape its switches:

- `boot.loader.systemd-boot.configurationLimit` is not constrained the way
  ASAHI's is (3, because a 477 M ESP filled after six 352 M generations and
  blocked a switch with ENOSPC).
- A `~/Downloads` symlink to a data disk needs the real directory removed first —
  home-manager will not clobber it — and on an absent disk it dangles on purpose,
  so downloads fail loudly instead of refilling `/`.

## After the switch

- `systemctl --user status headroom-proxy` and `curl -fsS
  http://127.0.0.1:8788/readyz` — a dead proxy presents as a dead agent, not as a
  Headroom error.
- `herdr agent list` — the daemon should be answering; a pane stuck `blocked`
  while working is the herdr identity problem, not a daemon problem.
- `sudo tailscale up` once per machine after the first switch that includes the
  tailscale module, and enable Serve once in a browser before any
  `tailscaleServe` oneshot can succeed.

## Rolling back

```sh
sudo nixos-rebuild --rollback --impure --flake ~/.config/dendritic#<HOST>
```

On NIXPC that is complete. On ASAHI it is not, for the bootloader reason above.
Note also that a rollback target is only available while its store paths survive
GC — `programs.nh.clean.extraArgs` keeps 5 generations and 14 days, and anything
collected is recompiled from source on the way back.
