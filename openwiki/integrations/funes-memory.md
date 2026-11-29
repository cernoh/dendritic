---
type: integration
title: funes memory
description: The pinned prebuilt funes binary that indexes past agent sessions into one memory, the packaging facts that decide whether it runs (interpreter rewrite in preFixup, installCheckPhase), and the two companion tools and scanner shim the push path cannot work without.
tags: [nix, funes, agent-memory, packaging, patchelf, trufflehog]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-a4c5d9c1780ce7842ba79fc6
    resource: repo://modules/features/AGENTS.md
  - id: openwiki-source-6fa04b5857d0cc7aa1737d6a
    resource: repo://modules/features/funes/_funes.pkg.nix
  - id: openwiki-source-fbfd103eeaabbdecc5be2d0f
    resource: repo://modules/features/funes/AGENTS.md
  - id: openwiki-source-42b320499e75dd7d9f7c3ec4
    resource: repo://modules/features/funes/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# funes memory

`funes` indexes past AI agent sessions into one local memory and serves it back as
MCP tools, so an agent can reach its own prior decisions mid-task. It is not in
nixpkgs: the flake fetches the upstream prebuilt release asset and wraps it into a
feature that also ships the two companions the publish path requires.

The feature is two files. `_funes.pkg.nix` is the derivation (the `_` prefix keeps
`import-tree` from reading it as a module); `default.nix` is the overlay, the NixOS
module, and the `perSystem` package/app. `attrs/programming` imports
`self.nixosModules.funes`, so both hosts get it.

## The package: a prebuilt Rust ELF that patches cleanly

`pinnedVersion` and a `pinnedSources` table of `{ url, hash }` per system are the
whole pin. Assets come from
`huggingface.co/buckets/huggingface/funes/resolve/v<pinnedVersion>/funes-<system>`
and upstream ships exactly three: `x86_64-linux`, `aarch64-linux`,
`aarch64-darwin`. `x86_64-darwin` throws on purpose, because neither host is
Darwin.

Building the crate instead would mean linking `lance`/`lance-index`
(DataFusion + arrow 58) with `faer`, `tokenizers`, `safetensors` and the Xet
client, plus `vendored-openssl` for the aarch64 cross-build. The release asset is
upstream's supported distribution channel, so the flake fetches it. The fetch must
stay hashed: an unhashed fetch breaks the pure host eval gates.

Unlike omp's Bun binary, this one is a plain Rust ELF — `readelf -d` reports
NEEDED for exactly `libc.so.6`, `libm.so.6`, `libgcc_s.so.1` and the loader, with
a max symbol version of GLIBC_2.35 — so an explicit interpreter/rpath rewrite is
all it takes.

### The rewrite must be `preFixup`, not a phase

nixpkgs does not set the interpreter for a prebuilt binary. `fixupPhase` has no
interpreter handling, and the only patchelf setup hook in nixpkgs only runs
`patchelf --shrink-rpath`. Normally `--set-interpreter` happens at link time
through the cc wrapper's `-dynamic-linker`, which never runs here. Omitting it
leaves `/lib64/ld-linux-x86-64.so.2`, which does not exist on NixOS, and every exec
fails with `cannot execute: required file not found`.

`preFixup` is the right hook because the phase order is unpack, patch, configure,
build, install, fixup, installCheck — so it runs *after* `installPhase` and
`$out/bin/funes` exists. A `patchPhase` rewrite would fail with `No such file or
directory` because the binary has not been installed yet.

**A hook must never call its own name.** stdenv already runs `preFixup` through
`runHook preFixup` inside `fixupPhase`, so a `runHook preFixup` inside the
`preFixup` body recurses until the stack overflows, surfacing as
`builder failed due to signal 11 (Segmentation fault)` at the top of `fixupPhase`
with no diagnostic and no output from the body at all — indistinguishable from a
segfaulting patchelf. `installPhase` legitimately calls `runHook preInstall`,
because a *phase* may invoke its own pre/post hooks; a *hook* may not invoke its
own name.

The interpreter and rpath come from stdenv's explicit attributes:

```nix
--set-interpreter "${stdenv.cc.bintools.dynamicLinker}"
--set-rpath "${lib.makeLibraryPath [ stdenv.cc.libc (lib.getLib stdenv.cc.cc) ]}"
```

`$NIX_DYNAMIC_LINKER` and `$NIX_LDFLAGS` are both traps in a `mkDerivation` with
no `buildInputs`: the first is **empty** (it exists only inside the cc-wrapper),
and the second is merely `-rpath $out/lib`, which hands patchelf a literal string
beginning with `-rpath ` and segfaults it instead of reporting a clean error.
`nativeBuildInputs = [ patchelf ]` deliberately pins a known patchelf rather than
whatever stdenv resolves.

`dontStrip = true` because the release is already built with `strip = symbols`, and
a second pass over ~216 MiB is pure cost.

### `installCheckPhase` is what makes the failure a build failure

```nix
doInstallCheck = true;
installCheckPhase = ''
  runHook preInstallCheck
  got=$($out/bin/funes --version)
  if [ "$got" != "funes ${pinnedVersion}" ]; then … exit 1; fi
  runHook postInstallCheck
'';
```

The first attempt at this package built successfully and produced a binary that
linked fine and died on every exec. Only the version assertion turned that into a
build failure. It catches three distinct faults at once: a wrong asset, a broken
patchelf rewrite, and an interpreter that cannot resolve. `pinnedVersion` and the
assertion must agree, so a half-finished bump fails loudly.

The closure is ~216 MiB per architecture — the embedding and rerank stacks. It is
a fetch rather than a build, but it is not a small store path. Currency is a pin
bump, not an activation fetch: a stale-but-working memory index is cheaper than a
binary moving under a live integration.

## The two companions the push path cannot work without

`environment.systemPackages` carries three entries, not one:

```nix
self.packages.${pkgs.stdenv.hostPlatform.system}.funes
pkgs.python3Packages.huggingface-hub   # provides `hf`
pkgs.trufflehog
```

`hf` is the only supported way to get a Hub token where funes reads it. funes
resolves the token as `$HF_TOKEN`, then `$HF_TOKEN_PATH`, then
`$XDG_CACHE_HOME/huggingface/token` (`~/.cache/huggingface/token`) — and that last
path is exactly what `hf auth login` writes. Without `hf` on `PATH`, `funes add
pi` prints "staying local" and there is nothing to run.

`trufflehog` is a gate, not a nicety. `funes push` refuses to publish unscanned:
it resolves the scanner from `$FUNES_TRUFFLEHOG`, then `$PATH`, then Homebrew and
a fixed directory list, and on a miss aborts with `The secret scan is mandatory -
refusing to proceed unscanned` before writing a single chunk. Sessions are raw
transcripts, so a token pasted into a chat becomes a published chunk unless a
scanner gates the push. There is no in-binary fallback and no flag to skip it.

All three are `systemPackages` rather than a home profile because the funes MCP
server is spawned by whichever agent is running, and that agent may be a
system-level one.

### The scanner shim, and why the shim and not a patched package

funes hard-codes its scanner argv in `src/scan.rs`:

```
filesystem <dir> --json --no-verification --no-update --fail --fail-on-scan-errors
  --results=verified,unknown,unverified
```

nixpkgs' `trufflehog` is a wrapper shell script whose only job is to inject its own
`--no-update` so the Go binary does not phone home for a version check. Both halves
then pass the flag, and trufflehog's kingpin parser rejects a repeated one:

```
trufflehog: error: flag 'no-update' cannot be repeated, try --help
```

funes treats any non-zero exit as a scanner failure and refuses the whole run, so
**every** scan-gated operation dies — `funes index` as much as `funes push`. It is
a Nix-packaging collision, never a secret in the sessions.

`trufflehog-funes` is a `writeShellApplication` that drops `--no-update` and
`--no-no-update` from the argv and execs the real wrapper through
`runtimeInputs`, so exactly one flag survives:

```sh
args=()
for arg in "$@"; do
  case "$arg" in
    --no-update | --no-no-update) ;;
    *) args+=("$arg") ;;
  esac
done
exec trufflehog "''${args[@]}"
```

It goes in `environment.variables.FUNES_TRUFFLEHOG` rather than in a home profile,
for the same system-level reason as the binary, and rather than as a patched
`pkgs.trufflehog` because:

- `$FUNES_TRUFFLEHOG` is funes' own documented **first** resolution step — the
  seam its resolution order was built for.
- an `overrideAttrs` would mean a rebuilt Go derivation and a forked nixpkgs
  package, and a human typing `trufflehog` would get the fork too.
- patching the flag out of the scanner's argv instead would silently re-enable the
  network version check on every scan.

Drop the shim only once upstream funes stops passing the flag itself. Until then
removing it re-breaks indexing.

## What the flake deliberately does not do

**`funes add <agent>` is never run.** Two independent reasons, and both must keep
holding:

1. It is interactive — it asks before the first index and offers to create a Hub
   dataset, and refuses to run unattended off a terminal.
2. It writes into pi's config, and `~/.pi/agent` is an out-of-store symlink to
   `modules/features/pi-coding-agent/home/agent`, whose `settings.json` is tracked
   in git. Registering the MCP server from outside the flake would edit a
   git-owned file that the next switch reverts.

**No token is ever materialised by the flake.** `hf auth login` writes into
`$HOME/.cache/huggingface/token` and funes keeps its state under `~/.funes/`, both
outside the checkout. Nothing in this feature may put a token into the Nix store, a
`home.file`, or an `environment.variables` default.

**No `<org>/<repo>` name is supplied.** Publishing means re-running
`funes add pi <org>/<repo>` or `funes push <org>/<repo>` by hand.

The one-time setup is therefore the user's, in a real terminal: `hf auth login`,
then `funes add pi`. `funes status` afterwards reports whether recall is reading
the local memory and how much this host has yet to push. A `funes push` before
both steps is expected to fail — first on the missing scanner (which the flake
fixes), then on the missing token (which it cannot).

## Verifying a bump

Bump recipe: read `SHA256SUMS` from the new release's
`resolve/v<new>/SHA256SUMS`, convert each hex digest with
`printf %s <hex> | xxd -r -p | base64`, bump `pinnedVersion`, and confirm with
`nix store prefetch-file --json <url>` whose `hash` field is the SRI.

Behavioural proof that the binary landed and runs:

```sh
nix build --no-link --print-out-paths .#packages.x86_64-linux.funes
ls "$OUT/bin" && "$OUT/bin/funes" --version
```

Scanner-flag proof — the check that would have caught the collision — runs funes'
*own* argv through the evaluated shim and requires exit 0:

```sh
FUNES_TRUFFLEHOG=$(nix eval --impure --raw \
  .#nixosConfigurations.NIXPC.config.environment.variables.FUNES_TRUFFLEHOG) \
  funes index
```

It must get past `scanning N chunk(s) for secrets` and finish. The failure it
replaces is the pair `trufflehog exited abnormally (Some(1))` plus
`flag 'no-update' cannot be repeated`.

One flake-evaluation caveat that bites every check above: a live pi messaging
broker leaves a `broker.sock` in the working tree, and a path-based
`builtins.getFlake "<repo>"` fails with `file '…/broker.sock' has an unsupported
type`. Use `git+file:///home/davr/.config/dendritic`, which copies only tracked
files. A new file also has to be `git add`-ed before any `nix eval`, or the
tracked import site fails with `undefined variable`.
