# codegraph feature — local code knowledge graph CLI and MCP server.
#
# Provides the pinned `codegraph` binary on the system PATH for every agent
# host (NIXPC and ASAHI via attrs/programming). OpenCode and Pi register its
# MCP server (`codegraph serve --mcp`) in their own config trees.
#
# Opt in from a host or bundle: imports = [ self.nixosModules.codegraph ];
# attrs/programming imports it, so both hosts get it.
{
  self,
  moduleWithSystem,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.codegraph = pkgs.callPackage ./_codegraph.pkg.nix { };
    };

  flake.nixosModules.codegraph = moduleWithSystem (
    { self', ... }:
    {
      environment.systemPackages = [ self'.packages.codegraph ];
    }
  );
}
