# .github — CI and automation

## Purpose
GitHub Actions workflows, issue/PR templates, and lint scripts for this flake. Runs outside the Nix sandbox (uses `nix run .#verify` impure path where needed).

## Ownership
- `workflows/ste-write.yml` — STE (Simplified Technical English) prose lint on PR/issue title+body; posts/updates `<!-- ste-lint -->` comment; fails check on violations; skips `*[bot]` authors.
- `workflows/ci.yml` — `Evaluate <HOST>` purity gate (pure `nix eval` of each host toplevel) plus `Flake check` (`nix flake check --impure`).
- `workflows/quality.yml` — changed-file `nixfmt --check` over the diff against the default branch.
- `workflows/update-flake.yml` — weekly `flake.lock` bump, opened as `automation/update-flake-lock` (see `README.md:CI`).
- `workflows/openwiki-update.yml` — **manual-only** `workflow_dispatch` job that runs the native OpenWiki CLI and opens a docs PR over `openwiki/`, `AGENTS.md` and itself. Never scheduled; see the contract below.
- `workflows/openwiki-pages.yml` — regenerates + deploys the OpenWiki visualizer to GitHub Pages at `/openwiki-visualizer/` on push to main touching `openwiki/**`, or manual dispatch.
- `scripts/ste-lint.py` — STE linter invoked by `ste-write.yml` (also runnable locally: `python3 .github/scripts/ste-lint.py < draft.md`).
- `ISSUE_TEMPLATE/issue.yml`, `pull_request_template.md` — contributor templates.

## Local Contracts
- **Prose gate is STE:** `ste-write.yml` concatenates `title + body` into `prose.txt`, runs `ste-lint.py → report.json`, and enforces `total == 0`. Signal is `::error::STE violations: N`.
- **Bot PRs are exempt:** author `*[bot]` short-circuits the job (update-flake-lock bot cannot rewrite its own body; GitHub Actions don't run on action-opened PRs anyway).
- **Comment lifecycle:** workflow upserts a `<!-- ste-lint -->` comment on failure, deletes it on pass — keeps one comment per PR/issue.
- **Nix CI has two jobs with different purity:** `Evaluate <HOST>` runs a *pure* `nix eval` of the host toplevel and is the purity gate — no `--impure`. `Flake check` runs `nix flake check --impure` and is the sandboxed ladder gate. `nix run .#verify` is the same ladder on the native machine, where impure hardware is visible.
- **The purity gate is only as good as the packages it forces:** `Evaluate <HOST>` fails when any package reachable from a host config fetches without a hash, because Home Manager's `.manpath` evaluates every entry of `home.packages`. Keep such packages pure. See #173.
- **`update-flake.yml` needs a repository setting, not just permissions:** the job requires `can_approve_pull_request_reviews: true`, or GitHub refuses the PR with `GitHub Actions is not permitted to create or approve pull requests`. Check it with `gh api repos/<owner>/<repo>/actions/permissions/workflow`. See #175.
- **Bump PRs arrive unvalidated:** GitHub runs no workflows on a PR that `GITHUB_TOKEN` opened. Close and re-open the bump PR to start `Nix CI` and `Nix quality` on it.
- **`openwiki-update.yml` is dispatch-only on purpose.** OpenWiki's own setup file writes a nightly `schedule: cron "0 8 * * *"`; that was removed because this repository updates its wiki through Pi **host mode** and holds no `OPENAI_API_KEY` secret, so a cron would fail every night and its PR would edit the DOX-rail `AGENTS.md` unattended. Trigger it by hand only when a CI-native run is genuinely wanted; it needs `secrets.OPENAI_API_KEY` and pins `OPENWIKI_MODEL_ID: gpt-5.6-terra`. **Expect this edit to be reverted by regeneration** — the file is an OpenWiki-managed setup file, so re-check the `on:` block after any `openwiki_finish` or regeneration and re-apply dispatch-only if the cron returns.
- **`openwiki-pages.yml` regenerates the visualizer in CI; no generated export is committed.** It runs the pinned npm `openwiki@0.9.0` (same version sites as `features/openwiki` + the pi tree; bump together) on the tracked `openwiki/` tree and deploys `site/` as the Pages artifact. Pages must be enabled once with `build_type=workflow` (`gh api repos/cernoh/dendritic/pages -X POST -f build_type=workflow`) or deploys fail; the first deploy must come from `main`.

## Work Guidance
- Test STE locally before pushing: `python3 .github/scripts/ste-lint.py < your-draft.md` and fix `violations` before opening PR.
- New workflow: place under `workflows/`; keep `nixConfig` caches in mind for `nix` steps (use `DeterminateSystems/nix-installer-action` or similar if needed).
- Weekly lock bump: no manual action unless CI signals eval breakage after the bump. Confirm the bump PR's checks after re-opening it.

## Verification
- `python3 .github/scripts/ste-lint.py < prose.txt` — local STE check (mirrors CI).
- `nix run .#verify` / `nix flake check --impure` — Nix gates (not GitHub-specific, but CI runs them).
- Dry-run workflow: `act -W .github/workflows/ste-write.yml` (via `features/act`, needs `docker`).
