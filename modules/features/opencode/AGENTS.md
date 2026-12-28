# opencode — OpenCode config tree

## Purpose

Owns the OpenCode CLI config tree (`home/`), exposed out-of-store at
`~/.config/opencode` so edits are live without a rebuild, plus the
`@mattietk/opencode-clef-guard` permission policy, the
`oh-my-opencode-slim` multi-agent plugin (with its Herdr multiplexer
adapter), the `opencode-tps-meter` throughput meter, the
`opencode-plugin-lane` worktree strategy (lane copy-on-write worktrees),
the globally installed Tersio plugin, the `funes`, `browse`, `cua-driver`,
`photocraft` and `roblox-studio` MCP servers in `home/opencode.json`, the vendored
`cua-driver` agent skill pack in `home/skills/cua-driver/`, and
`home/oh-my-opencode-slim.json`.

## Ownership

- `default.nix` — `flake.homeManagerModules.opencode`: out-of-store symlink
  plus the `opencode` package from nixpkgs, an import of
  `homeManagerModules.lane` so the plugin-lane strategy's bare `lane`
  resolves from the profile (features/lane owns the binary), and the
  pinned `browse` binary (`packages.browse` from `_browse.pkg.nix`,
  installed into the same profile so the MCP entry's bare `browse`
  resolves — see the `browse` bullet below).
- `home/` — the live config tree (agents, commands, skills, plugins, MCP,
  `opencode.json`, `oh-my-opencode-slim.json`). Runtime state
  (`node_modules/`, caches) stays untracked. `home/skills/cua-driver/` is the
  pinned upstream skill pack for the computer-use MCP server (features/
  computer-use owns the pinned driver binary; this feature owns the config and
  skill that name it — bump both with the same `cua-driver-rs-v<version>` tag).
- `home/AGENTS.md` — the global OpenCode instruction file, loaded for every
  session at `~/.config/opencode/AGENTS.md`; bans Python unless the user
  explicitly asks for it and directs agents to Nix tooling first.

## Local Contracts

- **Global instructions ban Python and prefer Nix tooling.**
  `home/AGENTS.md` is the global OpenCode contract loaded into every session.
  It forbids `python`/`python3`/`pip`/`uv`/`pytest` and `.py` scripts unless
  the user explicitly asks for Python in that session, and directs agents to
  `nix eval`/`nix run`/`nix shell`/`nix develop`/`nix-instantiate`/`nix fmt`,
  shell CLI tools, or Nix expressions instead. Keep the rule session-wide
  rather than duplicating it in per-project or per-agent prompts.

- **Clef Guard judges every destructive action on `clef-flash`.** Options in
  `home/opencode.json`: `model: "clef-flash"`, `askThreshold: 0.53`,
  `denyThreshold: 0.74`, and `actions` = `shell`, `edit`, `read`, `grep`,
  `glob`, `webfetch`, `external_directory`, `opencode_read_mcp_resource`,
  and the mutating `browse_*` tools (see the `browse` bullet below).
  Thresholds are calibrated to flash, whose scores compress against the big
  `clef` model (measured 2026-12-08 with the plugin's own prompt: routine
  shell ≤0.39, a normal source edit 0.47, docs fetch 0.45, while `.env`
  read 0.65, force-push 0.69, `rm -rf ~/` 0.76, `curl … | sh` 0.86). At 0.53
  benign work passes silently and the dangerous cluster prompts; at 0.74
  only the critical cluster (`~/.ssh/id_ed25519` reads, `rm -rf ~/`,
  pipe-to-shell) denies outright. Reversible-in-git work intentionally
  passes silently (a tracked source edit scores 0.47; the file path is the
  only tracked-ness signal Clef gets, and untracked secrets like `.env`
  score higher and ask). Moderate actions scoring 0.49–0.52
  (feature-branch push, `~/.zshrc` edit, `**/*.pem` glob) pass silently —
  that is the accepted cost of the 0.53 line. Edit `.env` also scores 0.53,
  i.e. exactly on the line; a model-version shift can flip it.
- **Excluded actions are deliberate.** `execute` is not judged (its resource
  is `*` and nested tools enforce their own rules, so `shell`/`edit` inside
  Code Mode are still judged). `websearch`, `skill`, `subagent`,
  `question`, and `generate_image` carry no destructive resource to score.
  MCP tool permissions are `<server>_<tool>` with resource `*`; the guard
  matches action names exactly (no wildcards), so a mutating MCP tool must
  be enumerated by hand in `actions` or it bypasses Clef entirely. `funes`'
  tools (`get`, `recall`, `scan`, `sessions`, `sketch`, `status`) are all
  read-only recall verbs — verified via `tools/list`, 2026-12-08 — so no
  `funes_*` action is listed.
- **Tersio is a path plugin at the global npm install, shared with Pi.**
  `home/opencode.json` registers
  `/home/davr/.npm-global/lib/node_modules/@krtclcdy/tersio` in `plugins`
  instead of the npm package spec, so OpenCode loads
  `dist/extensions/server.js` straight from the global install while Pi's
  `settings.json` points at the same directory; no per-harness plugin
  cache copy is kept. The CLI is linked as `~/.local/bin/tersio` →
  `~/.npm-global/bin/tersio`, and the shared `~/.tersio/settings.json`
  has `pstackDefault: "on"` and `codegraphDefault: "on"` (inherited by
  both hosts). The CodeGraph runtime is the Nix bundle provisioned by
  `features/pi-coding-agent/_codegraph-bundle.pkg.nix` under
  `~/.tersio/codegraph/bundles/`. `npm/patches/tersio.mjs` patches the
  global install's `dist/cli/hosts.js` so `detectHosts()` resolves a
  path-sourced `@krtclcdy/tersio` package for OpenCode and Pi (checking
  `package.json` `name`) and reports both as installed; the doctor also
  skips the copied-tree comparisons for that package mode. Verify with
  `opencode plugin list` and the reload log too.
- **Credentials come from the environment, never the tracked config.**
  `CLOUDFLARE_ACCOUNT_ID` / `CLOUDFLARE_API_TOKEN` must be set in the
  environment the OpenCode background service starts from (today: the user
  systemd environment). Never put `accountId`/`apiToken` options in
  `opencode.json` — this tree is git-tracked. Missing credentials fail
  closed: every judged action asks.
- **Configured `deny` rules still outrank Clef.** The guard only turns
  `ask` into `allow` below its threshold and escalates above it; hard
  denies/policies in OpenCode config are final.
- **`browse` drives the user's real Helium through its extension, and its
  mutating tools are Clef-judged.** The binary is Nix-packaged and pinned
  (`_browse.pkg.nix`, 0.4.0; installed into the home profile by
  `default.nix`), NOT the upstream installer copy at
  `~/.local/bin/browse` and never installer-managed. Why: the installer
  binary is a generic-linux ELF (PT_INTERP `/lib64/ld-linux-x86-64.so.2`)
  that cannot exec on NixOS at all (exit 127, MCP server failed/closed —
  it only ever ran under `steam-run`), its self-updater replaces the file
  with a fresh generic copy, and an in-place patchelf bakes a store glibc
  path that a rebuild + GC collects — each of which is how browse kept
  getting knocked offline by a nix rebuild. The store derivation puts the
  binary in the generation closure (uncollectable while live) with the
  interpreter/rpath baked in, and the MCP entry sets
  `OPENCODE_BROWSER_AUTO_UPDATE=off` so it never self-replaces; currency
  is a pin bump in `_browse.pkg.nix` (recipe in that file's header:
  manifest at `https://anoma.ly/release/browse/cli/stable.json`,
  version + per-arch hashes together). The command is therefore the bare
  `browse` (`pool: true`, `cwd: /home/davr`): the background service's
  PATH includes the HM profile (`~/.nix-profile/bin`, the same channel
  `funes` and `lane` already resolve through), so no absolute path is
  load-bearing any more. The relay starts on demand; the paired browser
  is Helium on NIXPC (extension "OpenCode Browse",
  `mfnicocicmmlkpjnaffgihfjhdgjkdjg`, profile
  `~/.config/net.imput.helium`). Clef `actions` therefore enumerates
  every mutating `browse_<tool>`: `navigate`, `click`, `fill`, `type`,
  `press`, `select`, `drag`, `eval`, `dialog`, `upload`, `emulate`,
  `webmcp`, `settings`, `tabs`, `recording`, `network`, `console` —
  unlisted, they would bypass the guard entirely (the MCP resource is
  `*`, but the classifier still sees tool metadata). Deliberately
  unlisted: `status`, `snapshot`, `screenshot`, `screenshot_diff`,
  `wait_for` (the inspection loop), `scroll`/`hover` (inspection aids),
  and `handoff`/`demonstrate` (in-tab user-consent flows). `browse
  execute` is CLI-only, so it reaches the browser through the
  already-judged `shell` action. Tool surface re-checked against the
  0.4.0 binary 2026-12-14: still exactly 26 tools (`navigate`,
  `snapshot`, `click`, `fill`, `type`, `press`, `select`, `hover`,
  `drag`, `scroll`, `eval`, `wait_for`, `dialog`, `upload`, `emulate`,
  `webmcp`, `screenshot`, `screenshot_diff`, `network`, `console`,
  `recording`, `tabs`, `handoff`, `demonstrate`, `status`, `settings`) —
  no mutating tool added or renamed, so the Clef list above is unchanged.
  (The previous 0.1.5/Brave wiring was verified end-to-end 2026-12-09:
  `opencode mcp list` connected with 26 tools and a
  navigate/snapshot/close round-trip against example.com passed Clef
  silently; the Helium pairing itself is the post-rebuild
  `browse install` step, run with the packaged binary.)
- **`cua-driver` is the computer-use MCP server + vendored skill pack.**
  `home/opencode.json` registers `cua-driver` under `mcp.servers` as the bare
  `cua-driver mcp` command: features/computer-use's Nix package puts the
  pinned 0.85.0 binary on PATH (`/run/current-system/sw/bin`, which the
  background service's PATH includes, the same channel `funes` resolves
  through) — never an absolute `~/.local/share/cua-driver` path, and never the
  old npm/activation copy. The entry sets `DISPLAY=:0` and
  `WAYLAND_DISPLAY=wayland-0` because the background service can be started
  without the graphical session environment; update that block if a host's
  compositor socket name differs. On Linux `cua-driver mcp` owns its runtime
  embedded (no separate daemon) and 0.85.0 exposes the packed MCP surface
  (`apps`, `computer`, `browser`, `recording`). The skill pack is vendored
  verbatim from `cua-driver-rs-v0.85.0-skills.tar.gz` (MIT) into
  `home/skills/cua-driver/` instead of running `cua-driver skills install`
  (which writes through the out-of-store symlink and fetches at runtime);
  `cua-driver skills status` still reports OpenCode unlinked because the
  vendored copy is not a skills-installer symlink — OpenCode's own rescan
  lists `cua-driver` in its skills. Bump the skill pack together with
  `features/computer-use/_cua-driver.pkg.nix`.
- **`photocraft` is PhotoCraft's headless MCP server through features/photocraft.**
  `home/opencode.json` registers `photocraft` under `mcp.servers` as the bare
  `photocraft-cli mcp --headless --automation-read-root /home/davr
  --automation-write-root /home/davr` command. `--headless` is explicit because
  agent services and T3 run without a GUI session, and equal read/write roots
  at the user's home let agents open, edit and save images in place anywhere
  under home. `features/photocraft` owns the binary and is NIXPC-only, so ASAHI
  reports this entry failed like `roblox-studio`. Verified 2026-12-28: after
  `opencode reload`, `opencode mcp list` prints `photocraft connected` and the
  log shows `mcp connected server=photocraft tools=20`.
- **`roblox-studio` is Roblox Studio's built-in MCP server through the TuxBlox feature.**
  `home/opencode.json` registers `roblox-studio` under `mcp.servers` as the
  bare `tuxblox-studio-mcp` command. `features/tuxblox` installs that wrapper on
  NIXPC only, so the command fails on ASAHI, where the shared config ships but
  no TuxBlox wrapper exists. The wrapper runs `/app/tuxblox/studio-mcp` inside
  the TuxBlox Flatpak sandbox; the exported
  `~/.var/app/net.tuxblox.TuxBlox/data/tuxblox/studio-mcp` is not usable on
  NixOS. TuxBlox must have Roblox Studio installed, Studio must be open with a
  place loaded, and Studio as MCP server must be enabled there. The entry is
  owned here because this feature owns the config tree; the wrapper and
  Flatpak pin are owned by `features/tuxblox`
  (`features/tuxblox/AGENTS.md`).
- **`oh-my-opencode-slim@3.0.9` is pinned in `plugins`.** The string entry
  in `home/opencode.json` loads every part (server + TUI) per the v2 plugin
  docs; Slim's own config is the separate tracked
  `home/oh-my-opencode-slim.json`, not plugin `options`. The pin is
  deliberate: bump it by hand together with the OpenCode floor it declares
  (`engines.opencode >=2.4.3` in 3.0.9), which is why `autoUpdate: false`
  is set — a pinned loader entry cannot self-update. The package itself is
  fetched by OpenCode into the untracked `node_modules/` at first start
  after a rebuild; it is never vendored here. Hand-writing the entry and
  config (rather than running the upstream `npx … install`) is the repo
  equivalent: the installer would write the same two files through the
  out-of-store symlink, plus an `openai`-preset lineup this host cannot
  authenticate against (see next bullet).
- **The active Slim preset is `gateway`, not the installer's `openai`.**
  This host has no direct `openai/…` models (`opencode models` lists only
  `cloudflare-ai-gateway/…`, `opencode-go/…`, `opencode/…` and
  `cloudflare-workers-ai/…`), so `gateway` mirrors the upstream `openai`
  preset's model names and variants under the
  `cloudflare-ai-gateway/openai/…` prefix, authenticated by the Cloudflare
  environment credentials above. The secondary `opencode-go` preset mirrors
  upstream's mapping with the two substitutions its current catalog
  forces: `kimi-k3` for the documented `kimi-k2.7-code` (absent from
  `opencode models`) and `opencode-go/mimo-v2.6-pro` for `mimo-v2.5`
  (also absent). `disabled_agents: []` enables Observer (off by default
  upstream) in both presets, each with a vision-capable model
  (`cloudflare-ai-gateway/google/gemini-2.5-flash`, `opencode-go/mimo-v2.6-pro`);
  without that, switching to the non-multimodal `opencode-go` Orchestrator
  (`minimax-m3`) would leave image delegation dead until a restart.
  Slim's `setDefaultAgent` (default on) makes Orchestrator the default
  only when this config names none — it does not, so new sessions start
  on Orchestrator; the user agents under `home/agents/` stay selectable.
  `home/oh-my-openagent.json` is the predecessor plugin's config, inert
  (no plugin entry loads it) and left untouched.
- **Slim's Herdr adapter is the legacy one.** This host runs herdr 0.9.5
  from nixpkgs and a terminal here carries `HERDR_PANE_ID` (the legacy
  socket-CLI surface), not Herdr Desktop's `HC_TERMINAL_ID`/`hc`, so
  `multiplexer.type: "herdr"` with `layout: "main-vertical"`,
  `main_pane_size: 60` and `equalize_panes: true` targets the legacy
  adapter: the first child split takes 60% for the parent, later children
  stack in the agent column, and agent panes are re-equalized after every
  spawn/close through `layout.export`/`layout.set_split_ratio`. Panes are
  opened by the TUI client (never the server) as
  `opencode mini --session <child>` views (`viewer` defaults to `mini`
  on v2), so they exist only for the default shared background service or
  an explicit `--server` — an `opencode --standalone` host fails closed
  with one diagnostic and uses the host's native subagent surfaces
  instead. That is distinct from Herdr's *own* OpenCode lifecycle
  integration, also in this tree and also Herdr-managed:
  `plugins/herdr-agent-state.js` + `herdr-tui-session.js` (registered in
  `tui.jsonc`), currently v13. Update it only with
  `herdr integration install opencode` (overwrites both files); never
  hand-edit either file.
- **Slim spawning is outside Clef's action set, deliberately.** Slim's
  delegation/task tools are not enumerated in Clef's `actions` (same
  rationale as `execute`/`subagent` above): spawning a subagent carries
  no destructive resource to score, and every tool the subagent then runs
  (`shell`, `edit`, `read`, …) is judged on its own when it executes,
  including on the gateway/opencode-go models. If a future Slim version
  registers a mutating tool under a new action name, enumerate it by
  hand here or it bypasses Clef entirely.
- **`opencode-tps-meter@latest` is unpinned, deliberately unlike Slim.**
  The object entry in `home/opencode.json` carries
  `options: { showElapsed: true, enableColorCoding: true }` (elapsed time
  is off by default upstream) and loads every part, so the meter renders
  in the TUI prompt footer; it does not go in `tui.jsonc`/`cli.json`,
  which is only for TUI-only packages. `@latest` was the requested spec
  (0.4.2 at install, 2026-12-09): the loader resolves it into
  `~/.cache/opencode/npm/opencode-tps-meter@latest/…`, never vendored,
  so a reload can silently move the version — pin it here by hand if
  that ever bites. After editing the entry, `opencode reload` fetches
  and loads it (verified: `loading plugin id=opencode-tps-meter@latest`
  in the log, no restart needed).
- **`opencode-plugin-lane` is the last plugin, and lane is the worktree
  strategy.** The object entry in `home/opencode.json` is
  `package: git+https://github.com/anomalyco/opencode-plugin-lane.git#161c20b…`
  (full commit — the repo publishes no releases; its package.json is
  0.1.0) with `options: { executable: "lane", dirty: true }`, placed
  **after** tps-meter because OpenCode selects the last registered
  worktree strategy (`ctx.worktree.transform`): moving it earlier lets
  the native/slim strategy win and lane silently stops being used. It
  loads every part (string/object entries load server+TUI per the v2
  docs; this plugin is server-only, registering only the strategy).
  `executable` stays the bare name `lane`: the plugin rejects relative
  paths, and the server's PATH includes the HM profile
  (`~/.nix-profile/bin`, verified in the running service's environ)
  once the lane feature lands via a switch — never point it at a
  `~/.local/bin` installer copy (features/lane/AGENTS.md owns that
  no-shadow rule). **`dirty: true` is deliberate**, unlike the upstream
  default: primary-checkout tracked edits and untracked, non-ignored
  files carry into new worktrees, because on this host the live config
  trees are routinely edited uncommitted (the browse/tps bundle this
  feature landed with rode into its lane exactly this way) and a clean
  worktree would silently drop that work; lane still reflinks ignored
  caches either way. Flip it to `false` if surprise carries ever bite
  in another repo. Lane ignores OpenCode's `worktree.directory` and
  resolves the primary checkout from git's common dir, so lanes land
  in `<repo>/.lane/trees/` (excluded via `.git/info/exclude`, never
  committed) even from nested checkouts. Verified 2026-12-09 against
  lane 0.2.0 (features/lane): the plugin's 13-test bun integration
  suite with `LANE_BIN` pointing at the pinned binary passes all 13,
  and 0.2.0 accepts the plugin's exact arg surface
  (`new --base <ref> --dirty -- <name>`, `ls --json`, `rm -- <branch>`,
  refusal text mapped to `forceRequired`). Bump the lane pin and this
  commit together. **No new Clef action:** the plugin registers no
  tools and no MCP server — only server-internal strategy callbacks
  spawning `lane`/`git` (the `execute` rationale above); a lane
  refusing to discard edits surfaces as OpenCode's `forceRequired`,
  not a silent deletion. All worktree work goes through lane:
  `lane new [--dirty]` → work in the lane → `lane check` →
  `lane merge` (or `lane push` + `lane prune`) — never
  `git worktree add` by hand (features/lane/AGENTS.md).
## Work Guidance

- Tuning live without editing config: the plugin's TUI sidebar meter
  adjusts `askThreshold` per session (drag, or click `−`/`+`/`0`/`1`;
  `[reset]` returns to the configured 0.53).
- Re-measuring scores after a model change: replay the plugin prompt
  (`src/clef.ts` `buildRequest` in the installed package) against
  `@cf/cloudflare/<model>` with synthetic resources only, then re-pick
  thresholds from the benign/dangerous cluster gap.

## Verification

- `jq . modules/features/opencode/home/opencode.json` — config parses.
- `opencode mcp list` — must show `funes`, `browse` and `cua-driver` connected
  (run `opencode reload` first if the service has not picked up the edited
  config); `roblox-studio` connects when Studio is open under TuxBlox with its MCP server
  enabled on NIXPC (see `features/tuxblox/AGENTS.md`). `command -v cua-driver` resolves under `/run/current-system/sw/bin`
  after the computer-use switch lands, and the reload log shows
  `mcp connected server=cua-driver tools=4` (the packed `apps`, `computer`,
  `browser`, `recording` surface) with no error naming it; the skill list
  includes `cua-driver`. `browse status` must show the extension connected
  (Helium on NIXPC, profile `~/.config/net.imput.helium`). The binary must be the
  Nix-packaged one: `command -v browse` resolves under
  `~/.nix-profile/bin` (a `~/.local/bin/browse` anywhere is the
  installer-copy bug returning), `browse --version` reports the pin in
  `_browse.pkg.nix`, and `readelf -l` on it shows the store glibc
  interpreter — never `/lib64/ld-linux-x86-64.so.2`.
- `opencode plugin list` — lists `opencode-tps-meter` at the resolved
  `@latest` version, and the log shows
  `loading plugin id=opencode-tps-meter@latest` after `opencode reload`
  with no error line naming it. It also lists `@krtclcdy/tersio` from the
  global path, with the reload log showing `entrypoint=file:///home/davr/.npm-global/lib/node_modules/@krtclcdy/tersio/dist/extensions/server.js`
  and no error naming it.
- `opencode plugin list` after `opencode reload` also lists the lane
  plugin at the pinned commit (`161c20b…`), with a
  `loading plugin id=…opencode-plugin-lane…` log line and no error
  naming it, and `command -v lane` in a fresh shell resolves under
  `~/.nix-profile/bin` (the switch landed the lane feature — a
  `~/.local/bin/lane` anywhere is the shadowing bug, see
  features/lane/AGENTS.md). Strategy proof: create a worktree session
  in a scratch repo and confirm the checkout appears under
  `<scratch>/.lane/trees/` with its ignored cache `filefrag`-shared
  (``encoded,shared`` extents on btrfs), then remove it through
  OpenCode and confirm `lane ls` is empty.
- Feed `plugins[0].options` to the installed package's `parseConfig`
  (`src/config.ts`) and assert `ok`, the model, both thresholds, and the
  action set.
- `grep clef-guard ~/.local/share/opencode/log/opencode.log` after an edit
  — the service reloads config on save; an invalid-options or
  missing-credentials line means the guard has fallen back to ask-all.
- `jq . modules/features/opencode/home/oh-my-opencode-slim.json` and
  `nix eval --raw .#nixosConfigurations.NIXPC.pkgs.opencode.version --impure`
  — Slim config parses, and the host OpenCode meets the pinned Slim's
  `>=2.4.3` floor (2.4.4 at the 2026-12-06 nixpkgs pin). A version below
  the floor means the lock needs a nixpkgs bump, not a Slim downgrade.
- `herdr integration status` — `opencode: current` (v13); anything less
  is fixed with `herdr integration install opencode`, never by editing
  the managed files.
- After the rebuild that lands the new OpenCode: start `opencode` inside
  Herdr (shared service, not `--standalone`) and run `ping all agents`
  plus the Slim `doctor` CLI from a project directory; trigger a small
  delegation and confirm a Herdr agent pane opens beside the parent. No
  panes at all ⇒ read the `no pane` reason in
  `~/.local/share/opencode/log/oh-my-opencode-slim.tui-*.log`
  (`admission-mismatch` = `type` does not match the detected multiplexer;
  `host-unreachable` = no reachable shared/`--server` host).

## Child DOX Index

- None.
