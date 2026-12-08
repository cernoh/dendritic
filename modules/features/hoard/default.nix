# hoard feature — game save backup and sync on NIXPC.
#
# [Hoard](https://github.com/rleeon/hoard) is a versioned, verified backup for
# game saves: `hoardd` watches watched folders and talks to Hoard One or a
# self-hosted server, and `hoard` is the thin CLI. This feature installs both
# from the pinned release tarball, adds the release's desktop AppImage as
# `hoard-desktop` (with its menu entry and icons), and makes `hoardd` a Home
# Manager user service so syncing
# does not depend on an open terminal or desktop app.
#
# Scope and shape, both deliberate:
#   - NIXPC only, imported by `attrs/gaming`; ASAHI stays untouched.
#   - Clients only: `hoard`, `hoardd`, and the GUI `hoard-desktop` (the pinned
#     AppImage, run through `appimage-run`). `hoard-server` and `hoard-admin`
#     are NOT installed. Connecting to a server is a user action (`hoard login`).
#   - The unit is `hoard.service`, not upstream's `hoard-sync.service`. Upstream
#     writes that unit into ~/.config/systemd/user from `hoard sync start`,
#     with a store path baked into ExecStart that breaks on the next GC. Keep
#     the two distinct: manage this one with `systemctl --user ... hoard`,
#     and do not run `hoard install`, `hoard upgrade`, or `hoard sync
#     start|stop|autostart`. Updates arrive by bumping the pin in
#     `_hoard.pkg.nix`.
#
# A NixOS module is the enable switch; it injects the home-manager half the
# same way `features/herdr` does, so this import is all a bundle has to say.
{ self, moduleWithSystem, ... }:
{
  flake.homeManagerModules.hoard = moduleWithSystem (
    { self', pkgs, ... }:
    {
      lib,
      config,
      ...
    }:
    let
      cfg = config.services.hoard;
      hoardd = lib.getExe' cfg.package "hoardd";
    in
    {
      options.services.hoard = {
        package = lib.mkOption {
          type = lib.types.package;
          default = self'.packages.hoard;
          defaultText = lib.literalExpression "self.packages.<system>.hoard";
          description = "The pinned Hoard package whose `hoardd` runs the user service.";
        };
      };

      config = {
        # The CLI is a user tool; the user profile is where it belongs.
        home.packages = [ cfg.package ];

        # systemd.user.services.* starts with systemd's compiled-in PATH, which
        # has no /run/current-system/sw/bin. List what the daemon may shell out
        # to instead of relying on the ambient session PATH.
        systemd.user.services.hoard = {
          Unit = {
            Description = "Hoard game save sync service";
            Documentation = [ "https://github.com/rleeon/hoard" ];
          };

          Service = {
            Type = "simple";
            # hoardd exits 75 when its own binary was replaced so the service
            # manager restarts it; on-failure covers that and real crashes.
            # A second daemon loses the socket bind and exits 0, so a clean stop
            # is not resurrected.
            ExecStart = hoardd;
            Environment = [
              "PATH=${
                lib.makeBinPath [
                  pkgs.coreutils
                  pkgs.systemd
                ]
              }"
            ];
            Restart = "on-failure";
            RestartSec = 5;
          };

          Install.WantedBy = [ "default.target" ];
        };
      };
    }
  );

  flake.nixosModules.hoard = _: {
    config.home-manager.sharedModules = [ self.homeManagerModules.hoard ];
  };

  perSystem =
    { pkgs, ... }:
    let
      hoard = pkgs.callPackage ./_hoard.pkg.nix { };
    in
    {
      packages.hoard = hoard;

      apps.hoard = {
        type = "app";
        program = "${hoard}/bin/hoard";
      };

      apps.hoard-desktop = {
        type = "app";
        program = "${hoard}/bin/hoard-desktop";
      };
    };
}
