# Clight feature — the `clight` ambient-brightness client plus the
# `clightd` system daemon it talks to, with the daemon patched in-tree.
#
# Import IS enabling (`../AGENTS.md`): ASAHI imports this module because
# the DMS DankClight plugin drives both halves — the user `clight`
# service's Conf.* properties on the session bus, and clightd's
# Backlight/Backlight2 objects on the system bus. The machine has a real
# ALS (`aop-sensors-als`, `in_illuminance_input`), so Sensor.Capture
# works; what does not work unpatched is screen-emitted-brightness
# capture: Mango answers the root-owned daemon's wlr-screencopy
# `capture_output` with the protocol `failed` event (the same call made
# as the session user succeeds), and clightd 5.9 segfaults in
# `wl_cleanup()` on that path — see `_clightd-wl-cleanup.patch` and
# `./AGENTS.md`. The patch rides an overlay on nixpkgs' `clightd`, so
# `services.clight` (which names `pkgs.clightd` itself) picks the fixed
# binary up with no second enable switch.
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

  flake.nixosModules.clight =
    { ... }:
    {
      nixpkgs.overlays = [ self.overlays.clightd ];
      services.clight.enable = true;
    };
}
