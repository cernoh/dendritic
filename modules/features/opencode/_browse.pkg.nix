# browse package — prebuilt binary from the Anomaly release service.
#
# Upstream (`anomalyco/browse`) distributes `browse` as a generic-linux
# tarball per platform (`opencode-browse-linux-<arch>-<version>.tgz`,
# containing `package/bin/browse` plus LICENSE/package.json). We fetch the
# matching tarball for the current system directly — no Rust build.
#
# Why Nix-packaged, pinned here, and NOT the upstream installer copy at
# `~/.local/bin/browse`: the installer's binary carries the generic
# PT_INTERP (`/lib64/ld-linux-x86-64.so.2`, which does not exist on NixOS),
# so direct exec dies with exit 127 ("NixOS cannot run dynamically linked
# executables") and the MCP server shows failed/closed. It only runs under
# `steam-run`. Patching that copy in place is not a fix either: the
# rewritten interpreter/rpath name a store glibc that a rebuild + GC can
# collect out from under it, and upstream's self-updater replaces the file
# with a fresh generic copy on its own schedule — both are exactly how
# browse kept getting "knocked offline with a nix rebuild". A store
# derivation makes the binary part of the closure: it cannot be collected
# while the generation lives, and `OPENCODE_BROWSER_AUTO_UPDATE=off` (set
# in home/opencode.json) stops it ever self-replacing. Currency is a pin
# bump here, never a self-update.
#
# To bump: read the manifest at
#   https://anoma.ly/release/browse/cli/stable.json
# and take the new `version` plus, together, each linux target's `url`
# (its path embeds the hex sha256) and `sha256`. Re-derive the SRI hashes
# yourself with `nix store prefetch-file <url>` per architecture — do not
# transcribe the hex by hand. The `installCheckPhase` asserts the reported
# version, so a half-finished bump (version moved, hashes not) fails the
# build loudly instead of shipping a silently wrong binary.
#
# Linux note: the binary is a plain Rust ELF whose NEEDED set is exactly
# libc/libm/libpthread/libdl (the latter two folded into libc on modern
# glibc) plus libgcc_s — verified against the 0.4.0 x86_64 asset. An
# explicit INTERP/RPATH rewrite onto the Nix glibc is therefore all it
# takes; no loader wrapper, no LD_LIBRARY_PATH dependence, so relay
# children spawned under systemd-run inherit a working binary with no
# environment carried over. The rewrite belongs in `preFixup`, not
# `patchPhase`: patchPhase runs before installPhase, so
# `$out/bin/browse` does not exist yet and patchelf would fail with
# "No such file or directory". The interpreter and rpath come from
# stdenv's explicit attributes, NOT from $NIX_DYNAMIC_LINKER/$NIX_LDFLAGS
# (both traps in a plain mkDerivation with no buildInputs — see
# features/funes/_funes.pkg.nix for the full post-mortem).
#
# `_` prefix: raw package definition — import-tree must not auto-import it
# as a flake-parts module; features/opencode/default.nix callPackages it.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
}:
let
  version = "0.4.0";

  sources = {
    "x86_64-linux" = {
      url = "https://anoma.ly/release/browse/files/7f9b4266a85428114c9a405f7c53eab159f2c5930c816fbfdbbf5a8f9d521986/opencode-browse-linux-x64-${version}.tgz";
      hash = "sha256-f5tCZqhUKBFMmkBffFPqsVnyxZMMgW+/279aj51SGYY=";
    };
    "aarch64-linux" = {
      url = "https://anoma.ly/release/browse/files/095652f9325b69011441b0d61b330462ba75ef48ca343742234636fddc386192/opencode-browse-linux-arm64-${version}.tgz";
      hash = "sha256-CVZS+TJbaQEUQbDWGzMEYrp170jKNDdCI0Y2/dw4YZI=";
    };
  };

  system = stdenv.hostPlatform.system;

  srcInfo =
    sources.${system}
      or (throw "browse has no upstream release asset for ${system}; upstream publishes linux-x64 and linux-arm64 (glibc) tarballs only");
in
stdenv.mkDerivation {
  pname = "browse";
  inherit version;

  src = fetchurl {
    inherit (srcInfo) url hash;
  };

  # The tarball unpacks to a single `package/` directory holding
  # bin/browse, LICENSE and package.json.
  sourceRoot = "package";

  nativeBuildInputs = [ patchelf ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bin/browse $out/bin/browse
    install -Dm444 LICENSE $out/share/doc/browse/LICENSE
    runHook postInstall
  '';

  # Runs at the START of fixupPhase, after installPhase, so
  # $out/bin/browse already exists. DO NOT add `runHook preFixup` to this
  # body: preFixup is a hook stdenv already runs from inside fixupPhase,
  # and calling it from inside itself recurses to a segfault with no
  # diagnostic (see features/funes/_funes.pkg.nix). stdenv.cc.libc supplies
  # libc/libm, (lib.getLib stdenv.cc.cc) supplies libgcc_s — together the
  # complete NEEDED set. Linux-only by construction (both pinned sources
  # are linux), so no platform gate is needed.
  preFixup = ''
    patchelf \
      --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
      --force-rpath \
      --set-rpath "${
        lib.makeLibraryPath [
          stdenv.cc.libc
          (lib.getLib stdenv.cc.cc)
        ]
      }" \
      "$out/bin/browse"
  '';

  # Catches a wrong asset, a bad patchelf rewrite, or an interpreter that
  # cannot resolve — all three produce a binary that parses and links but
  # dies on first exec with 127. This is the check that keeps the
  # "knocked offline" failure class from ever shipping silently again.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR"
    got=$($out/bin/browse --version)
    case "$got" in
      *${version}*) ;;
      *)
        echo "browse: expected --version to report ${version}, got '$got'" >&2
        exit 1
        ;;
    esac
    runHook postInstallCheck
  '';

  meta = {
    description = "Browser automation MCP server driving your real browser through its extension (prebuilt binary, pinned release)";
    homepage = "https://github.com/anomalyco/browse";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "browse";
  };
}
