# Headroom proxy — the local model gateway every Pi and Pi-Bolt request goes
# through. `models.json` routes the `opencode-go` provider at
# `http://127.0.0.1:8788/v1`, and Tersio's manifest
# (`~/.headroom/deploy/pi-8788/manifest.json`) records the gateway it forwards
# to (`https://opencode.ai/inference/go/openai/v1`).
#
# Headroom itself is an uv tool (`~/.local/share/uv/tools/headroom-ai`), not a
# Nix package, so Nix cannot own the install. It CAN own the two things that
# broke:
#
# 1. **The interpreter symlink.** `bin/python{,3,3.13}` in the venv point at a
#    `/nix/store/…-python3-3.13.x/bin/python3.13`. A GC collects it, `headroom`
#    then dies with `bad interpreter`, and every agent request reads
#    "connection refused" (Tersio's on-demand start fails silently). `repair`
#    relinks the venv to the flake's `python313`, refreshes `pyvenv.cfg` and
#    `uv-receipt.toml`, and restores `~/.local/bin/headroom`, on every HM
#    activation and again in `ExecStartPre` before every (re)start. The venv's
#    site-packages are ABI-compatible across 3.13 patch bumps, so the relink
#    never needs a `uv tool install` replay.
#
# 2. **The process.** Tersio used to start the proxy on demand, so a failed
#    start stayed failed until an agent happened to retry. The unit now owns
#    the port from `default.target`, survives Tersio's own stop path
#    (`Restart = always`, no start-rate limit), and re-reads the manifest on
#    restart so a routing change is not duplicated here. If another proxy
#    already answers (a session's on-demand start beat the unit), the runner
#    waits for it to leave instead of fighting it for the bind.
#
# Never set `HEADROOM_BACKEND` here: `openai` selects Headroom's LiteLLM path,
# which leaves for `api.openai.com` and reports a misleading `Incorrect API
# key` instead of proxying the gateway. Details and the runtime checks live in
# `home/agent/AGENTS.md` ("Headroom on Pi — port 8788").
{
  pkgs,
  config,
  lib,
  ...
}:

let
  homeDir = config.home.homeDirectory;
  port = 8788;
  target = "https://opencode.ai/inference/go/openai/v1";

  python = pkgs.python313;
  toolRoot = "${homeDir}/.local/share/uv/tools/headroom-ai";
  launcher = "${homeDir}/.local/bin/headroom";
  manifest = "${homeDir}/.headroom/deploy/pi-8788/manifest.json";

  repair = pkgs.writeShellScript "headroom-repair-venv" ''
    set -eu

    root=${lib.escapeShellArg toolRoot}
    launcher=${lib.escapeShellArg launcher}
    pythonDir=${lib.escapeShellArg "${python}/bin"}
    python=${lib.escapeShellArg "${python}/bin/python3.13"}

    [ -x "$python" ] || exit 0
    [ -d "$root/bin" ] || exit 0

    # The symlink a GC breaks; the venv has all three names.
    ln -sfn "$python" "$root/bin/python"
    ln -sfn python "$root/bin/python3"
    ln -sfn python "$root/bin/python3.13"

    version="$("$python" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])')"

    # `home` and `version_info` must agree with the interpreter the symlink
    # resolves to, or some tooling refuses the venv.
    if [ -f "$root/pyvenv.cfg" ]; then
      grep -qxF "home = $pythonDir" "$root/pyvenv.cfg" \
        || sed -i "s|^home = .*|home = $pythonDir|" "$root/pyvenv.cfg"
      grep -qxF "version_info = $version" "$root/pyvenv.cfg" \
        || sed -i "s|^version_info = .*|version_info = $version|" "$root/pyvenv.cfg"
    fi

    if [ -f "$root/uv-receipt.toml" ]; then
      grep -qxF "python = \"$python\"" "$root/uv-receipt.toml" \
        || sed -i "s|^python = .*|python = \"$python\"|" "$root/uv-receipt.toml"
    fi

    # A missing launcher is how a uv reinstall leaves the tool unreachable even
    # when the venv itself is healthy.
    if [ -x "$root/bin/headroom" ] && [ ! -e "$launcher" ]; then
      mkdir -p "$(dirname "$launcher")"
      ln -sfn "$root/bin/headroom" "$launcher"
    fi
  '';

  # One arg per line: Tersio's own deployment flags, with host/port removed so
  # the unit's single pair wins. An unreachable or partial manifest falls back
  # to the gateway the feature documents.
  argsFromManifest = pkgs.writeText "headroom-proxy-args.py" ''
    import json
    import sys

    manifest, port, target = sys.argv[1], sys.argv[2], sys.argv[3]

    try:
        with open(manifest) as handle:
            data = json.load(handle)
    except Exception:
        data = {}

    cleaned = []
    skip = False
    for arg in data.get("proxy_args") or []:
        if not isinstance(arg, str):
            continue
        if skip:
            skip = False
            continue
        if arg in ("--host", "--port"):
            skip = True
            continue
        if arg.startswith("--host=") or arg.startswith("--port="):
            continue
        cleaned.append(arg)

    if not any(a == "--openai-api-url" or a.startswith("--openai-api-url=") for a in cleaned):
        env = data.get("base_env") or {}
        url = env.get("OPENAI_TARGET_API_URL") or target
        cleaned += ["--openai-api-url", url]

    print("\n".join(cleaned))
  '';

  proxy = pkgs.writeShellScript "headroom-proxy" ''
    set -eu

    port=${toString port}
    manifest=${lib.escapeShellArg manifest}
    args=()

    if [ -f "$manifest" ]; then
      while IFS= read -r arg; do
        if [ -n "$arg" ]; then
          args+=("$arg")
        fi
      done < <(${python}/bin/python3 ${argsFromManifest} "$manifest" "$port" ${lib.escapeShellArg target} 2>/dev/null || true)
    fi

    if [ "''${#args[@]}" -eq 0 ]; then
      args=(--disable-kompress --openai-api-url ${lib.escapeShellArg target})
    fi

    # Another proxy on the port is not ours to fight: a session that beat this
    # unit leaves it serving, and this runner takes the bind when it goes.
    while ${pkgs.curl}/bin/curl -fsS -m 2 "http://127.0.0.1:$port/readyz" >/dev/null 2>&1; do
      sleep 5
    done

    exec ${lib.escapeShellArg launcher} proxy "''${args[@]}" --host 127.0.0.1 --port "$port"
  '';
in
{
  # Repair on every switch, not only when the unit restarts.
  home.activation.headroomProxy = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${repair}
  '';

  systemd.user.services.headroom-proxy = {
    Unit = {
      Description = "Headroom proxy for Pi (127.0.0.1:${toString port})";
      After = [ "network.target" ];
      # The tool is a uv install, not a Nix package: a machine without it is
      # skipped, not failed.
      ConditionPathExists = "${toolRoot}/bin/headroom";
      # A crash restart is legitimate; never give up on the unit's own port.
      StartLimitIntervalSec = 0;
    };

    Service = {
      Type = "simple";
      ExecStartPre = repair;
      ExecStart = proxy;
      Restart = "always";
      RestartSec = 2;
      WorkingDirectory = homeDir;
      Environment = [
        "HEADROOM_PORT=${toString port}"
        "HEADROOM_HOST=127.0.0.1"
        "TERSIO_HEADROOM_PROXY_URL=http://127.0.0.1:${toString port}/"
        # No HEADROOM_BACKEND: see the header.
        # `repair` greps and seds the venv metadata; systemd's own PATH has
        # neither, and coreutils does not ship them. Without these two the
        # ExecStartPre dies with 127 and the unit flaps forever.
        "PATH=${
          lib.makeBinPath [
            pkgs.bash
            pkgs.coreutils
            pkgs.curl
            pkgs.gnugrep
            pkgs.gnused
            pkgs.python313
          ]
        }:${toolRoot}/bin:${homeDir}/.local/bin"
      ];
    };

    Install.WantedBy = [ "default.target" ];
  };
}
