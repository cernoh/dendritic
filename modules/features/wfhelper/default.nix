# wfhelper feature — the Warframe companion desktop app on NIXPC.
#
# [WFHelper](https://github.com/WFHelper/WFHelper) reads inventory, prices it
# with warframe.market, scans relic/riven rewards on screen and tracks
# arbitration runs from EE.log. Imported by `attrs/gaming` (NIXPC only); import
# IS enabling, so there is no `enable` flag (`../AGENTS.md`).
#
# Two things are installed from this one import:
#   - the pinned release AppImage as `self.packages.<system>.wfhelper`, unpacked
#     with `appimageTools.extract` and run **natively** (patchelf + wrapper, no
#     `wrapAppImage`/`buildFHSEnv` bubblewrap sandbox — the sandbox's user
#     namespace is what blocks the memory read), with a menu entry and icon;
#   - `kernel.yama.ptrace_scope = 0`, which upstream documents as required for
#     the "Read from the running game" inventory source and mission tracking.
#     That is a host-wide sysctl, not an app setting: see ./AGENTS.md.
#
# Screen capture portals and the login keyring are already provided by
# `system/portals` and `system/wayland`. The Steam launch option
# `PROTON_LOG=1 %command%` (instant overlays) stays a user action.
{ self, moduleWithSystem, ... }:
let
  name = "wfhelper";
in
{
  flake.nixosModules.${name} = moduleWithSystem (
    { self', ... }:
    {
      environment.systemPackages = [ self'.packages.${name} ];

      # Upstream: inventory from the running game and EE.log mission tracking
      # read process memory, which Linux blocks at ptrace_scope=1. Without this
      # the app still runs but those two features fail. Set here so importing
      # gaming is the whole enable switch; the consequence is documented in
      # ./AGENTS.md.
      boot.kernel.sysctl."kernel.yama.ptrace_scope" = 0;
    }
  );

  perSystem =
    { pkgs, ... }:
    let
      wfhelper = pkgs.callPackage ./_wfhelper.pkg.nix { };
    in
    {
      packages.${name} = wfhelper;

      apps.${name} = {
        type = "app";
        program = "${wfhelper}/bin/wfhelper";
      };
    };
}
