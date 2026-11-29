---
type: integration
title: The gaming and Steam stack
description: The NIXPC-only gaming surface — nix-crab as the sole owner of programs.steam with SLSsteam injected through LD_AUDIT, the gaming bundle's proton extras, hoard's pinned client and its one sync unit, and per-host Flatpak lists whose admission test is the remote's arch matrix.
tags: [nix, nixos, steam, nix-crab, hoard, flatpak, gaming]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-93dbf9e0d568a0b966c90dea
    resource: repo://modules/attrs/gaming/default.nix
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-1e4a14418eac8636f49b162d
    resource: repo://modules/features/flatpak/default.nix
  - id: openwiki-source-df4d4043ec67810f45fed52f
    resource: repo://modules/features/hoard/AGENTS.md
  - id: openwiki-source-a6b7c31f5c58b8d078296e54
    resource: repo://modules/features/hoard/default.nix
  - id: openwiki-source-5e9521cbef55c450239d434c
    resource: repo://modules/features/nix-crab/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The gaming and Steam stack

The whole gaming surface is NIXPC-only. `attrs/gaming` is imported by
`hosts/NIXPC` and by nothing on ASAHI, so importing the bundle is the enable
switch for all three features below.

## The bundle

`attrs/gaming/default.nix` imports `assella`, `hoard` and `nix-crab` by name and
sets `programs.gamemode.enable = true`, which lets a game request the
`performance` governor, a renice and an I/O priority while it runs.

The three things the retired `features/steam` used to carry now live in
`attrs/gaming`, which is why that feature was deleted: a package option can have
only one owner, and nix-crab is Steam's.

## nix-crab owns `programs.steam`

Upstream moved from `ItszFinn/nix-crab` to `DarkReaperBoy/steamlauncher`, the
maintained continuation. The current shape is **one flat `programs.nix-crab.*`
namespace, one `nixosModules.default`, and no home-manager half at all** —
user-scoped files are written by `system.activationScripts."nix-crab-*"` during
`nixos-rebuild switch`. So `features/nix-crab/default.nix` is
`imports = [ inputs.nix-crab.nixosModules.default ]` plus one module function for
what needs `pkgs` and `config`.

The old local `patch` helper (`builtins.toFile` + `replaceStrings`) is gone. Its
four corrections all belonged to the previous upstream's module files, and the
current `modules/slssteam.nix` injects
`LD_AUDIT=<sls>/library-inject.so:<sls>/SLSsteam.so` from upstream's own flake
build of the pinned rev.

### What is enabled

| Option | Value |
| --- | --- |
| `slssteam.enable` | `true` — the `LD_AUDIT` injection plus the `~/.local/share/SLSsteam` links |
| `tools.enable` | `true` — installs `nix-crab-update` (`nix-crab-status` installs with the first enabled feature and needs no switch) |
| `steam.extraCompatPackages` | `[ pkgs.proton-ge-bin ]` |
| `steam.protontricks.enable` | `true` |
| `programs.nix-crab.user` | `config.dendritic.userName` — this repo declares the login name centrally rather than letting upstream auto-detect among `users.users` |

`protonup-qt` ships in `environment.systemPackages`, carried over with the other
two Steam extras.

### What stays deliberately off

Every option that would let Nix **own** a config file is off, and that is the
feature's core rule:

- `slssteam.manageConfig` stays `false` and `slssteam.settings.*` stay unset, so
  nothing rewrites `~/.config/SLSsteam/config.yaml` on a switch.
- `steam.config` is untouched, because `steam-config-nix` rewrites Steam's own
  per-game config.
- `netsock`, `accela`, `steamidra`, `millennium`, `luatools` and `downgrade` are
  not enabled, so each tool keeps writing the files it owns and a switch never
  touches them.

Turning any of those on is an option, not a default: read the upstream
`programs.nix-crab.*` docs before flipping one. The `nix-crab` input is the pin
carrier for every upstream artefact — SLSsteam's flake build, the
Millennium/slsteam-moon/Lumen release binaries, ACCELA's AppImage, netsock and
SteaMidra's tag list — so bumping it moves all of them at once and is the one
review step.

### One upstream quirk to leave alone

The pinned SLSsteam rev ships `library-inject.so` as a **0-byte file** (its
`Makefile` only hard-links the object when `-test -f` passes, so a failing
sub-build leaves the copied stub empty), and upstream's `LD_AUDIT` names it first.
glibc ignores an unloadable audit entry —
`ld.so: object … cannot be loaded as audit interface: file too short; ignored.`,
exit 0, next entry loads — so injection works and the cost is one harmless stderr
line per audited 32-bit process. Do **not** "fix" it by overriding
`slssteam.extraEnv.LD_AUDIT` to `SLSsteam.so` alone: SLSsteam's `main.cpp` strips
child-process `LD_AUDIT` entries matching `library-inject.so`, so dropping it
changes what games inherit.

## hoard: a client, and its service is not upstream's

`pkgs.hoard` in this flake's nixpkgs is Hyde46's unrelated command organiser, so
the pinned rleeon/hoard release is exposed only as
`self.packages.<system>.hoard`, with **no overlay under that name** — a host
cannot silently get the wrong program.

The same pinned derivation ships the CLI, the `hoardd` daemon and the desktop
AppImage as `hoard-desktop` through `pkgs.appimage-run`: one version pin and one
hash set, not a second package. `hoard-server` and `hoard-admin` are not
installed; `hoard login` and any self-host setup remain user actions.

**The unit is `hoard.service`, not `hoard-sync.service`.** Upstream's `hoard sync
start|stop|autostart` writes a unit with a store path baked into `ExecStart` that
stops existing after the next GC. Do not run those commands, `hoard install`, or
`hoard upgrade`; a release bump in `_hoard.pkg.nix` is the only update path.
`hoard.service` restarts `on-failure`, because `hoardd` exits 75 when its own
binary was replaced, and a second daemon loses the socket bind and exits 0, so a
clean stop is not resurrected. Like every user unit here it carries an explicit
`PATH` (`coreutils`, `systemd`).

Two failure modes are worth knowing before they happen:

- **The AppImage self-installs on its first GUI launch.** With no `hoard*`
  binaries in `~/.local/bin`, it copies the release's generic ELF `hoard`/`hoardd`
  and the AppImage there and writes an upstream `hoard-sync.service`. `~/.local/bin`
  is the first `PATH` entry, so those copies shadow the Nix profile and fail with
  the NixOS stub-ld message. The guard is three symlinks in `~/.local/bin` named
  `hoard`, `hoardd` and `hoard-desktop`, each pointing at
  `/etc/profiles/per-user/<user>/bin/<name>` — the stable profile link, not a
  `/nix/store` path.
- **The GUI rewrites the `hoard://` handler with a raw store path.** The
  derivation installs the AppImage mode 0444, so the handler it writes dies with
  permission denied; repoint it to `Exec=hoard-desktop %u`. Keep `autostart`
  false in `~/.local/share/hoard/prefs.json` for the same reason —
  `hoard.service` already provides login-time sync.

The release binaries are generic Rust ELFs with `libdbus-1.so.3` in NEEDED and a
non-Nix PT_INTERP, so `_hoard.pkg.nix` sets the Nix loader and an explicit rpath
(glibc, gcc, dbus) in `preFixup` and asserts `hoard --version` and `hoardd
--version` in `installCheckPhase`. Hashes are per-architecture and pure: the
x86_64 and aarch64 tarballs *and* AppImages each have their own SRI value, and
`pinnedVersion` plus all four hashes move together. Do not patchelf the AppImage —
its ELF header is only the runtime stub around an embedded squashfs.

## Flatpak: the remote's arch matrix decides, not a flag

`features/flatpak` carries declarative Flatpak state through `nix-flatpak` and
splits it in three:

| Module | Content |
| --- | --- |
| `flatpakCommon` | `services.flatpak.enable`, weekly `update.auto`, and `imports` of `portals`. **No application list** |
| `flatpakNixpc` | `com.obsproject.Studio`, `org.vinegarhq.Sober`, plus two pinned bundle records |
| `flatpakAsahi` | `com.stremio.Stremio` |

The admission test is the **remote's own arch matrix**, not a local flag: a
Flatpak the remote does not carry for the host arch makes
`flatpak-managed-install.service` exit 1 on every activation, and
`switch-to-configuration` then aborts with status 4. Two facts set the current
lists:

- `com.obsproject.Studio` is Flathub **x86_64-only** (`arches: ["x86_64"]`,
  runtime `org.freedesktop.Platform/x86_64/*`), so it must never sit in a shared
  list.
- **Sober cannot come to ASAHI at all.** Flathub publishes
  `org.vinegarhq.Sober` for `x86_64` only, stable and beta, and upstream has no
  ARM64 build; `flatpak install … org.vinegarhq.Sober` on the Mac fails with
  "Nothing matches … in remote flathub".

The `lib.optionals pkgs.stdenv.hostPlatform.isx86_64` / `isAarch64` guards are
belt-and-braces, not the installability rule. They keep a list inert if its
module is ever imported on the wrong host.

Some apps have a release asset but no Flathub listing, so `flatpakNixpc` holds a
local `bundles` list of `{ appId, sha256, bundle }` records —
`rocks.spotifast.Spotifast` and `com.nuvio.media.desktop`, whose Flathub page is a
404. A bundle record **replaces** its appId string in the install list, so the
same id must never also appear as a bare id. A bundle's runtime comes from its own
release metadata rather than the remote's arch matrix, so a pinned bundle cannot
fail the way a missing remote app does — but the runtime it names
(`org.gnome.Platform//50` for Nuvio) still has to be installable from Flathub.

`flake.flatpakPackages.nixpc` / `.asahi` are published bare-id lists. The declared
option type is `listOf str`, so bundle records cannot live there; they are
published for reuse and consumed nowhere today. `common` is `[ ]` on purpose.
