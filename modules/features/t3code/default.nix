# t3code feature — T3 Code desktop client; headless server ON (it is
# the T3 Connect host).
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
# - `server.enable = true`: the headless server (`t3 serve` as the HM
#   user unit `t3code.service`, `--no-browser`) is what keeps this host
#   reachable through T3 Connect — its managed cloudflared tunnel only
#   exists while a server runs, so with the server off the tunnel was
#   down whenever the desktop was closed (HTTP 530, `tunnel_down`).
#   The desktop attaches to the running server on 3773 instead of
#   spawning its own backend (verified on 0.1.16, 2026-12-14: one
#   listener, desktop stays up, no bearer-token failure) — this
#   replaces the earlier server-off contract, under which the desktop
#   spawned its own backend and an HM server beside it made it quit.
#   Do NOT use upstream's `t3 service install` for this: it downloads
#   a pinned foreign runtime into `~/.t3/runtime/versions` and fails
#   verification on NixOS (exit 127), besides bypassing the Nix pin
#   and the wrapper's cloudflared override. If `t3 connect status`
#   reports the tunnel missing while the server runs, re-provision
#   the link under the stored account — `t3 connect unlink`, then
#   `t3 connect link`, then restart `t3code.service` (the unlink
#   revokes the relay-side record; no browser sign-in is needed
#   while a stored credential exists). See `AGENTS.md`.
# - Theming follows the Dux shell's matugen palette at runtime, in BOTH
#   appearances. DMS has no built-in T3 template, so this feature registers
#   a user template (`matugen/dms/configs/t3code.toml`, the plugin-config
#   dir DMS's matugen runner appends to its merged config on every run)
#   whose input is `matugen/t3code-theme.json` and whose outputs are
#   `~/.t3/userdata/themes/matugen.json` (server home) and
#   `~/.t3-desktop/userdata/themes/matugen.json` (desktop client home,
#   see the client-home bullet below). One matugen run carries both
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
#     outputs are the only writers; each home's server watches its
#     themes dir and republishes `environmentThemes` when the file
#     changes (the desktop itself reapplies on its next theme
#     refresh/launch).
#   - The template is NOT in `programs.t3code.themes` for the same reason,
#     and it is not rendered from `self.scheme`: like GTK/Qt/MangoWM/
#     ghostty/Pi, T3 Code is a runtime-palette surface (the sixth; see
#     `features/dux/AGENTS.md` and `docs/.../color-source-and-theming.mdx`).
#     Before DMS's first matugen run at login the file simply does not
#     exist and T3 shows its built-in theme.
# - The desktop runs under a SEPARATE client home (`~/.t3-desktop`,
#   the wrapper's default `T3CODE_HOME`). The server owns `~/.t3`:
#   its home-ownership lock makes any desktop sharing that home quit
#   with "This T3 home is unavailable" (verified on 0.1.16 — the
#   desktop's preflight error-boxes and exits whenever a live server
#   owns its state dir, service-managed or not; only an SSH-launched
#   server yields). With its own home the desktop spawns a scratch
#   loopback backend there (3774) and pairs to the running server
#   (3773) as a remote environment — the flow the dialog itself
#   prescribes. One-time pairing: mint a link with `t3 pair` on the
#   host and open it in the desktop (or pair from the desktop's
#   environment UI). Upstream HM hardcodes `~/.t3/userdata` for
#   themes/settings, so this feature mirrors the theme into the
#   client home itself: a second matugen template output, plus an
#   activation merger (upstream's own `mkImpureConfigMerger` shape)
#   writing `defaultTheme = "matugen"` into
#   `~/.t3-desktop/userdata/settings.json`. The server home's copy
#   serves the paired/server environments (web and mobile clients);
#   the client home's copy themes the desktop's local environment.
#   An explicit `T3CODE_HOME` in the environment wins over the
#   wrapper's default.
# - The desktop binary's ozone platform is per-arch. On x86_64 (NIXPC,
#   scale-1 panels) it stays `--ozone-platform=x11`: under Wayland the
#   Electron/Chromium GPU process logs `'--ozone-platform=wayland' is
#   not compatible with Vulkan. Consider switching to
#   '--ozone-platform=x11' or disabling Vulkan`
#   (`ui/ozone/platform/wayland/gpu/wayland_surface_factory.cc`), and
#   X11 via XWayland is Chromium's own suggested switch — at scale 1
#   there is no scaling mismatch for it to expose. On aarch64 (ASAHI)
#   it is `--ozone-platform=wayland` with Vulkan disabled instead
#   (the Helium-on-NIXPC trio): ASAHI's panel runs at scale 1.75
#   (`hosts/ASAHI/_mango-settings.nix`), and an X11/XWayland client
#   there renders at the wrong logical size and is upscaled blurry
#   by the compositor (big and blurry, 2026-12-15) — native Wayland
#   is the only path that receives the fractional scale and renders
#   crisp at it. Gate on `hostPlatform.isAarch64` like the widevine
#   pointer in `features/helium`, not on the host name. Upstream's
#   wrapper is a `makeCWrapper` binary, so the system-wide
#   `NIXOS_OZONE_WL` (`wayland-base`) is never translated into a flag
#   for it — hence the explicit wrapper here, following the
#   `ghostty` feature's `symlinkJoin` shape. The flags precede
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
# - Ascend custom frontend: `_ascend-frontend.pkg.nix` builds the T3 Swap
#   overlay from the pinned commit's apps/web diff (patched onto upstream
#   v0.1.18) as `packages.<system>.t3code-ascend-frontend`; activation
#   copies a changed build into the author's stable
#   `~/.local/share/t3code-custom-frontend` folder. Pick it once via
#   View → Use Custom Frontend…; the setting stays in desktop-settings so
#   View → Restore Bundled Frontend remains available. See AGENTS.md.
{
  moduleWithSystem,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.t3code-ascend-frontend = pkgs.callPackage ./_ascend-frontend.pkg.nix { };
    };

  # Home-manager feature module. Import IS enabling.
  flake.homeManagerModules.t3code = moduleWithSystem (
    { self', ... }:
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # nixpkgs' t3code at the newest upstream version; see the header
      # and `_t3code.pkg.nix` for why this is not yet `pkgs.t3code`.
      t3codePinned = import ./_t3code.pkg.nix { inherit pkgs; };
      # The desktop's separate client home (see the header): upstream's
      # HM module hardcodes `~/.t3/userdata`, so the client-home theme
      # wiring below mirrors its settings activation by hand.
      t3codeDesktopUserDataDir = "${config.home.homeDirectory}/.t3-desktop/userdata";
      jsonFormat = pkgs.formats.json { };
      json5 = pkgs.python3Packages.toPythonApplication pkgs.python3Packages.json5;
      # Per-arch ozone flags (see the header): native Wayland with
      # Vulkan off on aarch64 (ASAHI, scale 1.75), X11 on x86_64
      # (NIXPC, scale 1). The Vulkan-off trio is load-bearing, not
      # cosmetic — dropping it reintroduces the mapped-but-unpainted
      # window on the Wayland path (see `features/nixpc-desktop`).
      desktopOzoneFlags =
        if pkgs.stdenv.hostPlatform.isAarch64 then
          "--ozone-platform=wayland --disable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
        else
          "--ozone-platform=x11";
      isAarch64 = pkgs.stdenv.hostPlatform.isAarch64;
      t3codeDesktop = pkgs.symlinkJoin {
        name = if isAarch64 then "t3code-wayland" else "t3code-x11";
        paths = [ t3codePinned ];
        postBuild = ''
          rm -f "$out/bin/t3code-desktop"
          cat > "$out/bin/t3code-desktop" <<'WRAPPER'
          #!${pkgs.runtimeShell}
          export T3CODE_HOME="''${T3CODE_HOME:-${config.home.homeDirectory}/.t3-desktop}"
          exec "${t3codePinned}/bin/t3code-desktop" ${desktopOzoneFlags} "$@"
          WRAPPER
          chmod +x "$out/bin/t3code-desktop"
        '';
        meta.mainProgram = "t3code-desktop";
      };
    in
    {
      programs.t3code = {
        enable = true;
        package = t3codeDesktop;
        # The always-on headless server that carries the T3 Connect
        # tunnel; the desktop attaches to it. See the header.
        server.enable = true;
        server.extraArgs = [ "--no-browser" ];
        # The matugen-written theme (see the header). Selecting it here is
        # a default, not a pin inside the app: changing theme in T3's UI
        # still works until the next activation re-merges this value.
        userSettings.defaultTheme = "matugen";
      };

      # Client-home theme selection (see the header): merge
      # `defaultTheme = "matugen"` into the desktop home's
      # settings.json with upstream's own merger shape, and make sure
      # its themes dir exists before the first matugen run writes there.
      home.activation.t3codeDesktopThemeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        lib.hm.generators.mkImpureConfigMerger {
          inherit pkgs;
          format = "json";
          empty = "{}";
          jqOperation = "$dynamic * $static";
          path = "${t3codeDesktopUserDataDir}/settings.json";
          mode = "600";
          staticSettings = jsonFormat.generate "t3code-desktop-settings" {
            defaultTheme = "matugen";
          };
          reader = "${lib.getExe json5} --as-json";
        }
      );

      home.activation.t3codeDesktopThemesDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [[ ! -v DRY_RUN ]]; then
          ${lib.getExe' pkgs.coreutils "mkdir"} -p ${lib.escapeShellArg "${t3codeDesktopUserDataDir}/themes"}
        fi
      '';

      # Ascend custom frontend: keep a stable, writable directory for T3's
      # folder picker and watcher (View -> Use Custom Frontend...). The
      # author's installer uses the same ~/.local/share path; activation
      # replaces it only when the pinned store build changes, so Restore
      # Bundled Frontend stays a manual choice rather than a Nix setting.
      home.activation.t3codeAscendFrontend = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [[ ! -v DRY_RUN ]]; then
          ascendStore=${lib.escapeShellArg self'.packages.t3code-ascend-frontend};
          ascendTarget=${lib.escapeShellArg "${config.home.homeDirectory}/.local/share/t3code-custom-frontend"};
          ascendMarker=${lib.escapeShellArg "${config.home.homeDirectory}/.local/share/.t3code-custom-frontend.store"};
          ascendCurrent=""
          if [[ -f "$ascendMarker" ]]; then
            ascendCurrent="$(<"$ascendMarker")"
          fi
          if [[ "$ascendCurrent" != "$ascendStore" ]]; then
            ${lib.getExe' pkgs.coreutils "rm"} -rf "$ascendTarget"
            ${lib.getExe' pkgs.coreutils "mkdir"} -p "$ascendTarget"
            ${lib.getExe' pkgs.coreutils "cp"} -r --no-preserve=mode,ownership "$ascendStore"/. "$ascendTarget"/
            ${lib.getExe' pkgs.coreutils "printf"} '%s\n' "$ascendStore" > "$ascendMarker"
          fi
        fi
      '';

      # DMS matugen user templates: registered in the plugin-config dir
      # DMS appends to its merged matugen config on every
      # wallpaper/theme run (`~/.config/matugen/dms/configs/*.toml`),
      # so this feature never has to claim the user's own
      # `~/.config/matugen/config.toml`. The input is this feature's
      # template file (a store path, regenerated with the generation);
      # the outputs are regular files each home's server watches — the
      # server home's (`~/.t3`) and the desktop client home's
      # (`~/.t3-desktop`), both from the same input and palette.
      xdg.configFile."matugen/templates/t3code-theme.json".source = ./matugen/t3code-theme.json;
      xdg.configFile."matugen/dms/configs/t3code.toml".text = ''
        [templates.t3code]
        input_path = '${config.xdg.configFile."matugen/templates/t3code-theme.json".source}'
        output_path = '${config.home.homeDirectory}/.t3/userdata/themes/matugen.json'

        [templates.t3code-desktop]
        input_path = '${config.xdg.configFile."matugen/templates/t3code-theme.json".source}'
        output_path = '${config.home.homeDirectory}/.t3-desktop/userdata/themes/matugen.json'
      '';
    }
  );
}
