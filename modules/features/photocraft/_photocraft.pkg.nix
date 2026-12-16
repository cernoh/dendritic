# photocraft package — PhotoCraft's pinned official Linux x86_64 release tarball.
#
# PhotoCraft is a native image editor in Rust (a Photoshop reimplementation)
# that is not in nixpkgs. Upstream publishes an AppImage, a Flatpak, .deb and
# .rpm packages and a Linux tarball per release, and its own flake builds
# `photocraft` + `photocraft-cli` from source against a pinned nixpkgs plus a
# `craft-fonts` source input. This derivation repacks the release **tarball**:
#
#   - The tarball is a real tree with both binaries (`bin/photocraft` and
#     `bin/photocraft-cli`) plus the whole desktop payload
#     (`share/applications`, `share/icons`, `share/metainfo`, `share/mime`,
#     completions, man pages and `share/doc`), laid out under one top-level
#     `photocraft-<ver>-linux-x86_64/` directory — `tar --strip-components=1`
#     installs it as-is.
#   - Why not the AppImage: it is a single squashfs binary that self-registers
#     its launcher entry and icons in `~/.local/share` on first run (upstream
#     documents `PHOTOCRAFT_NO_DESKTOP_INTEGRATION=1` to suppress it), needs
#     `--cli`/symlink handling for the CLI, and hides the whole desktop payload
#     from the Nix store. This flake installs system packages; the tarball puts
#     both binaries and the share tree on Nix.
#   - Why not the .deb/.rpm/Flatpak: same payload in another archive format, and
#     a Flatpak would additionally need the Flathub runtime (upstream ships it
#     as a standalone bundle) on a host that already runs the native app.
#   - Why not build from source: that would add a second flake input
#     (`storytold/photocraft`, carrying its own `nixpkgs` and `craft-fonts`
#     pins) and a full Rust workspace build. The official release build is the
#     supported artifact, and a pin bump is the update path.
#
# The two binaries are ordinary Rust ELFs: their only ELF NEEDED entries are
# libc/libm/libgcc_s and the loader; winit and wgpu `dlopen` the display,
# xkbcommon, Vulkan/EGL, dbus and fontconfig libraries at window-open time
# (`apps/photocraft/src/linux_libs.rs` is upstream's own preflight check for
# them). So patchelf rewrites the interpreter and rpath onto this flake's
# glibc/gcc, `autoAddDriverRunpath` adds the host GPU driver runpath
# (`/run/opengl-driver/lib`, supplied by `hardware.graphics.enable` on NIXPC —
# never a bundled driver), and `wrapProgram` supplies the `LD_LIBRARY_PATH`
# libraries and `PATH` tools upstream's `nix/package.nix` wrappers give the
# source build: X11, Wayland, xkbcommon, Vulkan, EGL, dbus and fontconfig
# libraries, plus `xdg-open`, `zenity` and fontconfig tools on PATH. The
# `installCheckPhase` runs both binaries' `--version` and asserts the share
# payload, so a bad hash, an interpreter that cannot resolve or a layout change
# fails the build loudly.
#
# To bump: read the new stable release's `SHA256SUMS.txt` (or the GitHub asset
# digest) for `photocraft-<ver>-linux-x86_64.tar.gz`, convert the hex digest
# with `nix hash convert --hash-algo sha256 --to sri <hex>`, and update
# `pinnedVersion` and `hash` together. Re-read upstream's `nix/package.nix`
# `runtimeLibs`/`runtimeTools` when release notes mention a new runtime
# dependency. Nightly builds exist as prereleases; this pin tracks stable.
#
# `_` prefix: raw package definition, skipped by import-tree and called from
# features/photocraft/default.nix.
{
  lib,
  stdenv,
  fetchurl,
  patchelf,
  makeWrapper,
  autoAddDriverRunpath,
  wayland,
  libxkbcommon,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxrandr,
  vulkan-loader,
  libglvnd,
  dbus,
  fontconfig,
  xdg-utils,
  zenity,
}:
let
  pinnedVersion = "0.24.6";

  system = stdenv.hostPlatform.system;

  # SRI of the official Linux x86_64 release tarball, from that release's
  # SHA256SUMS.txt (the GitHub asset digest agrees). Upstream publishes other
  # Linux arches too, but this feature is NIXPC-only, so only the arch the
  # host installs is pinned.
  hashes = {
    "x86_64-linux" = "sha256-tP4llN8UgaPCQ0js+qsmEehZT3Vzc7cJdfWAJjWieFk=";
  };

  hash =
    hashes.${system}
      or (throw "photocraft: unsupported system ${system}; this feature pins the x86_64-linux release tarball only");

  binaries = [
    "photocraft"
    "photocraft-cli"
  ];

  topDir = "photocraft-${pinnedVersion}-linux-x86_64";

  # The libraries upstream's source build's wrappers provide, because winit
  # and wgpu `dlopen` them rather than linking them as NEEDED entries.
  runtimeLibs = [
    wayland
    libxkbcommon
    libx11
    libxcb
    libxcursor
    libxi
    libxrandr
    vulkan-loader
    libglvnd
    dbus
    fontconfig
  ];

  # The binaries shell out to these by name: xdg-open for URLs, zenity for
  # file dialogs, and fontconfig's tools from PATH.
  runtimeTools = [
    fontconfig
    xdg-utils
    zenity
  ];
in
stdenv.mkDerivation {
  pname = "photocraft";
  version = pinnedVersion;

  src = fetchurl {
    url = "https://github.com/storytold/photocraft/releases/download/v${pinnedVersion}/${topDir}.tar.gz";
    inherit hash;
  };

  # Unpacked by hand in installPhase: strip the one top-level directory into
  # $out so the tarball's bin/ and share/ land at the store root.
  dontUnpack = true;

  nativeBuildInputs = [
    patchelf
    makeWrapper
    # Adds /run/opengl-driver/lib to both ELFs' runpath in postFixup, so the
    # host's GPU driver is reachable without bundling a driver (upstream's own
    # package.nix uses the same hook).
    autoAddDriverRunpath
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    tar -xzf $src -C $out --strip-components=1 "${topDir}"
    runHook postInstall
  '';

  # After installPhase, so the binaries exist. stdenv's explicit attributes,
  # not $NIX_DYNAMIC_LINKER / $NIX_LDFLAGS: in a plain mkDerivation the first
  # is empty and the second is a flag string, not a path (see funes).
  preFixup = ''
    for binary in ${lib.concatStringsSep " " binaries}; do
      patchelf \
        --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
        --force-rpath \
        --set-rpath "${
          lib.makeLibraryPath [
            stdenv.cc.libc
            (lib.getLib stdenv.cc.cc)
          ]
        }" \
        "$out/bin/$binary"
    done
  '';

  # Wrap both binaries, never the bare ELFs: the wrapper exports the
  # dlopen'd runtime libraries and the helper tools upstream's source build
  # also wraps. autoAddDriverRunpath has already augmented the ELFs' runpath
  # with the host driver path.
  postFixup = ''
    for binary in ${lib.concatStringsSep " " binaries}; do
      wrapProgram "$out/bin/$binary" \
        --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
        --prefix PATH : "${lib.makeBinPath runtimeTools}"
    done
  '';

  # Upstream ships the release binaries already stripped; a second pass over
  # the two large executables is pure cost.
  dontStrip = true;

  # A wrong asset, a broken interpreter rewrite, or an upstream layout change
  # all surface here instead of at first launch.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    for binary in ${lib.concatStringsSep " " binaries}; do
      HOME=$TMPDIR "$out/bin/$binary" --version | grep -F "$binary ${pinnedVersion}" || {
        echo "photocraft: $binary did not report version ${pinnedVersion}" >&2
        exit 1
      }
    done
    for file in \
      share/applications/ai.storyteller.photocraft.desktop \
      share/metainfo/ai.storyteller.photocraft.metainfo.xml \
      share/icons/hicolor/scalable/apps/ai.storyteller.photocraft.svg; do
      test -f "$out/$file" || {
        echo "photocraft: missing release file $file" >&2
        exit 1
      }
    done
    runHook postInstallCheck
  '';

  meta = {
    description = "Native image editor with a headless CLI and MCP server (pinned release tarball)";
    homepage = "https://github.com/storytold/photocraft";
    license = with lib.licenses; [
      mit
      asl20
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "photocraft";
  };
}
