{
  self,
  moduleWithSystem,
  ...
}:
{
  flake.nixosModules.gaming = moduleWithSystem (
    { ... }:
    let
      modules = with self.nixosModules; [
        assella
        # The Steam stack: nix-crab owns the Steam package (SLSsteam injection
        # through LD_AUDIT, proton-ge, protontricks, protonup-qt) and is the
        # single owner of programs.steam. It replaced `features/steam`, which
        # was deleted for exactly that reason.
        nix-crab
      ];
    in
    {
      imports = modules;

      # GameMode: lets games request the "performance" governor,
      # renice, and I/O priority while running.
      programs.gamemode.enable = true;
    }
  );
}
