# pi-coding-agent — Pi and its local model gateway

## Purpose
Install `pkgs.pi-coding-agent` as `pi` and keep its configuration tree
(`home/agent`, symlinked to `~/.pi/agent`) in this checkout. `features/pi-bolt`
is the second runtime over the same tree; nothing Pi-specific is duplicated
there. Headroom proxy is disabled; requests go directly to the upstream
gateway.

## Ownership
- `default.nix` — flake-parts module: `flake.nixosModules.pi-coding-agent`
  (system packages `pi`, `nodejs` and `bubblewrap`, the HM injection for
  `config.dendritic.userName`, the `pi` PATH shim, the `piTheme` activation entry) and an empty
  `flake.homeManagerModules.pi-coding-agent` that nothing imports.
- `_headroom-proxy.nix` — retained but **not imported**: the disabled venv
  repair and `headroom-proxy` user unit. `default.nix` deliberately omits it.
- `_codegraph-bundle.pkg.nix` — raw package definition (`_` prefix, so
  import-tree skips it) for the CodeGraph runtime Tersio would otherwise
  download: the pinned npm tarball with its bundled `node` and kernel addon
  `patchelf`'d so it can exec on NixOS. `default.nix` links it into
  `~/.tersio/codegraph/bundles/<target>-<version>`. `_codegraph-smoke.cjs` is
  the SDK smoke the build's `installCheckPhase` runs — the same one Tersio
  applies before it accepts a bundle.
- `home/` — the out-of-store config tree (`~/.pi` → this directory). Its
  contracts — extension set, version pins, `npm/patches/`, the herdr reporting
  extensions, and Headroom disabled — belong to `home/agent/AGENTS.md`.

## Local Contracts
- **Headroom proxy is disabled.** `default.nix` does not import
  `_headroom-proxy.nix`; `models.json` routes `opencode-go` directly to
  `https://opencode.ai/inference/go/openai/v1`; Tersio `headroomDefault` is
  `off` for every host scope; no `headroom-proxy` unit or user service runs.
  The old module's interpreter-repair/unit code remains in the checkout only
  as a re-enable reference. Re-enabling it previously hit missing
  `libstdc++`/`libz` for uv wheels in Nix builds; do not turn it back on
  without fixing that runtime linkage first.
- **`~/.pi` is an out-of-store symlink; `~/.local/bin/pi` is not.** The tree is
  live-editable, but the shim is a store copy so a forgotten `git add` fails
  the build instead of dangling `pi` at the prompt.
- **pi-t3-bridge's child sandbox uses the system-profile bubblewrap.**
  `default.nix` puts `pkgs.bubblewrap` in `environment.systemPackages`; NixOS has
  no `/usr/bin/bwrap`, `/bin/bash` or `/bin/true`, so
  `home/agent/npm/patches/pi-t3-bridge.mjs` adds
  `/run/current-system/sw/bin/bwrap` to the probe paths and resolves bash/true
  from the system profile, and gives the steer classifier's `streamSimple`
  call a `sessionId` so OpenCode accepts it (`x-opencode-session`).
  `~/.config/pi-t3/config.json` keeps `childSandbox: "on"`. After a switch verify `command -v bwrap` prints
  `/run/current-system/sw/bin/bwrap`; a host without the switch reports the
  sandbox unavailable and blocks child shells instead of running unsandboxed.
  Details: `home/agent/AGENTS.md` (`pi-t3-bridge`).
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
- Keep Headroom disabled. If re-enabling, `_headroom-proxy.nix` must stay
  aligned with the uv install layout and expose the Nix shared libraries the
  uv wheels need before any unit is imported.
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
  entries (`client.ts`, `client.js`) in the global tersio install under
  `~/.npm-global` are part of it; the script skips cleanly when that install
  is absent.
- `jq -r '.providers["opencode-go"].baseUrl' modules/features/pi-coding-agent/home/agent/models.json`
  — must be `https://opencode.ai/inference/go/openai/v1`, not the 8788 proxy.
- `systemctl --user is-active headroom-proxy` — must be unknown/not active;
  `tersio modes` and every `--host` scope must report `headroom=off`.
- `nix eval --impure --json '.#nixosConfigurations.NIXPC.config.home-manager.users.<user>.systemd.user.services.headroom-proxy'`
  — must be absent/null, not the old unit.

## Child DOX Index
- `home/agent/` — the tracked `~/.pi/agent` tree: extension set and pins,
  `npm/patches/`, herdr state, Headroom disabled → `home/agent/AGENTS.md`
