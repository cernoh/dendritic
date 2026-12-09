# opencode — OpenCode config tree

## Purpose

Owns the OpenCode CLI config tree (`home/`), exposed out-of-store at
`~/.config/opencode` so edits are live without a rebuild, plus the
`@mattietk/opencode-clef-guard` permission policy, the
`oh-my-opencode-slim` multi-agent plugin (with its Herdr multiplexer
adapter), the `opencode-tps-meter` throughput meter, and the `funes` and
`openwiki` MCP servers (OpenWiki also ships its skill at
`home/skills/openwiki/`) in `home/opencode.json` /
`home/oh-my-opencode-slim.json`.

## Ownership

- `default.nix` — `flake.homeManagerModules.opencode`: out-of-store symlink
  plus the `opencode` package from nixpkgs.
- `home/` — the live config tree (agents, commands, skills, plugins, MCP,
  `opencode.json`, `oh-my-opencode-slim.json`). Runtime state
  (`node_modules/`, caches) stays untracked.

## Local Contracts

- **Clef Guard judges every destructive action on `clef-flash`.** Options in
  `home/opencode.json`: `model: "clef-flash"`, `askThreshold: 0.53`,
  `denyThreshold: 0.74`, and `actions` = `shell`, `edit`, `read`, `grep`,
  `glob`, `webfetch`, `external_directory`, `opencode_read_mcp_resource`,
  and OpenWiki's five mutating lifecycle tools (`openwiki_openwiki_begin`,
  `openwiki_openwiki_submit_plan`, `openwiki_openwiki_next_page`,
  `openwiki_openwiki_submit_page`, `openwiki_openwiki_finish`).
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
  `funes_*` action is listed. `openwiki` likewise leaves its four retrieval
  tools (`openwiki_list_workspaces`, `openwiki_list_wikis`, `openwiki_search`,
  `openwiki_read`) and the inspect-only `openwiki_inspect_page_claims`
  unlisted, while its five mutating lifecycle tools ARE enumerated in
  `actions` — under the double prefix `openwiki_openwiki_*`, because OpenCode
  names MCP tools `<server>_<tool>` and the upstream tool names already carry
  `openwiki_`.
- **Credentials come from the environment, never the tracked config.**
  `CLOUDFLARE_ACCOUNT_ID` / `CLOUDFLARE_API_TOKEN` must be set in the
  environment the OpenCode background service starts from (today: the user
  systemd environment). Never put `accountId`/`apiToken` options in
  `opencode.json` — this tree is git-tracked. Missing credentials fail
  closed: every judged action asks.
- **Configured `deny` rules still outrank Clef.** The guard only turns
  `ask` into `allow` below its threshold and escalates above it; hard
  denies/policies in OpenCode config are final.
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
- **OpenWiki is hand-written here, not installer-run.** Upstream's
  `openwiki integrations install opencode` was verified broken under a clean
  `HOME` on 2026-12-09 (EACCES writing its install receipt into its read-only
  0555 staging dir) and writes the V1 `opencode.jsonc` shape
  (`mcp.openwiki` + `"enabled": true`) anyway, so this tree hand-writes the
  equivalent in the V2 `mcp.servers` shape, `funes`-style:
  `command: ["openwiki", "mcp", "--host", "opencode"]`, no `environment` and
  no `codemode` field. `home/skills/openwiki/SKILL.md` is a verbatim copy of
  the pinned 0.9.0 bundle's skill (its `agents/bob.yaml`/`agents/openai.yaml`
  are non-OpenCode host UI metadata and are omitted); bump this copy together
  with `features/openwiki`'s `pinnedVersion` and the pi npm range (`^0.9.0`).
  The command resolves `openwiki` by name from `features/openwiki`'s system
  PATH, never a store path — this tree is the live out-of-store symlink. That
  binary is NIXPC-only while this feature's HM module is imported on both
  hosts, so on ASAHI the MCP spawn fails in isolation and the skill's
  built-in fallback (search Markdown under `openwiki/` directly) is the path
  there.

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
- `opencode mcp list` — must show `openwiki` connected (run
  `opencode reload` first if the service has not picked up the edited
  config).
- `opencode plugin list` — lists `opencode-tps-meter` at the resolved
  `@latest` version, and the log shows
  `loading plugin id=opencode-tps-meter@latest` after `opencode reload`
  with no error line naming it.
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
