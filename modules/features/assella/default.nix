# assella feature — ASSella (niwia) via ASSella-nix, bumped by overlay.
#
# ASSella-nix pins niwia v3.1.1; `_assella.overlay.nix` overrides its source
# to the current niwia tag (v3.3.0beta2) and adds the runtime deps upstream's
# propagatedBuildInputs omits. Its header carries the target rationale, the
# dep derivation, and the bump recipe — read it before touching either file.
# Delete the overlay and resolve `inputs.assella` directly once ASSella-nix
# pins a release at or past the target.
{ inputs, moduleWithSystem, ... }:
let
  assellaOverlay = import ./_assella.overlay.nix { inherit inputs; };
in
{
  # Overlay: expose the bumped package as `pkgs.assella` for anyone who wants
  # the overlay rather than the module. The NixOS module below resolves the
  # same overlay against its own pkgs instead of requiring hosts to list it
  # in `nixpkgs.overlays` — the funes/pi-bolt pattern.
  flake.overlays.assella = assellaOverlay;

  flake.nixosModules.assella = moduleWithSystem (
    { pkgs, ... }:
    {
      environment.systemPackages = [ (pkgs.extend assellaOverlay).assella ];
    }
  );

  perSystem =
    { pkgs, ... }:
    let
      assellaPkg = (pkgs.extend assellaOverlay).assella;
    in
    {
      packages.assella = assellaPkg;

      apps.assella = {
        type = "app";
        program = "${assellaPkg}/bin/assella";
      };
    };
}
