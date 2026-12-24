# wheel — Thrustmaster FFB + Oversteer

## Purpose
NIXPC-only feature: the patched `hid-tmff2` kernel module (T248 on this host)
and the Oversteer tuning GUI.

## Ownership
`default.nix` owns module loading, the Oversteer package and the udev rule.
`_hid-tmff2.pkg.nix` overrides only `src` on nixpkgs' package; the carried
patches are described there and live in `hid-tmff2/`. `99-thrustmaster-wheel-perms.rules`
is Oversteer's upstream permission rule with `autocenter` added to the T248
chmod list (the driver now exposes that sysfs attribute).

## Local Contracts
- `hid-tmff2` builds against `config.boot.kernelPackages`, never
  `pkgs.linuxPackages_latest`, and loads as `hid-tmff-new` (the upstream module
  file name; the driver directory/sysfs name is `tmff2`).
- Carried T248 patches: report-7 pedal remap/inversion, `ffb_direction_sign = -1`
  because a positive level turns this wheel left, ignoring `FF_AUTOCENTER` events
  from games (ETS2 sends 2 on open and 0 when driving starts, which would wipe
  Oversteer's value) so hardware centering is owned by the `autocenter` sysfs
  attribute (default 100% on T248) that Oversteer reads and writes.
  Upstream's zero fuzz/flat input fix is kept unchanged.
- Oversteer needs write access to the HID sysfs attributes
  `range gain autocenter spring_level damper_level friction_level`;
  `services.udev.extraRules` installs `99-thrustmaster-wheel-perms.rules` from
  this directory. Never copy rules into `/etc` or `/usr` by hand on NixOS.
- Game profiles are user-owned, not Nix-rendered; ETS2 steering/FFB tuning stays
  in the ETS2 profile files. Oversteer profiles live under
  `~/.config/oversteer/profiles/` and stay editable in the GUI; the module only
  grants sysfs permissions and must not write wheel values itself.
- T248's `autocenter` is driven through the sysfs attribute (`autocenter_store`
  calls the low-level setter, including 0 to disable). Oversteer reads and
  writes that file; the udev rule chmods all six attributes on T248.

## Verification
- `nix-instantiate --parse modules/features/wheel/default.nix`
- `nix eval .#nixosConfigurations.NIXPC.config.services.udev.extraRules --impure --raw`
  contains the Thrustmaster rule.
- After switching: `ls -l /sys/bus/hid/devices/*044F*/range` is writable by the
  user, and Oversteer starts without the permission error.
