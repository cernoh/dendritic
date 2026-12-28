# nix-crab — declarative Steam stack for NIXPC.
#
# Upstream is DarkReaperBoy/steamlauncher, the maintained continuation of
# ItszFinn/nix-crab: ONE flat `programs.nix-crab.*` namespace, ONE
# `nixosModules.default`. It has no home-manager input and no second module
# half — user-scoped files are written by activation snippets during
# `nixos-rebuild switch` — so importing that module is the whole install.
#
# This feature is the import plus the switches this machine runs:
#
#   steam.enable               nix-crab owns `programs.steam` and its baseline
#                              FHS libraries. SLSsteam injection is OFF:
#                              headcrab (h3adcr-b) owns SLSsteam, updates
#                              ~/.local/share/SLSsteam/SLSsteam.so, and its
#                              patched steam.sh exports LD_AUDIT from there.
#                              Leaving upstream's slssteam.enable on made every
#                              activation replace that file and library-inject
#                              with symlinks to the pinned store build, which
#                              reverted headcrab until its script ran again.
#   steam.extraCompatPackages  proton-ge, carried over from the retired
#   steam.protontricks         `features/steam`: nix-crab owns Steam now (a
#   + protonup-qt              package option can only have ONE owner, and the
#                              Steam wrapper is nix-crab's).
#   steam.gamescopeSession     a `steam` wayland session from the display
#                              manager: gamescope launches Steam in tenfoot
#                              mode; upstream forwards this knob verbatim to
#                              `programs.steam.gamescopeSession`.
#   tools.enable               nix-crab-update on PATH. `nix-crab-status` needs
#                              no switch of its own — it installs with the
#                              first enabled feature.
#   psmisc                     `killall`, which headcrab's updater runs to stop
#                              Steam before replacing its injection library.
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
# (Millennium/slsteam-moon/Lumen release binaries, ACCELA's AppImage, netsock,
# SteaMidra's tag list). Bumping it moves all of them at once and is the one
# review step.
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

          environment.systemPackages = [
            pkgs.protonup-qt
            # headcrab runs `killall -w steam` before swapping SLSsteam.so;
            # NixOS does not provide psmisc by default.
            pkgs.psmisc
          ];
        }
      )
    ];

    programs.nix-crab = {
      # headcrab owns ~/.local/share/SLSsteam and its patched steam.sh injects
      # from there. Keep nix-crab's SLSsteam off so activation never overwrites
      # headcrab's copy or injects the pinned store build.
      slssteam.enable = false;
      # With slssteam off, nix-crab's steamNeeded gate no longer turns Steam
      # on by itself; request it explicitly so the rest of this stack still
      # installs and configures the Steam client.
      steam.enable = true;
      tools.enable = true;
    };
  };
}
