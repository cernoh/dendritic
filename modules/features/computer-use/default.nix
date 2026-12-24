# Computer-use toolchain: observe and drive a Wayland session from the shell.
# This covers agent GUI work (screenshot plus vision loops, scripted input) as
# well as manual screen capture (issue #146).
#
# One concern per feature dir. NixOS-scoped: every process in the session can
# use these binaries, and both hosts run a wlroots-based Wayland desktop
# (NIXPC mango, ASAHI niri).
#
# Included:
#   grim          wlroots screencopy — whole-layout, per-output, and region PNG
#   slurp         region picker for `grim -g "$(slurp)"`
#   wayland-utils wayland-info: which protocols the compositor really exposes
#   wlr-randr     output geometry and EDID ground truth
#   wlrctl        pointer injection plus foreign-toplevel control
#   wtype         keyboard injection via zwp_virtual_keyboard_manager_v1
#   cua-driver    Cua Driver CLI/MCP server, pinned Nix package from the
#                 upstream release tarball (see _cua-driver.pkg.nix)
#
# Deliberately absent:
#   - wl-clipboard: NIXPC gets wl-clipboard-rs through `mango`, ASAHI gets the
#     C wl-clipboard through the `clipboard` HM feature. A third copy here
#     would collide on wl-copy/wl-paste inside the system profile.
#   - ydotool: it needs write access to /dev/uinput, which is root-only here.
#   - xdotool / wmctrl: X11 only, useless under Wayland.
#
# `mango` also installs grim and slurp for its screenshot bindings. The
# duplicate is the same derivation, so buildEnv de-duplicates by store path.
#
# The cua-driver is Nix-packaged, not patched at activation: the old
# home.activation.cuaDriver copied the npm `@amaster.ai/pi-computer-use` ELF
# into ~/.local/share/cua-driver, which broke when that npm dependency was
# removed and named a store glibc a rebuild could collect. `packages.cua-driver`
# pins the upstream release asset, patches its interpreter/rpath in the store,
# and puts `cua-driver` on PATH for every agent/client (OpenCode's MCP entry
# in features/opencode resolves it by name).
#
# Also turns on the AT-SPI2 accessibility bus (org.a11y.Bus). The cua-driver
# inspects the desktop through it; with the bus unowned the driver reports
# `ax_capability` down and every element-tree tool fails, even on a live
# session. Enabling at-spi2-core starts the bus and stops the module's default
# NO_AT_BRIDGE=1 / GTK_A11Y=none overrides (what actually silences GTK a11y);
# the dconf key flips toolkit-accessibility so GTK apps publish their tree.
#
# Opt in from a host: imports = [ self.nixosModules.computerUse ];
# attrs/desktop imports it, so both hosts get it.
{ ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.cua-driver = pkgs.callPackage ./_cua-driver.pkg.nix { };
    };

  flake.nixosModules.computerUse =
    { pkgs, ... }:
    let
      cuaDriver = pkgs.callPackage ./_cua-driver.pkg.nix { };
    in
    {
      environment.systemPackages = with pkgs; [
        grim
        slurp
        wayland-utils
        wlr-randr
        wlrctl
        wtype
        cuaDriver
      ];

      # The cua-driver sees the desktop through AT-SPI2 (org.a11y.Bus). With the
      # bus unowned it reports ax_capability down and every element-tree tool
      # (get_window_state, element click/type/set_value) fails, even on a live
      # Wayland session. at-spi2-core starts the bus (dbus + systemd user unit)
      # and, by being enabled, stops the module's default NO_AT_BRIDGE=1 /
      # GTK_A11Y=none session overrides — those env vars are what actually
      # silence the GTK accessibility bridge. The dconf key flips
      # org.gnome.desktop.interface toolkit-accessibility, the switch the
      # driver's own probe names, so GTK apps publish their accessibility tree.
      # Host-agnostic: mango (NIXPC) and niri (ASAHI) both expose AT-SPI2 over
      # the session D-Bus, so this needs no per-host option.
      services.gnome.at-spi2-core.enable = true;
      programs.dconf.enable = true;
      programs.dconf.profiles.user.databases = [
        {
          settings."org/gnome/desktop/interface".toolkit-accessibility = true;
        }
      ];
    };
}
