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
# - Theming follows the Dux shell's matugen palette at runtime, in BOTH
#   appearances. DMS has no built-in T3 template, so this feature registers
#   a user template (`matugen/dms/configs/t3code.toml`, the plugin-config
#   dir DMS's matugen runner appends to its merged config on every run)
#   whose input is `matugen/t3code-theme.json` and whose output is
#   `~/.t3/userdata/themes/matugen.json`. One matugen run carries both
#   palettes (`{{colors.<role>.dark.hex}}` and `.light.hex`), so the single
#   emitted file is one theme with a dark base (`appearance = "dark"`,
#   plus `canvas`/`accent` so T3 can also derive a palette from it) and a
#   complete `variants.light`; every one of T3's colour roles is mapped
#   from an M3 role in both halves, so no built-in colour leaks through.
#   `userSettings.defaultTheme = "matugen"` selects it; the light/dark/
#   system appearance switch inside T3 then picks the matching half.
#   Two consequences fix the shape of this file:
#   - `programs.t3code.themes` stays unset. Upstream's activation copies
#     each declared theme over `~/.t3/userdata/themes/<id>.json` on every
#     switch, which would clobber the matugen-written file with a
#     build-time palette until the next wallpaper change. The matugen
#     output is the only writer; T3's server watches the themes dir and
#     republishes `environmentThemes` when the file changes (the desktop
#     itself reapplies on its next theme refresh/launch).
#   - The template is NOT in `programs.t3code.themes` for the same reason,
#     and it is not rendered from `self.scheme`: like GTK/Qt/MangoWM/
#     ghostty/Pi, T3 Code is a runtime-palette surface (the sixth; see
#     `features/dux/AGENTS.md` and `docs/.../color-source-and-theming.mdx`).
#     Before DMS's first matugen run at login the file simply does not
#     exist and T3 shows its built-in theme.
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
# - Version is locally overridden to the newest upstream release
#   (`_t3code.pkg.nix`): nixpkgs' `t3code` still carries 0.1.8 and a
#   flake update cannot move past whatever nixpkgs has merged. The
#   override reuses nixpkgs' derivation and wrapper unchanged, replacing
#   only version/src and the two lockfile hashes. Delete it and use
#   `pkgs.t3code` directly once the pinned nixpkgs reaches that version.
# - T3 Connect is enabled in the build: `_t3code.pkg.nix` bakes upstream's
#   production public config (Clerk publishable key, JWT template, CLI
#   OAuth client ID, relay URL — public identifiers from `.env.example`,
#   as in official builds) into the bundles; without it the nix build
#   reports Connect unavailable. Linking a T3 account stays a user action
#   outside Nix (`t3 connect`, or the desktop's Connect settings).
{
  ...
}:
{
  # Home-manager feature module. Import IS enabling.
  flake.homeManagerModules.t3code =
    {
      config,
      pkgs,
      ...
    }:
    let
      # nixpkgs' t3code at the newest upstream version; see the header
      # and `_t3code.pkg.nix` for why this is not yet `pkgs.t3code`.
      t3codePinned = import ./_t3code.pkg.nix { inherit pkgs; };
      t3codeX11 = pkgs.symlinkJoin {
        name = "t3code-x11";
        paths = [ t3codePinned ];
        postBuild = ''
          rm -f "$out/bin/t3code-desktop"
          cat > "$out/bin/t3code-desktop" <<'WRAPPER'
          #!${pkgs.runtimeShell}
          exec "${t3codePinned}/bin/t3code-desktop" --ozone-platform=x11 "$@"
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
        # The matugen-written theme (see the header). Selecting it here is
        # a default, not a pin inside the app: changing theme in T3's UI
        # still works until the next activation re-merges this value.
        userSettings.defaultTheme = "matugen";
      };

      # DMS matugen user template: registered in the plugin-config dir DMS
      # appends to its merged matugen config on every wallpaper/theme run
      # (`~/.config/matugen/dms/configs/*.toml`), so this feature never has
      # to claim the user's own `~/.config/matugen/config.toml`. The input
      # is this feature's template file (a store path, regenerated with the
      # generation); the output is a regular file T3's server watches.
      xdg.configFile."matugen/templates/t3code-theme.json".source = ./matugen/t3code-theme.json;
      xdg.configFile."matugen/dms/configs/t3code.toml".text = ''
        [templates.t3code]
        input_path = '${config.xdg.configFile."matugen/templates/t3code-theme.json".source}'
        output_path = '${config.home.homeDirectory}/.t3/userdata/themes/matugen.json'
      '';
    };
}
