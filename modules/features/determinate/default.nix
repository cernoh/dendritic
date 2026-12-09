# determinate — Determinate Nix as the system Nix implementation.
#
# Upstream is one flat module, `determinate.nixosModules.default`, with one
# switch, `determinate.enable` (default true). Importing it is the whole
# install: it assigns `nix.package` to Determinate's Nix build, replaces
# the nix-daemon's ExecStart with `determinate-nixd ... daemon`, adds the
# determinate-nixd socket, puts determinate-nixd in
# `environment.systemPackages`, and retargets the generated nix.conf to
# `environment.etc."nix/nix.conf".target = "nix/nix.custom.conf"` so that
# determinate-nixd owns /etc/nix/nix.conf and includes our generated file.
#
# There is no home-manager half upstream, and none here.
#
# Imported by `modules/system/core` (via `attrs/desktop` on both hosts), so
# NIXPC and ASAHI both run Determinate Nix and no host lists it. The full
# contracts — the no-follows input rule, the dual-homed cache, the nix.conf
# relocation, and why our `nix.registry.nixpkgs.flake` pin survives — are in
# this directory's AGENTS.md.
{
  inputs,
  ...
}:
{
  flake.nixosModules.determinate = {
    imports = [
      inputs.determinate.nixosModules.default
    ];

    # Upstream's default is already true; naming it here makes the switch
    # this feature exists for explicit and immune to an upstream default
    # flip.
    determinate.enable = true;
  };
}
