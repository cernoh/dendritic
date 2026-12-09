# openwiki — the standalone OpenWiki CLI

## Purpose
Put pinned OpenWiki's standalone CLI (`openwiki`) on PATH on NIXPC, built from the upstream npm
tarball with a vendored production lockfile. Imported by `modules/hosts/NIXPC/default.nix` only —
import IS enabling. This feature is the CLI surface only; the Pi extension that generates and reads
this repo's `openwiki/` wiki inside pi sessions stays owned by
`features/pi-coding-agent` (its `home/agent/AGENTS.md` openwiki bullets). OpenCode's MCP server
consumes this CLI by name from the system PATH; `features/opencode` owns that wiring.

## Ownership
- `default.nix` — overlay (`pkgs.openwiki`), NixOS module (`environment.systemPackages`), per-system
  package/app.
- `_openwiki.pkg.nix` — the pinned tarball, the `node_modules` FOD, native-addon patchelf, the
  launcher, and the install checks. Its header carries the full packaging reasoning.
- `_openwiki.package.json` / `_openwiki.package-lock.json` — the vendored production pair: the
  tarball's `package.json` with `devDependencies`/`scripts` stripped, and the lockfile generated
  from it. The FOD injects both over the tarball before `npm ci`.

## Local Contracts
- **One upstream version, all pins bump together.** `_openwiki.pkg.nix`'s `pinnedVersion`
  (0.9.0), the `^0.9.0` range in `pi-coding-agent/home/agent/npm/package.json`, the verbatim
  skill copy in `features/opencode/home/skills/openwiki/SKILL.md`, and `openwiki@0.9.0` in
  `.github/workflows/openwiki-pages.yml` + `.github/workflows/openwiki-update.yml` must bump
  together — the CLI and the Pi extension generate/read the same wiki files, and OpenCode's
  MCP/skill and CI consume the same version. The bump recipe (tarball hash, lockfile
  regeneration, FOD hash) is in `_openwiki.pkg.nix`'s header.
- **The tarball carries no lockfile, so the lock is vendored, not fetched.** Upstream develops
  against `pnpm-lock.yaml` and publishes a built `dist/`; `npm ci` runs against the vendored
  production lock (`--omit=dev`), never a resolve-at-build-time install. Do not "simplify" this
  to a bare `npm install` in the FOD — that re-resolves against the registry on every rebuild
  and the recursive hash becomes a lottery, not a lock.
- **`--allow-scripts=better-sqlite3` is load-bearing.** Current npm skips install scripts by
  policy; without the allowance the one native dependency lands without its `.node` addon and
  the CLI dies opening its sqlite state. `python3`/`gnumake`/`gcc` in the FOD are its node-gyp
  fallback. Same trap, same fix as the pi tree (`restore it with npm install-scripts approve
  better-sqlite3` there).
- **The FOD hash is per-architecture, taken on x86_64.** better-sqlite3's addon differs per
  arch, so the recursive hash only holds on the arch it was taken on — x86_64-linux, hence
  NIXPC-only (the `herdr-web-ui` constraint) and `meta.platforms = [ "x86_64-linux" ]`. An ASAHI
  import would need the hash re-taken there, not a code change.
- **`openwiki --init` is never run by the flake.** The standalone provider wizard is interactive
  and writes `~/.openwiki`; activation must not run it (funes' no-auto-`add` rule, same reason).
  Pi host mode needs no provider config at all — see the pi-coding-agent bullets.
- **Generated wiki output is not this feature's to manage.** `openwiki/` and `.openwikiignore`
  at the repo root are described in the root `AGENTS.md` (OpenWiki section) and the pi tree;
  this feature ships only the binary that can regenerate them. The Pages visualizer export is
  generated output too, but it is NOT committed — `.github/workflows/openwiki-pages.yml`
  regenerates it in CI from `openwiki/` and publishes it at `/openwiki-visualizer/`.

## Work Guidance
- Bump: follow `_openwiki.pkg.nix`'s header — new tarball hash, regenerate the vendored pair
  (strip `devDependencies`/`scripts`, `npm install --package-lock-only --ignore-scripts
  --omit=dev`), rebuild and paste the FOD hash from the mismatch error, bump every pin site
  named in the contract above.
- `git add` the new files before any `nix eval .#…`: a flake source copy carries tracked files
  only, and an untracked `default.nix` makes the tracked NIXPC host import fail with
  `attribute 'openwiki' missing`.
- Check a CLI flag change with the built binary, not a session — but not bare `--help`: that
  launches the Ink TUI and dies on raw-mode stdin off-TTY. Use a non-TUI subcommand
  (`integrations list` under a clean `HOME`; the discovery refuses symlinked config
  destinations). A real generation needs a provider credential — that proof is a user-run
  `openwiki --init` + generation, not a build gate.

## Verification
```sh
nix-instantiate --parse modules/features/openwiki/default.nix
nix-instantiate --parse modules/features/openwiki/_openwiki.pkg.nix
nix build --no-link --print-out-paths .#packages.x86_64-linux.openwiki
nix eval --impure --raw .#nixosConfigurations.NIXPC.config.system.build.toplevel.drvPath
nix eval --impure --json .#nixosConfigurations.NIXPC.config.environment.systemPackages --apply 'ps: builtins.length (builtins.filter (p: (p.pname or "") == "openwiki") ps)'
HOME=$TMPDIR TERM=dumb "$OUT/bin/openwiki" integrations list </dev/null
```

A green build proves the tarball, lockfile, native addon and launcher agree; it does not prove a
generation run (provider credentials are the user's, per the `--init` contract above).

## Child DOX Index
None.
