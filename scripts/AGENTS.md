# scripts — repo maintenance scripts

## Purpose

Repo-level maintenance helpers that operate outside the flake build: check
custom GitHub-release pins before a sweeping bump. Invoked by hand.

## Ownership

- `check-github-releases.mjs` — scans `modules/**/*.nix` and `flake.nix` for
  pinned GitHub releases and compares them with GitHub's latest release.

## Local Contracts

- **What it scans:** GitHub URLs with `releases/download/<tag>/`,
  `releases/tag/<tag>`, or `archive/refs/tags/<tag>.tar.gz`, plus
  `fetchFromGitHub { owner; repo; tag; }` blocks. `${version}` /
  `${pinnedVersion}` interpolation and simple aliases (`version = pinnedVersion`)
  are resolved from the same file. Full-line `#` comments are ignored.
- **Output and exit status:** table of repo, pinned tag, latest tag, status, and
  owning file; exits 1 when any pin is outdated or an API lookup fails, 0 when
  all current. `--report-only` forces exit 0 for informational runs.
- **Authentication:** uses `GITHUB_TOKEN` / `GH_TOKEN`, else falls back to
  `gh auth token` (5000 req/h vs 60 unauthenticated). A rate-limit error tells
  you to authenticate; never hardcode a token.
- **It never edits files.** A bump is still the owning `_*.pkg.nix` (or
  `flatpak/default.nix` / `flake.nix`) update plus hashes; follow that file's
  header recipe and update `flake.lock` separately if an input pin moved.
- **Scoped to GitHub releases.** `funes` (Hugging Face bucket), packages pinned
  by raw commit `rev` (`herdr-web`, the `assella` overlay), and npm/pnpm pins
  are intentionally not discovered. `herdr-web-ui` is discovered by its
  `fetchFromGitHub` tag; a reported mismatch there may require a structural
  re-port, not just a bump.

## Work Guidance

- Run from the repo root: `node scripts/check-github-releases.mjs`.
- Add a new release pin by using a normal GitHub release URL with a literal tag
  or a `${version}` / `${pinnedVersion}` variable in the package file; it is
  picked up automatically.
- After bumping, re-run the script; expect exit 0 before calling the sweep done
  (or account for known structural outliers in the report).

## Verification

- `node --check scripts/check-github-releases.mjs`
- `node scripts/check-github-releases.mjs` — live report; exit 1 if any pin is
  behind or a lookup fails.

## Child DOX Index

None.
