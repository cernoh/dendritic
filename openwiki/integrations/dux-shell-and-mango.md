---
type: integration
title: The Dux shell and MangoWM
description: How the four Dux inputs become four exported modules in one directory, why the upstream option names differ from the feature names, how the shell contributes its compositor keys through dendritic.mango.extraBinds, and how MangoWM's build-time validation turns a keyword or bind mistake into a failed rebuild.
tags: [nix, nixos, dux, dms, mangowm, wayland, theming]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-c77aba70d5ef4fca560321df
    resource: repo://modules/features/dux/AGENTS.md
  - id: openwiki-source-f3807a078cb8843b30372571
    resource: repo://modules/features/dux/calendar.nix
  - id: openwiki-source-2d6b106ed13ed4cd9783980b
    resource: repo://modules/features/dux/default.nix
  - id: openwiki-source-f894ff34a74e00064d083d7e
    resource: repo://modules/features/dux/greeter.nix
  - id: openwiki-source-d7c161832343be3829eee4a7
    resource: repo://modules/features/dux/search.nix
  - id: openwiki-source-c0519909c16e137a3b267d1e
    resource: repo://modules/features/dux/shell.nix
  - id: openwiki-source-01560466c7110f4b24314a7c
    resource: repo://modules/features/mango/default.nix
  - id: openwiki-source-49357b40191329bd3e64fffb
    resource: repo://modules/hosts/AGENTS.md
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The Dux shell and MangoWM

Both hosts run MangoWM as the compositor and the Dux (Dank) suite as the shell.
`features/dux` replaced `noctalia` + `noctaliaGreeter`; `features/mango` is the
compositor session.

## One directory, four inputs, five exported modules

The suite's four upstream inputs are held in one feature directory because the
suite is a single concern and the shell's settings must not drift between hosts.
`import-tree` registers each `*.nix` file separately, so a host may still import
one piece alone.

| File | Input | Option it enables | Half |
| --- | --- | --- | --- |
| `shell.nix` | `inputs.dms` (dux-shell) | `programs.dank-material-shell` | both |
| `greeter.nix` | `inputs.dms-greeter` | `programs.dms-greeter` | NixOS |
| `search.nix` | `inputs.dsearch` | `programs.dsearch` | HM |
| `calendar.nix` | `inputs.dcalendar` | `programs.dank-calendar` | HM |
| `default.nix` | — | the `dux` bundle plus the shell's mango binds | both |

### The option names are not the feature names

| Export | Upstream option |
| --- | --- |
| `nixosModules.dms`, `homeManagerModules.dms` | `programs.dank-material-shell` |
| `nixosModules.dms-greeter` | `programs.dms-greeter` |
| `homeManagerModules.dsearch` | `programs.dsearch` |
| `homeManagerModules.dcalendar` | `programs.dank-calendar` |

The retired `programs.dms-shell` no longer exists anywhere, so defining it aborts
the rebuild with ``The option `home-manager.users.<user>.programs.dms-shell'
does not exist``. The mirror-image failure is the important rule: **defining an
option without importing the upstream module that declares it fails
identically**, so every file here is `imports = [
inputs.<input>.<class>Modules.default ]` **plus** settings. Upstream owns the
options and their systemd units; this repo only decides which host imports them.

Consequences of upstream's own split:

- `dms.service` is defined by upstream in **both** halves, so `systemd.enable` is
  set on the HM half only. Enabling it in both installs the unit twice.
- `dms-greeter` is NixOS-only, because it runs before any user session exists. It
  reads `services.greetd.settings.default_session.user` but never sets it, and its
  own assertions reject a user that does not exist — so `greeter.nix` assigns
  `config.dendritic.userName` there.
- `dsearch` publishes no NixOS module at all, so `programs.dsearch` exists only
  inside home-manager.
- `dank-calendar` defines `dcal.service` in both halves; the HM one is kept,
  because it is the half that can bind the unit to the compositor's
  `wayland.systemd.target`.

`default.nix` also sets `environment.systemPackages = [ pkgs.qt6.qt5compat ]` on
both halves, a Qt5 compatibility shim the DMS clight widget and other Qt5-era QML
imports need.

### `package` stays at the upstream default

`mkModuleWithDmsPkgs` builds the shell from the **consumer's** `pkgs`, so the
shell shares one nixpkgs evaluation with the quickshell it runs.
`inputs.dms.packages.<system>.default` would build against dux-shell's locked
nixpkgs — a second Qt tree, for an upstream with no binary cache at all. The same
reasoning is why the four Dux inputs do not follow `nixpkgs`.

### `settings`, `clipboardSettings` and `session` are never declared

Upstream renders each as a store symlink under `~/.config/dms/`, and the shell
rewrites those files from its own UI. Declaring them freezes the live
`settings.json` (bar layout, widgets, `currentThemeName`) at build time and
breaks in-app persistence. The shell's runtime settings are deliberately not
nix-managed.

## The shell owns its compositor keys

`default.nix` adds four `dendritic.mango.extraBinds` entries as absolute
`${lib.getExe config.programs.dank-material-shell.package}` invocations:

| Key | Action |
| --- | --- |
| `SUPER,D` | `dms ipc call launcher toggle` |
| `SUPER+SHIFT,S` | `dms screenshot region` |
| `CTRL,Print` | `dms screenshot full` (the focused output) |
| `ALT,Print` | `dms screenshot window` |

An absolute store path, not a bare `dms`, because a mango `spawn_shell` bind
inherits the session `PATH` while the shell is installed per-user. Noctalia's
`SUPER+SHIFT+T` toggled its `cernoh/terminal` dropdown panel; DMS has no dropdown
terminal (its only `scratchpad` IPC target is Hyprland-gated), so that key was
**dropped** rather than bound to something that is not a terminal. `SUPER+T` still
spawns `$TERMINAL`.

The compositor feature never names an application. `features/mango` declares
`dendritic.mango.{monitorRule,extraEnv,extraBinds,gaps,borderWidth,xkbRulesLayout}`
and looks nothing up itself; each host supplies the values from its own
`_mango-settings.nix`. A host that imports `dux` without `mango` cannot set those
options at all.

## MangoWM validates at build time, so mistakes are build failures

`features/mango` renders the config into the store and gates it:

```
configFile = pkgs.runCommand "mango-config.conf" { } ''
  cp ${pkgs.writeText "mango-config.conf" configText} "$out"
  ${realMango}/bin/mango -c "$out" -p || exit 1
'';
```

The session binary is then a wrapper —
`makeWrapper ${realMango}/bin/mango "$out/bin/mango" --add-flags "-c ${configFile}"`
— exposed as `programs.mango.package` and used as the `Exec` of the session. No
`~/.config/mango` is owned by a home-manager profile; the config is a store path.

Three rules follow from that gate:

**Config keywords belong to upstream.** mango rejects a config on the *first*
unknown keyword, on any value over 255 bytes, and on any key-binding conflict,
and each of those aborts the whole rebuild rather than the feature. Upstream
renamed most keywords to snake_case at rev `0fbfef4b`
(`monitorrule`→`monitor_rule`, `windowrule`→`window_rule`, `exec-once`→`exec_once`,
`appid`→`app_id`, `isfloating`→`is_floating`, `gappih`→`gap_inner_horizontal`,
`focuscolor`→`focus_color`, …). After any `mangowm` bump the authoritative list is
the `strcmp(key, "…")` chain in the input's `src/config/option_defs.c`; a long
inline command should become a `pkgs.writeShellScript` helper rather than a bind
argument of hundreds of bytes.

**The dynamic-theme include is appended, not declared.** The rendered text is
`(toMango settings) + "\n" + colorsInclude + …`, where `colorsInclude =
"source_optional = /home/<user>/.config/mango/dms/colors.conf"`. `toMango` sorts
attributes, so a `*_color` key sorting after `source_optional` (`urgent_color`)
would beat the include. It is `source_optional` rather than `source` because the
build-time gate runs in the sandbox, where that path cannot exist, and the
required form would fail the build. The path is absolute rather than `./` because
a relative path resolves against the file's own directory, which is the store.

**Colours reach the config two ways.** The build-time values
(`focus_color`, `border_color`, `urgent_color`, `root_color`, `shadows_color`) come
from `self.scheme.palette.*`; the runtime overrides come from the shell's matugen
output through that include.

## The greeter owns greetd

`greeter.nix` sets `programs.dms-greeter.compositor.name = "mango"` — the option
has **no default**, and it is also the name upstream resolves the compositor
package from — and assigns `services.greetd.settings.default_session.user =
config.dendritic.userName`. No host passes a greeter session argument, because
greetd's session is derived from the compositor name.

## The noctalia files are now imported by nothing

Both hosts still carry `_noctalia-settings.nix`, and `features/noctalia` and
`features/noctalia-greeter` still export their modules. Nothing imports the
settings files any more: `dux` replaced that shell on both hosts.

`features/noctalia` remains live for a different reason — its `cernoh/terminal`
panel plugin and the `ghostty-term` helper that bridges the Luau sandbox to
`libghostty-vt`. The two `_noctalia-settings.nix` files are kept as reference for
a future `programs.dank-material-shell.settings` translation, and the museum
reskin values they carry apply to nothing until that translation exists.

## Verifying a change

- `nix-instantiate --parse modules/features/dux/*.nix`
- `nix eval .#nixosConfigurations.<HOST>.config.home-manager.users.<user>.programs.dank-material-shell --impure`
  — the HM user name differs per host (`davr` on NIXPC, `da` on ASAHI); the two
  must report identical values for the `enable*` flags and `systemd.restartIfChanged`.
  That identical-values check *is* the "same on both hosts" contract.
- `nix eval .#nixosConfigurations.<HOST>.config.programs.dank-material-shell --impure`
  must report `systemd.enable = false`.
- A `mango -c <file> -p` failure inside the build is a keyword or bind
  conflict, not a runtime bug.
