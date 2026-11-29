---
type: architecture
title: Bundles and cross-host system modules
description: How machine-class bundles in modules/attrs compose features by name and how modules/system owns the cross-host concerns that both NIXPC and ASAHI import, including why the hardware-profiles registry deliberately exports no NixOS module.
tags: [nix, flake-parts, nixos-modules, bundles, dendritic]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-bca7325f011f61014284e19c
    resource: repo://modules/attrs/AGENTS.md
  - id: openwiki-source-c1db0831aee07aee1a3c3021
    resource: repo://modules/attrs/desktop/default.nix
  - id: openwiki-source-93dbf9e0d568a0b966c90dea
    resource: repo://modules/attrs/gaming/default.nix
  - id: openwiki-source-eae5d7ce406d3515a8335221
    resource: repo://modules/attrs/programming/default.nix
  - id: openwiki-source-591bbccfa2cb4751ab0aa0af
    resource: repo://modules/hosts/NIXPC/default.nix
  - id: openwiki-source-7b237794c7615f2ef143ab2d
    resource: repo://modules/system/AGENTS.md
  - id: openwiki-source-d1b4730ef8d0fd5363c52092
    resource: repo://modules/system/core/default.nix
  - id: openwiki-source-8a3e47bc47161bd7224a9056
    resource: repo://modules/system/disk-health/default.nix
  - id: openwiki-source-d3ebfced4e8e91755e6e4271
    resource: repo://modules/system/distributed-builds/_link.nix
  - id: openwiki-source-f5ed5d7c011654d28fba1d19
    resource: repo://modules/system/distributed-builds/builder.nix
  - id: openwiki-source-089a4e0af9df572c029bd685
    resource: repo://modules/system/distributed-builds/client.nix
  - id: openwiki-source-907db55e04bc44311299bd1c
    resource: repo://modules/system/hardware-profiles/default.nix
  - id: openwiki-source-d8374da921a16b9aa5fe9226
    resource: repo://modules/system/home-manager/default.nix
  - id: openwiki-source-1269b80b501205bcf63b4be1
    resource: repo://modules/system/wayland.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# Bundles and cross-host system modules

Two layers sit between a feature directory and a host preset. `modules/attrs/`
groups features by machine class, and `modules/system/` holds the concerns every
desktop host shares. A host imports one bundle plus a handful of system modules
and its own configuration module; it does not list features one by one.

## Bundles are composition, not configuration

Each bundle exports `flake.nixosModules.<name>` and its body is almost entirely an
`imports` list built from `self.nixosModules`, so the bundle file names what a
machine class gets and nothing else.

| Bundle | Exported module | Members |
| --- | --- | --- |
| `attrs/desktop` | `flake.nixosModules.desktop` | `core`, `network`, `audio`, `homeManager`, `act`, `waylandBase`, `computerUse`, `stylix`, `nautilus` |
| `attrs/gaming` | `flake.nixosModules.gaming` | `assella`, `hoard`, `nix-crab`, plus `programs.gamemode.enable` |
| `attrs/programming` | `flake.nixosModules.programming` | `lazygit`, `dojjo`, `agent-browser`, `pi-coding-agent`, `funes`, plus `EDITOR`/`VISUAL` |

`docker` arrives through `act`, so the desktop bundle does not name it and a host
that needs the daemon (`mcpContainers`, `paseo`) must not import `docker` again
or the module is defined twice and the docker `extraGroups` entry duplicated.

### Why desktop is a plain module and the other two are not

`attrs/desktop/default.nix` defines `flake.nixosModules.desktop` as a plain
module — not `moduleWithSystem` — so its `pkgs` argument is the NixOS *configured*
`system` package set. That is what lets `nixpkgs.config.allowUnfree = true` inside
the same file cover `obsidian` in `environment.systemPackages`;
`moduleWithSystem`'s `pkgs` is the raw flake-parts `perSystem` set, which would
evaluate an unfree package against an unconfigured set and trip the license
refusal. `attrs/gaming` and `attrs/programming` are `moduleWithSystem` because
they only need the module set, never `pkgs`.

### desktop owns the overlay that makes herdr link

`desktop/default.nix` is also where `flake.overlays.herdr` is declared and applied
through `nixpkgs.overlays`. The overlay adds `lld` to herdr's
`nativeBuildInputs` and sets `NIX_RUSTFLAGS = "-C link-arg=-fuse-ld=lld"`, because
binutils 2.46 rejects the overlapping FDEs in the zig-built static
`libghostty-vt`. `NIX_RUSTFLAGS` is load-bearing: the nixpkgs rustc wrapper only
appends that variable, so `RUSTFLAGS` never reaches the rustc invocation that
links the binary. Keeping the overlay in the bundle means every desktop host gets
the fix without a host edit, and the file's own comment sets the removal
condition — delete it once nixpkgs ships a herdr that links.

### desktop keeps runtimes out

`desktop` carries CLI tooling shared by both hosts (`p7zip`, `ripgrep`, `fd`,
`jq`, `yazi`, `herdr`, `cachix`, `texliveFull`, …) and deliberately excludes
language runtimes and language servers. `jdk`, `python3`, `nodejs`, `deno` and
`bun` come per-project through `direnv` (`features/programming`), and the LSPs
live inside the `nvf` editor feature.

## modules/system owns the cross-host concerns

Every directory here exports `flake.nixosModules.<name>` matching its purpose,
and `system/core` is the root bundle the desktop base and both hosts import.

`core` composes `user`, `bootloader`, `nixSettings`, `hardware` and `locale` from
a local `modules` list, enables `openssh` and `avahi`, and sets
`system.stateVersion = lib.mkDefault "25.05"` so a host installed on a later
release can move upward without a priority fight. It also defines
`flake.lib.hardwareFromMachine`, which is *not* imported as a module: hosts call
it as a function in their own `modules` list so the machine's
`/etc/nixos/hardware-configuration.nix` is consumed only while evaluating that
host on that machine, with a placeholder root filesystem (and a `warnings` entry)
everywhere else. Without that gate, evaluating ASAHI from NIXPC leaked
`x86_64-linux` into `nixpkgs.hostPlatform` and refused aarch64-only packages.

| Module | Owns |
| --- | --- |
| `core` (`bootloader`, `hardware`, `locale`, `nix-settings`, `user`) | base system, caches, `hardwareFromMachine` |
| `homeManager` | home-manager wiring and the all-host HM feature list |
| `network` | NetworkManager, `services.unbound`, firewall off |
| `audio` | PipeWire/PulseAudio layout, and the import of `features/easyeffects` so the stack and its effects app stay one switch |
| `drivers.asahiPlatform` / `drivers.nvidiaDrivers` | platform-specific driver aspects |
| `wayland` | Wayland + XWayland toolkit, portal stack, polkit agent, gnome-keyring, sudo/polkit caches |
| `portals` | GNOME + WLR + GTK portal backends, `config.common.default = "*"` |
| `tailscale`, `time-sync` (`timeSync`), `obs`, `watt`, `diskHealth` | single-purpose, opt-in per host |
| `remoteBuilder` / `distributedBuilds` | the two halves of the build link |

### home-manager is the all-host HM switch

`system/home-manager/default.nix` imports `inputs.home-manager.nixosModules.default`,
sets `useGlobalPkgs`, `useUserPackages` and `backupFileExtension = "hm-backup"`,
then enables a fixed home-manager feature set for `config.dendritic.userName`:
`nvf`, `agent-browser`, `programming`, `fish`, `nushell`, `opencode`,
`waylandBase`, `stylix`, `retrosmartCursor`. A host-scoped HM feature must not be
added to that list. `herdr`, `herdr-web`, `herdr-web-ui` and
`wayfinder-dashboard` inject their own HM module through
`home-manager.sharedModules` from their NixOS module, so importing the NixOS
module is the single enable switch — listing one here put both herdr bridges and
their packages into ASAHI's closure.

### wayland is intentionally self-sufficient

`system/wayland.nix` ships the full toolkit even where `mango`, `computer-use` or
`clipboard` already installs part of it, because a debugging tool that only
exists when an unrelated feature is enabled is worse than a duplicated store
path. It also owns the portal stack for both hosts by importing `portals`, so
hosts import `wayland` and not `portals`; `features/flatpak` imports `portals`
too, and the import is idempotent either way.

The keychain half is two services and two caches. The polkit agent's `ExecStart`
names `${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1` — the
package installs nothing under `bin`, so a `bin/...` path dies `203/EXEC` and
leaves the session with no interactive authentication agent — and the unit
carries no `Type = "dbus"`/`BusName`, because the agent is a plain long-running
client that registers with polkitd through the Authority. `services.gnome.gnome-keyring.enable`
is defaulted on, `security.sudo.extraConfig` uses `lib.mkAfter` to set
`Defaults timestamp_timeout=60`, and
`security.polkit.settings.Polkitd.ExpirationSeconds` is `1800`. Neither caches a
password and `security.sudo.wheelNeedsPassword` stays on.

### disk-health is opt-in and declares the collector itself

`system/disk-health` installs `smartmontools` and `services.smartd` with `-n
standby`, then declares the noctalia drive-health plugin's collector as a
`noctalia-drive-health.{service,timer}` pair because the plugin's own installer
writes into `/etc/systemd/system`, a read-only symlink into the store on NixOS.
The alternative would leave the panel on `stale` with `installed = true` and no
unit behind it.

### The build link holds two halves, and only one is wired

`system/distributed-builds/` has no `default.nix`; the halves are separate
outputs and a host names the one it needs.

- `builder.nix` exports `flake.nixosModules.remoteBuilder` (imported by
  `hosts/NIXPC`): a `remotebuild` system user authorized by the committed public
  key, that user in `nix.settings.trusted-users` (which is what lets the
  `ssh-ng` protocol's `nix-daemon --stdio` import unsigned paths), `min-free` /
  `max-free` garbage collection, and `MemoryMax = "90%"` with `OOMScoreAdjust`
  on `nix-daemon` so a build is killed before the session.
- `client.nix` exports `flake.nixosModules.distributedBuilds`, and nothing imports
  it. `hosts/ASAHI/default.nix` dropped it and `asahiConfiguration.nix` forces
  `nix.buildMachines = []`, so ASAHI builds every derivation locally.
- `_link.nix` is imported by both, so the account, key path, tailnet address and
  base64 host key cannot drift if the link is revived.

## The hardware-profiles registry exports no module

`system/hardware-profiles/default.nix` publishes `flake.nixosHardwareProfiles` —
`common-gpu-nvidia-nonprime`, `common-cpu-amd`, `common-pc-ssd` — and no
`flake.nixosModules` entry at all. A module cannot import conditionally on its own
`config` (that is the documented `config`-in-`imports` recursion trap) and the
upstream nixos-hardware profiles set their values unconditionally, so they cannot
be gated with `mkIf` from outside either. The import must be static, which means
it belongs in the host's `modules` list: each host splices its selected profiles
from its own `_hardware-profiles-settings.nix` onto `modules`. Naming a key that
the registry does not define then fails evaluation with a missing attribute
instead of silently importing nothing.

The AGENTS.md matrix in that directory is the record of what was considered,
applied and rejected per host; a registry row without a matrix row is not a
complete change.
