# opencode — OpenCode config tree

## Purpose

Owns the OpenCode CLI config tree (`home/`), exposed out-of-store at
`~/.config/opencode` so edits are live without a rebuild, plus the
`@mattietk/opencode-clef-guard` permission policy in `home/opencode.json`.

## Ownership

- `default.nix` — `flake.homeManagerModules.opencode`: out-of-store symlink
  plus the `opencode` package from nixpkgs.
- `home/` — the live config tree (agents, commands, skills, plugins, MCP,
  `opencode.json`). Runtime state (`node_modules/`, caches) stays untracked.

## Local Contracts

- **Clef Guard judges every destructive action on `clef-flash`.** Options in
  `home/opencode.json`: `model: "clef-flash"`, `askThreshold: 0.53`,
  `denyThreshold: 0.74`, and `actions` = `shell`, `edit`, `read`, `grep`,
  `glob`, `webfetch`, `external_directory`, `opencode_read_mcp_resource`.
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
  be enumerated by hand in `actions` or it bypasses Clef entirely. The only
  configured MCP server today is `funes`, whose tools (`get`, `recall`,
  `scan`, `sessions`, `sketch`, `status`) are all read-only recall verbs —
  verified via `tools/list`, 2026-12-08 — so no `funes_*` action is listed.
- **Credentials come from the environment, never the tracked config.**
  `CLOUDFLARE_ACCOUNT_ID` / `CLOUDFLARE_API_TOKEN` must be set in the
  environment the OpenCode background service starts from (today: the user
  systemd environment). Never put `accountId`/`apiToken` options in
  `opencode.json` — this tree is git-tracked. Missing credentials fail
  closed: every judged action asks.
- **Configured `deny` rules still outrank Clef.** The guard only turns
  `ask` into `allow` below its threshold and escalates above it; hard
  denies/policies in OpenCode config are final.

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
- Feed `plugins[0].options` to the installed package's `parseConfig`
  (`src/config.ts`) and assert `ok`, the model, both thresholds, and the
  action set.
- `grep clef-guard ~/.local/share/opencode/log/opencode.log` after an edit
  — the service reloads config on save; an invalid-options or
  missing-credentials line means the guard has fallen back to ask-all.

## Child DOX Index

- None.
