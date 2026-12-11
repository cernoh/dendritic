# CodeGraph bundle — Tersio's CodeGraph runtime, fetched from npm and made
# runnable on NixOS.
#
# Why this exists: Tersio installs CodeGraph itself, at runtime, into
# `~/.tersio/codegraph/bundles/` (`extensions/codegraph/install.ts`). That
# install cannot succeed on NixOS, and it fails loudly on every pi session with
#
#   Warning: CodeGraph installation failed: Command failed:
#     …/bundles/.codegraph-XXXX/node --liftoff-only -e const fs = require('node:fs');
#
# for two reasons, both in the upstream package `@colbymchenry/codegraph-<target>`:
#
# 1. It ships its own Node runtime (`node`, ~121 MiB) that is a plain glibc
#    binary with `[Requesting program interpreter: /lib64/ld-linux-x86-64.so.2]`.
#    On NixOS that path is `stub-ld`, which refuses every generic-linux binary
#    ("Could not start dynamically linked executable"), and `libstdc++.so.6`
#    is missing anyway. Tersio's smoke check (`verifyBundle`) execs exactly
#    that binary, so the install aborts and its stage directory is deleted.
# 2. Nothing in the install is patchable in place: npm install → smoke check →
#    `fs.rename` happen inside one function call, with no hook between them.
#
# So the runtime is provisioned here instead. Tersio's own lookup
# (`resolveCodeGraphLibrary` → `newestBundledLibrary`) scans
# `<tersioHome>/codegraph/bundles/<target>[-<version>]` for `lib/dist/index.js`
# and takes the highest version; when it finds one it never attempts an
# install. A store copy symlinked into that directory is therefore a complete,
# offline, GC-safe substitute for the download — and the only way the bundled
# Node can be fixed, because a store path can be rewritten at build time.
#
# What the build does: unpack the npm tarball, then rewrite the two ELFs in it
# with `patchelf` the way `features/funes/_funes.pkg.nix` documents (explicit
# interpreter + rpath from stdenv attributes; `$NIX_DYNAMIC_LINKER` does not
# exist in a plain derivation and `$NIX_LDFLAGS` is not an rpath value):
#   - `node`         — interpreter + rpath (glibc, libstdc++, libgcc_s)
#   - `lib/kernel/codegraph-kernel.node` — rpath only (a shared object has no
#     interpreter; it needs libgcc_s, which its own rpath must supply because
#     `dlopen` resolution does not inherit the program's)
# The `installCheckPhase` then runs the SAME SDK smoke Tersio runs before it
# accepts a bundle (`_codegraph-smoke.cjs`), so a wrong tarball, a bad rewrite
# or a kernel addon that cannot load fails the build instead of a session.
#
# Strictly pinned. A CodeGraph bump is a pin edit here (both systems), and the
# artifact is pure, so it stays in the flake's eval gates. Tersio's own install
# path is deliberately left alone: it is unreachable while this bundle resolves,
# and it stays the fallback on hosts without this module (where a warning is the
# honest outcome).
#
# To bump: set `pinnedVersion`, then
#   nix store prefetch-file --json \
#     https://registry.npmjs.org/@colbymchenry/codegraph-linux-x64/-/codegraph-linux-x64-<v>.tgz
# and paste its `hash` below (same for `-linux-arm64`). Confirm with
# `nix build` — the smoke test is the real gate.
#
# `_` prefix: raw package definition — import-tree must not auto-import it as a
# flake-parts module; `pi-coding-agent/default.nix` callPackages it.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
}:
let
  pinnedVersion = "1.6.5";

  # npm distribution targets are `<platform>-<arch>` with npm's arch names
  # (`x64`/`arm64`), which is also the directory name Tersio looks for.
  pinnedSources = {
    "linux-x64" = {
      url = "https://registry.npmjs.org/@colbymchenry/codegraph-linux-x64/-/codegraph-linux-x64-${pinnedVersion}.tgz";
      hash = "sha256-YNlitpP0KZF0yBHmLkV+j9LhcxERbtMGZavsntVp31o=";
    };
    "linux-arm64" = {
      url = "https://registry.npmjs.org/@colbymchenry/codegraph-linux-arm64/-/codegraph-linux-arm64-${pinnedVersion}.tgz";
      hash = "sha256-sQtxcCcGwFtDssJuFHOdPbfXG/g0y5rnl3CRWSWmO8U=";
    };
  };

  platform = stdenv.hostPlatform;
  target = "${platform.parsed.kernel.name}-${if platform.isAarch64 then "arm64" else "x64"}";

  srcInfo =
    pinnedSources.${target}
      or (throw "codegraph bundle: no npm package for ${target}; upstream publishes linux-x64 and linux-arm64 only");

  libPath = lib.makeLibraryPath [
    stdenv.cc.libc
    (lib.getLib stdenv.cc.cc)
  ];
in
stdenv.mkDerivation {
  pname = "codegraph-bundle";
  version = pinnedVersion;

  src = fetchurl {
    inherit (srcInfo) url hash;
  };

  # The npm tarball's single top-level directory. Unpacked explicitly rather
  # than left to stdenv's detection, which would name the build tree `package`.
  sourceRoot = "package";

  nativeBuildInputs = [ patchelf ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -a ./. $out/
    # The tarball carries the modes, but the smoke check execs `node` and the
    # CLI wrapper is what `~/.local/bin/codegraph` symlinks to.
    chmod 0755 $out/node $out/bin/codegraph
    runHook postInstall
  '';

  # Node is 121 MiB and upstream already ships it stripped; a second pass is
  # pure cost, and stripping V8's own binary is not something to do on a hunch.
  dontStrip = true;

  # Runs at the start of fixupPhase, i.e. after installPhase. DO NOT add
  # `runHook preFixup` in this body — stdenv already runs the hook, and calling
  # it from inside itself recurses until the stack overflows (an undiagnosed
  # `signal 11` at the top of fixupPhase). See `_funes.pkg.nix`, which cost five
  # builds to learn that.
  preFixup = lib.optionalString platform.isLinux ''
    patchelf \
      --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
      --force-rpath \
      --set-rpath "${libPath}" \
      "$out/node"

    for addon in "$out"/lib/kernel/*.node; do
      patchelf --force-rpath --set-rpath "${libPath}" "$addon"
    done
  '';

  # The one gate that matters: the bundle must RUN, not merely unpack. A
  # stub-ld interpreter, a garbled rpath and a kernel addon that dlopen cannot
  # satisfy all look fine until something is executed.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    echo "codegraph bundle node: $($out/node --version)"
    smoke=$(mktemp -d)
    $out/node --liftoff-only ${./_codegraph-smoke.cjs} "$out/lib/dist/index.js" "$smoke"
    rm -rf "$smoke"
    runHook postInstallCheck
  '';

  # Tersio resolves `<tersioHome>/codegraph/bundles/<bundleDir>`; the name must
  # match its `<target>-<version>` convention or the copy is invisible.
  passthru.bundleDir = "${target}-${pinnedVersion}";

  meta = {
    description = "CodeGraph self-contained runtime bundle (prebuilt npm package, patched for NixOS)";
    homepage = "https://github.com/colbymchenry/codegraph";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
