# wheel feature -- Thrustmaster wheel support: the hid-tmff2 force-feedback
# kernel module plus the oversteer tuning GUI.
#
# The module must be built against the kernel THIS host boots, and it must be
# LOADED. `environment.systemPackages` does neither: it copies the .ko into the
# system profile and stops there, so no modalias is registered, udev never binds
# it, and the wheel stays on hid-generic -- which implements no EV_FF at all, so
# every force-feedback effect a game uploads is silently dropped. That was this
# host's state until 2026-11-29; the wheel had a working FFB driver sitting
# unused in the Nix store.
{
  self,
  ...
}:
{
  flake.nixosModules.wheel =
    {
      config,
      pkgs,
      ...
    }:
    let
      # The vendored, patched source. See _hid-tmff2.pkg.nix for what the patch
      # changes and why; it overrides only `src` on the nixpkgs package.
      hidTmff2 = import ./_hid-tmff2.pkg.nix {
        inherit (config.boot.kernelPackages) hid-tmff2;
      };
    in
    {
      # config.boot.kernelPackages, never pkgs.linuxPackages_latest: the channel
      # moves independently of the booted kernel (it had already drifted to 7.3.6
      # while this host ran 7.3.4), and an out-of-tree module built against the
      # wrong kernel is rejected by insmod with a vermagic mismatch that reads
      # like a broken driver rather than a version skew.
      boot.extraModulePackages = [ hidTmff2 ];

      # The upstream Makefile names the module `hid-tmff-new`, not `hid-tmff2`,
      # and modprobe resolves by file name.
      boot.kernelModules = [ "hid-tmff-new" ];

      # Oversteer writes range/gain/spring_level/damper_level/friction_level
      # in the HID device's sysfs directory; the driver exposes them root-only
      # unless the wheel vendor's udev rule chmods them to 0666. The rule file
      # is the one shipped in Oversteer's data/udev, moved into this feature so
      # it is installed by the NixOS generation instead of a mutable /etc tree.
      services.udev.extraRules = builtins.readFile ./99-thrustmaster-wheel-perms.rules;

      environment.systemPackages = [
        self.packages.${pkgs.stdenv.hostPlatform.system}.wheel
      ];
    };

  perSystem =
    {
      pkgs,
      ...
    }:
    {
      packages.wheel = pkgs.oversteer;
    };
}
