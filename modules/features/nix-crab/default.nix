# nix-crab — declarative h3adcr-b equivalent for Steam on NIXPC.
#
# Upstream ships one module set per half, and importing them is the whole
# install: `nixosModules.default` injects SLSsteam through LD_AUDIT and the
# CloudRedirect hook through LD_PRELOAD, `homeModules.default` provides
# SLSsteam's config.yaml, netsock, the CloudRedirect CLI + Flatpak app and the
# optional app stacks. Both halves must be live at once, so the NixOS module
# pulls the home-manager half into `home-manager.sharedModules` — the host
# imports one feature, not two modules.
#
# Four upstream defects make `imports = [ inputs.nix-crab.nixosModules.default ]`
# unusable, so the module files are imported the way upstream's own flake.nix
# does and each defect is corrected by literal substitutions (see `patch`
# below). No upstream module is copied into this repo:
#
#   1. modules/cloudredirect.nix calls `pkgs.runCommand` while its argument
#      pattern is only `{ config, lib, ... }`. `pkgs` is an unbound variable,
#      which Nix rejects at *parse* time — the file cannot be imported at all,
#      so even with every option off the whole eval dies there (checked on
#      db25da7 and on main, 2026-11-17).
#   2. modules/cloudredirect.nix appends `/cloud_redirect.so` to the upstream
#      input, but that input is `type = "file"` — its store path *is* the .so,
#      so the staging copy dies with "Not a directory".
#   3. modules/home.nix hardcodes the flatpakrepo of `Selectively11/CloudRedirect`,
#      whose account is gone (404) while `crghofficial/cloudredirect` serves the
#      same repo and app id. A dead remote makes the user's flatpak install
#      unit fail, so the `org.cloudredirect.CloudRedirect` app never lands.
#   4. modules/slssteam.nix still stages and LD_AUDITs `library-inject.so`,
#      which current SLSsteam no longer builds — its own flake injects with
#      `LD_AUDIT=<SLSsteam.so>` alone, so the audit staging fails at build.
#
# flake.nix retargets nix-crab's own two dead CloudRedirect inputs at that same
# live continuation, so the CLI and the .so are already the real thing here.
{
  self,
  inputs,
  ...
}:
let
  src = inputs.nix-crab;
  pinned = src.inputs;

  # Literal substitutions over an upstream module file. `builtins.toFile` needs
  # no derivation, so this stays at module-eval time, and every substitution is
  # checked: a missing anchor throws rather than silently importing the broken
  # original. Either upstream reshaped the file (re-read it) or it fixed the
  # defect itself (drop the substitution) — both want a human, neither wants a
  # half-patched module.
  patch =
    file: subs:
    let
      original = builtins.readFile "${src}/modules/${file}";
      apply =
        text: subst:
        let
          next = builtins.replaceStrings [ subst.from ] [ subst.to ] text;
        in
        if next == text then
          throw ''
            features/nix-crab: ${file} no longer contains the ${subst.what} this
            feature patches. Either the nix-crab input reshaped the file, or
            upstream fixed it — re-read ${src}/modules/${file} and update (or drop)
            the substitution in modules/features/nix-crab/default.nix.
          ''
        else
          next;
    in
    builtins.toFile file (builtins.foldl' apply original subs);

  # Two defects in this one file. `pkgs` is used without being declared, and the
  # hook path appends `/cloud_redirect.so` to the upstream input — but that input
  # is a `type = "file"` flake input whose store path *is* the .so (named
  # `…-source`), so the copy fails with "Not a directory". The moon fork is a git
  # input, where the filename is real, so only the else-branch changes.
  cloudredirectModule = patch "cloudredirect.nix" [
    {
      what = "`pkgs`-missing argument pattern";
      from = "  lib,\n  ...\n}";
      to = "  lib,\n  pkgs,\n  ...\n}";
    }
    {
      what = "`type = file` upstream hook treated as a directory";
      from = "      else \"\${cloudredirect}/cloud_redirect.so\";";
      to = "      else \"\${cloudredirect}\";";
    }
  ];

  homeModule = patch "home.nix" [
    {
      what = "dead Selectively11 flatpakrepo URL";
      from = "raw.githubusercontent.com/Selectively11/CloudRedirect";
      to = "raw.githubusercontent.com/crghofficial/cloudredirect";
    }
  ];

  # Upstream SLSsteam dropped its two-library injection: `library-inject.so` no
  # longer exists (checked at the pinned rev), `make audit-libs` emits a single
  # SLSsteam.so and SLSsteam's own flake now injects with
  # `LD_AUDIT=${sls-steam}/SLSsteam.so` alone (nix-modules/wrapped.nix). nix-crab
  # still stages and names both, so the build dies on the missing file. The
  # slsteam-moon fork does still build both objects — re-add the second path if
  # `slsteam-moon.enable` is ever turned on.
  slssteamModule = patch "slssteam.nix" [
    {
      what = "library-inject.so staging copy";
      from = "    cp \${slsRaw}/library-inject.so \"$out/\"\n";
      to = "";
    }
    {
      what = "library-inject.so rpath strip";
      from = "    patchelf --remove-rpath \"$out/library-inject.so\"\n";
      to = "";
    }
    {
      what = "two-library LD_AUDIT";
      from = "            LD_AUDIT = \"\${sls}/library-inject.so:\${sls}/SLSsteam.so\";";
      to = "            LD_AUDIT = \"\${sls}/SLSsteam.so\";";
    }
  ];
in
{
  flake.nixosModules.nix-crab = {
    imports = [
      # `accela` and `steamidra` are home-module options, so only these four
      # modules belong to the NixOS half — upstream's split, unchanged.
      (import "${src}/modules/millennium.nix" { inherit (pinned) millennium; })
      (import cloudredirectModule { inherit (pinned) cloudredirect cloudredirect-moon; })
      (import slssteamModule { inherit (pinned) sls-steam slsteam-moon; })
      "${src}/modules/downgrade.nix"
    ];

    # SLSsteam: the client unlock, injected with LD_AUDIT into programs.steam
    # (which this implies). `.slssteam.extraEnv` is the merge point CloudRedirect
    # uses for LD_PRELOAD.
    programs.nix-crab.slssteam.enable = true;

    # CloudRedirect: LD_PRELOAD set to the pinned cloud_redirect.so, plus the
    # Flatpak service. Saves only sync while SLSsteam's config keeps
    # `DisableCloud: no`, which the home half defaults.
    programs.nix-crab.cloudredirect.enable = true;

    home-manager.sharedModules = [ self.homeManagerModules.nix-crab ];
  };

  flake.homeManagerModules.nix-crab = {
    imports = [
      # This repo's own nix-flatpak, never the copy nix-crab pins: both declare
      # `services.flatpak`, and one module instance is what keeps the home app
      # list and features/flatpak from disagreeing.
      (import homeModule {
        inherit (pinned)
          sls-steam
          steamnetsock
          cloudredirect
          cloudredirect-moon
          cloudredirect-cli
          ;
        inherit (inputs) nix-flatpak;
      })
      "${src}/modules/millennium-addons.nix"
      (import "${src}/modules/luatools-moon.nix" { inherit (pinned) lumen luatools-moon; })
      (import "${src}/modules/steamidra.nix" { inherit (pinned) steamidra; })
      (import "${src}/modules/accela.nix" { inherit (pinned) accela; })
    ];

    # ACCELA: the Enter The Wired depot downloader, seeded (slssteam_mode +
    # library_mode) to hand its games to SLSsteam instead of managing them
    # itself. Home-module option only — it ships a desktop app and a seeded
    # config, nothing system-wide.
    programs.nix-crab.accela.enable = true;

    # Millennium, the LuaTools stack (slsteam-moon + Lumen), SteaMidra and the
    # client downgrade stay off: Millennium's pinned bun-deps FOD no longer
    # realizes, and the LuaTools stack wants the CEF endpoint Millennium's
    # plugins would fight over. See the flake's Features list before enabling.
  };
}
