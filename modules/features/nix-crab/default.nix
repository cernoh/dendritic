# nix-crab — declarative Steam unlock stack for NIXPC.
#
# Upstream is now DarkReaperBoy/steamlauncher, the maintained continuation of
# ItszFinn/nix-crab: ONE flat `programs.nix-crab.*` namespace, ONE
# `nixosModules.default`. It has no home-manager input and no second module
# half — user-scoped files are written by activation snippets during
# `nixos-rebuild switch` — so importing that module is the whole install.
#
# This feature is the import plus the switches this machine runs:
#
#   slssteam.enable            upstream SLSsteam through LD_AUDIT on the Steam
#                              package, plus the ~/.local/share/SLSsteam links
#                              a patched steam.sh reads for game launches.
#   steam.extraCompatPackages  proton-ge, carried over from the retired
#   steam.protontricks         `features/steam`: nix-crab owns Steam now (a
#   + protonup-qt              package option can only have ONE owner, and the
#                              injection override is nix-crab's).
#   steam.gamescopeSession     a `steam` wayland session from the display
#                              manager: gamescope launches Steam in tenfoot
#                              mode; upstream forwards this knob verbatim to
#                              `programs.steam.gamescopeSession`.
#   tools.enable               nix-crab-update on PATH. `nix-crab-status` needs
#                              no switch of its own — it installs with the
#                              first enabled feature.
#
# Everything that would let Nix OWN a config file is deliberately off:
# `slssteam.manageConfig` (writes ~/.config/SLSsteam/config.yaml on every
# switch) and `slssteam.settings.*` stay false/unset, `steam.config` is
# untouched (steam-config-nix rewrites Steam's own per-game config), and
# netsock / ACCELA / SteaMidra / Millennium / LuaTools / downgrade are not
# enabled, so each tool keeps writing the files it owns and a switch never
# touches them. Turning any of those on is an option, not a default — read
# `nix-crab-status` upstream docs (`programs.nix-crab.*`) before flipping one.
#
# The `nix-crab` input is the pin carrier for every upstream artifact
# (SLSsteam's own flake build, Millennium/slsteam-moon/Lumen release binaries,
# ACCELA's AppImage, netsock, SteaMidra's tag list). Bumping it moves all of
# them at once and is the one review step.
{
  inputs,
  ...
}:
{
  flake.nixosModules.nix-crab = {
    imports = [
      inputs.nix-crab.nixosModules.default

      # Steam's own extras need `pkgs`, which a flake-level attrset has no
      # access to, so they are a module function of their own. `user` is the
      # same story: it reads this repo's centrally-declared login name instead
      # of letting upstream auto-detect among `users.users`.
      (
        { pkgs, config, ... }:
        {
          programs.nix-crab = {
            user = config.dendritic.userName;
            steam = {
              extraCompatPackages = [ pkgs.proton-ge-bin ];
              protontricks.enable = true;
              # Forwarded verbatim to programs.steam.gamescopeSession by
              # upstream's freeform passthrough: adds the `steam` wayland
              # session and enables gamescope (mkDefault) on NIXPC.
              gamescopeSession.enable = true;
            };
          };

          environment.systemPackages = [ pkgs.protonup-qt ];
        }
      )
    ];

    programs.nix-crab = {
      slssteam.enable = true;
      tools.enable = true;
    };
  };
}
