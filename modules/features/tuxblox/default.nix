# tuxblox feature — Roblox Player and Roblox Studio on NIXPC.
#
# [TuxBlox](https://tuxblox.net/) runs the official Roblox Windows/macOS
# clients through its bundled compatibility layer. Upstream publishes a
# Flatpak bundle for x86_64 only. Release 4.0 is the first with Roblox Player
# support and is still on the experimental branch (stable 3.12.15.4 has Studio
# only), so this feature pins the 4.0.16.1 experimental bundle. Importing this
# module is the whole enable switch through `attrs/gaming` on NIXPC; it imports
# `flatpakCommon` itself, so the Flatpak service and weekly updates arrive with
# the feature.
#
# `tuxblox-studio-mcp` is the MCP client entry point. TuxBlox ships its
# `studio-mcp` gateway inside the Flatpak sandbox, where `/app` and Flatpak's
# runtime loader exist. The copy upstream exports to
# `~/.var/app/net.tuxblox.TuxBlox/data/tuxblox/studio-mcp` cannot run outside
# the sandbox on NixOS (generic PT_INTERP and a `compat` symlink to `/app`).
# The wrapper runs the gateway inside the Flatpak and points TUXBLOX_ROOT at
# the same user data directory the Flatpak entry point uses.
{ self, moduleWithSystem, ... }:
let
  appId = "net.tuxblox.TuxBlox";
  version = "4.0.16.1";
  channel = "experimental";
  bundleSha256 = "sha256-rQhW1WBkjhkeTEM3K+z87STrcHuTd/f8j+c2I7WoDiQ=";
  bundleUrl = "https://github.com/tuxblox/tuxblox/releases/download/${version}/${appId}.${version}.x86_64.flatpak";
in
{
  flake.nixosModules.tuxblox = moduleWithSystem (
    { self', ... }:
    { lib, pkgs, ... }:
    {
      imports = [ self.nixosModules.flatpakCommon ];

      # Upstream's Flatpak is x86_64-only. Gaming is imported only by NIXPC;
      # the guard keeps another host from installing or exposing the x86_64
      # wrapper if this feature is ever imported there.
      services.flatpak.packages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
        # TuxBlox's Flatpak declares this extension for its 32-bit
        # compatibility layer and Roblox's StudioMCP.exe, but leaves it out
        # of the bundle and relies on an extension that Flatpak does not
        # auto-install from another remote. Keep the explicit Flathub ref so
        # the MCP gateway and 32-bit helpers can execute inside the sandbox.
        "org.freedesktop.Platform.Compat.i386/x86_64/26.08"
        {
          inherit appId;
          sha256 = bundleSha256;
          bundle = "${pkgs.fetchurl {
            url = bundleUrl;
            sha256 = bundleSha256;
          }}";
        }
      ];

      environment.systemPackages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
        self'.packages.tuxblox-studio-mcp
      ];
    }
  );

  perSystem =
    { pkgs, ... }:
    {
      packages.tuxblox-studio-mcp = pkgs.writeShellScriptBin "tuxblox-studio-mcp" ''
        exec ${pkgs.flatpak}/bin/flatpak run \
          --env=TUXBLOX_ROOT="$HOME/.var/app/${appId}/data/tuxblox" \
          --env=TUXBLOX_PACKAGED_FORM=flatpak \
          --command=/app/tuxblox/studio-mcp \
          ${appId}//${channel} "$@"
      '';
    };
}
