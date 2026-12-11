# hoard package — the client binaries from rleeon/hoard's pinned release tarball.
#
# The `hoard` in nixpkgs is a DIFFERENT program (Hyde46's command organiser).
# This derivation is [rleeon/hoard](https://github.com/rleeon/hoard), the game
# save backup and sync system, and is deliberately not published as an overlay:
# that would shadow the nixpkgs attribute with an unrelated tool.
#
# Upstream's Linux tarball ships four standalone binaries (`hoard`, `hoardd`,
# `hoard-server`, `hoard-admin`) plus docs, and the same release publishes a
# Tauri desktop AppImage per Linux arch. This feature installs the two client
# binaries and the GUI (`hoard-desktop`, with its bundled .desktop entry and
# icons), but not the server/admin tools.
# Building from source means compiling the whole Tauri/Svelte workspace even
# for the headless client, so the supported release assets are fetched instead.
# The pin is pure — an activation-time fetch would break the flake's pure eval
# gates — and currency is a pin bump, not a check for "latest".
#
# The binaries are ordinary Rust ELFs, but they are linked against libdbus and
# carry a generic Linux PT_INTERP. Both need an explicit rewrite onto the Nix
# loader and rpath; without it they exec-fail with the stub-ld message or
# "libdbus-1.so.3: cannot open shared object file". The installCheck below is
# what turns either failure into a build failure (a bad ELF can link and parse
# yet die on first exec). The AppImage is deliberately NOT patched: its ELF
# payload is an embedded squashfs, and `appimage-run` extracts it into the
# user's cache and runs `AppRun` inside an FHS sandbox, so neither patchelf nor
# a host FUSE module/setuid helper is needed.
#
# To bump: download both `hoard-<version>-linux-{x86_64,aarch64}.tar.gz` and
# both `hoard-desktop-<version>-linux-{x86_64,aarch64}.AppImage` files from the
# new release, verify against upstream's `.sha256` sidecars, convert each hex
# digest with `nix hash convert --hash-algo sha256 --to sri <hex>`, and update
# `pinnedVersion` and all four hashes together. The installCheck assertion uses
# the same version string, so a half-finished bump fails loudly.
#
# `_` prefix: raw package definition, skipped by import-tree and called from
# features/hoard/default.nix.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
  makeWrapper,
  appimage-run,
  dbus,
}:
let
  pinnedVersion = "1.3.0";

  # SRI of the upstream release tarballs, verified against their .sha256 files.
  hashes = {
    "x86_64-linux" = "sha256-gLO17mMqQabfMiaaKVxEzcxr9hFDv0TLeAZYGrD+7nA=";
    "aarch64-linux" = "sha256-XHuTYsBwsAcZiL+qlw04FXi/4W3jngikArMJ/YP8WhQ=";
  };

  # SRI of the desktop AppImages from the same release, verified against their
  # own .sha256 sidecars. Different asset, different hash — never reuse the
  # tarball hash here.
  appImageHashes = {
    "x86_64-linux" = "sha256-Y/FqwtDTEPE204Ri+0iOrISmVUDODYu59CnHLkui1r0=";
    "aarch64-linux" = "sha256-NU3K/LoXlQRznKqzjmdrHGbxra8qJWCiQItL43o2eSI=";
  };

  system = stdenv.hostPlatform.system;
  arch = lib.head (lib.splitString "-" system);

  unsupported = throw "hoard has no upstream release assets for ${system}; upstream publishes x86_64-linux and aarch64-linux only";
  hash = hashes.${system} or unsupported;
  appImageHash = appImageHashes.${system} or unsupported;

  # Upstream's asset names use the CPU alone (x86_64), not the Nix system
  # triple (x86_64-linux).
  topDir = "hoard-${pinnedVersion}-linux-${arch}";
  appImageName = "hoard-desktop-${pinnedVersion}-linux-${arch}.AppImage";
  binaries = [
    "hoard"
    "hoardd"
  ];

  rpath = lib.makeLibraryPath [
    stdenv.cc.libc
    (lib.getLib stdenv.cc.cc)
    (lib.getLib dbus)
  ];
in
stdenv.mkDerivation {
  pname = "hoard";
  version = pinnedVersion;

  src = fetchurl {
    url = "https://github.com/rleeon/hoard/releases/download/v${pinnedVersion}/${topDir}.tar.gz";
    inherit hash;
  };

  appImage = fetchurl {
    url = "https://github.com/rleeon/hoard/releases/download/v${pinnedVersion}/${appImageName}";
    hash = appImageHash;
  };

  dontUnpack = true;

  nativeBuildInputs = [
    patchelf
    makeWrapper
    appimage-run
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/share/hoard
    tar -xzf $src -C $out/bin --strip-components=1 \
      "${topDir}/hoard" "${topDir}/hoardd"
    install -m 0444 $appImage "$out/share/hoard/${appImageName}"

    # The AppImage already ships a .desktop entry with Exec=hoard-desktop and
    # Icon=hoard-desktop — exactly the wrapper and icon installed here — so
    # no patching is needed. --appimage-extract only unpacks its squashfs
    # payload; it needs no FUSE mount in the build sandbox.
    install -m 0755 $appImage ./hoard.AppImage
    ./hoard.AppImage --appimage-extract > /dev/null
    install -D -m 0644 squashfs-root/usr/share/applications/Hoard.desktop \
      "$out/share/applications/Hoard.desktop"
    mkdir -p "$out/share/icons"
    cp -r squashfs-root/usr/share/icons/hicolor "$out/share/icons/"
    runHook postInstall
  '';

  # Runs after installPhase, so the binaries exist. The interpreter must be
  # Nix's glibc loader, and libdbus is a real NEEDED library, not a dlopen:
  # both go into the rpath. Values come from stdenv/dbus attributes, never
  # $NIX_DYNAMIC_LINKER or $NIX_LDFLAGS (empty / wrong in a plain derivation).
  preFixup = ''
    for binary in ${lib.concatStringsSep " " binaries}; do
      patchelf \
        --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
        --force-rpath \
        --set-rpath "${rpath}" \
        "$out/bin/$binary"
    done
  '';

  # The AppImage is a self-contained squashfs payload; only the two plain ELF
  # clients get the loader/rpath rewrite above. `hoard-desktop` is a wrapper
  # that hands the untouched AppImage to appimage-run.
  postFixup = ''
    makeWrapper ${lib.getExe appimage-run} "$out/bin/hoard-desktop" \
      --add-flags "$out/share/hoard/${appImageName}"
  '';

  # Upstream already strips the release binaries; a second pass is pure cost.
  dontStrip = true;

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    for binary in ${lib.concatStringsSep " " binaries}; do
      got=$($out/bin/$binary --version)
      if [ "$got" != "$binary ${pinnedVersion}" ]; then
        echo "hoard: expected '$binary ${pinnedVersion}', got '$got'" >&2
        exit 1
      fi
    done
    test -x "$out/bin/hoard-desktop" || {
      echo "hoard: missing hoard-desktop launcher" >&2
      exit 1
    }
    test -f "$out/share/hoard/${appImageName}" || {
      echo "hoard: missing desktop AppImage" >&2
      exit 1
    }
    test -f "$out/share/applications/Hoard.desktop" || {
      echo "hoard: missing desktop entry" >&2
      exit 1
    }
    runHook postInstallCheck
  '';

  meta = {
    description = "Game save backup and sync client and desktop GUI (pinned prebuilt release)";
    homepage = "https://github.com/rleeon/hoard";
    license = lib.licenses.agpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "hoard";
  };
}
