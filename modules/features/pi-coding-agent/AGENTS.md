# pi-coding-agent — Pi and its local model gateway

## Purpose
Install `pkgs.pi-coding-agent` as `pi`, keep its configuration tree
(`home/agent`, symlinked to `~/.pi/agent`) in this checkout, and keep the local
Headroom proxy every request is routed through alive. `features/pi-bolt` is the
second runtime over the same tree; nothing Pi-specific is duplicated there.

## Ownership
- `default.nix` — flake-parts module: `flake.nixosModules.pi-coding-agent`
  (system package, the HM injection for `config.dendritic.userName`, the `pi`
  PATH shim, the `piTheme` activation entry) and an empty
  `flake.homeManagerModules.pi-coding-agent` that nothing imports.
- `_headroom-proxy.nix` — Home-Manager module imported by the injection above:
  the venv interpreter repair and the `headroom-proxy` user unit.
- `_codegraph-bundle.pkg.nix` — raw package definition (`_` prefix, so
  import-tree skips it) for the CodeGraph runtime Tersio would otherwise
  download: the pinned npm tarball with its bundled `node` and kernel addon
  `patchelf`'d so it can exec on NixOS. `default.nix` links it into
  `~/.tersio/codegraph/bundles/<target>-<version>`. `_codegraph-smoke.cjs` is
  the SDK smoke the build's `installCheckPhase` runs — the same one Tersio
  applies before it accepts a bundle.
- `home/` — the out-of-store config tree (`~/.pi` → this directory). Its
  contracts — extension set, version pins, `npm/patches/`, herdr state,
  Headroom routing and health checks — belong to `home/agent/AGENTS.md`.

## Local Contracts
- **The unit owns loopback 8788, not Tersio.** `models.json` routes the
  `opencode-go` provider at `http://127.0.0.1:8788/v1`; `headroom-proxy` starts
  at `default.target`, `Restart=always` with `StartLimitIntervalSec = 0`.
  Tersio's `ensureHeadroomRuntime` now finds the port answering and reuses it;
  its on-demand start is only the fallback. This also survives Tersio's own
  stop path, which does not recognise a unit-started proxy.
- **Headroom is an uv tool; Nix owns only what breaks.** The venv at
  `~/.local/share/uv/tools/headroom-ai` is out-of-store, but
  `bin/python{,3,3.13}` are symlinks into `/nix/store`. `repair` relinks them
  to `pkgs.python313`, rewrites `pyvenv.cfg` (`home`, `version_info`) and
  `uv-receipt.toml`, and restores `~/.local/bin/headroom`; it runs on every
  activation (`home.activation.headroomProxy`) and as `ExecStartPre`, so a GC
  or a uv reinstall repairs itself without a `uv tool install` replay.
  The activation entry and the unit both reference the interpreter, so every
  live generation roots its own `python313` and a GC cannot collect the path
  that generation repairs to. Site-packages are ABI-compatible across 3.13
  patch bumps; a move to 3.14 means changing `python313` in
  `_headroom-proxy.nix` and reinstalling the tool.
- **Never set `HEADROOM_BACKEND` in the unit.** `openai` selects Headroom's
  LiteLLM path, which leaves for `api.openai.com` and reports a misleading
  `Incorrect API key`; without it the manifest's `--openai-api-url` forwards to
  `https://opencode.ai/inference/go/openai/v1`.
- **`repair`'s shell tools belong in the unit `PATH`.** It greps and seds
  `pyvenv.cfg` / `uv-receipt.toml`, and `grep`/`sed` are separate nixpkgs from
  coreutils; systemd's compiled-in PATH has neither. A missing one makes
  `ExecStartPre` exit 127, the unit flaps (`Restart=always`), and the port goes
  to Tersio's on-demand proxy — which exports the manifest's
  `base_env.HEADROOM_BACKEND=openai` and reproduces the bogus
  `Incorrect API key` above. So the unit's `PATH` names `gnugrep` and `gnused`
  deliberately, and a flapping unit is diagnosed by reading
  `journalctl --user -u headroom-proxy` before touching the manifest.
- **The manifest stays the source of truth for proxy flags.**
  `~/.headroom/deploy/pi-8788/manifest.json` supplies `proxy_args` (and
  `base_env.OPENAI_TARGET_API_URL` as a fallback); the unit strips `--host` /
  `--port` so its own pair wins, and falls back to `--disable-kompress
  --openai-api-url <gateway>` when the manifest is absent.
- **A proxy already on the port is not fought.** If a session's on-demand
  start beat the unit, the runner waits on `/readyz` and takes the bind when it
  goes, so the unit never flaps on "address already in use".
- **The unit is skipped where the tool does not exist.**
  `ConditionPathExists` names the tool's real `bin/headroom`, not the
  `~/.local/bin` link, so a missing launcher is repaired rather than gating the
  service off. `pi` reaches both hosts through `attrs/programming`; a host
  without the uv install simply never starts the unit.
- **`~/.pi` is an out-of-store symlink; `~/.local/bin/pi` is not.** The tree is
  live-editable, but the shim is a store copy so a forgotten `git add` fails
  the build instead of dangling `pi` at the prompt.
- **The CodeGraph runtime is ours, not Tersio's download.** Tersio's own
  install (npm → SDK smoke → rename) cannot succeed on NixOS: the package's
  bundled `node` is a generic-glibc ELF, `/lib64/ld-linux-x86-64.so.2` is
  `stub-ld`, and `libstdc++` is absent, so its smoke check execs nothing and
  the install aborts with a warning on every session. The package is fetched
  and patched here instead, and linked to the one path Tersio's
  `newestBundledLibrary` scan reads — a store path, never an out-of-store link,
  because the `patchelf` rewrite only holds while the bundle is immutable. The
  directory name must stay `<target>-<version>` (`linux-x64-1.6.5`, npm's arch
  names) or the copy is invisible and the download path comes back. Both files
  must be `git add`ed: the flake source copy carries tracked files only, and a
  missing smoke file fails the build. Runtime contracts and the worker patch
  are in `home/agent/AGENTS.md` ("Extension version pins").
- **The theme activation lives in the NixOS half.** `flake.homeManagerModules.pi-coding-agent`
  is exported but imported nowhere; `home.activation.piTheme` reaches the user
  through `home-manager.users.<name>`, and its dag comes from
  `inputs.home-manager.lib.hm.dag` because a NixOS module's `lib` has no `hm`.
  It writes `~/.pi/agent/themes/sepia.json` from `self.scheme.pi`, which is now
  the *override* rather than the live theme: `home/agent/settings.json` sets
  `"theme": "system"`, so the TUI takes its palette from the terminal's own
  colors (the DMS/matugen `dankcolors` ghostty renders) and follows a wallpaper
  change without a rebuild. Keep the activation — `/theme sepia` is the way
  back to the nix palette, and the file is the only copy of it.

## Work Guidance
- Extension pins, `npm/patches/` re-apply hooks and the herdr reporting
  contracts: see `home/agent/AGENTS.md` before editing `home/`.
- Keep `_headroom-proxy.nix` aligned with the uv install layout; a uv major
  change that moves the tool root is a change to this file, not a manual fix.
- `home/agent` is gitignored for runtime state (sessions, caches, logs, browser
  profiles); never commit generated files from it.

## Verification
- `nix-instantiate --parse modules/features/pi-coding-agent/default.nix`
- `nix-instantiate --parse modules/features/pi-coding-agent/_headroom-proxy.nix`
- `nix-instantiate --parse modules/features/pi-coding-agent/_codegraph-bundle.pkg.nix`
- `nix build --impure --no-link --print-out-paths --expr 'let f =
  builtins.getFlake ("git+file://" + toString ./.); p =
  f.inputs.nixpkgs.legacyPackages.${builtins.currentSystem}; in p.callPackage
  (./. + "/modules/features/pi-coding-agent/_codegraph-bundle.pkg.nix") { }'`
  — its `installCheckPhase` runs the CodeGraph SDK smoke, so a wrong tarball or
  a bad `patchelf` rewrite fails the build instead of a session. (`git+file://`
  matters: a plain path makes Nix copy the whole checkout and choke on
  `pi-sessions/messaging/broker.sock`.)
- `nix eval --impure --raw '.#nixosConfigurations.NIXPC.config.home-manager.users.davr.home.file."​.tersio/codegraph/bundles/linux-x64-1.6.5".source'`
  — must be that same bundle store path.
- `npm run patch:check` in
  `modules/features/pi-coding-agent/home/agent/npm` — the CodeGraph worker
  entries (`client.ts`, `client.js`) are part of it.
- `nix build --impure --no-link '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.home.activationPackage'`
  — builds the unit and the repair script; the unit file must name
  `ExecStartPre=…-headroom-repair-venv`.
- `nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.systemd.user.services.headroom-proxy'`
  — `Restart = "always"`, `StartLimitIntervalSec = 0`, no `HEADROOM_BACKEND`.
- Runtime: `systemctl --user is-active headroom-proxy`, `curl -fsS
  http://127.0.0.1:8788/readyz`, then a `pi-bolt -p …` / `pi -p …` turn.
- GC drill: repoint `~/.local/share/uv/tools/headroom-ai/bin/python` at a
  nonexistent store path (or roll back to a generation with a different
  interpreter), run `systemctl --user restart headroom-proxy`, and confirm
  `/readyz` answers again — `ExecStartPre` must restore the link.

## Child DOX Index
- `home/agent/` — the tracked `~/.pi/agent` tree: extension set and pins,
  `npm/patches/`, herdr state, Headroom routing → `home/agent/AGENTS.md`
