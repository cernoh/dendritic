---
type: workflow
title: Changing a host
description: What a host edit actually touches — the default.nix shape, the _<feature>-settings.nix channel for machine facts, the three edits that add a nixos-hardware profile, the three keyboard channels that must agree, and why a driver package choice lives in the host config module.
tags: [nix, workflow, hosts, nixos-hardware, keyboard, drivers]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-01560466c7110f4b24314a7c
    resource: repo://modules/features/mango/default.nix
  - id: openwiki-source-49357b40191329bd3e64fffb
    resource: repo://modules/hosts/AGENTS.md
  - id: openwiki-source-bb6ade813513c8c2fc0d0c37
    resource: repo://modules/hosts/ASAHI/_mango-settings.nix
  - id: openwiki-source-3a02c8cfdf0bc4108d3c61ba
    resource: repo://modules/hosts/ASAHI/asahiConfiguration.nix
  - id: openwiki-source-8410f7b39e03c8a9a2270267
    resource: repo://modules/hosts/ASAHI/default.nix
  - id: openwiki-source-ee7bbc15b83e88b9f24095f6
    resource: repo://modules/hosts/NIXPC/_mango-settings.nix
  - id: openwiki-source-591bbccfa2cb4751ab0aa0af
    resource: repo://modules/hosts/NIXPC/default.nix
  - id: openwiki-source-611d50ca23fc189d7554d361
    resource: repo://modules/hosts/NIXPC/nixpcConfiguration.nix
  - id: openwiki-source-d1b4730ef8d0fd5363c52092
    resource: repo://modules/system/core/default.nix
  - id: openwiki-source-d7c0be4e86f7575759f10c13
    resource: repo://modules/system/core/locale.nix
  - id: openwiki-source-c66d6a82f0eb773fb72e282b
    resource: repo://modules/system/drivers/nvidia.nix
  - id: openwiki-source-cc9199600fc6d0db7fc3dbbd
    resource: repo://modules/system/hardware-profiles/AGENTS.md
  - id: openwiki-source-907db55e04bc44311299bd1c
    resource: repo://modules/system/hardware-profiles/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Changing a host

`modules/hosts/<HOST>/default.nix` produces one `flake.nixosConfigurations`
entry. Everything machine-specific has a designated home, and putting a fact in the
wrong one is either a silent divergence or a hard eval error.

## The shape of the file

```nix
let
  hardwareProfiles = import ./_hardware-profiles-settings.nix { inherit self; };
in
{
  flake.nixosConfigurations.<HOST> = inputs.nixpkgs.lib.nixosSystem {
    system = "<arch>-linux";
    modules = with self.nixosModules; [
      (self.lib.hardwareFromMachine "<arch>-linux")   # 1
      desktop                                        # 2
      <hostConfiguration>                            # 3
      …per-host features…                            # 4
    ] ++ hardwareProfiles;                           # 5
  };
}
```

The order is not cosmetic. `hardwareFromMachine` must come first, because it is
what decides whether the machine's `/etc/nixos/hardware-configuration.nix` is
imported or a placeholder root filesystem is substituted. `desktop` is the shared
base. The host configuration module carries the machine facts. The splice at the
end is the only way nixos-hardware profiles enter.

## Where a machine fact goes

| Kind of fact | Where it lives |
| --- | --- |
| login name, kernel channel, driver package branch, extra filesystems, `stateVersion` | `modules/hosts/<HOST>/<host>Configuration.nix` |
| a value a shared feature expects (`dendritic.mango.*`) | `modules/hosts/<HOST>/_<feature>-settings.nix`, imported by the config module |
| a nixos-hardware profile selection | `modules/hosts/<HOST>/_hardware-profiles-settings.nix` |
| something both hosts need | a feature or a bundle, never a host |

The `_` prefix on the settings files is not decoration: `import-tree` skips them,
and each host imports its own explicitly.

### The settings channel, and why an undeclared key is fatal

`_mango-settings.nix` is a plain attrset assigned to `dendritic.mango`:

```nix
dendritic.mango = import ./_mango-settings.nix;
```

`features/mango` declares `dendritic.mango.{monitorRule,extraEnv,extraBinds,gaps,borderWidth,xkbRulesLayout}`
and nothing else. A key the feature does not declare is an **unknown-option eval
error**, not a warning — which is the point: the settings file cannot drift into
inventing configuration the feature will silently ignore.

NIXPC's file carries its two EDID-verified outputs (including the rule that
`refresh` is only read when `width` and `height` are set too), the NVIDIA/Wayland
`extraEnv` list, the two `tagmon` binds, `gaps = 10`, `borderWidth = 5` and
`xkbRulesLayout = "gb"`. ASAHI's carries one output with `scale:1.75`, `gaps = 16`,
`borderWidth = 4` and `xkbRulesLayout = "gb(mac)"`.

## Adding a nixos-hardware profile: three edits

The registry in `modules/system/hardware-profiles/default.nix` publishes
`flake.nixosHardwareProfiles` and **exports no module**, so no profile can be
imported by name and none can be enabled by an option. Adding one is three edits
and the third is not optional:

1. **A registry row** — `flake.nixosHardwareProfiles.<key> = inputs.nixos-hardware.nixosModules.<attr>;`
2. **The host's settings file** — add `profiles.<key>` to the list the function
   returns, so `default.nix`'s `++ hardwareProfiles` picks it up.
3. **A coverage-matrix row** in `modules/system/hardware-profiles/AGENTS.md` —
   verdict and reason, in the host's block.

A key the registry does not define fails evaluation with a missing attribute,
which is the typo guard. And the matrix is the reason the registry exists: it
records what was **rejected** and why, and a rejection row is never deleted —
upstream's `common-cpu-amd-pstate`, for instance, is rejected because it sets
`amd_pstate=active` for any kernel ≥ 6.3 with no CPU-family gate, and getting that
wrong costs a boot rather than a rebuild.

Re-check the rejected rows after every `nix flake update`: `nixos-hardware`
publishes no tags, so the lock rev is the only pin, and a new `common-*` profile
can invalidate a rejection.

## The keyboard has three channels that must agree

| Channel | Option |
| --- | --- |
| X11/XKB | `services.xserver.xkb.layout` + `.variant` |
| console | `console.keyMap` |
| the compositor | `dendritic.mango.xkbRulesLayout`, rendered as mango's `xkb_rules_layout` |

`system/core/locale.nix` provides the shared defaults — `layout = lib.mkDefault
"gb"`, `variant = lib.mkDefault ""`, `console.keyMap = lib.mkDefault "uk"` — all
`mkDefault` precisely so a host can override by normal priority instead of
colliding.

**The compositor's own keymap is the one that actually types.** ASAHI therefore
overrides all three to `gb` / `mac` / `gb` plus `gb(mac)`, because that is the
"English (UK, Macintosh)" layout: Shift+3 is `£`, `€` and `#` sit on the third
level of 2 and 3, and Shift+2 stays `@`. The physical fn key is remapped to Right
Alt by a system-level `systemd.services.evremap` in `asahiConfiguration.nix`,
because `gb(mac)` reaches the third level through `ISO_Level3_Shift`, which the
`mac` variant binds to Right Alt.

Changing one channel and not the others gives a desktop where the console, an
XWayland app and the compositor disagree about what a key does.

## A driver package choice belongs in the host config module

`system/drivers/nvidia.nix` is a cross-host aspect and deliberately assigns **no**
`hardware.nvidia.package`. NIXPC names it:

```nix
hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.latest;
```

Two reasons for that split. A host without a line of its own still gets whatever
nixpkgs calls production, so the aspect stays usable on a machine that never
considered the question. And the choice stays visible where the host's other
machine facts live — `latest` is a compound
(`selectHighestVersion production new_feature`), so it re-points on its own when
the flake's nixpkgs advances, which is exactly the kind of fact someone reading
the host file needs to see.

The same reasoning puts `boot.kernelPackages = pkgs.linuxPackages_latest`,
`boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` and the data-disk
`fileSystems` entries in `nixpcConfiguration.nix` rather than in a shared module.

## What a host must not import

- `portals` — both hosts import `wayland`, which imports `portals`. A direct
  import is redundant (and idempotent, so it will not fail loudly).
- `docker` — `attrs/desktop` reaches it through `act`; importing it again defines
  the module twice and duplicates the `extraGroups` entry.
- `distributedBuilds` on ASAHI — retired, and `asahiConfiguration.nix` forces both
  `nix.buildMachines` and `nix.settings.builders` empty so it cannot come back
  through another route.
- `herdr-web`, `herdr-web-ui`, `wayfinder-dashboard` on ASAHI — each ships its
  home-manager half from its NixOS module, so the import is the enable switch, and
  ASAHI runs no agents. `herdr-web-ui` also has an x86_64-only fixed-output hash.

## Proving the edit

```sh
nix-instantiate --parse modules/hosts/<HOST>/default.nix
nix eval .#nixosConfigurations.<HOST>.config.<option> --impure
nix run .#verify -- --host <HOST>
```

An off-machine eval prints the documented `placeholder root filesystem` warning —
that is the cross-machine branch working, not a failure. The hardware gate in
`nix run .#verify` is the only check that can distinguish a real machine from the
placeholder, so run it on the host itself before deploying. See
`/openwiki/workflows/rebuild-and-deploy.md` for the switch, and
`/openwiki/testing/verification-ladder.md` for what each gate actually asserts.
