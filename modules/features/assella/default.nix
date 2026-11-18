{ self, inputs, moduleWithSystem, ... }:
{
  flake.nixosModules.assella = moduleWithSystem (
    { pkgs, ... }:
    {
      environment.systemPackages = [
        inputs.assella.packages.${pkgs.system}.assella
      ];
    }
  );
}
