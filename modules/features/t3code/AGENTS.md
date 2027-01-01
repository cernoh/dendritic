# T3 Code (`features/t3code`)

## Purpose

The T3 Code desktop client (`programs.t3code`, home-manager only, injected by
the `programming` bundle): the enable switch, the always-on headless server,
the per-arch ozone wrapper (X11 on x86_64, native Wayland on aarch64),
a local version override to upstream's newest
release while nixpkgs lags (with T3 Connect's public config baked in),
a Dux-matugen theme that follows the wallpaper in both appearances, and
the Ascend custom frontend overlay built and copied for the desktop folder
picker.

## Ownership

`default.nix` owns the package wrapper, the theme registration, and the
Ascend frontend activation copy. `_ascend-frontend.pkg.nix` builds Ascend's
`apps/web/dist` from pinned upstream v0.1.18 plus
`_ascend-frontend.patch` (the applied overlay's apps/web diff, including
its 0.1.18 import adaptations and bundled Figtree fonts). `_t3code.pkg.nix`
is the local version override (nixpkgs' derivation with version/src and the
two lockfile hashes replaced; the only place the pinned upstream version and
its hashes live). `matugen/t3code-theme.json` is the matugen template
(data, not a nix module): it maps every T3 colour role onto an M3 role for
both palettes and is the only place that mapping lives.

## Local Contracts

- **The version is overridden locally, temporarily.** nixpkgs' `t3code`
  still carries 0.1.8, so `_t3code.pkg.nix` reuses nixpkgs' derivation and
  wrapper unchanged and replaces only version/src plus the `pnpmDeps` and
  resource-monitor `cargoHash` lockfile hashes (currently upstream
  0.1.18), with the old `postPatch` dropped (upstream now defaults the
  Vite host to `127.0.0.1` and commits its SPDX templates) and one
  `undici` catalog-specifier alignment patch applied in both postPatches
  (the pinned pnpm 12.9 cannot reconcile it frozen against the lockfile
  pnpm 12.26 generated). Delete `_t3code.pkg.nix` and use `pkgs.t3code`
  directly once the pinned nixpkgs reaches the target version; the bump
  recipe and drift checklist are in that file's header.
- **T3 Connect is enabled in the build, linked by the user.** Upstream
  gates Connect on public config (Clerk publishable key, JWT template, CLI
  OAuth client ID, relay URL); source builds without it report "T3 Connect
  is unavailable in this build". `_t3code.pkg.nix` exports upstream's
  production public identifiers (`.env.example`, the same values official
  builds bake in — public by design, not secrets) in `preBuild`, so the
  server, desktop and web bundles all embed them; runtime env still
  overrides. Linking a T3 account is a one-time browser-OAuth user action
  (`t3 connect` or the desktop's Connect settings) and stays outside Nix —
  no credential is ever declared here. Deletion caveat: stock nixpkgs
  builds bake no public config, so re-check Connect when the override goes.
- **Theming is runtime, not build-time — the sixth matugen surface.** DMS has
  no built-in T3 template, so this feature registers a user template in
  `~/.config/matugen/dms/configs/t3code.toml` (the plugin-config dir DMS's
  matugen runner appends to its merged config on every run; it never claims
  the user's `~/.config/matugen/config.toml`). The templates write the same
  theme to both homes on every wallpaper/theme change —
  `~/.t3/userdata/themes/matugen.json` (server home) and
  `~/.t3-desktop/userdata/themes/matugen.json` (desktop client home; the
  client-home bullet below). `userSettings.defaultTheme = "matugen"`
  selects it server-side; the client home's selection is the activation
  merger described there, because upstream HM hardcodes `~/.t3/userdata`. T3's light/dark/system
  appearance switch then picks the matching half of that one file: dark base
  (`appearance = "dark"` + `canvas`/`accent`) and a complete
  `variants.light`. Every T3 colour role is present in both halves, mapped
  from an M3 role (`{{colors.<role>.dark.hex}}` / `.light.hex`), so no
  built-in colour leaks through a partial palette. Colours come from the
  matugen run, never from `self.scheme`.
- **`programs.t3code.themes` stays unset, on purpose.** Upstream's activation
  copies each declared theme over `~/.t3/userdata/themes/<id>.json` on every
  switch; a declared theme here would clobber the matugen output with a
  build-time palette until the next wallpaper change. The matugen templates
  are the only writers of the two `matugen.json` files. (T3 refuses
  symlinks in the themes dir, which is why HM's `themes` copies at all —
  and why the templates write regular files directly.)
- **A missing file is fine.** Before DMS's first matugen run at login,
  `matugen.json` does not exist and T3 shows its built-in theme; DMS runs
  matugen at startup, so the file appears without a rebuild.
- **The server is ON — it is the T3 Connect host.** HM's `t3code.service`
  user unit runs the pinned `t3 serve --no-browser`; linger is enabled, so
  it starts at boot and survives logout and desktop quits. The managed
  cloudflared tunnel exists only while a server runs: server OFF (the old
  contract) left the desktop's backend as the only server, and closing the
  desktop put the tunnel down (HTTP 530 `tunnel_down`, 2026-12-14). The
  desktop attaches to the running server on 3773 (verified on 0.1.16:
  single listener, desktop stays up, no
  `DesktopLocalEnvironmentAuthBackendNotConfiguredError`); the earlier
  quit-on-external-server behavior is gone. Desktop ozone platform is
  per-arch: `--ozone-platform=x11` on x86_64 (NIXPC, scale-1 panels —
  the Vulkan/Wayland incompatibility from the wrapper header, with no
  scaling mismatch for XWayland to expose), and
  `--ozone-platform=wayland` plus the Vulkan-off trio
  (`Vulkan,VulkanFromANGLE,DefaultANGLEVulkan` — load-bearing per
  `features/nixpc-desktop`) on aarch64 (ASAHI). ASAHI's panel runs at
  scale 1.75 (`hosts/ASAHI/_mango-settings.nix`), where an X11/XWayland
  client renders at the wrong logical size and is compositor-upscaled
  blurry (big and blurry, 2026-12-15); native Wayland receives the
  fractional scale and renders crisp at it. Gated on
  `hostPlatform.isAarch64`, not the host name (the `features/helium`
  precedent).
- **Never `t3 service install`.** Upstream's installer downloads a pinned
  foreign runtime into `~/.t3/runtime/versions/<ver>/t3` and verifies it by
  execution — exit 127 on NixOS — and would bypass this pin and the
  wrapper's cloudflared override anyway. The HM unit is the background
  service. If the tunnel is missing while the server runs (`t3 connect
  status` unreachable): a `CloudLinkAccountMismatchError` in the unit
  journal means the relay-side link belongs to another account —
  `t3 connect unlink` (revokes the relay record), `t3 connect link`, then
  restart `t3code.service`; a stored credential needs no browser sign-in.
  A fresh link can also read as DNS-missing for up to ~30 minutes (stale
  negative cache) while the tunnel is already registered in
  `~/.t3/userdata/logs/relay-client.ndjson`.
- **Ascend is the T3 Swap custom frontend, pinned and built inside this
  feature.** The listing `workspace-shell.md` pins
  `thelaggingway/t3code` commit
  `53df8fa62b8649b43848db6906b95fa6c9051a69` (built on
  `0.1.18-nightly.20261222.6627`). Its 92 non-merge commits cherry-pick
  cleanly, oldest first, onto tag `v0.1.18`; the branch keeps none of the
  fork's `AGENTS.md` or `.github/` changes. The overlay changes only
  `apps/web/src/custom/` (73 new files) and the mount in
  `apps/web/src/components/AppSidebarLayout.tsx`, with no changes under
  `apps/server`, `apps/desktop`, `apps/mobile*` or `packages/`; the only
  typecheck adaptation for 0.1.18 is importing contracts through their
  subpath exports instead of the removed barrel and using
  `@t3tools/client-runtime/model-ordering` instead of the removed
  `apps/web/src/modelOrdering.ts`. `_ascend-frontend.patch` is
  `git diff --binary v0.1.18 HEAD -- apps/web` from the applied checkout
  (binary Figtree woff2 fonts included; OFL). `_ascend-frontend.pkg.nix`
  builds that patch on upstream `v0.1.18` with the same source/pnpm
  lockfile hashes as `_t3code.pkg.nix` and installs only `apps/web/dist`
  (sourcemaps off) as `packages.<system>.t3code-ascend-frontend`.
  `home.activation.t3codeAscendFrontend` copies the store build into the
  author's stable `~/.local/share/t3code-custom-frontend` directory when
  the store path changes (marker
  `~/.local/share/.t3code-custom-frontend.store`), so T3's
  View → Use Custom Frontend… picker can choose it and the folder watcher
  sees updates; activation never writes `desktop-settings.json`, so
  View → Restore Bundled Frontend stays a user choice. Keep the version,
  source hash, and pnpm hash in sync with `_t3code.pkg.nix`; the patch's
  pnpm dependency set is unchanged by the overlay.
- **Ascend's network and privilege surface is the overlay's, not T3's
  server's.** Outside its own web UI, the overlay talks to a helper at
  `127.0.0.1:3774` (same-origin `/api/...` when served on 3774, or
  `https://<host>:3774` on Tailscale) for workspace sync (groups, labels,
  favorite models, councils, swarms; a newer helper copy replaces local
  state), and optional Amp/Capy/Hoplite API/CORS/ACP/terminal proxies. It
  contacts `ampcode.com` (or a user-entered Amp URL), `api.capy.ai`, and
  `api.hoplite.sh` only after a token/key or Hoplite CLI sign-in; uploaded
  files go to the storage URL the service returns. In desktop the three
  views send requests, including keys, to the loopback helper first, and
  Capy auto-sends its key to the helper to write `~/.config/capy/api-key`
  (even when the view's sync toggle is off). Keys live unencrypted in
  browser localStorage. Council seats and swarm orchestrators start with
  full-access permissions and council rounds advance on their own; Canvas
  can open T3 terminals/web previews and its opt-in Monitor GPU button
  runs a fixed read-only probe in a terminal every 10 seconds until
  stopped. The helper itself is not included; without it workspace sync
  and Hoplite fail, Capy falls back to direct reads, and Amp often hits
  browser CORS.
- **The desktop uses a separate client home (`~/.t3-desktop`).** The
  wrapper defaults `T3CODE_HOME` there (an explicit environment value
  wins). The server owns `~/.t3` and its home-ownership lock: a desktop
  sharing that home error-boxes "This T3 home is unavailable" and quits
  (0.1.16, any live owner — only SSH-launched servers yield). In its own
  home the desktop spawns a scratch loopback backend (3774) and pairs to
  the running server (3773) as a remote environment — the dialog's own
  prescribed flow, one-time per client home: `t3 pair` mints a
  `t3code://pair?…` link (5-minute TTL by default) to open in the
  desktop, or pair from its environment UI. HM `userSettings` and the
  matugen theme in the server home serve the paired/server
  environments (web and mobile clients); the client home's local
  environment is scratch for connections, but not for theming —
  upstream HM hardcodes `~/.t3/userdata`, so this feature mirrors the
  theme there itself (the second matugen template output above, plus
  activation entries `t3codeDesktopThemeSettings` — upstream's
  `mkImpureConfigMerger` shape writing `defaultTheme = "matugen"`
  into `~/.t3-desktop/userdata/settings.json` — and
  `t3codeDesktopThemesDir`, which `mkdir -p`s the client themes dir
  so a matugen run before first launch still lands).

## Work Guidance

- To retune the mapping, edit `matugen/t3code-theme.json` only — both
  palettes use the same role table, dark in `colors`, light in
  `variants.light`. A new T3 colour role must be added to both halves or it
  falls back to the built-in palette for that half.
- Verify a template edit by rendering it with the live matugen binary (see
  Verification) before relying on a wallpaper change to do it.
- To update Ascend, follow the listing's pinned-commit flow in a
  `pingdotgg/t3code` checkout branched from the matching `v<version>` tag,
  inspect the diff before building, drop `AGENTS.md`/`CLAUDE.md`/`.agents/`
  and `.github/` changes, and adapt only real API drift with typecheck.
  Regenerate the patch with
  `git diff --binary v0.1.18 HEAD -- apps/web > modules/features/t3code/_ascend-frontend.patch`
  and keep `_ascend-frontend.pkg.nix`'s version/source/pnpm hashes aligned
  with `_t3code.pkg.nix`. Rebuild the checkout with `vp i`, `vp run check
  apps/web` (fix only type errors), and `vp build` in `apps/web`.

## Verification

- `nix-instantiate --parse modules/features/t3code/default.nix`
- `nix-instantiate --parse modules/features/t3code/_t3code.pkg.nix`
- `nix-instantiate --parse modules/features/t3code/_ascend-frontend.pkg.nix`
- `nix build --impure --no-link --print-out-paths .#packages.x86_64-linux.t3code-ascend-frontend`
  must produce a directory with `index.html` and `assets/`; the activation
  script then copies it to `~/.local/share/t3code-custom-frontend`.
  In the applied T3 Code checkout, typecheck with
  `./node_modules/.bin/effect-tsgo vp check --no-fmt --no-lint apps/web`
  (only type errors are in scope; formatting is intentionally not run) and
  build `apps/web/dist` with `vp build` in `apps/web`.
- Build the overridden package (the `^out` is required — a bare `.drv`
  path is realised as itself and builds nothing):
  `nix build --no-link --print-out-paths "$(nix eval --impure --raw .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.t3code.package.drvPath)^out"`
  must succeed, and the output's `bin/t3 --help` must run (proves the
  server bundle) while `bin/t3code-desktop` execs the 0.1.18 wrapper
  with `--ozone-platform=x11` (the x86_64/NIXPC path). For ASAHI,
  `nix derivation show` on
  `.#nixosConfigurations.ASAHI.config.home-manager.users.da.programs.t3code.package.drvPath`
  must contain `--ozone-platform=wayland` and the Vulkan-off trio and
  no `--ozone-platform=x11`; a live switch on ASAHI plus a launched
  desktop at the panel's logical size, crisp, is the runtime proof.
  The output's `bin/t3 connect --help` must
  print connect usage, not "T3 Connect is unavailable" (proves the public
  config baked in).
- `nix eval .#nixosConfigurations.NIXPC.config.home-manager.users.davr.programs.t3code.userSettings --impure`
  must report `defaultTheme = "matugen"`, and
  `.config.xdg.configFile."matugen/dms/configs/t3code.toml".text` must name
  the template input and both outputs (`~/.t3/userdata/themes/matugen.json`
  and `~/.t3-desktop/userdata/themes/matugen.json`). After activation,
  `~/.t3-desktop/userdata/settings.json` must also report
  `defaultTheme = "matugen"` (activation entries
  `t3codeDesktopThemeSettings` / `t3codeDesktopThemesDir`) and the client
  themes dir must exist.
- Render check (no rebuild, no wallpaper change): run the installed
  `matugen` against the template with a config that imports the live
  `~/.local/state/dms/dms-colors.json` palette, then confirm the output is
  valid JSON with all 61 roles in both halves and `#rrggbb` values.
- The desktop wrapper must launch under the client home: after
  activation, `t3code-desktop` stays up beside the server (its scratch
  backend listens on 3774 under `~/.t3-desktop`, the server still owns
  3773) with no "This T3 home is unavailable" dialog in its trace.
- The server unit is the running host: `systemctl --user is-active
  t3code.service`, and `t3 connect status` must show the tunnel set up
  (within ~30 minutes of a re-link a DNS-missing verdict is the stale
  negative cache, not a failure — the relay log's `Registered tunnel
  connection` lines are the proof).
- `nix flake check --impure` covers the eval.

## Child DOX Index

None.
