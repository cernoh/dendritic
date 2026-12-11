# t3code feature — T3 Code desktop client; headless server OFF.
#
# Upstream ships `programs.t3code` in Home Manager (client package,
# themes/keybindings/user- and client-settings, and a `server` submodule);
# this feature is the enable switch plus two local contracts. Anything
# exotic (themes, keybindings, settings, `mutable*`, `server.extraArgs`,
# `server.environmentFile`) goes straight into the upstream option, not
# into a local wrapper.
#
# Opt in from a host's `home-manager.users.<name>.imports`:
#   imports = [ self.homeManagerModules.t3code ];
#
# The `programming` bundle injects this module through
# `home-manager.sharedModules`, so importing `programming` (as NIXPC
# does) is the whole enable switch.
#
# - `server.enable = false` (for now). The desktop app spawns its OWN
#   backend at startup ("bootstrap backend start requested", sequential
#   port scan from 3773). With the HM headless server (`t3 serve` as
#   `t3code.service`) already owning 3773, the desktop was pushed to
#   3774, its `desktop:get-local-environment-bearer-token` handler
#   failed with `DesktopLocalEnvironmentAuthBackendNotConfiguredError`,
#   and the app quit ~10s later. Re-enabling the background server
#   needs the desktop pointed at that external server first — do not
#   just flip this back on.
# - The desktop binary is wrapped with `--ozone-platform=x11`. Under
#   Wayland the Electron/Chromium GPU process logs `'--ozone-platform=
#   wayland' is not compatible with Vulkan. Consider switching to
#   '--ozone-platform=x11' or disabling Vulkan`
#   (`ui/ozone/platform/wayland/gpu/wayland_surface_factory.cc`); the
#   X11 platform (via XWayland on mango) is Chromium's own suggested
#   switch. Upstream's wrapper is a `makeCWrapper` binary, so the
#   system-wide `NIXOS_OZONE_WL` (`wayland-base`) is never translated
#   into a flag for it — hence the explicit wrapper here, following
#   the `ghostty` feature's `symlinkJoin` shape. The flag precedes
#   `"$@"`, so desktop-entry `%U` and CLI args still pass through.
{
  ...
}:
{
  # Home-manager feature module. Import IS enabling.
  flake.homeManagerModules.t3code =
    {
      pkgs,
      ...
    }:
    let
      t3codeX11 = pkgs.symlinkJoin {
        name = "t3code-x11";
        paths = [ pkgs.t3code ];
        postBuild = ''
          rm -f "$out/bin/t3code-desktop"
          cat > "$out/bin/t3code-desktop" <<'WRAPPER'
          #!${pkgs.runtimeShell}
          exec "${pkgs.t3code}/bin/t3code-desktop" --ozone-platform=x11 "$@"
          WRAPPER
          chmod +x "$out/bin/t3code-desktop"
        '';
        meta.mainProgram = "t3code-desktop";
      };
    in
    {
      programs.t3code = {
        enable = true;
        package = t3codeX11;
        # Desktop owns its backend lifecycle; see the header.
        server.enable = false;
      };
    };
}
