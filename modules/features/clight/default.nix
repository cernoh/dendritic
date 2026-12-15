# Clight feature — the `clight` ambient-brightness client plus the
# `clightd` system daemon it talks to, with both patched in-tree.
#
# Import IS enabling (`../AGENTS.md`): ASAHI imports this module because
# the DMS DankClight plugin drives both halves — the user `clight`
# service's Conf.* properties on the session bus, and clightd's
# Backlight/Backlight2/KbdBacklight objects on the system bus. The
# machine has a real ALS (`aop-sensors-als`, `in_illuminance_input`),
# so Sensor.Capture works; what does not work unpatched is
# screen-emitted-brightness capture: Mango answers the root-owned
# daemon's wlr-screencopy `capture_output` with the protocol `failed`
# event (the same call made as the session user succeeds), and clightd
# 5.9 segfaults in `wl_cleanup()` on that path — see
# `_clightd-wl-cleanup.patch` and `./AGENTS.md`. The patch rides an
# overlay on nixpkgs' `clightd`, so `services.clight` (which names
# `pkgs.clightd` itself) picks the fixed binary up with no second
# enable switch.
#
# The second patch is on the user `clight` client and is about the
# keyboard LED (`/sys/class/leds/kbd_backlight`, clightd's
# KbdBacklight object — Set works, verified live). Upstream pauses the
# KEYBOARD module and zeroes the LED on ANY non-zero display state,
# DISPLAY_DIMMED included, so the keyboard died with the idle dimmer
# (20s battery / 45s AC after last input) and looked permanently
# broken. `_clight-kbd-dimmed-timeout.patch` pauses only on DPMS-off
# (and suspend, as before) and instead runs the configured kbd timeout
# as a timer while dimmed: lit in the dark after input, off after a
# short idle timeout, relit from the kbd curve on undim. The timeouts
# below pin the values that timer (and the DMS plugin's Keyboard
# timeout display) uses: `keyboard.timeouts = [ AC, BATT ]`, the
# upstream defaults made explicit so they cannot drift silently.
#
# The backlight capture timeouts are shortened from upstream
# (batt night 5400s / AC night 2700s) because at those values ambient
# changes — lights out included — went unnoticed for up to 90 minutes
# on battery, keyboard included. Arrays are [day, night, event] per
# `backlight.ac_timeouts`/`batt_timeouts` in clight's config loader.
# ALS recapture is a cheap iio read; on battery the screen-content
# module is disabled upstream, so these cost no screencopies.
{
  self,
  ...
}:
{
  flake.overlays.clightd = final: prev: {
    clightd = prev.clightd.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./_clightd-wl-cleanup.patch ];
    });
  };

  flake.overlays.clight = final: prev: {
    clight = prev.clight.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./_clight-kbd-dimmed-timeout.patch ];
    });
  };

  flake.nixosModules.clight =
    { ... }:
    {
      nixpkgs.overlays = [
        self.overlays.clightd
        self.overlays.clight
      ];
      services.clight.enable = true;
      services.clight.settings = {
        backlight = {
          ac_timeouts = [
            600
            600
            300
          ];
          batt_timeouts = [
            600
            300
            300
          ];
        };
        keyboard.timeouts = [
          15
          5
        ];
      };
    };
}
