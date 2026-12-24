# sober feature - Roblox Player via Sober on NIXPC.
#
# Sober (org.vinegarhq.Sober) is the Android-runtime Roblox Player client.
# Flathub publishes it for x86_64 only, so this feature keeps the app id out
# of shared lists and gates it with the host platform. It owns the flatpak
# service import itself, so importing this module is the whole enable switch.
{ self, ... }:
{
  flake.nixosModules.sober =
    { lib, pkgs, ... }:
    {
      imports = [ self.nixosModules.flatpakCommon ];

      services.flatpak.packages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
        "org.vinegarhq.Sober"
      ];
    };
}
