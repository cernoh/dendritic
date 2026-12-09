# openwiki package — the standalone OpenWiki CLI, built from the pinned npm
# tarball with a vendored production lockfile.
#
# Two surfaces, and this file is only one of them:
#
#   1. The Pi extension (`openwiki_*` tools inside a pi/pi-bolt session) is
#      owned by `features/pi-coding-agent` — it installs `npm:openwiki` into
#      pi's own npm tree (`home/agent/npm/package.json`), which is the
#      documented install path there. This derivation does not replace it;
#      it packages the same upstream version's *standalone CLI*
#      (`dist/cli/cli.js`, the `openwiki` bin), which otherwise exists only
#      as an unlinked `node_modules/.bin` entry inside that tree and is on
#      no PATH (`which openwiki` fails on a stock checkout).
#   2. The standalone CLI runs the DeepAgents documentation agent itself
#      (`openwiki --init` provider wizard, `~/.openwiki`). That wizard is
#      interactive and user-run — nothing here or in activation may run it,
#      the same reason `features/funes` never runs `funes add`.
#
# Why not `buildNpmPackage` straight from the tarball: the npm tarball
# ships no lockfile (upstream develops against `pnpm-lock.yaml` in git and
# publishes a built `dist/`), and `buildNpmPackage`'s `npmDepsHash` FOD is
# derived from the lockfile *in src*. So the lockfile is generated once,
# from the tarball's production deps only, and vendored beside this file
# (`_openwiki.package.json` with `devDependencies`/`scripts` stripped —
# the lock's root entry must match it — plus `_openwiki.package-lock.json`).
# Two derivations, the `herdr-web-ui` shape:
#
#   1. `openwiki-node-modules` is a fixed-output derivation. It injects the
#      vendored pair over the tarball's `package.json` and runs
#      `npm ci --omit=dev` against the registry, once. The recursive hash
#      is the lock on the tree, so a rebuild is offline and deterministic.
#      `--allow-scripts=better-sqlite3` is load-bearing: current npm skips
#      install scripts by policy ("not yet covered"), which leaves the one
#      native dependency — better-sqlite3, pulled in transitively by
#      `@langchain/langgraph-checkpoint-sqlite` — without its `.node`
#      addon, and the CLI dies the first time it opens its sqlite state.
#      (The pi tree hit the identical trap; see
#      `pi-coding-agent/home/agent/AGENTS.md`.) The addon is then rebuilt
#      unconditionally with node-gyp (`python3`/`gnumake`/`gcc` inputs):
#      prebuild-install's GitHub download is flaky in a sandbox, and either
#      source of nondeterminism — a downloaded prebuilt one run, a compiled
#      one the next — would move the FOD hash between rebuilds. The rebuild
#      is cleaned down to the stripped `.node` (no rpath, no build-tree
#      files) so the FOD output references no store path.
#   2. `openwiki` copies the tarball's published fileset (`dist/`,
#      `integrations/`, `skills/`, README, LICENSE, package.json — the
#      `files` list) plus that `node_modules`, `patchelf`s the native
#      addons onto the Nix library path, and wraps the CLI entry with the
#      store node. No build step: upstream publishes `dist/` compiled.
#
# The FOD hash is the tree npm resolves for the architecture it is taken
# on (better-sqlite3's prebuilt/compiled addon differs per arch), so it is
# taken on x86_64-linux — the same constraint as `herdr-web-ui`, and the
# reason this feature is NIXPC-only rather than a hash to chase.
#
# To bump: set `pinnedVersion`, refresh the tarball hash with
# `nix store prefetch-file --json https://registry.npmjs.org/openwiki/-/openwiki-<v>.tgz`,
# regenerate the vendored pair from the new tarball's `package.json`
# (strip `devDependencies`/`scripts`, then
# `npm install --package-lock-only --ignore-scripts --omit=dev`), rebuild
# and paste the FOD hash the mismatch error reports — then bump the pi
# tree's `npm:openwiki` range in the same commit, so the CLI and the Pi
# extension stay one version.
#
# `_` prefix: data sibling, imported explicitly by `default.nix`.
{
  lib,
  stdenv,
  fetchurl,
  cacert,
  nodejs_24,
  python3,
  gnumake,
  gcc,
  perl,
  makeWrapper,
  patchelf,
}:
let
  pinnedVersion = "0.9.0";
  version = pinnedVersion;

  src = fetchurl {
    url = "https://registry.npmjs.org/openwiki/-/openwiki-${pinnedVersion}.tgz";
    hash = "sha256-hZHU7NQzENChEDTGJFz0EXO65i5W/HiLlAc3ANcPPTI=";
  };

  # The one derivation that touches the registry. `recursive` hash mode
  # covers the whole `node_modules` tree; `npm ci` against the vendored
  # lockfile is what makes the output depend on that lock, not on whatever
  # the registry serves on rebuild day.
  nodeModules = stdenv.mkDerivation {
    pname = "openwiki-node-modules";
    inherit version src;

    # node-gyp fallback toolchain for better-sqlite3 (see header). The
    # primary path is its prebuilt binary, fetched by `prebuild-install`.
    nativeBuildInputs = [
      nodejs_24
      python3
      gnumake
      gcc
      patchelf
      perl
    ];

    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = "sha256-L5R/hl9BQuS8JYCrDJe9rypJ9gQemK5G5V1A2GxNsUY=";

    # `fixupPhase` rewrites shebangs to absolute store paths, and an FOD
    # output may not reference any store path. Nothing in `node_modules`
    # is executed from here — the consumer copies the tree and the wrapper
    # calls the store node on `dist/cli/cli.js` — so the patching is
    # skipped rather than made idempotent (herdr-web-ui's reasoning).
    dontFixup = true;

    buildPhase = ''
      runHook preBuild
      # A build sandbox has no writable HOME, and npm writes cache below it.
      export HOME=$TMPDIR
      export npm_config_cache=$TMPDIR/npm-cache
      # A build sandbox has no /etc/ssl/certs, so registry TLS fails with
      # UNABLE_TO_GET_ISSUER_CERT_LOCALLY; point node at the nixpkgs bundle.
      export NODE_EXTRA_CA_CERTS=${cacert}/etc/ssl/certs/ca-bundle.crt
      # The tarball ships no lockfile; the vendored production pair is the
      # lock and must land before `npm ci` reads either file.
      cp ${./_openwiki.package.json} package.json
      cp ${./_openwiki.package-lock.json} package-lock.json
      # npm rejects `--allow-scripts` on the command line for project-scoped
      # installs ("Add the entries to the allowScripts field in package.json,
      # or to .npmrc, instead") — .npmrc is the seam that leaves the vendored
      # package.json a faithful copy of upstream's production metadata.
      printf 'allow-scripts=better-sqlite3\n' > .npmrc
      npm ci --omit=dev --no-audit --no-fund
      # Force one path to the addon, whichever way the install script went:
      # prebuild-install's GitHub download is not reliable in a sandbox, and
      # a locally compiled addon embeds build-tree store paths (rpath to the
      # gcc lib, DWARF header paths, node-gyp Makefiles) that a fixed-output
      # derivation may not reference. So rebuild better-sqlite3 against the
      # store node, then clean the output down to the stripped .node alone:
      # rpath removed (the consumer patchelfs it onto the Nix library path),
      # intermediates and build-tree files deleted.
      (cd node_modules/better-sqlite3 && \
        ${lib.getExe nodejs_24} ${nodejs_24}/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js \
          rebuild --release --nodedir=${nodejs_24})
      rm -rf node_modules/better-sqlite3/prebuilds \
        node_modules/better-sqlite3/build/Release/obj.target \
        node_modules/better-sqlite3/build/Release/test_extension.node
      find node_modules/better-sqlite3/build -type f ! -name '*.node' -delete
      find node_modules -name '*.node' -exec strip {} +
      # `--remove-rpath` drops the DT_RUNPATH entry but the old string stays
      # in .dynstr slack, and Nix's FOD reference check is a byte scan — so
      # scrub same-length X's over any remaining /nix/store/… bytes in the
      # addons (dead slack at this point; the consumer patchelfs a real
      # rpath back on). The grep assertion makes a residue fail loudly here
      # rather than as a reference error with no file named.
      find node_modules -name '*.node' -exec patchelf --remove-rpath {} +
      find node_modules -name '*.node' -exec perl -i -0777 -pe \
        's{/nix/store/[0-9a-z]+-[A-Za-z0-9._+-]*} { "X" x length($&) }ge' {} +
      ! grep -rq "/nix/store" node_modules
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r node_modules $out/
      runHook postInstall
    '';

    meta = {
      description = "Locked production dependency tree for openwiki";
      homepage = "https://github.com/langchain-ai/openwiki";
    };
  };

  # Native addons from the FOD (better-sqlite3's prebuilt binary is a
  # generic-glibc ELF) get the Nix interpreter treatment on the .so side:
  # rpath only, from stdenv attributes — `$NIX_DYNAMIC_LINKER` does not
  # exist in a plain derivation's environment (`features/funes`).
  libPath = lib.makeLibraryPath [
    stdenv.cc.libc
    (lib.getLib stdenv.cc.cc)
  ];
in
stdenv.mkDerivation {
  pname = "openwiki";
  inherit version src;

  nativeBuildInputs = [
    makeWrapper
    patchelf
  ];

  sourceRoot = "package";

  installPhase = ''
    runHook preInstall

    # The published fileset, kept in the package-tree shape the CLI expects:
    # `dist/cli/cli.js` resolves its imports and `node_modules` relative to
    # itself, so the tree under lib/node_modules/openwiki is the npm layout.
    mkdir -p $out/lib/node_modules/openwiki
    cp -r dist integrations skills README.md LICENSE package.json \
      $out/lib/node_modules/openwiki/
    cp -r ${nodeModules}/node_modules $out/lib/node_modules/openwiki/node_modules

    # The FOD tree is a read-only store copy and `patchelf` must open its
    # targets for writing, so make the copy writable first.
    chmod -R u+w $out/lib/node_modules/openwiki/node_modules
    find $out/lib/node_modules/openwiki/node_modules -name '*.node' | while read -r addon; do
      patchelf --force-rpath --set-rpath "${libPath}" "$addon"
    done

    # Upstream's bin entry is a `#!/usr/bin/env node` script; run it through
    # the store node explicitly (engines: node >=22.22.0), the herdr-web
    # launcher shape, so no PATH node is assumed.
    makeWrapper ${lib.getExe nodejs_24} $out/bin/openwiki \
      --add-flags $out/lib/node_modules/openwiki/dist/cli/cli.js

    runHook postInstall
  '';

  # Two proofs, because each catches a different silent failure: the
  # non-TUI `integrations list` shows the CLI entry, its module graph and
  # its config discovery all load headlessly (bare `--help` launches the
  # Ink TUI and dies on raw-mode stdin — and a `| head` pipe would mask
  # that by exiting 0), and opening an in-memory better-sqlite3 database
  # proves the one native addon whose install script npm's policy
  # otherwise skips actually landed. Starting a real generation is not a
  # check — it needs a provider credential and a TTY wizard, neither of
  # which a build sandbox has. HOME is pinned to $TMPDIR because the
  # integrations discovery refuses symlinked config destinations, which a
  # developer's real HOME is full of.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME=$TMPDIR
    TERM=dumb $out/bin/openwiki integrations list </dev/null
    cd $out/lib/node_modules/openwiki
    ${lib.getExe nodejs_24} -e '
      const Database = require("better-sqlite3");
      const db = new Database(":memory:");
      db.exec("CREATE TABLE t (x INTEGER)");
      console.log("better-sqlite3 loaded");
    '
    runHook postInstallCheck
  '';

  meta = {
    description = "CLI that generates and maintains an OpenWiki for a codebase";
    homepage = "https://github.com/langchain-ai/openwiki";
    license = lib.licenses.mit;
    mainProgram = "openwiki";
    # The FOD hash is the x86_64 tree (see header); NIXPC only.
    platforms = [ "x86_64-linux" ];
  };
}
