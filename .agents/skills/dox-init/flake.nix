{
  description = "dox-init — scan, scaffold, and check a DOX AGENTS.md tree (no system python3 needed)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          dox-init = pkgs.stdenv.mkDerivation {
            pname = "dox-init";
            version = "0.1.0";
            src = ./.;
            dontBuild = true;
            installPhase = ''
              runHook preInstall
              mkdir -p $out/share/dox-init $out/bin
              cp -r scripts references $out/share/dox-init/
              cp SKILL.md $out/share/dox-init/
              cat > $out/bin/dox-init <<EOF
              #!/usr/bin/env bash
              exec ${pkgs.python3}/bin/python3 $out/share/dox-init/scripts/dox_init.py "\$@"
              EOF
              chmod +x $out/bin/dox-init
              runHook postInstall
            '';
            meta = {
              description = "Initialize a DOX AGENTS.md hierarchy for a project, empty or populated";
              mainProgram = "dox-init";
            };
          };
          default = self.packages.${system}.dox-init;
        }
      );

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.dox-init}/bin/dox-init";
        };
      });
    };
}
