{ self, inputs, moduleWithSystem, ... }:
{
  flake.nixosModules.assella = moduleWithSystem (
    { pkgs, ... }:
    let
      # ASSella-nix's `propagatedBuildInputs` is not ASSella's dependency set:
      # the app's own `requirements.txt` names more, and every gap only shows up
      # at runtime as `ModuleNotFoundError` (pyyaml first, `rich` next — the
      # latter is imported at module level by `managers/cli_manager.py`, so the
      # app died on startup, not on the CLI path). This is the rest of that lock
      # file; `steam-py` already propagates cachetools, protobuf, requests,
      # urllib3, vdf and pycryptodomex, and PIL/numpy/urwid/just-playback are
      # upstream's dropped extras, so none of those belong here.
      runtimeDeps = with pkgs.python3Packages; [
        capstone # deps/steamless.py
        curl-cffi # core/at0m.py, utils/plugin_manager.py (import-guarded)
        pycryptodome # deps/steamless.py imports `Crypto`
        pysocks # `socks5h://` proxies in utils/isp_bypass.py need it
        pyyaml # utils/yaml/*
        rich # ui/text_menus.py, imported at module level
        wsproto # steam.client websocket support
      ];
    in
    {
      environment.systemPackages = [
        (inputs.assella.packages.${pkgs.system}.assella.overrideAttrs (old: {
          propagatedBuildInputs = (old.propagatedBuildInputs or [ ]) ++ runtimeDeps;
        }))
      ];
    }
  );
}
