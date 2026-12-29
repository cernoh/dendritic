# maccel feature -- mouse acceleration driver plus its CLI/TUI for live tuning.
#
# NIXPC only. Upstream (Gnarus-G/maccel) ships one NixOS module,
# `nixosModules.default`, which owns `boot.kernelModules = [ "maccel" ]`,
# the optional modprobe parameter line, the `maccel` group, and the udev
# rules that hand the sysfs parameter files and `/dev/maccel` to that group.
# Its kernel module package is replaced by `_maccel-kernel.pkg.nix` below
# because upstream's raw `installPhase` bypasses kbuild's xz/sign steps and
# breaks the NixOS module aggregator.
#
# `enableCli = true` installs the `maccel` binary (CLI + ratatui TUI with the
# sensitivity graph), creates `/var/opt/maccel/resets`, and installs the udev
# rules that chgrp the parameter files to `maccel` when the module appears.
# `users.groups.maccel.members` is what lets the login user run it without
# sudo. The parameter options stay unset on purpose: the driver's built-in
# defaults apply (linear mode, SENS_MULT 1.0, ACCEL 0, ...) and `maccel tui`
# starts from them. Live CLI/TUI edits are session-only and revert at reboot;
# copy chosen values into the `parameters` block below to persist them.
#
# No GUI exists upstream: the TUI (with its sensitivity graph) is the only
# interactive frontend. The out-of-tree maccel-gui prototype is abandoned,
# unlicensed, pinned to an old maccel-core revision, and its binary runs on a
# mock store rather than sysfs.
{
  inputs,
  ...
}:
{
  flake.nixosModules.maccel =
    { config, lib, ... }:
    let
      maccelKernelModule = config.boot.kernelPackages.callPackage ./_maccel-kernel.pkg.nix {
        src = inputs.maccel;
      };
    in
    {
      imports = [ inputs.maccel.nixosModules.default ];

      hardware.maccel = {
        enable = true;
        enableCli = true;
        # parameters = {
        #   mode = "synchronous";
        #   sensMultiplier = 1.0;
        #   ...
        # };
      };

      # Upstream's module.nix installs a raw `maccel.ko`, which fails the
      # NixOS module aggregation (`cat: .../maccel.ko.cer: No such file or
      # directory`) because kbuild never compressed/signed it.
      # `_maccel-kernel.pkg.nix` runs kbuild's modules_install instead.
      #
      # Do not mkForce `boot.extraModulePackages`: that list is shared with
      # nvidia-open and hid-tmff2, and forcing it drops every other
      # out-of-tree module from the booted system. Append the patched module
      # normally, then rebuild only the module tree with upstream's broken
      # `maccel-dkms` entry filtered out.
      boot.extraModulePackages = [ maccelKernelModule ];

      system.modulesTree = lib.mkForce (
        let
          kernelModules = lib.getOutput "modules" config.boot.kernelPackages.kernel;
          otherPackages = lib.filter (p: (p.pname or "") != "maccel-dkms") config.boot.extraModulePackages;
        in
        [ kernelModules ] ++ otherPackages ++ [ maccelKernelModule ]
      );

      users.groups.maccel.members = [ config.dendritic.userName ];
    };
}
