# helium feature — the Helium browser (imputnet/helium) on both hosts.
#
# Helium is a privacy-focused Chromium fork. It is not in nixpkgs, and
# upstream (imputnet/helium-linux) officially ships a signed binary
# tarball, a .deb repo, a Fedora COPR and an AppImage — Flatpak is
# explicitly refused upstream because it breaks Chromium's sandbox. This
# feature repacks the official tarball in-tree (`_helium.pkg.nix`, the
# hoard pattern) rather than consuming a community flake, so the binary
# is patched onto this flake's nixpkgs in one rev; see that file's header
# for the bump recipe and why the AppImage/.deb/community flakes lose.
#
# Scope and shape, both deliberate:
#   - Both hosts import it: NIXPC (alongside Brave) and ASAHI, where it
#     replaces Brave wholesale. The tarball publishes an aarch64 build
#     and the derivation carries both hashes, so ASAHI was an import,
#     not a repack (verified building on ASAHI, 2026-12-14).
#   - The NixOS module is the enable switch; it injects the home-manager
#     half through `home-manager.sharedModules` (the hoard/herdr
#     pattern), so one import in the host list is the whole feature.
#   - `programs.helium.commandLineArgs` mirrors brave's: generic flags
#     live here, host GPU tuning lives in `features/nixpc-desktop`
#     (including the load-bearing Vulkan-off for NVIDIA/Wayland — see
#     that feature's AGENTS.md). One asymmetry vs Brave: this feature
#     adds no ozone flag of its own, because the package wrapper expands
#     `--ozone-platform-hint=auto` at launch when NIXOS_OZONE_WL (from
#     wayland-base) and WAYLAND_DISPLAY are both set.
#   - No extensions, dictionaries or managed profile: Helium ships its
#     own uBlock Origin fork, and the profile dir
#     (~/.config/net.imput.helium) is app-owned runtime state. The one
#     home-manager-managed file in it is the aarch64 Widevine pointer
#     below. Updates arrive by bumping the pin in `_helium.pkg.nix`;
#     the Linux tarball has no self-update to run.
#   - Widevine on aarch64 (ASAHI): Chromium's component updater has no
#     ARM64/Linux Widevine payload — the same gap Brave's feature
#     pointers around — so on aarch64 the HM module writes the
#     `latest-component-updated-widevine-cdm` pointer at the packaged
#     linux_arm64 CDM, exactly as `features/brave` does for Brave.
#     x86_64 needs nothing: the updater downloads the CDM itself.
{ self, moduleWithSystem, ... }:
{
  flake.homeManagerModules.helium = moduleWithSystem (
    { self', pkgs, ... }:
    {
      # The inner `pkgs` (the consuming host's configured set) is what
      # the Widevine pointer below must use: the outer perSystem `pkgs`
      # carries no `nixpkgs.config.allowUnfree` and refuses
      # `widevine-cdm` at eval.
      pkgs,
      lib,
      config,
      ...
    }:
    let
      cfg = config.programs.helium;
    in
    {
      options.programs.helium = {
        package = lib.mkOption {
          type = lib.types.package;
          default = self'.packages.helium;
          defaultText = lib.literalExpression "self.packages.<system>.helium";
          description = "The Helium package to install. Defaults to this flake's pinned repack of upstream's signed tarball.";
        };

        commandLineArgs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "--disable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
          ];
          description = "Extra command-line flags passed to Helium, appended after the package wrapper's own flags. Only the last --enable-features/--disable-features occurrence reaches Chromium: never add an --enable-features flag without repeating the wrapper's conditional WaylandWindowDecorations.";
        };
      };

      config = {
        # aarch64 only (see header): point Helium's component updater at
        # the packaged linux_arm64 CDM. `force = true` for the same
        # reason as features/brave: Chromium rewrites this pointer at
        # runtime, so the live file always diverges from the store text
        # and HM would otherwise fail on the backup file.
        home.file = lib.optionalAttrs pkgs.stdenv.hostPlatform.isAarch64 {
          ".config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm" = {
            text = ''{"Path":"${pkgs.widevine-cdm}/share/google/chrome/WidevineCdm"}'';
            force = true;
          };
        };

        home.packages = [
          (
            if cfg.commandLineArgs == [ ] then
              cfg.package
            else
              pkgs.runCommand "helium-wrapped"
                {
                  nativeBuildInputs = [ pkgs.makeWrapper ];
                  meta.mainProgram = "helium";
                }
                ''
                  mkdir -p $out/bin
                  makeWrapper ${cfg.package}/bin/helium $out/bin/helium \
                    --add-flags ${lib.escapeShellArg (lib.concatStringsSep " " cfg.commandLineArgs)}
                  ln -s ${cfg.package}/share $out/share
                ''
          )
        ];
      };
    }
  );

  flake.nixosModules.helium = _: {
    config.home-manager.sharedModules = [ self.homeManagerModules.helium ];
  };

  perSystem =
    { pkgs, ... }:
    let
      helium = pkgs.callPackage ./_helium.pkg.nix { };
    in
    {
      packages.helium = helium;

      apps.helium = {
        type = "app";
        program = "${helium}/bin/helium";
      };
    };
}
