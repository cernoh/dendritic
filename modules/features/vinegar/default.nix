# vinegar feature - Roblox Studio via Vinegar on NIXPC.
#
# Vinegar boots Roblox Studio under its own Wine (kombucha) build. nixpkgs
# ships Vinegar 1.9.4, whose CLI has no `exec <program>` entry point. Upstream
# added it in commit 35ba034d14dbc40f8128db09176e206dab1999df (2026-12-01) so
# MCP clients can launch Studio's bundled StudioMCP.exe inside Vinegar's Wine
# prefix without going through GtkApplication. This feature applies that
# one-commit patch through `overlays.vinegar` and installs the result.
#
# Scope and shape:
#   - NIXPC only through `attrs/gaming`; the nixpkgs package supports
#     x86_64-linux only.
#   - No Nix-owned config: Vinegar writes ~/.config/vinegar/config.toml and
#     prefixes under ~/.local/share/vinegar. The module only installs the
#     binary; the launch and `Enable Studio as MCP server` toggle are user
#     actions, and the MCP server is registered in the opencode and
#     pi-coding-agent config trees as `vinegar exec StudioMCP.exe --stdio`.
{ self, ... }:
{
  flake.overlays.vinegar = final: prev: {
    vinegar = prev.vinegar.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./_vinegar-exec.patch ];
    });
  };

  flake.nixosModules.vinegar =
    { pkgs, lib, ... }:
    {
      nixpkgs.overlays = [ self.overlays.vinegar ];

      environment.systemPackages = lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [ pkgs.vinegar ];
    };
}
