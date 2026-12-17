# Declarative Flatpak applications for both NixOS hosts.
#
# Import is enabling. Both host aspects inherit the shared service setup, but
# the application lists are per host: every Flatpak here is arch-bound, and an
# app the remote does not carry for the host arch makes
# flatpak-managed-install.service exit 1, which makes switch-to-configuration
# abort with status 4.
{ inputs, self, ... }:
let
  # com.obsproject.Studio publishes arches ["x86_64"] with runtime
  # org.freedesktop.Platform/x86_64/*, so it must NOT sit in a shared list —
  # ASAHI (aarch64) then fails every activation with
  # "Nothing matches com.obsproject.Studio in remote flathub".
  nixpcAppIds = [
    "com.obsproject.Studio"
    "org.vinegarhq.Sober"
  ];

  # Every id here must be carried for aarch64 by the remote — that is the whole
  # admission test, because `flatpak remote-info` refusing the ref is exactly
  # what aborts activation. Stremio passes: Flathub serves
  # `com.stremio.Stremio` for both aarch64 and x86_64 (`arches` in
  # https://flathub.org/api/v2/summary/com.stremio.Stremio), and
  # `flatpak remote-ls flathub --arch=aarch64` lists it. Sober is absent on
  # purpose, not by oversight: Flathub publishes it x86_64-only and upstream has
  # no ARM64 build yet (vinegarhq/sober#1221, and the FAQ says so outright), so
  # adding it here would fail every ASAHI activation.
  asahiAppIds = [
    "com.stremio.Stremio"
  ];
in
{
  flake.flatpakPackages = {
    common = [ ];
    nixpc = nixpcAppIds;
    asahi = asahiAppIds;
  };

  flake.nixosModules.flatpakCommon = {
    imports = [
      inputs.nix-flatpak.nixosModules.nix-flatpak
      self.nixosModules.portals
    ];

    services.flatpak = {
      enable = true;
      update.auto = {
        enable = true;
        onCalendar = "weekly";
      };
    };
  };

  flake.nixosModules.flatpakNixpc =
    { lib, pkgs, ... }:
    let
      # Apps whose upstream publishes a .flatpak release asset but has no
      # Flathub listing, so the record pins the release URL and the asset's own
      # sha256 (the same value serves as its fetchurl hash; nix-flatpak compares
      # it against the state file to decide whether to reinstall). A bundle
      # record replaces its appId string in the install list, so an appId here
      # must not also appear as a bare id above.
      bundles = [
        rec {
          appId = "rocks.spotifast.Spotifast";
          sha256 = "80c0c7673d6c5bfb3df780df8436c13d795d32c69f970591b87397468a465fe9";
          bundle = "${pkgs.fetchurl {
            url = "https://github.com/crmne/spotifast/releases/download/v0.18.0/spotifast-v0.18.0-x86_64.flatpak";
            inherit sha256;
          }}";
        }
        rec {
          appId = "com.nuvio.media.desktop";
          sha256 = "38a66867879445b0cc98b6bac47449c821a7ef1da7de1dd767224a7926354b93";
          bundle = "${pkgs.fetchurl {
            url = "https://github.com/NuvioMedia/NuvioDesktop/releases/download/0.1.44-beta/Nuvio-Linux-x86_64-0.1.44-beta.flatpak";
            inherit sha256;
          }}";
        }
      ];
    in
    {
      imports = [ self.nixosModules.flatpakCommon ];

      # Every Flatpak here is x86_64-only.
      services.flatpak.packages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 (
        nixpcAppIds ++ bundles
      );
    };

  flake.nixosModules.flatpakAsahi =
    { lib, pkgs, ... }:
    {
      imports = [ self.nixosModules.flatpakCommon ];

      # The arch gate keeps this list inert if the aspect is ever imported on an
      # x86_64 host, mirroring flatpakNixpc's isx86_64 guard. It is not what
      # makes the ids installable — the remote's own arch matrix does that.
      services.flatpak.packages = lib.optionals pkgs.stdenv.hostPlatform.isAarch64 asahiAppIds;
    };
}
