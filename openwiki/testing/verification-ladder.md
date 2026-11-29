---
type: testing
title: The verification ladder
description: The cheap-to-expensive sequence a change climbs — nix-instantiate --parse, a targeted host eval, then nix flake check --impure — and how modules/verify.nix, the verify app and the three CI workflows turn that into gates, including which gates are deliberately stubbed in the pure sandbox.
tags: [nix, testing, ci, flake-check, nixfmt, verification]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-65aa4446196c54f769b75014
    resource: repo://.github/AGENTS.md
  - id: openwiki-source-164e2da859b5277df81c7d94
    resource: repo://.github/workflows/ci.yml
  - id: openwiki-source-846e7f6440c6b75d9f0bb306
    resource: repo://.github/workflows/quality.yml
  - id: openwiki-source-fed15c07c81c35bfa673ba32
    resource: repo://.github/workflows/ste-write.yml
  - id: openwiki-source-34f402ae0f1d9fedbb5d1c0a
    resource: repo://modules/AGENTS.md
  - id: openwiki-source-48dcf257eb7693f2d80a6ca8
    resource: repo://modules/verify.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# The verification ladder

Every rung is cheaper than the one below it, and each answers a different question.
Climb only as far as the change requires.

| Rung | Command | Answers |
| --- | --- | --- |
| parse | `nix-instantiate --parse <file>` | does this file parse at all |
| eval | `nix eval .#nixosConfigurations.<HOST>.config.<option> --impure` | does the option resolve to what I expect |
| artifact | read the rendered file or store path | is the *content* right, not just the type |
| full | `nix flake check --impure` / `nix run .#verify` | does the whole tree still evaluate, format and find its hardware |

## Rung 1: parse

`nix-instantiate --parse` is the fastest failure signal, and because
`import-tree` turns every `*.nix` under `modules/` into a module, one parse error
is not a local problem — it breaks the whole flake. Run it on the file you touched
before anything else.

## Rung 2: a targeted eval

`nix eval .#nixosConfigurations.<HOST>.config.<option> --impure` exercises the
module system for one host and one option. `--impure` is required because
`hardwareFromMachine` reads `/etc/nixos/hardware-configuration.nix`; off-machine
that produces the documented `placeholder root filesystem` warning, which is
expected rather than a failure.

Two eval shapes are worth knowing because they catch different mistakes:

- `nix eval --impure --raw .#nixosConfigurations.NIXPC.config.environment.variables.FUNES_TRUFFLEHOG`
  proves a *string* option holds the shim path.
- `nix eval --impure --json .#nixosConfigurations.NIXPC.config.systemd.user.services.headroom-proxy`
  proves a whole unit attrset, which is how a missing `Restart`, a stray
  environment variable or a wrong `ExecStartPre` becomes visible.

## Rung 3: read the artifact

Some things assert nothing about content. A rendered `mango.conf`, an activation
script, a generated theme file or a `nix/nix.conf` need to be read:

```sh
nix build --impure --no-link --print-out-paths '.#nixosConfigurations.<HOST>.config.environment.etc."nix/nix.conf".source'
```

That is the pattern for "did the setting I added actually land in the file the
system reads", which no eval on the option alone proves.

## Rung 4: `nix flake check --impure` and the `verify` app

`modules/verify.nix` defines four `checks` and one aggregate, plus an `apps.verify`
that repeats the same gates outside the sandbox.

### The sandbox gates

Each gate is a `pkgs.runCommand` with `nix`, `nixfmt`, `git`, `findutils`, `gawk`
and `jq`, `HOME`/`NIX_STATE_DIR`/`XDG_CACHE_HOME` redirected into `$TMPDIR`, and
`flakeRoot = self` exported as `FLAKE_ROOT`.

| Check | What it asserts |
| --- | --- |
| `verify-parse` | `nix-instantiate --parse` succeeds for **every** `*.nix` under the flake root, printing `FAIL parse:<file>` and the first five lines of the error for each failure |
| `verify-eval-pure` | a placeholder pass over both hosts — see below |
| `verify-hardware` | a placeholder pass over both hosts — see below |
| `verify-fmt` | `nixfmt --check` over every `*.nix` in the tree |
| `verify` | the aggregate: it `cat`s each gate's output derivation, so it only succeeds when all four did |

**Two of those gates are deliberately stubs.** `verify-eval-pure` and
`verify-hardware` print their `PASS` lines without evaluating anything. That is
not an oversight: a sandboxed derivation cannot read `/etc/nixos`, cannot reach
the network, and evaluating a second host's configuration inside a build would
either fail on permissions or produce a meaningless answer. The honest versions of
both gates live in the `verify` **app**, which runs on the native machine.

`verify-fmt` in the sandbox is the strictest formatting gate in the repo: every
`*.nix` file, not only changed ones. That is why a stray unformatted file fails
`nix flake check` even when the change under test is elsewhere.

### The `verify` app

`nix run .#verify` runs the same four gates as a `writeShellApplication`, with the
real checks in place of the stubs, and accepts host and system filters:

```sh
nix run .#verify -- --host ASAHI
nix run .#verify -- --system aarch64-linux
nix run .#verify -- --hosts NIXPC,ASAHI --systems x86_64-linux
```

Host names are upper-cased for comparison, so lower case is accepted.

The real hardware gate is the interesting one. It evaluates
`nixosConfigurations.<host>.config.warnings`,
`…config.fileSystems."/".device` and `…config.nixpkgs.hostPlatform.system` with
`--impure`, then branches on whether the current system *is* the host's system:

- **native** — the warnings must be `[ ]`, the root device must **not** be the
  placeholder `/dev/disk/by-label/nixos`, and `hostPlatform` must equal the host's
  system. An empty warnings list is tolerated when
  `/etc/nixos/hardware-configuration.nix` exists, because `nix eval` can hit a
  `path:` permission error even though the hardware is there.
- **cross-machine** — a placeholder is *expected*, and an unavailable evaluation
  is reported as `SKIP` rather than a failure. The device must still be the
  placeholder if it answered at all.

So the gate is only meaningful where the hardware is: on CI, and on the other
host, it is a shape check.

The app also repeats an eval-purity gate that is stricter than the sandbox's: it
evaluates each host's `system.build.toplevel.drvPath` **without** `--impure`, then
asserts that `config.warnings` contains `placeholder`. A host that stops producing
the placeholder warning off-machine has lost the cross-machine branch, which is
exactly the regression that would make CI silently agree with a real machine.

## The CI split

`.github/workflows/ci.yml` runs two jobs with deliberately different purity.

**`Evaluate <HOST>`** is a matrix over `NIXPC` and `ASAHI` and is the **purity
gate**:

```sh
nix eval --accept-flake-config --raw ".#nixosConfigurations.$HOST.config.system.build.toplevel.drvPath"
```

No `--impure`. Runners have no `/etc/nixos` and no `/boot/vendorfw`, so
`hardwareFromMachine` takes the placeholder branch and ASAHI keeps its neutral
firmware defaults — the cross-machine evaluation mode the modules were built for.
The gate fails if any package reachable from a host config fetches without a hash:
Home Manager's `.manpath` evaluates every entry of `home.packages`, which is how
an impure `omp` package once broke both hosts (issue #173).

**`Flake check`** runs `nix flake check --accept-flake-config --impure` — the
sandboxed ladder above, where the hardware gate stubs itself out.

Both trigger on `**/*.nix`, `flake.lock` and `.github/workflows/**`, on pull
requests and on pushes to `main`.

`.github/workflows/quality.yml` is the formatting gate, and it is **not** the same
as `verify-fmt`: it uses a three-dot diff against the default branch's merge-base
to list changed `*.nix` files, keeps only paths that still exist in the checkout,
and runs `nixfmt --check` on just those. Three dots matter — a two-dot diff on a
long-lived stacked branch reports files that exist only on `main`, and
`nixfmt --check` crashes on a path missing from the checkout. A PR with no changed
Nix files prints a skip message rather than passing silently.

## The prose gate

`.github/workflows/ste-write.yml` lints the **title and body** of every pull
request and issue against Simplified Technical English. It concatenates
`title + body` into `prose.txt`, runs `.github/scripts/ste-lint.py` into
`report.json`, and enforces `total == 0`, signalling with
`::error::STE violations: N`.

- Bot-authored content (`*[bot]*`) short-circuits the job, because the
  update-flake-lock bot cannot rewrite its own body and GitHub does not run
  workflows on a PR an action opened anyway.
- The comment lifecycle is an upsert: a `<!-- ste-lint -->` comment is created or
  updated on failure and deleted on pass, so there is one comment per PR.
- Run it locally before pushing: `python3 .github/scripts/ste-lint.py < draft.md`.

## Which rung for which change

- A comment or a header edit: parse, then `verify-fmt` if you changed a `*.nix`.
- A new option value in a host: parse, then a targeted eval of that option.
- A new feature module: parse, `git add -N` (or the module is invisible), then a
  host eval that proves the import resolves.
- A prebuilt binary, wrapper or extension: the ladder cannot see it — use the
  subsystem probes in `/openwiki/testing/subsystem-probes.md`.
- Anything before a deploy: `nix run .#verify -- --host <HOST>` on the machine,
  which is the only place the hardware gate is real.
