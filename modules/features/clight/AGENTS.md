# clight — ambient-brightness client + patched clight/clightd, ASAHI only

## Purpose

Enable NixOS' `services.clight` (the user `clight` client on the session bus
and the system `clightd` daemon on the system bus) for the DMS DankClight
plugin, on both binaries patched in-tree. ASAHI imports it
(`modules/hosts/ASAHI/default.nix`) — the only host with an ALS
(`aop-sensors-als`, `in_illuminance_input` under `/sys/bus/iio/devices/iio:device1`)
and the host the plugin was enabled for. Import IS enabling (`../AGENTS.md`).
The keyboard LED (`/sys/class/leds/kbd_backlight`, clightd's `KbdBacklight`
object) is driven by the same stack: clight maps the screen backlight level
through an inverse curve to a keyboard level, so in the dark the keyboard
lights as the screen dims.

## Ownership

- `default.nix` — `flake.overlays.clightd` and `flake.overlays.clight` (the
  patches) and `flake.nixosModules.clight` (overlays +
  `services.clight.enable = true` + the capture/kbd timeout settings below).
- `_clightd-wl-cleanup.patch` — the upstream fix, applied to
  `src/modules/screen_plugins/wl.c`.
- `_clight-kbd-dimmed-timeout.patch` — the dimmed-state keyboard fix, applied
  to clight's `src/modules/keyboard.c`.

## Local Contracts

- **The clightd patch, not a config knob, is the fix for the daemon.** On
  2026-12-14 every `nixos-rebuild switch` on ASAHI ended `status 4` with
  `clightd.service` core-dumping: `Failed to copy frame`, then SEGV at
  `si_addr=0x8` in `get_frame_brightness` → `method_getbrightness`. Root cause
  is upstream (Clightd 5.9, still unfixed on `master`): `wl_cleanup()`
  dereferences `output->buffer` unconditionally, but a failed screencopy
  never reaches `frame_handle_buffer_done()`, so `buffer` is NULL — `0x8` is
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
- **The clight patch makes dimmed ≠ off for the keyboard.** Upstream's
  KEYBOARD module pauses on *any* non-zero display state and zeroes the
  LED, and drops `KBD_BL_REQ` while dimmed. The dimmer idle-dims the
  screen 20s (battery) / 45s (AC) after the last input (clightd's Idle
  clients watch `/dev/input` via inotify), so the keyboard was off almost
  all the time the user was not actively typing — it looked permanently
  broken even though clight computed correct levels (live log 2026-12-14:
  ambient 0.000 → screen 0.000 → keyboard 0.799, with `KbdPct` and
  `/sys/class/leds/kbd_backlight/brightness` stuck at 0 while `DIMMED`;
  a `/dev/input` access undimmed the display and the LED jumped to
  `1 − BlPct` = 0.92 → 235, then the idle timeout killed it again). The
  patch pauses the module only on `DISPLAY_OFF` (DPMS; suspend still
  pauses as upstream), and while dimmed it arms a `CLOCK_MONOTONIC`
  timerfd for the configured kbd timeout, then zeroes the LED
  (`idle_off`) until the display undims, when the curve level is
  restored. Clightd's `KbdBacklight.Set` itself works (verified live:
  0.5 → brightness 128 via the bus, polkit `allow_active`).
- **Kbd timeouts here mean "seconds after dimming before the LED goes
  off".** `keyboard.timeouts = [15, 5]` (AC, battery — the upstream
  defaults, pinned explicitly in `default.nix` so they cannot drift)
  now drive that timer; total time from last input to keyboard-off is
  therefore AC 45+15s and battery 20+5s at upstream dimmer timeouts
  (unchanged). A timeout ≤ 0 still disables the module upstream
  (TIMEOUT pause). The patch keeps calling clightd's `SetTimeout`:
  ASAHI's pwm-leds has no `stop_timeout` sysattr, so it returns `false`
  harmlessly — do not chase that, and do not rebuild the timer around
  it. The DMS plugin's Keyboard section only *displays* `KbdPct` and
  these timeouts; it has no keyboard control (its sliders list
  `Backlight2` screen devices). The separate DMS `brightnessSlider`
  widget bound to `leds:kbd_backlight` is manual-only — clight
  overwrites it on the next backlight update.
- **Capture timeouts are shortened so ALS changes are noticed.**
  `backlight.ac_timeouts = [600, 600, 300]` and
  `batt_timeouts = [600, 300, 300]` ([day, night, event]) replace
  upstream `[600, 2700, 300]` / `[1200, 5400, 600]`: at upstream values
  a lights-out change went unnoticed for up to 90 minutes on battery
  at night (keyboard included), because the ambient capture timer is
  the only thing that re-reads the ALS on battery (the screen-content
  module's battery timeout is −1 upstream, so battery captures are
  cheap iio reads, no screencopies).
- **Drop each patch when upstream ships its fix.** For clightd: on a
  version bump, diff `wl_cleanup()` in the new `wl.c` first; if
  `output->buffer` is null-checked there, delete
  `_clightd-wl-cleanup.patch` and its overlay. For clight: check
  whether `keyboard.c` still pauses on `DISPLAY_DIMMED` (the
  `DISPLAY_UPD` handlers and the `KBD_BL_REQ` gate); if upstream keeps
  the keyboard lit while dimmed, delete
  `_clight-kbd-dimmed-timeout.patch` and its overlay. If the code moved,
  rebase the hunks — both patches are deliberately small and
  context-stable.
- **ASAHI only.** The import lives in the host preset, not a bundle, for
  the same reason as the host's other one-machine deltas: NIXPC has no
  ALS and never had clight enabled. Do not promote this into `desktop`.

## Work Guidance

- Do not edit either patch by trial-and-error against a live switch: build
  the package first (`nix build .#nixosConfigurations.ASAHI.pkgs.clightd`
  and `.#nixosConfigurations.ASAHI.pkgs.clight`, or the host toplevel) and
  read the patch phase output.
- New files in this directory are invisible to a git-flake eval until
  tracked: `git add -N modules/features/clight` (the
  `modules/AGENTS.md` untracked-module rule) — the patches are read by path
  from the flake source, so an untracked patch fails the build, not the
  parse.

## Verification

```sh
nix-instantiate --parse modules/features/clight/default.nix
nix build --impure --no-link '.#nixosConfigurations.ASAHI.pkgs.clightd'
nix build --impure --no-link '.#nixosConfigurations.ASAHI.pkgs.clight'
nix run .#verify -- --host ASAHI
nix flake check --impure
```

The builds prove the patches apply to the pinned `clightd`/`clight` and
compile. They do not prove the daemon survives a refused copy or that the
keyboard timer behaves — those need the deployed services, i.e. after a
switch on ASAHI:

```sh
sudo nixos-rebuild switch --impure --flake ~/.config/dendritic#ASAHI
busctl call org.clightd.clightd /org/clightd/clightd/Screen/Wl \
  org.clightd.clightd.Screen GetEmittedBrightness ss wayland-0 /run/user/1000
systemctl is-active clightd   # active; the call may error (EIO) — that is the fix working
journalctl -u clightd --since -1min --no-pager | grep -c SEGV   # 0
```

Keyboard backlight (do this in a dark room):

```sh
cat /sys/class/leds/kbd_backlight/brightness   # > 0 at the curve level (~204/255 on battery in the dark)
busctl --user get-property org.clight.clight /org/clight/clight org.clight.clight KbdPct
# Stop touching input: the screen dims after 20s (battery) / 45s (AC); the
# LED stays on, then goes off 5s / 15s later; typing undims and relights it.
# Shine a bright light on the ALS, then force a capture:
busctl --user call org.clight.clight /org/clight/clight org.clight.clight Capture bb true false
# -> screen backlight rises and the keyboard goes to its (bright-room) curve level, ~0
tail -n 5 /run/user/1000/clight/clight.log   # "Screen backlight: … -> Keyboard backlight: …"
```

A pre-switch smoke test that needs no root: run the built `clightd`
against a private `dbus-daemon` (`DBUS_SYSTEM_BUS_ADDRESS=unix:path=…`)
and call `GetEmittedBrightness` as the session user — it returns a real
brightness there. The failed-copy path itself is only reachable from
the root daemon in production, which is exactly why the null guards,
not the capture, are the contract.

## Child DOX Index

None.
