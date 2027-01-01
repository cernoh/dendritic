# lane feature — lukeed/lane copy-on-write Git worktrees.
#
# Lane creates isolated worktrees under `.lane/trees/<name>/` and, on
# reflink filesystems (APFS, btrfs, XFS — this repo lives on btrfs),
# clones ignored build caches by reference (`clonefile`/`FICLONE`), so a
# new lane starts warm while allocating storage only for blocks it
# changes. Without reflinks it degrades to a plain worktree and skips
# ignored caches. It also carries durable notes (`.lane/memory/`,
# anchored to files/symbols, audited by `lane check`) — lane never calls
# a model; it is a plain CLI either way.
#
# Wiring beyond the binary:
# - Fish: the shell's live `config.fish` sources `lane shellenv fish`
#   (guarded `type -q lane`, direnv pattern) so `lane new|enter|merge`
#   cd in/out of lanes and lane names complete. The fish feature also
#   packages this same derivation (shell packages what it runs at
#   startup; one store path collapses in the profile).
# - This repo: `lane init` has been run — `.lane/.gitkeep` is the
#   tracked skeleton and the `lane:protocol` block at the end of the
#   root AGENTS.md is lane's agent contract (land with `lane merge` /
#   `lane push`, then `lane prune`; never hand-edit `.lane/`).
# - OpenCode has no plugin using lane; no plugin-lane entry exists.
#
# Opt in from a home-manager configuration:
#   imports = [ self.homeManagerModules.lane ];
{ self, ... }:
{
  flake.homeManagerModules.lane =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [
        self.packages.${pkgs.stdenv.hostPlatform.system}.lane
      ];
    };

  perSystem =
    { pkgs, ... }:
    let
      lanePkg = pkgs.callPackage ./_lane.pkg.nix { };
    in
    {
      packages.lane = lanePkg;

      apps.lane = {
        type = "app";
        program = "${lanePkg}/bin/lane";
      };
    };
}
