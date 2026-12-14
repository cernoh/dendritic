# clight — ambient-brightness client + patched clightd daemon, ASAHI only

## Purpose

Enable NixOS' `services.clight` (the user `clight` client on the session bus
and the system `clightd` daemon on the system bus) for the DMS DankClight
plugin, on a patched `clightd`. ASAHI imports it
(`modules/hosts/ASAHI/default.nix`) — the only host with an ALS
(`aop-sensors-als`, `in_illuminance_input` under `/sys/bus/iio/devices/iio:device1`)
and the host the plugin was enabled for. Import IS enabling (`../AGENTS.md`).

## Ownership

- `default.nix` — `flake.overlays.clightd` (the patch) and
  `flake.nixosModules.clight` (overlay + `services.clight.enable = true`).
- `_clightd-wl-cleanup.patch` — the upstream fix, applied to
  `src/modules/screen_plugins/wl.c`.

## Local Contracts

- **The patch, not a config knob, is the fix.** On 2026-12-14 every
  `nixos-rebuild switch` on ASAHI ended `status 4` with `clightd.service`
  core-dumping: `Failed to copy frame`, then SEGV at `si_addr=0x8` in
  `get_frame_brightness` → `method_getbrightness`. Root cause is upstream
  (Clightd 5.9, still unfixed on `master`): `wl_cleanup()` dereferences
  `output->buffer` unconditionally, but a failed screencopy never reaches
  `frame_handle_buffer_done()`, so `buffer` is NULL — `0x8` is
  `&((cl_buffer *)NULL)->shm_data`. The patch guards `frame`/`buffer` in
  cleanup, frees the frame struct the old code leaked per capture, and
  returns `-EIO` when no output copied (instead of a bogus 0 brightness;
  `screen.c` already handles `-EIO`, and the client treats a call error
  as "screen module unsupported" while ambient ALS capture continues).
- **Why the copy fails here, and why not to "fix" it by disabling the
  capture.** The daemon is a root system service; Mango answers its
  `zwlr_screencopy_manager_v1_capture_output` with the protocol `failed`
  event. The identical `GetEmittedBrightness` call from the session user
  succeeds (verified against a private bus: `0.137255`), and the ALS
  path (`Sensor.Capture`) is unaffected either way. Do not chase this by
  running `clightd` as the user (the sysfs backlight
  `/sys/class/backlight/apple-panel-bl` is root-write-only), by building
  `clightd` with `enableScreen = false` (loses the working niri-session
  capture for no gain — a refused copy is now survivable), or by dropping
  `services.clight` (the DMS plugin's `available` check needs the user
  client, and its sliders need `Backlight2.Set` from the daemon).
- **Drop the patch when upstream ships the guard.** On a `clightd`
  version bump (or a nixpkgs override that carries the fix), diff
  `wl_cleanup()` in the new `wl.c` first: if `output->buffer` is null-
  checked there, delete `_clightd-wl-cleanup.patch` and the overlay and
  keep only `services.clight.enable = true`. If the new `wl.c` moved the
  cleanup elsewhere, rebase the two hunks — they are deliberately small
  and context-stable.
- **ASAHI only.** The import lives in the host preset, not a bundle, for
  the same reason as the host's other one-machine deltas: NIXPC has no
  ALS and never had clight enabled. Do not promote this into `desktop`.

## Work Guidance

- Do not edit the patch by trial-and-error against a live switch: build
  the package first (`nix build .#nixosConfigurations.ASAHI.pkgs.clightd`
  or the host toplevel) and read the patch phase output.
- New files in this directory are invisible to a git-flake eval until
  tracked: `git add -N modules/features/clight` (the
  `modules/AGENTS.md` untracked-module rule) — the patch is read by path
  from the flake source, so an untracked patch fails the build, not the
  parse.

## Verification

```sh
nix-instantiate --parse modules/features/clight/default.nix
nix build --impure --no-link '.#nixosConfigurations.ASAHI.pkgs.clightd'
nix run .#verify -- --host ASAHI
nix flake check --impure
```

The build proves the patch applies to the pinned `clightd` and compiles.
It does not prove the daemon survives a refused copy — that needs the
root-owned system daemon, i.e. after a switch on ASAHI:

```sh
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#ASAHI
busctl call org.clightd.clightd /org/clightd/clightd/Screen/Wl \
  org.clightd.clightd.Screen GetEmittedBrightness ss wayland-0 /run/user/1000
systemctl is-active clightd   # active; the call may error (EIO) — that is the fix working
journalctl -u clightd --since -1min --no-pager | grep -c SEGV   # 0
```

A pre-switch smoke test that needs no root: run the built `clightd`
against a private `dbus-daemon` (`DBUS_SYSTEM_BUS_ADDRESS=unix:path=…`)
and call `GetEmittedBrightness` as the session user — it returns a real
brightness there. The failed-copy path itself is only reachable from
the root daemon in production, which is exactly why the null guards,
not the capture, are the contract.

## Child DOX Index

None.
