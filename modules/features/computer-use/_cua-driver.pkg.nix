# cua-driver package — pinned prebuilt release tarball from trycua/cua.
#
# Upstream distributes the Rust driver as per-platform tarballs as GitHub
# release assets (`cua-driver-rs-<version>-linux-<arch>.tar.gz`) and installs
# the same tarball through `curl https://cua.ai/driver/install.sh | sh`. The
# assets carry a generic glibc PT_INTERP (`/lib64/ld-linux-x86-64.so.2`), which
# NixOS cannot exec, so the derivation rewrites every ELF in the bundle onto
# the Nix glibc and the X11/xkbcommon libraries before installing it.
#
# Why Nix-packaged, pinned here, and NOT the npm `@amaster.ai/pi-computer-use`
# copy or the upstream installer at `~/.local/bin/cua-driver`: the npm copy
# lives inside pi's untracked npm tree (it disappears when that dependency is
# removed, leaving activation with nothing to patch), and an activation-copied
# `~/.local/share/cua-driver` binary names a store glibc that a rebuild + GC
# collects out from under it. A store derivation puts the driver in the
# generation closure with the interpreter/rpath baked in, and the profile's
# `cua-driver` symlink resolves by name. Currency is a pin bump here, never
# `cua-driver update --apply` (the store copy is read-only on purpose).
#
# The whole release dir goes in `$out/libexec/cua-driver`: the driver resolves
# `cua-cursor-theme` and `wayland-helper` relative to its own path, and the
# shared library and node runtime sit beside it. `$out/bin/cua-driver` is a
# symlink, never a wrapper script: the driver re-executes `/proc/self/exe` for
# `status`/`stop`, and on Linux `/proc/self/exe` resolves through the symlink
# to the real ELF so siblings still resolve from libexec.
#
# To bump: read `SHA256SUMS` from the matching
#   https://github.com/trycua/cua/releases/tag/cua-driver-rs-v<new>
# release, confirm each `linux-x86_64` / `linux-arm64` tarball with
#   nix store prefetch-file --json <url>
# and bump `version` and both hashes together. The `installCheckPhase` asserts
# the reported version, so a half-finished bump fails the build. The skill pack
# is a separate release asset (`cua-driver-rs-v<new>-skills.tar.gz`) vendored
# into features/opencode/home/skills/cua-driver; bump both with the same tag.
#
# `_` prefix: raw package definition — import-tree must not auto-import it as a
# flake-parts module; features/computer-use/default.nix callPackages it.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
  libX11,
  libXi,
  libxkbcommon,
  libXext,
  libXfixes,
  libXrender,
  libxcb,
  libXau,
  libXdmcp,
  libbsd,
  zlib,
}:
let
  version = "0.85.0";

  sources = {
    "x86_64-linux" = {
      arch = "x86_64";
      hash = "sha256-KONDLMF4EI0Xm8uVYR04zgKOS7mZxmSBs2DMcZn/F5M=";
    };
    "aarch64-linux" = {
      arch = "arm64";
      hash = "sha256-OSmTMywiqtwEGY5Pr4rX5SP9LvUiClGkmTQAOqY2vxo=";
    };
  };

  system = stdenv.hostPlatform.system;

  srcInfo =
    sources.${system}
      or (throw "cua-driver has no upstream release asset for ${system}; upstream publishes linux x86_64 and arm64 tarballs only");

  # The binaries' NEEDED set is libxkbcommon, libX11, libXi, libgcc_s, libdl,
  # libpthread, libm and libc; keep the X11/xkbcommon transitive deps in the
  # rpath too so the shared SDK library and node runtime load cleanly.
  rpath = lib.makeLibraryPath [
    stdenv.cc.libc
    (lib.getLib stdenv.cc.cc)
    libX11
    libXi
    libxkbcommon
    libXext
    libXfixes
    libXrender
    libxcb
    libXau
    libXdmcp
    libbsd
    zlib
  ];
in
stdenv.mkDerivation {
  pname = "cua-driver";
  inherit version;

  src = fetchurl {
    url = "https://github.com/trycua/cua/releases/download/cua-driver-rs-v${version}/cua-driver-rs-${version}-linux-${srcInfo.arch}.tar.gz";
    inherit (srcInfo) hash;
  };

  nativeBuildInputs = [ patchelf ];

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec" "$out/bin" "$out/share/doc/cua-driver"
    cp -a . "$out/libexec/cua-driver"
    chmod -R u+w "$out/libexec/cua-driver"

    while IFS= read -r -d "" f; do
      case "$(head -c 4 "$f" | od -An -tx1 | tr -d " \n")" in
        7f454c46)
          patchelf --force-rpath --set-rpath '${rpath}' "$f"
          if patchelf --print-interpreter "$f" >/dev/null 2>&1; then
            patchelf --set-interpreter '${stdenv.cc.bintools.dynamicLinker}' "$f"
          fi
          ;;
      esac
    done < <(find "$out/libexec/cua-driver" -type f -print0)

    ln -s "$out/libexec/cua-driver/cua-driver" "$out/bin/cua-driver"
    install -m 0444 "$out/libexec/cua-driver/LICENSE" "$out/share/doc/cua-driver/LICENSE"
    install -m 0444 "$out/libexec/cua-driver/THIRD_PARTY_NOTICES.md" "$out/share/doc/cua-driver/THIRD_PARTY_NOTICES.md"
    runHook postInstall
  '';

  # Upstream strips its release binaries; a second pass over ~70 MiB of ELF is
  # pure cost. Keep our explicit rpath intact rather than letting fixupPhase's
  # shrink-rpath trim the transitive library entries.
  dontStrip = true;
  dontPatchELF = true;

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR"
    got=$($out/bin/cua-driver --version)
    if [ "$got" != "cua-driver ${version}" ]; then
      echo "cua-driver: expected 'cua-driver ${version}', got '$got'" >&2
      exit 1
    fi
    runHook postInstallCheck
  '';

  meta = {
    description = "Cross-platform computer-use automation driver (prebuilt binary, pinned release)";
    homepage = "https://github.com/trycua/cua";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "cua-driver";
  };
}
