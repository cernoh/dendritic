# Global instructions

## Readable output is HTML, not Markdown

Anything I have to **read and compare** ships as one self-contained HTML file in
`<repo>/artifacts/`, styled with the Marathon industrial-acid theme: specs,
plans, design explorations (N options side by side), code-review writeups,
explainers, status reports, throwaway config editors.

Load the `html-artifacts` skill before writing one. It carries the build
procedure, the exploration-card contract (A/B/C key, tradeoff line, real code,
pros/cons, metrics, picked card), the style contract (no hex outside `:root`),
and the pre-done checks (render it, look at it).

Markdown stays for what an agent reads back: code, task lists, agent briefs,
commit messages, DOX/AGENTS.md files.

**Tracker skills own their own canonical record.** When a skill like `wayfinder`
keeps state on an issue tracker, that state stays Markdown _in the tracker_ —
map body, ticket bodies, the Decisions-so-far index. HTML is for the assets
those tickets link out to (prototype pages, research reports, option
comparisons), never a replacement for the record the next session queries. Add
`html-artifacts` to a map's `## Notes` block so every session working that map
gets the theme.

**The channel itself is an extension.** `extensions/html-artifacts-channel.ts`
injects the `artifact_channel` system-prompt section (HTML-first rule,
`frontier.html` for every grilling round, `theme.css` path, `xdg-open` on
handover). It is the only thing that makes HTML the _default_ rather than a
strong preference; deleting that one file reverts to Markdown, and the skill
stays usable by hand. Self-check:
`node ~/.pi/agent/extensions/html-artifacts-channel.check.mjs`.

## Session titles in herdr

`extensions/herdr-title-sync.ts` forwards the pi session name to the herdr pane
(`pane.report_metadata`), so tabs show a real title.

- Default: `pi-sessions` `autoTitle` generates the title; this extension only
  forwards it.
- Opt in to a custom title agent with `~/.pi/agent/settings.json`:

  ```json
  { "herdrTitleSync": { "agent": "title-generator" } }
  ```

  The agent is a pi agent definition at `~/.pi/agent/agents/<name>.md`; its body
  is the system prompt, and its `model` / `thinking` frontmatter override the
  defaults. `agents/title-generator.md` ships as the ready-to-use one.

- The two modes are **exclusive**. With `herdrTitleSync.agent` set, also set
  `sessions.autoTitle.enable` to `false` in the same settings file, otherwise
  `pi-sessions` keeps writing titles and the two race. With autoTitle off,
  `/title` becomes this extension's regenerate-this-session command.
- Scope: pane title only. The extension's single herdr call is
  `pane.report_metadata`; it never renames a tab or a space/workspace.
- Cadence, timeout, token budget, and prompt all come from
  `sessions.autoTitle.*` (`refreshTurns`, `timeoutSecs`, `tokenBudget`,
  `prompt`). `tokenBudget` must cover a verbose model: 64 tokens returns an
  empty title (current setting: 512).
- `/name` pauses automatic retitling, same as `pi-sessions`; `/title` resumes
  it.
- **Titles come from the session's own model.** `agents/title-generator.md`
  carries no `model:` frontmatter, so `resolveModel` in
  `extensions/herdr-title-sync.ts` returns the current session model (`ctx.model`)
  and titles are paid for on that provider like any other turn. There is no local
  title model and no `pi-titler` provider in `models.json` — the local llama.cpp
  feature was removed rather than kept resident for titles alone. `thinking:
  off` in the agent still holds, so a reasoning session model does not spend the
  512-token budget deliberating before answering.
- Self-check: `node ~/.pi/agent/extensions/herdr-title-sync.check.mjs`

## Herdr agent state under Pi-Bolt

Herdr only lets an agent own its pane when it reports under a source/agent pair
that is **hard-coded in the herdr binary** (`full_lifecycle_hook_authority` in
`src/detect/mod.rs`): `("herdr:pi","pi")`, `("herdr:omp","omp")`,
`("herdr:mastracode","mastracode")`, `("herdr:opencode","opencode")`,
`("herdr:kilo","kilo")`, `("herdr:kimi","kimi")`. There is no config key or
plugin hook that adds a pair.

Pi-Bolt's compiled-in reporter identifies as `("pi-bolt","pi-bolt")`, so herdr
keeps screen-scraping the pane with Pi's detection manifest and misreads a
running Pi-Bolt as `blocked` (the `x` in the sidebar), while its session
reference and resume command are ignored.

- `extensions/herdr-pi-bolt-state.ts` reports **the `("herdr:pi","pi")` pair** —
  herdr's own Pi identity — so Pi-Bolt gets the same lifecycle authority `pi`
  gets: reported state wins, screen detection is skipped, and the session is
  recorded with `resume_argv = ["pi-bolt","--session",…]`.
- The file is deliberately **not** named `herdr-agent-state.ts`: Pi-Bolt skips a
  file with that name as "Herdr's Pi integration" and defers to its built-in.
  Its own filename loads everywhere and no-ops unless it detects the Pi-Bolt
  runtime (`process.execPath` matching `pi-bolt`, or `PI_HERDR_NO_SELF_REPORT`),
  so plain `pi` keeps using herdr's integration untouched.
- `settings.json` carries `"extensions": ["-builtin:herdr"]`. That entry turns
  Pi-Bolt's built-in reporter off and is ignored by plain `pi` (no builtin of
  that name). The two cannot coexist: herdr keeps **one** hook authority per
  pane and the last report wins, so a second reporter that is wrong about
  `blocked` would flap both the state and the label.
- Consequence to expect: a Pi-Bolt pane shows agent `pi` in `herdr agent list`
  and the sidebar. The pane title still says `Pi-Bolt - …` (`herdr-title-sync`),
  and `pi-bolt doctor` reports the builtin as `turned off` plus the stale skip
  reason for `herdr-agent-state.ts` — both are correct.
- Takes effect on **new Pi-Bolt processes**. An already-running session keeps
  its loaded built-in reporter until it is restarted.
- Self-check: `node ~/.pi/agent/extensions/herdr-pi-bolt-state.check.mjs`
  (drives the extension against a fake herdr socket: identity, session, resume
  command, state machine, seq ordering, release on quit).

## Herdr-spawned agent children run Pi-Bolt

`herdr_spawn_agent` (pi-herdr) launches a child with
`herdr agent start <name> --kind pi --pane <id> -- <argv>`. Herdr resolves a
kind to ONE **hard-coded canonical executable** and types that literal word into
the pane's shell — `pi` for `--kind pi`. There is no knob:
`herdr agent start
--help` prints "Supported agent kind and canonical
executable", the 0.9.5 config reference has no `[agents.*]` section, and the
kind→`(source, agent)` allowlist in AGENTS.md above is likewise compiled in. So
a fleet child used to run plain `pi` and silently lack `builtin:codemode`,
`builtin:tool-search`, `builtin:mcp`, `builtin:usage` and `builtin:llama.cpp` —
and read `herdr-agent-state.ts` instead of nothing-skipped +
`herdr-pi-bolt-state.ts`.

The only interception point is PATH resolution inside that pane, so:

- **`bin/pi` is a shim** with one gate and two markers:
  - `PI_HERDR_SESSION` — the variable pi-herdr stamps into every pi child pane's
    environment via `pane split --env`, and which nothing else sets. That is the
    `herdr_spawn_agent` path.
  - `PI_HERDR_PI_BOLT=1` — explicit opt-in for a hand-driven agent pane (the
    per-tab background-agent recipe below).

  Either one → `exec pi-bolt`. Neither → `exec` the real
  `/run/current-system/sw/bin/pi` with the same argv, byte for byte: the user's
  shell, scripts, `pi update` and every other pane are untouched, and `exec`
  keeps `process.execPath` real for pi's self-locating code.
- **`~/.local/bin/pi` is a symlink to it**, because that directory is the FIRST
  entry of the session PATH that herdr panes inherit. `~/.pi/agent/bin` is only
  on PATH inside a pi process (pi prepends it), which is too late — the lookup
  happens in the pane's shell, before pi starts. Panes pick the shim up
  immediately; no herdr restart needed.
- That link is declared in `modules/features/pi-coding-agent/default.nix`
  (`home.file.".local/bin/pi".source = ./home/agent/bin/pi`) as a **store
  copy**, so a fresh checkout reproduces it. Two consequences: `git add` the
  shim before the next switch (a flake source copy only carries tracked files,
  so the build fails loudly if you forget), and changing the shim itself needs a
  rebuild. The first switch after the manual `ln -s` leaves a `pi.backup` beside
  it.
- Opt out with `PI_HERDR_PLAIN_PI=1` (force real pi even where the gate would
  fire), or `pi-bolt` / `/run/current-system/sw/bin/pi` by name.
- Failure mode to recognize: if `~/.local/bin/pi` ever goes missing, children
  revert to plain `pi` **silently** — they still work, they just lose the
  compiled-in tooling. That is what `bin/pi --self-check` is for.
- Verified end to end on herdr 0.9.5: a child answering
  `readlink -f
  /proc/$PPID/exe` returns `.../pi-bolt-1.0.3/lib/pi-bolt/pi`,
  and the pane registers as agent `pi` under its spawn name with working→done
  states, a listed pane, and close-on-settle — byte-identical herdr behaviour to
  a plain-`pi` child (A/B tested by disabling the shim), so the shim changes the
  executable and nothing else.

## Extension version pins

`pkgs.pi-coding-agent` is the runtime (`pi` 1.6.1) and `pi-bolt` 1.4.0 embeds
its own `pi` 1.7.0 over the same config tree, so **1.6.1 is the floor** for
anything that must work in both. Extensions may only use pi APIs that exist in
it, so `npm/package.json` holds the install set and its ranges:

- `pi-slate` — the terminal UI: composer, session sidebar, and
  syntax-highlighted `edit`/`write` cards. It replaced `@bismawy/pi-arnative` on
  2026-11-29, together with that extension's `arnative/` state directory and the
  `models.json.bak-model-heal` its model-heal left behind. Slate owns surfaces
  independently and the live set is `pi-slate.json` (tracked): `editor`,
  `sidebar`, `tool-cards` — its fresh-install default, so the file records which
  surfaces are reclaimed rather than duplicating pi. `header`, `footer` and
  `transcript` are deliberately left out: pi's own header/footer keep working
  and the full transcript stays visible. It adds no model-facing tools and
  carries no palette of its own, so it renders whatever pi's theme says —
  `"theme": "system"` themes Slate and pi identically. `/slate diagnostics`
  names a surface it could not take, and `/slate surfaces` changes the set
  (needs `/reload`).
- `@bismawy/pi-decision-eye` — the maintained successor of
  `@bismawy/pi-jev-eye`, which was **unpublished from npm** (the registry answers
  404, so nothing can resolve the old `^0.5.1`; only the surviving
  `github.com/bismawy/pi-jev-eye#v0.5.1` tag would). Same three layers — offline
  destructive-command and secret blocking, test verification on `tool_result`, a
  semantic write/diff gate through the decision provider — plus presets, folder
  scope and an active-only spend ledger. What changes for the user: the command
  is `/decision` (not `/jev-eye`), the inline trigger is `/eye`, and the package
  ships **no skills bundle**, so the old `eye-judgment` skill is gone. State is
  `agent/pi-decision-eye/`: `auth.json` (secret), `config.json` (presets,
  backends, scope) and `usage.json` (per-day ledger) — the Jev/Clef credential
  was copied over from `pi-jev-eye/auth.json`, whose old directory is left on
  disk unread as the pre-migration copy. jev-eye's `routing.json` (light/heavy
  model split) has no counterpart and was retired with the package.
- `cc-my-pi` — Claude-Code-style rendering bundle, replacing `pi-open-tui`. It
  declares its own `pi` manifest (two extension entries plus
  `cc-my-pi-dark.json`), bundles `pi-tasks` and `pi-paster` (so a standalone
  `npm:@tintinweb/pi-tasks` must never be added), and its first load auto-runs a
  setup wizard that writes `settings.json`. 1.4.3 verified loading on pi 1.4.0.
  It is **not in the install set today** (`npm/package.json` and
  `settings.json` packages do not list it), so `home/settings.json` is a
  leftover from that install, not live state.
- `pi-agent-browser-native` — unpin OK since 0.87.0 provides
  `ctx.sessionManager.buildSessionProjection()`; currently resolves to 0.9.60.
- `pi-sessions` stays at 0.24.x. 0.25.0 declares **Pi 1.8.0 or later** and its
  changelog says "Update Pi before updating pi-sessions"; the runtime above is
  pi 1.6.1 / pi-bolt's embedded 1.7.0, so the range is `^0.24.0` until
  `pkgs.pi-coding-agent` (or the pi-bolt pin) reaches 1.8. Do not read
  `npm outdated` as a task list: this one row is expected to stay red.
- **The unlock path is the Pi-Bolt release, not a bare `pkgs.pi-coding-agent`
  bump** (operator decision, 2026-12-03). When a Pi-Bolt pin arrives that
  embeds pi 1.8+, move `pi-sessions` to `^0.25.0` in the same commit as that
  pin. Do not raise `pkgs.pi-coding-agent` alone to reach 1.8.0 first: that
  widens the skew against pi-bolt's embedded build, which is the version the
  fleet children actually run.
- `pi-cowboy` may cross minors (0.43 → 0.49 verified 2026-12-03): no pi-version
  gate, its requirements are herdr 0.8+, and its `worktree` field became
  available outside dev mode rather than changing shape.
- `@krtclcdy/tersio` — the package ships its OpenCode plugin entry at
  `extensions/server.ts` (default export is a Plugin object, not a pi factory),
  and pi's conventional discovery loads every top-level `extensions/*.ts`, so
  startup aborts with "Extension does not export a valid factory function". The
  package declares no `pi` manifest, so `settings.json` uses the object form
  with `extensions: ["!extensions/server.ts"]` to load the real extension set
  (caveman, pstack, rtk, combo, commands, timing, updater) and skip the plugin
  entry. Drop the filter only when upstream adds a `pi` manifest.
  **This is package mode, and it is the whole install.** Upstream has a second,
  mutually exclusive shape: `tersio install --host pi` copies 150 files into
  `~/.pi/agent/extensions` (tree mode) and warns "pi also has a tersio package
  … or both copies load". Never run it here — that directory is this checkout
  (out-of-store symlink), so the copy would land in git and double-load against
  the package. It would also register an MCP server in `settings.json`.
  `npm/patches/tersio.mjs` keeps the diagnosis honest about the shape in use:
  `doctor.js` and `host-tree.js` compare every installed host against a copied
  tree, so package mode reported a phantom "Add-on tree content: 150 declared
  files not written" — an **issue** whose printed remedy (`tersio doctor --fix
  extensions`) cannot clear it, because that repair skips a tree with zero files
  present. The patch skips the comparison only when the host reads `via:
  package` **and** no declared file exists on disk, so a half-written tree is
  still caught; omp keeps its check (its plugin dir *is* the package), dsh is
  exempt (`via: package` by design). Re-check with `npm run patch:check` after any
  install; verified on 2.25.23, where the pi host reports 0 missing and the only
  remaining `❌` is omp/codegraph — omp's own add-on tree, which is
  `tersio install --host omp`'s job, not a pi-side fault.
- **CodeGraph's runtime is Nix's, not Tersio's download.** Tersio installs its
  CodeGraph add-on at runtime (`~/.tersio/codegraph/bundles/<target>-<version>`,
  npm download plus an SDK smoke check) and that install cannot succeed on
  NixOS: the package ships its own `node`, a generic-glibc ELF whose interpreter
  `/lib64/ld-linux-x86-64.so.2` is `stub-ld` here and whose `libstdc++` is
  missing, so the smoke check execs nothing, the stage is deleted, and every
  session prints `Warning: CodeGraph installation failed: Command failed: …node
  --liftoff-only -e …`. `_codegraph-bundle.pkg.nix` provisions the same bundle
  instead — pinned npm tarball, `patchelf` on `node` and
  `lib/kernel/codegraph-kernel.node`, Tersio's own SDK smoke as `installCheck` —
  and `default.nix` links it to the directory name Tersio's
  `newestBundledLibrary` scan reads, so its download never runs. Bump = a pin
  edit there, for both systems at once. The per-project index is
  `<repo>/.codegraph/codegraph.db`, gitignored at the repo root.
- **The CodeGraph worker has to be the compiled build, because `bun` is not
  installed.** Tersio forks `extensions/codegraph/worker.ts` and, since a
  package install puts it under `node_modules` where Node refuses to strip
  types, expects `bun` on PATH (`resolveHostBinary('bun')`); without it *every*
  CodeGraph call was `CodeGraph worker exited (1)` with no message, because the
  fork's stdio is `ignore`. `npm/patches/tersio.mjs` prefers the compiled
  `worker.js` the same package ships (`dist/extensions/codegraph/`), in both
  copies of `client`: `extensions/codegraph/client.ts` (pi's manifest names the
  .ts) and `dist/extensions/codegraph/client.js` (the other hosts). Do not
  "fix" this by installing bun.
- **RTK is tersio's add-on, not a nix package.** `rtk` (rtk-ai/rtk, the token
  filter behind tersio's `rtk=on` combo) comes from upstream's installer into
  `~/.local/bin` (musl static, so it runs on NixOS):
  `curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/master/install.sh |
  sh`. nixpkgs carries `rtk` 1.0.1, deliberately unused — the add-on is
  tersio-managed like Caveman, pstack, Ponytail and Headroom, and a nix copy at
  an older version would be shadowed by `~/.local/bin` (first in PATH) while
  doctor still reported the version gap. `tersio doctor` proves it with `RTK
  binary: ok rtk <version>`; without the binary the filter is inert, not broken.
- **Tersio's MCP server is wired by hand into `agent/mcp.json`.** Upstream would
  do it through `tersio install --host pi`, which is the tree-mode command above
  — so the entry was written with pi's own writer instead:

  ```sh
  pi mcp add tersio --description "Tersio agent usage: stats, sessions, …" -- \
    node '~/.pi/agent/npm/node_modules/@krtclcdy/tersio/dist/tersio.js' mcp
  ```

  `agent/mcp.json` is tracked, so a fresh checkout carries it; `pi mcp list`
  must print `tersio: connected, 7 tools` (`tersio_stats`, `_sessions`,
  `_activity`, `_hosts`, `_modes`, `_headroom`, `_codegraph` — the last one
  arrived with 2.25.23). Three details are load-bearing:
  the command is `node` plus a `~/`-rooted script path because `tersio` itself is
  not on PATH (only `~/.pi/agent/npm/node_modules/.bin/tersio`, which npm
  recreates on every install) and a bare `tersio` in the entry would fail to
  spawn; the `~/` form is what pi's `mcp.json` resolves at spawn; and the file
  is edited only through `pi mcp add`/`remove`, never by hand, so pi keeps the
  schema it validates. A running session needs `/reload` (or a restart) to pick
  it up. This is also what clears doctor's `Pi MCP` warning — `tersio doctor`
  reads the same `mcpServers` map.

- **REA is registered by its own `setup`, which is the one exception to the
  `pi mcp add` rule above.** `npx rea-agents@latest setup --client pi --yes`
  writes the `rea` entry into `agent/mcp.json` (leaving
  `mcp.json.rea.backup` beside it) and copies its skill to the **shared**
  `~/.agents/skills/reverse-engineer-anything`, because pi is the one client
  with no `skillPath` of its own. The writer is purpose-built for pi
  (`format: "pi"`, upstream ships a `verify:pi-client` test), and after it runs
  `pi mcp list` must still show the other servers and
  `rea: connected, 274 tools`. `--dry-run` prints the resolved plan and applies
  nothing; `--client <name>` scopes it; `--yes` is the only approval it needs.
  Four consequences worth keeping straight: the registration pins an npx cache
  path (`~/.npm/_npx/<hash>/node_modules/.bin/rea`), so pruning that cache breaks
  the server and the fix is re-running `setup` — a stable `npm i -g rea-agents`
  would need `~/.npm-global/bin` on PATH, which it is not; that cache key is
  shared across `@latest` calls, so an `npx` run **rewrites the registered
  launcher in place** on a release bump and leaves the installed skill one
  version behind (`doctor --skill` reports `state: stale`, `installed_tool_count`
  short of the server's), repaired with
  `rea setup --skill-client shared --skill --yes` and nothing else touched;
  `agent/mcp.json` is tracked, so the registration arrives as a reviewable diff,
  and since the pre-REA content is committed, `mcp.json.rea.backup` is redundant
  once verified; and `rea doctor` still ends `healthy: false` for reasons that do not
  stop Ghidra — the host is classified `unsupported_host` (nixos) and
  Hopper/IDA/Kuna are absent by design — so a red doctor is not a broken
  install. Read the individual checks instead: `ghidra` and `ghidra-java` are
  what gate native work, and the `ghidra` bullet in `modules/features/AGENTS.md`
  owns what they need; a scoped `rea doctor --client pi --skill` is the green
  check (`healthy: true`, with `registration_environment:pi` left `unknown` while
  `GHIDRA_INSTALL_DIR`/`JAVA_HOME` are unrecorded in the entry). Narrow the
  catalog with
  `--tool-families` or `--tool-catalog-profile hot-cold` only if 274 tools ever
  cost too much; pi already lists them as `codemode, global` (through tool
  search), not eagerly in the prompt.

`settings.json` lists packages unversioned, so a bare `pi install npm:<pkg>`
silently un-pins. Update from the repo path instead: bump the range in
`npm/package.json` (or `npm update <pkg>`) and run
`npm install --omit=dev --legacy-peer-deps` in
`modules/features/pi-coding-agent/home/agent/npm`. Do not run
`pi update --extensions`: it calls npm with `--prefix ~/.pi/agent/npm`, and npm
resolves that symlinked path one level deeper every run, appending duplicate
`../../../.config/dendritic/...` package-lock keys (329 were committed before
the 2026-10-15 cleanup, and one `pi update` grew them to 1613). A corrupted lock
also makes `npm audit` report a phantom extraneous `pi-mcp-client`; regen with
`rm package-lock.json node_modules && npm install --omit=dev
--legacy-peer-deps`
from the repo path. Peer ranges name pi 0.99 stubs; the real runtime comes from
nix.

## Runtime state in this git-tracked directory

`~/.pi/agent` is an out-of-store symlink into this repo, so anything an
extension writes at runtime lands inside a git-owned directory. Most of it is
listed in `.gitignore`; two entries are credentials and must stay listed.

- `extensions/auto-router.routes.json` is durable routing configuration. The
  router's decisions, events, budget stats, latency, and ratings files are
  runtime state and are ignored individually; do not ignore the routes file.
- **`pi-freeflow-relay-state.json` carries a LIVE secret.** `relays[].auth` is a
  256-bit token the `pi-freeflow` provider presents to the deployed Cloudflare
  worker (`relay-*.zoiny.workers.dev`). It is written the moment a relay is
  added and rotates only when the relay is re-added, so a commit leaks a working
  credential for the life of the relay. Same hazard as `auth.json`, and it is
  ignored for the same reason. Found untracked and unignored on 2026-10-08
  during the funes push; the token had never been committed, so nothing needed
  rotating — check `git log --all -S<token>` before assuming that again.
- **`auth.json` holds pi provider credentials.** Never read it into a prompt, a
  commit, or an artifact.
- **`pi-sessions/messaging/` is ephemeral IPC, and a live `broker.sock` breaks
  the flake.** Nix's git tree copy cannot hash a unix socket, so while the
  messaging broker is running every `nix eval .#…`, `nix flake check`, and
  `nixos-rebuild` on this checkout fails with
  `file '…broker.sock' has an unsupported type`. The directory is ignored for
  that reason, not for secrecy: `broker.sock`, `broker.pid`, and `broker.log`
  are all recreated by the running session.
- A credential written here is **not** evidence it was ever exposed. Before
  rotating, prove reachability: `git log --all -S<token> --oneline` and
  `git grep <token>`. An untracked file that was never staged needs a gitignore
  rule, not a rotation.

### Resolving merges in this runtime state

Pi rewrites these files on nearly every session, so a pull conflicts on them
constantly. Resolve by content, never by "ours" or "theirs" as a side:

- `agent/commandcode-models.json`, `agent/pi-freeflow-opencode-version.json`,
  `agent/pi-freeflow-update.json`, `home/cc-my-pi-update-check.json` are
  generated caches — a `checkedAt` stamp plus a provider catalog. The newer
  `checkedAt` wins (usually ours, but read the stamp, not the branch label),
  and a catalog is **never hand-merged**: a union resurrects models the
  provider has dropped, which fails at call time rather than at eval time.
  Re-check the resolved file is valid JSON; a broken cache silently hides
  models instead of breaking a build.
- `home/settings.json` is cc-my-pi's preferences file, and cc-my-pi's first
  load on a config directory without one copies its defaults back as exactly
  `{"ccMyPiSetupDone": true}`. A merge that takes that stub (a branch that
  never had the file) silently drops every rendering setting the live TUI
  reads through `~/.pi`; it is a strict subset of a real file, so keep the
  superset.
- `home/tasks/**` is background-task scratch — the job json and its captured
  output, rewritten by the running session. `home/.gitignore` ignores it, so a
  task pair appearing in a merge diff is upstream noise rather than repo
  content, and it never gets committed back.

## Headroom on Pi — port 8788

Wayfinder Relay owns loopback 8787 (`modules/features/wayfinder-dashboard`), so Tersio's default Headroom port points at the dashboard, not a proxy. Pi's Headroom proxy lives on 8788; OMP is deliberately left unrouted.

- `extensions/headroom-proxy-port.ts` (listed in `settings.json`) sets `TERSIO_HEADROOM_PROXY_URL=http://127.0.0.1:8788/` and `HEADROOM_PORT=8788` inside Pi, so Pi subagents and herdr children inherit it. Do not put it in fish config — that would also route OMP.
- `~/.headroom/deploy/pi-8788/manifest.json` records the OpenAI upstream `https://opencode.ai/inference/go/openai/v1`. The `headroom-proxy` user unit (`../_headroom-proxy.nix`) starts the proxy from that manifest and Pi's `opencode-go` provider points at `http://127.0.0.1:8788/v1`; Tersio's `ensureHeadroomRuntime` finds the live port and reuses it, so its on-demand start is only the fallback. Tersio's `ensureAgentProviderRoute` treats a provider block with only `modelOverrides` as configured, so `models.json` carries the full block (`api`, `baseUrl`, catalog models, and the existing `modelOverrides`); rerun `routeHostOn('pi')` with the env above if a Pi update flattens it.
- Never follow the warning's `tersio install --host pi --headroom-default on` hint: in this package-mode install it copies 150 files into this checkout and double-loads Tersio. Use `tersio modes --host pi headroom on` and the routing call above instead.
- Headroom is an uv tool, not a nix package. Its venv's `bin/python{,3,3.13}` are symlinks into `/nix/store`, so a GC used to kill `headroom` with `bad interpreter`; `../_headroom-proxy.nix` relinks them to the flake's `python313` (and refreshes `pyvenv.cfg` / `uv-receipt.toml`) on every activation and again in the unit's `ExecStartPre`. Only a host without that module needs the manual fix: relink to `$(nix build nixpkgs#python313 --print-out-paths)/bin/python3.13`. Resolve the interpreter by name, never bake a store path into a tracked config.
- **A dead proxy looks like a dead agent.** `models.json` still routes `opencode-go` at 8788, so when nothing listens there every `pi` and `pi-bolt` request fails with `Connection error.` / "connection refused" — not with a Headroom error. Check `/readyz` (then `systemctl --user status headroom-proxy`) before touching the provider config; the unit should already be repairing and restarting it. Start it by hand only where the unit is absent, from the manifest and with no `HEADROOM_BACKEND` in the environment (`openai` there selects Headroom's LiteLLM path and the upstream leaves for `api.openai.com`, surfacing as a bogus `Incorrect API key`): `env HEADROOM_PORT=8788 headroom proxy --disable-kompress --openai-api-url https://opencode.ai/inference/go/openai/v1`. The gateway also needs `x-opencode-session` on every request; Headroom forwards it from the client, so a `400 MissingSessionID` is the client dropping it, not the proxy.
- Verify: `curl -fsS http://127.0.0.1:8788/readyz`; `curl -fsS http://127.0.0.1:8788/stats` must show `api_requests` climbing; a fresh `pi-bolt -p …` transcript must contain `HEADROOM MODE ACTIVE` and no `does not route through it` warning.
- **Refreshing the `opencode-go` model catalog is a manual reconciliation, not `pi-bolt update --models`.** That command prints `Model catalogs refreshed` and leaves `models-store.json` untouched (`models-store.json` is `{models,lastModified,etag,checkedAt}` for `opencode-go` only; after the 2026-12-03 run its `checkedAt` was still 8 days old and the file's md5 did not change). Read the live catalog through the proxy instead — `curl -fsS -H "x-opencode-session: catalog-refresh" http://127.0.0.1:8788/v1/models` — then reconcile `providers["opencode-go"]` in `models.json`: keep existing entries verbatim (they carry hand-tuned `thinkingLevelMap`/`compat`/`inputLimits`), build new ones from the payload (`limit.context` → `contextWindow`, `limit.output` → `maxTokens`, `cost.text.*.price` → `cost`, `modalities.input` → `input`, `capabilities.reasoning.effort` → `thinkingLevelMap`, `api: "openai-completions"`), and add the standard `modelOverrides` entry (`compat.supportsLongCacheRetention:false`, `sendSessionAffinityHeaders:true`). Skip `recommended_api` `embeddings` and `systemone` models: pi's registry is for chat completions. 2026-12-03: 37 models, `+longcat-2.5 step-5 hy4-flash beam-contributor glm-5.4 minimax-m4`, `−hy4-flash-free kimi-k2.7-code`. 2026-12-16: 32 models, `+deepseek-v4.1-flash-fast subq-savant-1.4-free muse-ember-1.1`, `−beam-free hy3 hy4-preview longcat-2.0 longcat-2.5-free mimo-v2.5 mimo-v2.5-pro step-5-preview`; `deepseek-v4.1-flash` renamed `DeepSeek V4.1 Flash 1214` (and new fast variant added).

## pi-lazy-loader and pi-lazy-skill-tool

`@valdo766hi/pi-lazy-skill-tool` (skills lazy-loading) declares a peer range of
pi `>=0.85.1 <0.86.0 || >=1.0.0 <1.1.0`, which excludes the live runtime (1.4.0
on 2026-10-30, both `/run/current-system/sw/bin/pi` and the build embedded in
`pi-bolt` 1.0.3) — installed anyway via `--legacy-peer-deps` and verified
working on 0.87.1 (2026-10-06: `skill` + `skill_search` tools register,
exact-name load returns the real skill body, `typebox` resolves from pi's own
node_modules). It must stay eager: it hooks
`session_start`/`context`/`before_provider_request`. Default adaptive routing,
no `lazy-skill.json` — defaults are the config.

**Local patch, pi 1.4.0 skew.** Two 1.4 divergences broke `/skill:<name>` (and
`/lazy-skill`, which forwards to it): pi wraps its skill catalog in
`<skills>…</skills>` joined by a single newline, so the extension's exact-anchor
`formatSkillsForPrompt()` rewrite always misses (`failure: "missing"`) and the
compact catalog never applies; and `command.sourceInfo.baseDir` is now the
resource root (`~/.pi/agent`) rather than the skill directory. Because
`handlePromptResult` skipped `publishSnapshot` on that failure, the only
published snapshot stayed the command-registry one from `session_start`, whose
wrong `baseDir` made `guardSkillContext` reject every `/skill:` block by
swapping the whole message for
`[SKILL_UNREADABLE] Skill instructions are unreadable.` (`skill` tool calls kept
working — they read `filePath` and never compare block text.)

The guard compares the block against
`References are relative to ${skill.baseDir}.\n\n${body}`, so the snapshot's
`baseDir` must equal the skill's **own directory** — pi writes the block that
way. Two edits under `npm/node_modules/@valdo766hi/pi-lazy-skill-tool/src/` fix
it: `index.ts` publishes the snapshot before the failure return, and
`slash-command.ts` sets `const baseDir = dirname(sourcePath)`
**unconditionally**. An earlier version of that second edit kept an
`if (command.sourceInfo.baseDir)` override, which silently restored the resource
root and made the fix look applied while `/skill:` stayed broken — do not
reintroduce it.

`npm/patches/pi-lazy-skill-tool.mjs` holds both edits and is wired as
`postinstall`, so the `npm install` / `pi update --extensions` that erases them
(`npm/.gitignore` is `*`, node_modules is not tracked) also re-applies them.
`npm run patch:check` exits nonzero when either is missing, and a missing
upstream anchor warns instead of silently half-patching — re-read the failure
and update the script when upstream changes shape. Drop the patch and the script
once upstream supports 1.4 and the catalog can be compacted again.

Verify with `pi-bolt -p "/skill:wayfinder reply with the first 8 words"`: the
reply must quote the skill body, not report the instructions as unreadable. A
clean session without tools (`--no-tools`) never showed the bug — it takes pi's
append path instead of the anchored replace, so it is not a valid check.

`pi-lazy-loader` is installed but defers **nothing**. Whole-package audit
2026-10-06: every installed package registers LLM-callable tools (`pi-fff`,
`pi-web-access`, `pi-mcp-client`, `pi-background-tasks`, `pi-subagents`,
`pi-agent-browser-native`, `pi-herdr`, `pi-sessions`, `pi-computer-use`,
`rpiv-todo`, `pi-memory`, `bigpowers`, `pi-lazy-skill-tool`), providers
(`pi-freeflow`, `pi-commandcode-provider`, `pi-background-tasks`),
`before_agent_start` prompt hooks (`pi-tool-discipline`, `ponytail`), or
session-start UI panels and session commands (`cc-my-pi`) — all disqualified by
the loader's own caveats (tools invisible to the LLM until activation, missed
startup events). The loose extensions in `extensions/` are likewise hook-driven
(`html-artifacts-channel` = `before_agent_start`, `herdr-*` = `session_start`),
so `lazy.json` has no targets either. Do not add `lazy: true` to a package
without re-running this audit against its whole `node_modules` tree, not just
its entry file.

## pi-vision-tool — `describe_image` for text-only sessions

`pi-vision-tool` adds one tool, `describe_image`: an image plus a free-text
prompt goes to a vision model, the text answer comes back as a tool result, so a
session model without eyes (DeepSeek, most open models) can still read a
screenshot. The **calling** model picks the cost/quality knob per call
(`compress`, `reasoning`, prompt) — there is no per-use configuration.

**The vision model is opencode Go's cheapest image-capable one:
`opencode-go/mimo-v2.6-flash`** — $0.14 input / $0.28 output, $0.0028 cached
read, $60 monthly allowance on Go (≈150k requests a month at the estimate
table's token mix, the highest allowance of any vision model on the plan).
Ordering among models the tool can actually reach: `mimo-v2.6-flash` and
`mimo-v2.5` ($0.14/$0.28) < `glm-5.3-flash` ($0.15/$0.50) <
`deepseek-v4.1-flash` and `minimax-m3.1-flash` ($0.15/$0.60). Reach for
`glm-5.3-flash` when a screenshot read needs more eyes — ~5% more per call.

Cheaper _listed_ prices are traps, not options: `muse-spark-1.2/1.3-contributor`
($0.10/$0.20), `gpt-6-luna`, `claude-haiku-5-5`, `grok-4.7` are served only over
the responses/messages APIs, `qwen3.8-flash` ($0.15/$0.47) only over messages,
and the tool hard-codes `POST {baseUrl}/chat/completions` with an OpenAI body —
it has no provider layer to translate for. That `/chat/completions` is also why
config lives in `~/.pi/agent/vision-tool.json` (tracked, like `settings.json`;
`/vision config …` writes it) and is pointed at a provider whose models pi's own
registry already marks `input: ["text", "image"]`.

**Two opencode quirks break it out of the box**, and
`npm/patches/pi-vision-tool.mjs` fixes both — wired as `postinstall` +
`npm run patch:check`, same pattern as the lazy-skill-tool patch, because
`node_modules` is untracked and every install restores pristine 1.3.7. Follow
any `npm install` with `npm run patch:check`: a dependency-adding run has been
observed to finish without the root postinstall, leaving both patch scripts
unapplied.

- opencode's edge refuses a request with no conversation header —
  `400 MissingSessionID`, "cannot be routed efficiently". Pi's own provider
  sends `x-opencode-session`; the tool's raw `fetch` did not, so every call died
  before the model was reached. The patch adds one id per process (= per pi
  session, which is the granularity the router wants).
- `reasoning_effort` accepts only `none|low|medium|high`, and the tool sends
  pi's level name verbatim, so the default level `off` came back
  `400 Param Incorrect`. The patch maps `off → none` for opencode providers:
  same intent, no reasoning tokens.

Verify end to end (≈$0.0002 of allowance, nothing written to a session):

```sh
pi -nc -ns -np --no-mcp --no-session --mode json \
  --model opencode-go/deepseek-v4.1-flash \
  -p "Call describe_image with image_path=<png>, compress=true, prompt='…'" \
  | grep -o '\"toolName\":\"describe_image\"'
```

A tool execution plus no `Vision tool error` means header, auth lookup and
answer all worked. `pi -ne -e <pkgdir>` isolates the extension from the rest of
the load set when the question is the extension itself. `sharp` compression does
work — its prebuilt `@img/sharp-linux-x64` optional deps install fine even
though npm's allowScripts policy blocks sharp's own install script; pass
`compress: false` when a pixel-level read matters, `reasoning: "medium"` for UI
layout questions.

`npm audit` reports two high advisories on `sharp` (libvips, libheif, librsvg
CVEs) and answers **"No fix available"**: pi-vision-tool pins `sharp` 0.33.x and
the patched range starts above 0.35.5-rc.1. That is expected, not a broken
install — do not add an `overrides` entry to chase it, because the pin is what
pi-vision-tool was written against and a major sharp bump would break the tool
silently. Re-check only when `pi-vision-tool` itself ships a newer range.

## pi-auto-router — two extensions share the name

`pi-auto-router` resolves to different code depending on the source, and both
shapes are present in this tree's history:

- **policy-engine flavor** — `npm:pi-auto-router`
  (`danialranjha/pi-auto-router`, 0.3.1): entries `index.ts` + `model-status.ts`,
  code under `src/` (`types.ts`, `policy-engine.ts`, `display.ts`), routes from
  `extensions/auto-router.routes.json`. It does not read `auto-router.json`. Its
  route is the `failover` one: Beam Free first, DeepSeek V4 Pro as the second
  target during Go Off-Peak, GPT 6 Luna last, with the DeepSeek target excluded
  through weekday UTC peak windows. Failover retries retryable errors only
  before substantive output begins.
- **classifier-only flavor** — `git:github.com/lucasamonrc/pi-auto-router`
  (0.1.x, cloned to `agent/git/github.com/lucasamonrc/pi-auto-router`):
  `src/{catalog,classifier,router,setup,cloudflare,config}.ts`, task routing from
  `auto-router.json`, no policy engine and no routes at all. It supplies the
  `auto-router` model through `/route`, not `auto-router/failover`.

`settings.json` declares the **git** source, and its `defaultProvider`/
`defaultModel` name a concrete `opencode-go` model because the git flavor has no
`failover` route. Consequences to keep straight: `auto-router.json` is the live
config, and `extensions/auto-router.routes.json` is dormant — it is the policy
flavor's config file and only becomes live if the source is switched back to
`npm:pi-auto-router`.

`auto-router.json` is the task-routing config: every `pool` model has an explicit
`models` override with a `tier` and at least one `strength`, and every built-in
kind — including `debugging` — has an explicit `tier`, `prefer`, `model` and
`hardModel`. No model outside `pool` may be referenced by `models`, `kinds`,
`fallback` or `direct`. The pool is cheap/free opencode-go first:
`hy4-flash` (the listed successor of the retired `hy4-flash-free`, $0.07/$0.28)
serves `question`, `small_change`, ordinary `large_context`, `fallback` and
`direct`; `beam-contributor`, `beam-free` and `longcat-2.5-free` are the free
light alternatives. `deepseek-v4.1-flash` serves `feature`, `frontend`,
`debugging` and `architecture`, with `mimo-v2.6-pro` as their hardModel;
`muse-spark-1.3-contributor` serves ordinary `writing`, with
`deepseek-v4.1-flash` as its hardModel.

**A model can leave the plan without leaving `--list-models`.** OpenCode Go
retired `hy4-flash-free` and `kimi-k2.7-code`; both still appear in
`pi-bolt --list-models opencode-go` because pi's own built-in `opencode-go`
catalog keeps them, while calling one fails with `400 … isn't included in
OpenCode Go`. So `--list-models` is not evidence of inclusion and no
`models.json` edit removes them — probe with
`pi-bolt --mode json --no-session --model opencode-go/<id> -p 'say OK'` and grep
for `isn't included`. Do that probe whenever a routed model starts failing, and
before trusting the pool after a gateway catalog change.

`pi-auto-router` policy times use the Pi process's local clock. The earlier
`extensions/auto-router-utc.ts` package entry sets `TZ=UTC` before the router
loads so the published OpenCode Go schedule stays correct through UK daylight
saving. This affects local-time handling in Pi and its child processes.

`npm/patches/pi-auto-router.mjs` adds the `exclude-target` policy rule the
policy flavor's stock `exclude-provider` cannot express (every route target
shares `opencode-go`). It looks for the checkout in both places pi can put it —
`npm/node_modules` or the `agent/git/…` clone — and **skips with a printed
reason when the checkout has no `src/policy-engine.ts`**, which is the
git flavor, rather than failing; this runs as `postinstall`, so a skip must not
break `npm install`. The script's earlier revision hard-coded
`npm/node_modules` and made every install exit 1 once the source moved to git.
The five auto-router analytics files are ignored runtime output; keep
`auto-router.routes.json` tracked either way.

## pi-t3-bridge — T3 Code bridge, pstack and tstack

`npm/package.json` pins `pi-t3-bridge` `^0.8.3` (0.8.3) and `settings.json`
lists `npm:pi-t3-bridge`; its manifest loads all three extensions (`bridge.ts`,
`pstack.ts`, `tstack.ts`) on both runtimes. The bridge adds the T3 card tools
(`tasks`, `ask`, `plan`), `transcript`, `pstack_model`, the commands
`/t3-usage`, `/t3-transcript`, `/t3-exhausted <family>` and
`/t3-recovered <family>`, and compacts Pi's skills catalog
(`options.sections.skills`) unless another package registers a `skills` tool.
Inside a T3 thread (`T3CODE_THREAD_ID`) it defers to T3's own injected MCP
extension; outside it registers an MCP server named `t3` at
`http://127.0.0.1:3773/mcp` and probes it every 3 s (status bar says
"not signed in" without auth).

**Local patch `npm/patches/pi-t3-bridge.mjs`** (postinstall + `patch:check`, same
pattern as lazy-skill-tool/vision-tool). Upstream
`pstack/skills/setup-pstack/scripts/t3-sheet.mjs` has a top-level CLI guard
`existsSync(process.argv[1]) ? realpathSync(process.argv[1]) : null`; under
Pi-Bolt's compiled Bun `argv[1]` is the virtual `/$bunfs/root/pi`, `existsSync`
reports true, and `realpathSync`'s lstat throws `ENOENT`, failing the whole
`pstack.ts` extension load (`pi-bolt doctor` lists it under Problems). The patch
wraps the resolution in try/catch. Any npm install restores pristine
`node_modules`, so always run `npm run patch:check` after it.

Settings live at `~/.config/pi-t3/config.json` (defaults: `bashTimeoutSeconds`
300, `childSandbox` `"on"`, `classifierModel` unset, `mcpUrl`, `steer` `"on"`).
This machine's file sets `childSandbox: "off"` and `steer: "shadow"` (operator
choice, 2026-12-17); the model sheet is `~/.config/pi-t3-bridge/models.md`
(`session hook: off` stops the per-prompt `pi_t3_bridge` section); state is
`~/.local/state/pi-t3/` (`accounts.json`, `ledger.jsonl`, `steer.jsonl`,
`pstack-overlay/<hash>/`).

- **`steer` defaults to `"on"` and costs a model call.** With no
  `typesafe/jev-latest` in the model catalog the stop-check classifier is the
  session model (observed `deepseek-v4.1-flash` / `hy4-flash` in `steer.jsonl`,
  logging `Request was aborted` for short `-p` runs). `steer: "shadow"` (this
  machine) logs verdicts without nudging or altering the session; `"off"`
  disables the checks and their classifier calls; set `classifierModel` to pin
  a cheaper model.
- **Child sandbox cannot start on stock NixOS.** `src/pstack/sandbox.ts` probes
  only `/usr/bin/bwrap` and `/usr/local/bin/bwrap`, so a delegated child whose
  first message is a complete pstack brief (`# Task:` heading + header fields +
  the required `##` sections) has every bash command blocked with `bwrap is not
  installed in …` under the default `childSandbox: "on"`. An ordinary T3
  `delegate_task` brief without `# Task:` is not treated as a child. This
  machine sets `childSandbox: "off"` (lifts the block and logs `SANDBOX: off`
  in the report); the repo offers no `/usr/bin/bwrap` shim.
- **pstack/tstack skills.** Most pstack skills (`architect`, `arena`, `tdd`,
  `teach`, `principle-*`) carry `disable-model-invocation: true`, so they stay
  out of the compact catalog and load only by name (or via `/skill:`), while
  the catalog lists `poteto-mode`, `deslop`, `fix-ci`, `fix-merge-conflicts`,
  `get-pr-comments`, `make-pr-easy-to-review`, `setup-pstack`,
  `what-did-i-get-done`; tstack lists `babysit-pr`, `council`, `file-pr`,
  `full-send`, `full-stop`, `leaving-pr-comments`, `modernize`, `sol-loop`,
  `takeover`.

Verify: `pi-bolt doctor` lists all three `npm:pi-t3-bridge` extensions as
`run time` with no Problems; a `--mode json` run shows `tasks`/`ask`/`plan`/
`pstack_model` in the tools section and the `pi_t3_bridge` section in the system
prompt; and `pi-bolt --no-session --mode json --model
opencode-go/deepseek-v4.1-flash -p "/skill:wayfinder reply with the first 8
words"` expands the skill block rather than `[SKILL_UNREADABLE]` with the
bridge's compact catalog active.

## Herdr background agents

When `HERDR_ENV=1` and I ask for background subagents (research, prototype,
oracle, review, exploration, delegated work):

- Give each one its **own tab in the same workspace (space)**, not a split pane.
  `herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --no-focus
  --env PI_HERDR_PI_BOLT=1`
  then `herdr agent start <name> --kind pi --pane <returned-pane-id>`. The
  `--env PI_HERDR_PI_BOLT=1` is what makes that pane run **Pi-Bolt** rather than
  plain `pi` (`~/.pi/agent/bin/pi` is the PATH shim; without the marker herdr's
  `--kind pi` canonical executable resolves to the real pi).
- Name the agent and the tab after what it is doing: `research`, `prototype`,
  `oracle`, `review` (`herdr tab rename <tab> <label>`).
- Never spawn background work when not inside herdr; fall back to normal tools.

## T3 Code background agents

When `T3CODE_THREAD_ID` is set (Pi running under the T3 Code server) and I ask
for background subagents (research, prototype, oracle, review, exploration,
delegated work), spawn them through T3 Code's `delegate_task` (call
`orchestrator_capabilities` once per thread before the first launch) instead of
pi's own `subagent` tool. T3-delegated subagents are real child threads: their
timeline and commands open in T3 Code's right panel, whereas pi-subagents
async children do not appear there. Keep Pi's `subagent` tool for direct
foreground work and non-T3 sessions; do not mix both tools in one fan-out.

## funes — recall past sessions before re-deriving them

Every pi session is indexed into a funes memory and published to
`crenoo/funes-memory`, so prior decisions are retrievable instead of
re-derivable. **Reach for recall before you re-derive, guess, or ask the user
something this host already decided.**

- **In pi, call the `recall` tool directly** — the funes pi extension
  (`~/.funes/agents/pi`, registered in `settings.json`) already exposes the
  whole surface: `recall`, `get`, `sessions`, `sketch`, `scan`, `status`. It is
  bound to the remote, so a hit is live for every host and every agent. The
  skill `funes-recall` documents the workflow: load it by name before recalling.
- **CLI form**, for shell work and for any agent that is not pi:
  ```sh
  funes recall "what did we decide about …" --memory crenoo/funes-memory
  ```
  Narrow it with `-k <n>`, `--candidates <n>` (4x `-k` or more turns on the
  cross-encoder rerank), `--type text|thinking|tool_use|tool_result`,
  `--harness <id>`, `--since/--until YYYY-MM-DD`.
- **`funes ask` does not work here** — it only accepts `claude` or `codex`,
  neither of which is installed, and `pi` is not an accepted value. The
  equivalent is installed as a command:
  `~/.pi/agent/bin/funes-ask-pi "<question>"`, or
  `~/.pi/agent/bin/funes-ask-pi --self-test` to verify the wiring. It recalls,
  then hands the passages to a fresh single-turn pi on the _same_ model. Always
  resolve the `SOURCE:` line it prints with `get` before repeating the answer —
  the child has been observed inventing a session id.
- **A recall hit is a pointer, not the answer.** Each hit prints a
  `→ get <session> --from A --to B --memory …` line; call `get` with that exact
  range to read the surrounding turns before you treat a passage as a decision.
- Trigger phrases that mean "search the memory first": _we decided_, _last
  time_, _why did we_, _you said earlier_, _did I already_, or any request to
  recover an earlier rationale, constraint, or rejected alternative.
- **Never run `funes index` by hand.** The extension converts and indexes on
  every `turn_end` and publishes at `session_shutdown`. A manual run competes
  for the memory lock and just logs
  `another funes memory operation is in progress`.
- **Never run `funes update`.** The binary is pinned by the dendritic flake
  (`modules/features/funes/_funes.pkg.nix`) and lives in the read-only nix store
  behind `/run/current-system/sw/bin/funes`. Bump `pinnedVersion` instead.
- **Secrets are redacted at index time; treat that as the rule, not an
  obstacle.** If a push reports `held back N row(s)`, that is `funes scrub`
  followed by another push — never a blanket allow, and never paste a raw
  finding into chat.
- A hit may be **wrong**: the index stores what was said, including a conclusion
  later disproved. Check the session date and corroborate before acting on it.
- If background indexing or publishing stops, read
  `~/.funes/agents/pi/scripts/funes-sync.log` before touching anything — it
  names the failing step per turn. `funes status` reports pending embedding and
  what the remote is still missing.

