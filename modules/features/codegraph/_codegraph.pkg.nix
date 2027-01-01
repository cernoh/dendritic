# codegraph bundle — CodeGraph's self-contained CLI and MCP server, fetched
# from npm and made runnable on NixOS.
#
# Why Nix-packaged, pinned here, and NOT the upstream installer copy at
# `~/.local/bin/codegraph`: the platform package carries its own Node runtime
# (`node`, ~121 MiB) built against `/lib64/ld-linux-x86-64.so.2` and without
# NixOS's `libstdc++.so.6`. A store derivation patches both ELFs with
# patchelf, puts the CLI on the system closure, and survives GC.
#
# What the build does: unpack the npm platform package, then rewrite:
#   - `node`                                  — interpreter + rpath
#   - `lib/kernel/codegraph-kernel.node`      — rpath only (a dlopen'd shared
#     object needs libgcc_s on its own rpath; it inherits no program rpath)
# The install check runs the SDK smoke, exercising indexAll() and the native
# kernel addon, so a wrong tarball or a bad rewrite fails the build.
#
# To bump: set `version`, then
#   nix store prefetch-file --json \
#     https://registry.npmjs.org/@colbymchenry/codegraph-linux-x64/-/codegraph-linux-x64-<v>.tgz
# (same for `-linux-arm64`) and paste its `hash` below. Confirm with
# `nix build` — the smoke test is the real gate.
#
# `_` prefix: raw package definition — import-tree must not auto-import it as
# a flake-parts module; codegraph/default.nix callPackages it.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
}:
let
  version = "1.6.7";

  sources = {
    "linux-x64" = {
      url = "https://registry.npmjs.org/@colbymchenry/codegraph-linux-x64/-/codegraph-linux-x64-${version}.tgz";
      hash = "sha256-YHe4fYL+z7wtT5su60pkZyLXxKhUAQFktaxJJ6M9hhw=";
    };
    "linux-arm64" = {
      url = "https://registry.npmjs.org/@colbymchenry/codegraph-linux-arm64/-/codegraph-linux-arm64-${version}.tgz";
      hash = "sha256-m8AcmZUsGM7mV1PFBinDT24/l/UU+ZNxigVziI0aMhA=";
    };
  };

  platform = stdenv.hostPlatform;
  target = "${platform.parsed.kernel.name}-${if platform.isAarch64 then "arm64" else "x64"}";

  srcInfo =
    sources.${target}
      or (throw "codegraph: no npm package for ${target}; upstream publishes linux-x64 and linux-arm64 only");

  libPath = lib.makeLibraryPath [
    stdenv.cc.libc
    (lib.getLib stdenv.cc.cc)
  ];
in
stdenv.mkDerivation {
  pname = "codegraph";
  inherit version;

  src = fetchurl {
    inherit (srcInfo) url hash;
  };

  sourceRoot = "package";

  nativeBuildInputs = [ patchelf ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -a ./. $out/
    chmod 0755 $out/node $out/bin/codegraph
    runHook postInstall
  '';

  # The bundled Node and the kernel addon are prebuilt binaries; stripping
  # V8's executable is pure cost and risks breaking it.
  dontStrip = true;

  # Runs at the start of fixupPhase, after installPhase. Never call
  # `runHook preFixup` from this body — stdenv already runs it and recursing
  # overflows the stack (the `signal 11` trap from features/funes).
  preFixup = ''
    patchelf \
      --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
      --force-rpath \
      --set-rpath "${libPath}" \
      "$out/node"

    for addon in "$out"/lib/kernel/*.node; do
      patchelf --force-rpath --set-rpath "${libPath}" "$addon"
    done
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR"
    echo "codegraph node: $($out/node --version)"
    smoke=$(mktemp -d)
    $out/node --liftoff-only ${./_codegraph-smoke.cjs} "$out/lib/dist/index.js" "$smoke"
    rm -rf "$smoke"
    got=$($out/bin/codegraph --version)
    case "$got" in
      *${version}*) ;;
      *)
        echo "codegraph: expected --version to report ${version}, got '$got'" >&2
        exit 1
        ;;
    esac
    runHook postInstallCheck
  '';

  meta = {
    description = "Local-first code intelligence MCP server and CLI, self-contained with its own Node runtime";
    homepage = "https://github.com/colbymchenry/codegraph";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "codegraph";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
