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

## Herdr-spawned agent children run Pi-Bolt

A herdr child is launched with
`herdr agent start <name> --kind pi --pane <id> -- <argv>`. Herdr resolves a
kind to ONE **hard-coded canonical executable** and types that literal word into
the pane's shell — `pi` for `--kind pi`. There is no knob:
`herdr agent start --help` prints "Supported agent kind and canonical
executable", the 0.9.5 config reference has no `[agents.*]` section, and the
kind→`(source, agent)` allowlist is compiled in. So a fleet child used to run
plain `pi` and silently lack `builtin:codemode`, `builtin:tool-search`,
`builtin:mcp`, `builtin:usage` and `builtin:llama.cpp`.

The only interception point is PATH resolution inside that pane, so:

- **`bin/pi` is a shim** with one gate and two markers:
  - `PI_HERDR_SESSION` — legacy marker the removed `pi-herdr` stamped into its
    child panes; nothing sets it now, and the branch stays for panes that still
    inherit it.
  - `PI_HERDR_PI_BOLT=1` — explicit opt-in for a hand-driven agent pane.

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
  `readlink -f /proc/$PPID/exe` returns `.../pi-bolt-1.0.3/lib/pi-bolt/pi`,
  and the pane registers as agent `pi` under its spawn name with working→done
  states, a listed pane, and close-on-settle.

## Plugins

Only two Pi plugins are installed:

- `@juicesharp/rpiv-todo` — the `todo` tool for tracking multi-step work.
- `pi-subagents` — the `subagent` tool, builtin agent definitions, and async
  subagent runs and artifacts under `~/.pi/agent/sessions/`.

`settings.json` lists both in `packages`; `npm/package.json` pins their version
ranges. No local extension files are loaded (`home/agent/extensions/` is not
configured), and `npm/patches/` is gone.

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
`rm package-lock.json node_modules && npm install --omit=dev --legacy-peer-deps`
from the repo path. Peer ranges name pi 0.99 stubs; the real runtime comes from
nix.

## MCP servers

`agent/mcp.json` is tracked; edit it only through `pi mcp add` / `pi mcp remove`
so pi keeps the schema it validates. A running session needs `/reload` or a
restart to pick up changes.

- **`codegraph`** — `mcp.json` points at `/run/current-system/sw/bin/codegraph`
  with args `serve --mcp` and `exposure: "direct"` so `codegraph_explore` is on
  the model's native tool list. features/codegraph installs and pins the CLI on
  both hosts; the `<!-- CODEGRAPH_START -->` block in this file points
  subagents at the tool and the `codegraph explore` CLI.
- **`tersio`** — `pi mcp add tersio --description "Tersio agent usage: stats,
  sessions, …" -- /home/davr/.local/bin/tersio mcp`; `pi mcp list` must print
  `tersio: connected, 7 tools`.
- **`roblox-studio`** — `agent/mcp.json` names the absolute command
  `/run/current-system/sw/bin/tuxblox-studio-mcp`, which runs TuxBlox's
  `/app/tuxblox/studio-mcp` gateway inside the Flatpak sandbox and exposes
  Studio's built-in MCP proxy. The config is shared with ASAHI, where TuxBlox
  and its wrapper are not installed by design. Install Roblox's Studio MCP
  server in Studio under TuxBlox, launch Studio with a place loaded, and enable
  Studio as MCP server before connecting.
- **`photocraft`** — `agent/mcp.json` names `/run/current-system/sw/bin/photocraft-cli`
  with args `mcp --headless --automation-read-root /home/davr
  --automation-write-root /home/davr`, written with `pi mcp add`. `--headless`
  avoids depending on an open desktop window; the shared home root lets agents
  open, edit and save images in place under `/home/davr`. The package is
  NIXPC-only, so ASAHI reports it failed.
- **`nushell`** — `agent/mcp.json` names `/etc/profiles/per-user/davr/bin/nu`
  with args `--mcp`, written with `pi mcp add nushell --description "…" -- /etc/profiles/per-user/davr/bin/nu --mcp`.
  Nixpkgs' 0.117.0 build includes the `mcp` feature. The server loads
  `~/.config/nushell` at startup, so keep `config.nu` and `functions.nu`
  parse-clean with `nu --ide-check`.
- **REA** — `npx rea-agents@latest setup --client pi --yes` writes the `rea`
  entry (leaving `mcp.json.rea.backup` beside it) and copies its skill to the
  shared `~/.agents/skills/reverse-engineer-anything`. The registration pins an
  npx cache path; pruning that cache breaks the server and the fix is
  re-running `setup`. `pi mcp list` must show `rea: connected, 274 tools`.
  Narrow the catalog with `--tool-families` or `--tool-catalog-profile
  hot-cold` only if 274 tools ever cost too much.

## Runtime state in this git-tracked directory

`~/.pi/agent` is an out-of-store symlink into this repo, so anything an agent
or plugin writes at runtime lands inside a git-owned directory. Most of it is
listed in `.gitignore`; the credential files must stay listed.

- **`auth.json` holds pi provider credentials.** Never read it into a prompt, a
  commit, or an artifact.
- A credential written here is **not** evidence it was ever exposed. Before
  rotating, prove reachability: `git log --all -S<token> --oneline` and
  `git grep <token>`. An untracked file that was never staged needs a gitignore
  rule, not a rotation.

### Resolving merges in this runtime state

Pi rewrites settings files on sessions, so a pull conflicts on them. Resolve by
content, never by "ours" or "theirs" as a side.

## Headroom — disabled

Headroom is disabled. `models.json` routes `opencode-go` directly to
`https://opencode.ai/inference/go/openai/v1`, and `../_headroom-proxy.nix` is
not imported, so no `headroom-proxy` user unit runs. No Headroom extension is
loaded.

- Re-enable only by fixing the uv-tool runtime linkage first: the previous
  proxy hit missing `libstdc++`/`libz` in Nix builds for compiled wheels and
  required the interpreter repair/unit in `../_headroom-proxy.nix`.
- Verify disabled: `systemctl --user is-active headroom-proxy` reports inactive
  or unknown; the provider `baseUrl` above is the direct upstream URL.
- **Refreshing the `opencode-go` model catalog is a manual reconciliation, not
  `pi-bolt update --models`.** Fetch the live catalog from the upstream gateway
  with the provider's credentials (`https://opencode.ai/inference/go/openai/v1/models`),
  then reconcile `providers["opencode-go"]` in `models.json`: keep existing
  entries verbatim (they carry hand-tuned `thinkingLevelMap`/`compat`/`inputLimits`),
  build new ones from the payload (`limit.context` → `contextWindow`,
  `limit.output` → `maxTokens`, `cost.text.*.price` → `cost`, `modalities.input`
  → `input`, `capabilities.reasoning.effort` → `thinkingLevelMap`, `api:
  "openai-completions"`), and add the standard `modelOverrides` entry
  (`compat.supportsLongCacheRetention:false`, `sendSessionAffinityHeaders:true`).
  Skip `recommended_api` `embeddings` and `systemone` models: pi's registry is
  for chat completions.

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
timeline and commands open in T3 Code's right panel, whereas pi-subagents async
children do not appear there. Keep Pi's `subagent` tool for direct foreground
work and non-T3 sessions; do not mix both tools in one fan-out.

## funes — recall past sessions before re-deriving them

Every pi session is indexed into a funes memory and published to
`crenoo/funes-memory`, so prior decisions are retrievable instead of
re-derivable. **Reach for recall before you re-derive, guess, or ask the user
something this host already decided.** The funes pi extension is not installed,
so use the CLI:

```sh
funes recall "what did we decide about …" --memory crenoo/funes-memory
```

- Narrow it with `-k <n>`, `--candidates <n>` (4x `-k` or more turns on the
  cross-encoder rerank), `--type text|thinking|tool_use|tool_result`,
  `--harness <id>`, `--since/--until YYYY-MM-DD`.
- **`funes ask` does not work here** — it only accepts `claude` or `codex`,
  neither of which is installed, and `pi` is not an accepted value. The
  equivalent is installed as a command:
  `~/.pi/agent/bin/funes-ask-pi "<question>"` (or `--self-test`). It recalls,
  then hands the passages to a fresh single-turn pi on the _same_ model. Always
  resolve the `SOURCE:` line it prints with `get` before repeating the answer.
- **A recall hit is a pointer, not the answer.** Each hit prints a
  `→ get <session> --from A --to B --memory …` line; call `get` with that exact
  range to read the surrounding turns before treating a passage as a decision.
- Trigger phrases: _we decided_, _last time_, _why did we_, _you said earlier_,
  _did I already_, or any request to recover an earlier rationale, constraint,
  or rejected alternative.
- **Never run `funes index` by hand.** A manual run competes for the memory
  lock and logs `another funes memory operation is in progress`.
- **Never run `funes update`.** The binary is pinned by the dendritic flake
  (`modules/features/funes/_funes.pkg.nix`) and lives in the read-only nix
  store behind `/run/current-system/sw/bin/funes`. Bump `pinnedVersion` instead.
- **Secrets are redacted at index time; treat that as the rule, not an
  obstacle.** If a push reports `held back N row(s)`, that is `funes scrub`
  followed by another push — never a blanket allow, and never paste a raw
  finding into chat.
- A hit may be **wrong**: the index stores what was said, including a conclusion
  later disproved. Check the session date and corroborate before acting on it.

<!-- CODEGRAPH_START -->
## CodeGraph

In repositories indexed by CodeGraph (a `.codegraph/` directory exists at the repo root), reach for it BEFORE grep/find or reading files when you need to understand or locate code:

- **MCP tool** (when available): `codegraph_explore` answers most code questions in one call — the relevant symbols' verbatim source plus the call paths between them, including dynamic-dispatch hops grep can't follow. Name a file or symbol in the query to read its current line-numbered source. If it's listed but deferred, load it by name via tool search.
- **Shell** (always works): `codegraph explore "<symbol names or question>"` prints the same output.

If there is no `.codegraph/` directory, skip CodeGraph entirely — indexing is the user's decision.
<!-- CODEGRAPH_END -->
