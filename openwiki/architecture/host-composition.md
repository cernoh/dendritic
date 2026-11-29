---
type: architecture
title: Host composition
description: How each host preset assembles one concrete nixosSystem — the hardwareFromMachine gate first, the desktop bundle as the shared base, per-host deltas, and the nixos-hardware list spliced onto the module list — and how NIXPC and ASAHI actually differ.
tags: [nix, nixos, hosts, nixpc, asahi, composition]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-49357b40191329bd3e64fffb
    resource: repo://modules/hosts/AGENTS.md
  - id: openwiki-source-65f4f34f430af614b5f275db
    resource: repo://modules/hosts/ASAHI/_hardware-profiles-settings.nix
  - id: openwiki-source-3a02c8cfdf0bc4108d3c61ba
    resource: repo://modules/hosts/ASAHI/asahiConfiguration.nix
  - id: openwiki-source-8410f7b39e03c8a9a2270267
    resource: repo://modules/hosts/ASAHI/default.nix
  - id: openwiki-source-591bbccfa2cb4751ab0aa0af
    resource: repo://modules/hosts/NIXPC/default.nix
  - id: openwiki-source-611d50ca23fc189d7554d361
    resource: repo://modules/hosts/NIXPC/nixpcConfiguration.nix
  - id: openwiki-source-d1b4730ef8d0fd5363c52092
    resource: repo://modules/system/core/default.nix
  - id: openwiki-source-162d00e7b81e09a7b5413b00
    resource: repo://modules/system/core/user.nix
  - id: openwiki-source-c66d6a82f0eb773fb72e282b
    resource: repo://modules/system/drivers/nvidia.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Host composition

`modules/hosts/<HOST>/default.nix` produces exactly one
`flake.nixosConfigurations.<HOST>` by calling `inputs.nixpkgs.lib.nixosSystem`
with a `system` and a `modules` list. There are two hosts: `NIXPC`
(`x86_64-linux`, NVIDIA, two monitors) and `ASAHI` (`aarch64-linux`, Apple
Silicon, one HiDPI panel).

The shape of both files is identical, and the order matters:

```nix
modules = with self.nixosModules; [
  (self.lib.hardwareFromMachine "<system>")   # 1. machine facts, or a placeholder
  desktop                                     # 2. the shared base
  <hostConfiguration>                         # 3. this host's system config
  <bundles and features>                      # 4. per-host deltas
] ++ hardwareProfiles;                        # 5. spliced nixos-hardware profiles
```

## 1. The hardware gate comes first

`(self.lib.hardwareFromMachine "<system>")` is defined in `system/core` and is
consumed only here. On the native machine it imports
`/etc/nixos/hardware-configuration.nix`, which supplies the real
`fileSystems."/"` by-uuid and the machine's `nixpkgs.hostPlatform`. Everywhere
else — CI, the other host, a sandbox — it substitutes a placeholder ext4 root and
raises a `warnings` entry explaining which branch was taken. That gate is why
evaluating ASAHI from NIXPC does not leak `x86_64-linux` into ASAHI's
`hostPlatform`.

## 2. The shared base

Both hosts import `desktop` from `attrs/desktop`, which itself composes `core`,
`network`, `audio`, `homeManager`, `act`, `waylandBase`, `computerUse`, `stylix`
and `nautilus`, sets `nixpkgs.config.allowUnfree = true`, applies the `herdr`
link overlay, and carries one shared `environment.systemPackages` list. `stylix`
and `nautilus` live in the bundle because neither is host-specific.

## 3–4. What each host actually adds

### NIXPC

System modules, in file order: `nixpcConfiguration`, `bootvine`,
`nixpcDesktop`, `nvidiaDrivers`, `diskHealth`, `gaming`, `flatpakNixpc`,
`programming`, `mango`, `wayland`, `dux`, `ghostty`, `tailscale`, `remoteBuilder`,
`herdr`, `herdr-web` (+ `services.herdr-web.tailscaleServe.enable = true`),
`herdr-web-ui` (+ `services.herdr-web-ui.tailscaleServe.enable = true`),
`mcpContainers`, `paseo`, `wayfinder-dashboard`
(+ `services.wayfinder-dashboard.tailscaleServe.enable = true`), `pi-titler`,
`pi-bolt`, `ghidra`, `wheel`.

`nixpcConfiguration.nix` holds the machine facts: `boot.kernelPackages =
pkgs.linuxPackages_latest`, `hardware.nvidia.package =
config.boot.kernelPackages.nvidiaPackages.latest`, `boot.binfmt.emulatedSystems =
[ "aarch64-linux" ]`, btrfs support, the SATA data-disk mounts pinned by
`/dev/disk/by-id` WWN paths, and the host's home-manager additions (`dux`,
`ghostty`, `nixpcDesktop`, `brave`, `prismlauncher`, `easyeffects`, `vesktop`).

The NVIDIA **package** choice is here and not in `system/drivers/nvidia.nix` on
purpose: the cross-host aspect assigns no package at all, so a host without a line
of its own still gets whatever nixpkgs calls production, and NIXPC's choice stays
visible where its other machine facts live. `latest` is a compound
(`selectHighestVersion production new_feature`), so it re-points when the flake's
nixpkgs advances `new_feature`.

### ASAHI

System modules: `asahiConfiguration`, `bootvine`, `asahiPlatform`, `widevine`,
`niri`, `mango`, `wayland`, `dux`, `ghostty`, `programming`, `watt`, `timeSync`,
`tailscale`, `flatpakAsahi`, `obs`, then an inline module setting
`services.xserver.xkb = { layout = "gb"; variant = "mac"; }` and
`console.keyMap = "gb"`, then `{ services.clight.enable = true; }`.

MangoWM runs *beside* niri: the greeter starts mango by default and niri stays
installed as the second session.

`asahiConfiguration.nix` holds the machine facts, and several are `mkForce`
precisely so a later input bump cannot undo them:

- `nix.settings = { max-jobs = mkForce 4; cores = mkForce 0; }` — 8 vCPU with no
  SMT and 7.3 GiB RAM plus zswap-backed 12 GiB disk swap.
- `nix.buildMachines = mkForce [ ]` **and** `nix.settings.builders = mkForce ""`.
  The second line is the load-bearing one: `buildMachines = []` means "write no
  `/etc/nix/machines`", not "write an empty one", and `builders` defaults to
  `@/etc/nix/machines`, so a file left by an older generation would still route
  work off-box.
- `services.earlyoom.enable = mkForce false` and `zramSwap.enable = mkForce
  false` — the memory policy is zswap in front of a 12 GiB `/swapfile`.
- `dendritic.userName = "da"` (the default is `"davr"`), and
  `system.stateVersion = "25.11"` because stateVersion must never move backwards.
- The vendorfw gate: `hardware.asahi.peripheralFirmwareDirectory` is
  `/boot/vendorfw` only when `builtins.currentSystem == "aarch64-linux"` **and**
  `builtins.getEnv "USER" == "root"`. `builtins.pathExists` on that root-only
  path throws for any other user — `tryEval` does not contain it — which would
  break every cross evaluation.
- `systemd.services.evremap` maps the physical `KEY_FN` to `KEY_RIGHTALT`, because
  the `gb(mac)` keymap reaches `€`/`#` through `ISO_Level3_Shift`.

ASAHI's home-manager additions are `niri`, `dux`, `ghostty`, `posyCursors`,
`clipboard`, `widevine`, `brave`, `vesktop`, plus its own
`asahi-reboot-notify` oneshot.

## 5. Profiles are spliced, not assigned

`_hardware-profiles-settings.nix` is a **function** `{ self, ... }: [ …modules ]`
that looks keys up in `self.nixosHardwareProfiles`. The host `let`-binds its
result and appends it: `modules = [ … ] ++ hardwareProfiles;`.

NIXPC selects `common-gpu-nvidia-nonprime`, `common-cpu-amd` and
`common-pc-ssd`. ASAHI selects nothing, because nixos-hardware has no Apple
Silicon profile. This cannot be an option — a NixOS module cannot import
conditionally on its own `config`, and the upstream profiles set their values
unconditionally.

## What must stay host-scoped, and why

**The three agent-facing servers are NIXPC-only.** `herdr-web`, `herdr-web-ui` and
`wayfinder-dashboard` each ship their home-manager module from their own NixOS
module through `home-manager.sharedModules`, so `hosts/ASAHI/default.nix` must not
import them. The herdr bridges grant terminal control of every pane to whoever
reaches them, and ASAHI runs no agents. `herdr-web-ui` is doubly excluded: its
`node_modules` fixed-output hash describes the x86_64 dependency tree, so building
it on aarch64 fails with a hash mismatch.

The `herdr` **binary** is not host-scoped and stays in `attrs/desktop`'s shared
`systemPackages`, because it is a multiplexer client as well as a server.
`pi-bolt` and `pi-titler` are NIXPC-only for the same reason as the bridges.

**The build link's client half is retired.** NIXPC still imports `remoteBuilder`,
but ASAHI no longer imports `distributedBuilds`, and the `builders = ""` force is
what makes that durable. Reinstating the link would re-add a
`/root/.ssh/remotebuild` key install and make a dead tailnet break builds, since
an unreachable listed machine fails its jobs rather than degrading to local — and
the Mac already advertises `big-parallel`, which is the only feature gate that
mattered.

**Neither host imports `portals` directly.** Both import `wayland`, which imports
`portals`, so the portal stack has one entry point.

**The keyboard layout is three channels that must agree per host.**
`services.xserver.xkb.layout`+`variant`, `console.keyMap`, and
`dendritic.mango.xkbRulesLayout` (rendered as mango's `xkb_rules_layout`). The
compositor's own keymap is the one that actually types, so the mango value is the
one that matters; `system/core/locale.nix` defaults both channels to the NIXPC
pair (`gb`/`uk`), and ASAHI overrides all three to `gb`/`mac`.
