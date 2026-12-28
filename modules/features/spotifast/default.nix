# spotifast feature — Spotifast Flatpak on NIXPC plus its Dux-matugen theme.
#
# Spotifast (`rocks.spotifast.Spotifast`) publishes a `.flatpak` release asset
# but has no Flathub listing, so the pinned bundle record lives here and the
# module imports `flatpakCommon` itself. NIXPC is x86_64 and the only host that
# installs it; the host-platform gate keeps the bundle and the home-manager
# half inert if this module is ever imported elsewhere.
#
# The Flatpak keeps its configuration under
# `~/.var/app/rocks.spotifast.Spotifast/config/spotifast/`, including the
# `themes/` folder Spotifast watches on Linux. DMS has no built-in Spotifast
# template, so this feature registers two user templates in
# `~/.config/matugen/dms/configs/spotifast.toml` (the dir DMS appends to its
# merged config on every run) that write one palette file per appearance into
# that themes folder. Light and dark are separate files because Spotifast's
# palette format names one `base` per file; the filenames are selected through
# `theme_pair` for Follow system, or individually in Settings → Appearance.
#
# Spotifast rewrites `settings.json` from its own memory, so the activation
# seeder only runs while the app is closed and never overwrites a custom theme
# or a pair the user picked. It seeds only the untouched Follow system default
# (no `custom_theme`, no light/dark pair choices), plus a first-run settings
# file before Spotifast ever creates one.
{ self, ... }:
{
  flake.nixosModules.spotifast =
    { lib, pkgs, ... }:
    {
      imports = [ self.nixosModules.flatpakCommon ];

      home-manager.sharedModules = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
        self.homeManagerModules.spotifast
      ];

      # The release asset has no Flathub listing, so the record pins the URL
      # and the asset's own sha256 (also the fetchurl hash nix-flatpak compares
      # against its state file). A bundle record replaces the appId string, so
      # this id must never also sit in a bare-id list.
      services.flatpak.packages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
        rec {
          appId = "rocks.spotifast.Spotifast";
          sha256 = "80c0c7673d6c5bfb3df780df8436c13d795d32c69f970591b87397468a465fe9";
          bundle = "${pkgs.fetchurl {
            url = "https://github.com/crmne/spotifast/releases/download/v0.18.0/spotifast-v0.18.0-x86_64.flatpak";
            inherit sha256;
          }}";
        }
      ];
    };

  flake.homeManagerModules.spotifast =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      homeDir = config.home.homeDirectory;
      configDir = "${homeDir}/.var/app/rocks.spotifast.Spotifast/config/spotifast";
      themesDir = "${configDir}/themes";
      settingsFile = "${configDir}/settings.json";

      seedSettings = pkgs.writeShellApplication {
        name = "spotifast-seed-theme";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.procps
        ];
        text = ''
          settings_file=${lib.escapeShellArg settingsFile}
          if pgrep -u "$(id -un)" -x spotifast >/dev/null 2>&1; then
            echo "spotifast-seed-theme: Spotifast is running; skipping theme selection until it is closed" >&2
            exit 0
          fi
          mkdir -p "$(dirname "$settings_file")"
          if [ ! -f "$settings_file" ]; then
            jq -n '{theme: "system", theme_pair: {light: {filename: "Matugen Light.json"}, dark: {filename: "Matugen.json"}}}' > "$settings_file.tmp"
            chmod 644 "$settings_file.tmp"
            mv "$settings_file.tmp" "$settings_file"
            exit 0
          fi
          needs_seed="$(jq -r '(.theme // "system") == "system" and (.custom_theme // null) == null and ((.theme_pair // {}) | ((.light // null) == null and (.dark // null) == null))' "$settings_file" 2>/dev/null || echo false)"
          if [ "$needs_seed" != "true" ]; then
            exit 0
          fi
          tmp="$(mktemp "$(dirname "$settings_file")/.settings.XXXXXX")"
          trap 'rm -f "$tmp"' EXIT
          if jq '.theme_pair = {light: {filename: "Matugen Light.json"}, dark: {filename: "Matugen.json"}}' "$settings_file" > "$tmp"; then
            chmod 644 "$tmp"
            mv "$tmp" "$settings_file"
            trap - EXIT
          else
            echo "spotifast-seed-theme: unable to parse $settings_file; leaving it unchanged" >&2
          fi
        '';
      };
    in
    {
      # DMS appends `~/.config/matugen/dms/configs/*.toml` to its merged
      # matugen config on every run, so this feature never owns the user's
      # `~/.config/matugen/config.toml`. Both outputs are regular files in
      # Spotifast's Flatpak config dir, which Spotifast watches itself.
      xdg.configFile = {
        "matugen/templates/spotifast-dark.json".source = ./matugen/spotifast-dark.json;
        "matugen/templates/spotifast-light.json".source = ./matugen/spotifast-light.json;
        "matugen/dms/configs/spotifast.toml".text = ''
          [templates.spotifast-dark]
          input_path = '${config.xdg.configFile."matugen/templates/spotifast-dark.json".source}'
          output_path = '${themesDir}/Matugen.json'

          [templates.spotifast-light]
          input_path = '${config.xdg.configFile."matugen/templates/spotifast-light.json".source}'
          output_path = '${themesDir}/Matugen Light.json'
        '';
      };

      home.activation.spotifastTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [[ ! -v DRY_RUN ]]; then
          ${lib.getExe' pkgs.coreutils "mkdir"} -p ${lib.escapeShellArg themesDir}
          ${lib.getExe seedSettings}
        fi
      '';
    };
}
