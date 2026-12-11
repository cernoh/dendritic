# rom feature — flamboyant output monitor for the Nix build tool.
#
# Installs the tagged release (version 0.6.2 at the time of writing)
# system-wide, so `rom` is on PATH for every shell and agent on the host.
# Upstream's development flake (`github:manic-systems/rom`) is deliberately
# not used: the tagged nixpkgs release is the recommended channel, and
# taking it keeps this feature free of a new flake input.
#
# The completions are this feature's one local addition on top of
# `pkgs.rom`. nixpkgs' package is a plain `buildRustPackage` and installs
# only the binary (no `share/` tree at all), while upstream's own
# `nix/package.nix` adds `installShellFiles` and generates the bash, zsh,
# fish and nushell completions from the built binary
# (`COMPLETE=<shell> rom`). The override below reproduces exactly that on the stable
# package, so the completions the upstream README promises ("the Nix
# package installs completions") are true here too: NixOS links
# `/share/fish/vendor_completions.d` and `/share/bash-completion` from
# `environment.systemPackages` by default (`environment.pathsToLink`).
# Drop the override when nixpkgs' rom grows its own completion install;
# the cross-build guard (skip completions when the build platform cannot
# run the just-built binary) is upstream's, kept so an aarch64-from-x86_64
# build degrades to binary-only instead of failing.
#
# Opt in from a host or bundle: imports = [ self.nixosModules.rom ];
# attrs/programming imports it, so both hosts get it.
{
  self,
  ...
}:
{
  flake.nixosModules.rom =
    {
      pkgs,
      ...
    }:
    {
      environment.systemPackages = [
        self.packages.${pkgs.stdenv.hostPlatform.system}.rom
      ];
    };

  perSystem =
    {
      pkgs,
      lib,
      ...
    }:
    {
      # Stable nixpkgs rom plus upstream's completion install, nothing else
      # overridden. Exposed as `self.packages.<system>.rom` (the lazygit
      # shape) rather than through an overlay, so plain `pkgs.rom` stays
      # the unmodified nixpkgs package everywhere else.
      packages.rom = pkgs.rom.overrideAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
          pkgs.installShellFiles
        ];
        postInstall = lib.optionalString (pkgs.stdenv.hostPlatform.emulatorAvailable pkgs.buildPackages) ''
          installShellCompletion --cmd rom \
            --bash <(COMPLETE=bash ${pkgs.stdenv.hostPlatform.emulator pkgs.buildPackages} $out/bin/rom) \
            --zsh <(COMPLETE=zsh ${pkgs.stdenv.hostPlatform.emulator pkgs.buildPackages} $out/bin/rom) \
            --fish <(COMPLETE=fish ${pkgs.stdenv.hostPlatform.emulator pkgs.buildPackages} $out/bin/rom) \
            --nushell <(COMPLETE=nu ${pkgs.stdenv.hostPlatform.emulator pkgs.buildPackages} $out/bin/rom)
        '';
      });
    };
}
