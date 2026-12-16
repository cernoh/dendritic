# GTK and Qt theming — handed to the Dux shell's dynamic theming.
#
# The flake palette lives in modules/features/scheme and is the build-time
# source for everything nix renders itself (nvf, zellij, tmux, omp, the greetd
# greeter, swaylock, the shell's own fallbacks). GTK, Qt, the compositor and the
# terminal are NOT rendered from it any more: DMS's dynamic theming (matugen,
# `programs.dank-material-shell.enableDynamicTheming`) writes those files at
# runtime from the current wallpaper, so a wallpaper change recolours the whole
# session instead of waiting for a rebuild.
#
# Why stylix's own `targets.gtk` and `targets.qt` are off:
# - `targets.gtk` renders `~/.config/gtk-{3,4}.0/gtk.css` as a store symlink.
#   DMS's `gtk.sh` refuses to touch a user-managed `gtk.css` symlink (it says so
#   and leaves it alone), so leaving the target on pins GTK to the build-time
#   palette and silently drops every matugen colour. With it off, DMS creates
#   `gtk.css` as a real file and owns GTK's colours.
# - `targets.qt` writes a Kvantum theme plus the qt5ct/qt6ct `custom_palette`
#   settings. DMS writes `~/.config/qt6ct/colors/matugen.conf` and its own
#   `qt6ct.conf`; two owners of the same file drift. It also sets
#   `QT_STYLE_OVERRIDE=kvantum` (NixOS half), which beats qt6ct and would leave
#   Qt apps on Kvantum colours no matter what matugen generates.
#
# What stylix still provides is the non-colour scaffolding those targets also
# gave us, now written explicitly below: HM's `gtk` options (stage GTK's theme,
# font and GTK4 mirroring) and a `qt` module pointed at `qt6ct`, the platform
# theme whose config DMS writes. Font and icon choices keep coming from the
# `stylix.fonts` / `stylix.icons` options, so nothing about them is duplicated
# here.
#
# Dark mode is forced on both toolkits, declaratively. GTK: the theme name is
# `adw-gtk3-dark` and `gtk.colorScheme = "dark"`, which HM renders as
# `gtk-application-prefer-dark-theme=true` in both `settings.ini` files (plus
# GTK4's `gtk-interface-color-scheme`) and as dconf `color-scheme =
# prefer-dark` / `gtk-theme = adw-gtk3-dark` — the keys the portal and
# libadwaita apps actually read, including Flatpaks. DMS's own dark-mode
# refresh writes the same values, so the two agree while the shell stays dark;
# its light-mode toggle would override until the next switch re-applies these.
# Qt: `home.activation.forceDarkQt` below pins `qt{5,6}ct.conf` to DMS's
# `DankMatugenDark.colors` palette (the file DMS's kcolorscheme template
# regenerates on every matugen run), preserving the `icon_theme` DMS writes.
#
# The Qt binaries themselves are installed explicitly (`platformTheme.package`
# below): HM's package map is keyed `qtct`, so `platformTheme.name = "qt6ct"`
# yields only the env var and no package — and without a `qt6ct`/`qt5ct`
# binary on PATH, DMS's `qt.sh` exits 1 ("Neither qt5ct nor qt6ct found") and
# never writes Qt colours at all. That was the live failure: both `qt*ct.conf`
# files held only DMS's `icon_theme` line, so Qt apps fell back to a light
# palette. The user-manager PATH already carries the HM profile bin, which is
# where these land.
#
# Empty on purpose elsewhere: `autoEnable = false` keeps stylix off every
# application this flake themes itself, and `homeManagerIntegration.autoImport
# = false` makes this file the only importer of the HM module.
{
  self,
  inputs,
  ...
}:
let
  # Shared by both halves: same switch, same palette.
  base = {
    enable = true;
    autoEnable = false;
    polarity = self.scheme.mode;

    # Takes the base16 attrset directly. stylix strips the leading '#'.
    base16Scheme = self.scheme.base16;

    # The pinned stylix (rev 3482216) hard-codes `release = "26.11"` in its
    # release.nix, while this flake tracks nixos-unstable (currently 27.05) and
    # home-manager main. Stylix warns from both its NixOS half (release !=
    # config.system.nixos.release) and its HM half (release !=
    # config.home.version.release). Since stylix follows our nixpkgs, every
    # package it touches is from the same eval as the rest of the system, so the
    # release-number lag is benign — not the mixed-package-set case the check
    # is warning about. This is the "accept the risk" switch the warning itself
    # recommends; set it in `base` so it lands on both halves.
    enableReleaseChecks = false;
  };
in
{
  flake.nixosModules.stylix =
    { ... }:
    {
      imports = [ inputs.stylix.nixosModules.stylix ];

      stylix = base // {
        homeManagerIntegration.autoImport = false;
        # No targets: see the header. GTK/Qt colours are DMS's.
        targets = {
          gtk.enable = false;
          qt.enable = false;
        };
      };
    };

  flake.homeManagerModules.stylix =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.stylix.homeModules.stylix ];

      stylix = base // {
        targets = {
          gtk.enable = false;
          qt.enable = false;
        };
      };

      # The half of stylix's gtk target that is not colour: HM still stages
      # GTK's theme (and therefore `settings.ini`, the cursor and the font). No
      # `gtk.css` is written here — that file is DMS's now.
      #
      # `gtk.gtk4.theme` is deliberately set to null. HM renders a non-null value
      # as a store symlink at `~/.config/gtk-4.0/gtk.css`, and `gtk.sh`'s
      # `inject_dank_import` refuses a symlinked `gtk.css` ("user-managed symlink;
      # leaving it untouched") — it then exits 1 and the shell reports "Failed to
      # apply GTK". `stateVersion = "25.05"` still makes `config.gtk.theme` the
      # *default* for this option, so null has to be explicit (it is also what
      # 26.05 adopts). With it unset, DMS creates that file itself; GTK4 ignores
      # `gtk-theme-name` anyway — it reads only user CSS — so the theme import HM
      # added bought nothing that matugen's colours do not cover.
      gtk = {
        enable = true;
        theme = {
          package = pkgs.adw-gtk3;
          name = "adw-gtk3-dark";
        };
        # Forced dark: HM renders this as `gtk-application-prefer-dark-theme =
        # true` in the GTK3 and GTK4 `settings.ini`, GTK4's
        # `gtk-interface-color-scheme = dark`, and dconf `color-scheme =
        # prefer-dark` (the portal value libadwaita and Flatpak apps follow).
        # See the header.
        colorScheme = "dark";
        gtk4.theme = null;
        font = {
          inherit (config.stylix.fonts.sansSerif) name package;
          size = config.stylix.fonts.sizes.applications;
        };
      };

      # `qt6ct` is the platform theme DMS writes colours and style into
      # (`~/.config/qt6ct/qt6ct.conf` + `colors/matugen.conf`). HM's job here is
      # the session env (`QT_QPA_PLATFORMTHEME=qt6ct`), the `qt6ct`/`qt5ct`
      # binaries DMS's `qt.sh` looks up on PATH, and pinning both configs to
      # the dark palette at activation; the `qt6ctSettings` option stays unset
      # so neither file becomes a store symlink the shell cannot edit.
      #
      # `platformTheme.package` is explicit because `name = "qt6ct"` alone
      # installs nothing: HM's package map is keyed `qtct`, and `qt6ct` misses
      # it (`platformPackages.qt6ct or [ ]`), leaving DMS's `qt.sh` to exit 1
      # with "Neither qt5ct nor qt6ct found" — see the header.
      qt = {
        enable = true;
        platformTheme = {
          name = "qt6ct";
          package = [
            pkgs.qt6Packages.qt6ct
            pkgs.libsForQt5.qt5ct
          ];
        };
      };

      # Force the dark Qt palette. Both `qt*ct.conf` files are DMS-owned
      # (written in place by `qt.sh` and by the shell's icon-theme sync), so
      # this only ensures the two colour keys under `[Appearance]` — creating
      # the file in DMS's own shape when absent, preserving everything else
      # (notably `icon_theme`). `DankMatugenDark.colors` is the palette DMS's
      # kcolorscheme matugen template regenerates on every run beside the
      # mode-following `DankMatugen.colors` its `qt.sh` points at; pinning the
      # dark file keeps Qt dark even if the shell is toggled light, until the
      # next switch. A dangling path before DMS's first run is harmless:
      # qt6ct falls back to its default palette until the file appears.
      home.activation.forceDarkQt = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run mkdir -p "$HOME/.config/qt6ct" "$HOME/.config/qt5ct"
        force_dark_qtct() {
          local config_file="$1"
          local scheme="$HOME/.local/share/color-schemes/DankMatugenDark.colors"
          if [ ! -f "$config_file" ]; then
            printf '[Appearance]\ncustom_palette=true\ncolor_scheme_path=%s\n' "$scheme" >"$config_file"
            return
          fi
          if ! grep -q '^\[Appearance\]' "$config_file"; then
            printf '\n[Appearance]\ncustom_palette=true\ncolor_scheme_path=%s\n' "$scheme" >>"$config_file"
            return
          fi
          if grep -q '^custom_palette=' "$config_file"; then
            sed -i 's/^custom_palette=.*/custom_palette=true/' "$config_file"
          else
            sed -i '/^\[Appearance\]/a custom_palette=true' "$config_file"
          fi
          if grep -q '^color_scheme_path=' "$config_file"; then
            sed -i "s|^color_scheme_path=.*|color_scheme_path=$scheme|" "$config_file"
          else
            sed -i "/^\[Appearance\]/a color_scheme_path=$scheme" "$config_file"
          fi
        }
        force_dark_qtct "$HOME/.config/qt6ct/qt6ct.conf"
        force_dark_qtct "$HOME/.config/qt5ct/qt5ct.conf"
      '';
    };
}
