# _assella.overlay.nix — bump ASSella past ASSella-nix's pin.
#
# [ASSella-nix](https://github.com/UltimatePlayer97/ASSella-nix) packages
# [niwia/ASSella](https://github.com/niwia/ASSella) but pins its `assella-src`
# input to v3.1.1, and upstream does not track niwia releases promptly. This
# overlay keeps upstream's derivation whole — its custom python3 (the
# steam-py / vdf / gevent-eventemitter / just-playback package overrides) and
# its Qt + dotNET wrapper are the hard part to re-derive — and overrides only
# `src`, `version`, and `propagatedBuildInputs` (see below).
#
# Target: v3.3.0beta2 (2026-12-08), the newest niwia tag when this was
# written. It is a prerelease: a manifest-provider overhaul (Ryu/LuaTools
# providers, controller rewrite) whose author flags unfixed edge cases and
# no follow-up until late Jan/Feb 2027 barring major bugs. The stable line is
# v3.2.1; choosing beta2 over it was deliberate. One cosmetic consequence:
# the tag's `src/res/version` still reads `3.2.1`, so the app's in-app
# updater reports 3.2.1 whatever the derivation says. The packaging-relevant
# layout is unchanged from v3.1.1 — `src/` tree with `main.py`, `src/deps/`,
# and `src/res/logo/icon.png` — which is all upstream's installPhase assumes.
#
# Runtime deps: ASSella-nix's `propagatedBuildInputs` is not ASSella's
# dependency set. The app's own `requirements.in` names more (capstone,
# curl-cffi, pysocks, pyyaml, rich, wsproto), and every gap only shows up at
# runtime as `ModuleNotFoundError` (`rich` is imported at module level by
# `managers/cli_manager.py`, so that gap killed the app on startup). The
# rest of the lock file already arrives via steam-py (cachetools, protobuf,
# requests, urllib3, vdf, pycryptodomex) or upstream's list, and
# PIL/numpy/urwid/just-playback are upstream's extras beyond `requirements.in`.
# `pycryptodome` stays even though beta2's `requirements.in` dropped it:
# `src/deps/steamless.py` now tries `Cryptodome` first and `Crypto` as
# fallback, pycryptodomex arrives via steam-py, and the extra package is
# harmless insurance for that fallback.
#
# These deps come from `final.python3Packages` while the base package was
# built against ASSella-nix's own python3. That only works because the
# `assella` input follows this flake's nixpkgs (flake.nix) — drop that follow
# and the two python sets diverge.
#
# Bump recipe: take the new tag's narHash with
# `nix flake prefetch github:niwia/ASSella/<tag>`, then replace `rev`, `hash`,
# and `version` together below. Before trusting the bump, diff the tag against
# the current one: the `src/` top level (installPhase assumes it) and
# `requirements.in` (runtimeDeps above is derived from it). Delete this file —
# and the `pkgs.extend` wiring in default.nix — once ASSella-nix pins a
# release at or past the target.
{ inputs }:
final: _prev:
let
  runtimeDeps = with final.python3Packages; [
    capstone # deps/steamless.py
    curl-cffi # core/at0m.py, utils/plugin_manager.py (import-guarded)
    pycryptodome # deps/steamless.py Crypto fallback (Cryptodome-first since 3.2.x)
    pysocks # `socks5h://` proxies in utils/isp_bypass.py need it
    pyyaml # utils/yaml/*
    rich # ui/text_menus.py, imported at module level
    wsproto # steam.client websocket support
  ];
in
{
  assella =
    (inputs.assella.packages.${final.stdenv.hostPlatform.system}.assella).overrideAttrs
      (old: {
        version = "3.3.0beta2";
        src = final.fetchFromGitHub {
          owner = "niwia";
          repo = "ASSella";
          rev = "v3.3.0beta2";
          hash = "sha256-9x92Jv+Ws83Fkat4U1usgE0vTiM2K7Dg2GUrb/zm6Tk=";
        };
        propagatedBuildInputs = (old.propagatedBuildInputs or [ ]) ++ runtimeDeps;
      });
}
