# Bottles feature — [Bottles](https://usebottles.com/), an easy-to-use
# Wineprefix manager for running Windows games/apps outside Steam.
#
# The package is nixpkgs' `pkgs.bottles`: a `buildFHSEnv` (multiArch)
# wrapper around `bottles-unwrapped`, with the vkBasalt/lsfg-vk toggles
# upstream ships. There is no pinned AppImage, tarball, overlay, or
# `self.packages` export here — the name is nixpkgs' own (`hoard` in
# `../AGENTS.md` is the warning about what a same-named package means),
# and the version tracks this host's nixpkgs (67.7 in the NIXPC
# closure when this feature landed). Bump nixpkgs and re-check the
# wrapper; don't vendor it.
#
# No Nix-owned config: Bottles creates its prefixes/runners and rewrites
# its settings in your home directory, so there is nothing declarative
# to own. See ./AGENTS.md.
#
# Enabled by the `gaming` bundle (`attrs/gaming`), which injects this
# home-manager module through `home-manager.sharedModules` beside
# `gamingTools`. Import IS enabling; NIXPC only, because ASAHI never
# imports `gaming`.
{
  ...
}:
{
  # Home-manager feature module. Import IS enabling.
  flake.homeManagerModules.bottles =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [ pkgs.bottles ];
    };
}
