# wfhelper package — the pinned upstream AppImage, unpacked and run natively.
#
# WFHelper is an Electron/Svelte Warframe companion. Upstream publishes a single
# x86_64 Linux AppImage per release and no Linux tarball, so the release asset is
# the only installable artifact. There is no flake input and no overlay: this
# derivation exposes `self.packages.<system>.wfhelper` directly, the way
# `features/hoard` does for its desktop AppImage.
#
# Packaging:
#   - `appimageTools.extract` unpacks the squashfs payload in the build sandbox.
#     It reads the ELF section table for the offset, so the dynamically-linked
#     runtime stub is never executed; `postExtract` rewrites the bundled desktop
#     entry.
#   - The extracted AppDir is then run **natively, without an FHS sandbox**. The
#     usual `appimageTools.wrapAppImage` puts the app in a `buildFHSEnv`
#     (bubblewrap) sandbox, and bubblewrap always creates a **user namespace**.
#     A process in a child user namespace has no `CAP_SYS_PTRACE` for the host's
#     processes, so `/proc/<warframe pid>/mem` and `process_vm_readv` fail with
#     `EPERM` — which presents in the UI as "WAITING FOR DATA / Linux blocks
#     WFHelper from reading Warframe's memory (kernel.yama.ptrace_scope)",
#     even when `kernel.yama.ptrace_scope` is already 0 (it is, from
#     `features/wfhelper/default.nix`). Running outside bubblewrap is what makes
#     the in-game inventory source work.
#
# To bump: download `WFHelper-<version>.AppImage` from the new release, compute
# `nix hash file --sri <file>`, and update `pinnedVersion` and `hash` together.
# The build-time checks assert the desktop Exec rewrite and icon, so a mismatched
# asset or a changed upstream layout fails the build loudly.
#
# `_` prefix: raw derivation, skipped by import-tree and called from
# features/wfhelper/default.nix.
{
  lib,
  stdenv,
  fetchurl,
  appimageTools,
  makeWrapper,
  patchelf,
  wrapGAppsHook3,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  gdk-pixbuf,
  glib,
  gsettings-desktop-schemas,
  gtk3,
  libdrm,
  libgbm,
  libGL,
  libnotify,
  libxkbcommon,
  nspr,
  nss,
  pango,
  systemd,
  vulkan-loader,
  libX11,
  libXcomposite,
  libXcursor,
  libXdamage,
  libXext,
  libXfixes,
  libXi,
  libXrandr,
  libXScrnSaver,
  libXtst,
  libxcb,
  libxshmfence,
}:
let
  pname = "wfhelper";
  pinnedVersion = "2.1.1";
  version = pinnedVersion;
  appImageName = "WFHelper-${version}.AppImage";

  src = fetchurl {
    url = "https://github.com/WFHelper/WFHelper/releases/download/v${version}/${appImageName}";
    hash = "sha256-04lf525fLcWC9yI6Bw4PZn0MUZNUfKrypvVqfoCvRdM=";
  };

  extracted = appimageTools.extract {
    inherit pname version src;
    # Upstream's entry says `Exec=AppRun --no-sandbox %U`; AppRun only exists
    # inside the extracted tree, so point the menu entry at this package's
    # `bin/wfhelper`. Keep `--no-sandbox` (upstream passes it: the store cannot
    # hold a setuid `chrome-sandbox`, and the wrapper adds the same default for
    # CLI launches).
    postExtract = ''
      substituteInPlace $out/wfhelper.desktop \
        --replace-warn 'Exec=AppRun --no-sandbox %U' 'Exec=wfhelper --no-sandbox %U'
    '';
  };

  # What Electron (and the bundled node modules: sharp, onnxruntime, koffi)
  # link against or dlopen at runtime.
  runtimeLibs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    cairo
    cups
    dbus
    expat
    gdk-pixbuf
    glib
    gtk3
    libdrm
    libgbm
    libGL
    libnotify
    libxkbcommon
    nspr
    nss
    pango
    systemd
    vulkan-loader
    libX11
    libXcomposite
    libXcursor
    libXdamage
    libXext
    libXfixes
    libXi
    libXrandr
    libXScrnSaver
    libXtst
    libxcb
    libxshmfence

    # libstdc++/libgcc_s for sharp and onnxruntime.
    stdenv.cc.cc.lib
  ];

  libPath = lib.makeLibraryPath runtimeLibs;
  appDir = "$out/lib/wfhelper";
in
stdenv.mkDerivation {
  inherit pname version;
  src = extracted;
  sourceRoot = "${pname}-${version}-extracted";

  nativeBuildInputs = [
    makeWrapper
    patchelf
    wrapGAppsHook3
  ];

  buildInputs = runtimeLibs ++ [ gsettings-desktop-schemas ];

  # The tree is upstream's Electron bundle. Everything in it is a shared object
  # or a resource except the three executables below; nothing is compiled here.
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  # `autoPatchelfHook` walks every ELF in the tree, including the bundled
  # node_modules for other architectures (koffi, onnxruntime) and the legacy
  # GTK2 tray libs in usr/lib whose deps are not in nixpkgs. Only the
  # executables need their interpreter rewritten, so patch those explicitly.
  dontAutoPatchelf = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/wfhelper $out/bin $out/share/applications $out/share/icons
    cp -a ./. ${appDir}/

    # Executables: point at Nix's dynamic loader and give them an rpath to the
    # nix store libraries. `$ORIGIN` keeps the bundled libs (libffmpeg.so,
    # libEGL.so, ...) resolvable next to the binary.
    for exe in wfhelper chrome_crashpad_handler; do
      patchelf \
        --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
        --set-rpath "\$ORIGIN:${libPath}" \
        ${appDir}/$exe
    done

    makeWrapper ${appDir}/wfhelper $out/bin/wfhelper \
      --prefix LD_LIBRARY_PATH : "${appDir}:${appDir}/usr/lib:${libPath}" \
      --add-flags "--no-sandbox"

    install -D -m 0644 ${appDir}/wfhelper.desktop \
      $out/share/applications/wfhelper.desktop
    cp -r ${appDir}/usr/share/icons/hicolor $out/share/icons/

    # The rewrite is a pin against upstream layout changes: fail the build if
    # the asset changed and the Exec line no longer matches.
    grep -q '^Exec=wfhelper --no-sandbox %U$' \
      $out/share/applications/wfhelper.desktop || {
      echo "wfhelper: desktop Exec was not rewritten to the wrapper" >&2
      exit 1
    }
    find $out/share/icons -name wfhelper.png | grep -q . || {
      echo "wfhelper: bundled icon missing" >&2
      exit 1
    }
    # The launcher must not be a bubblewrap/FHS sandbox: the in-game memory
    # reader needs the host user namespace (see the header comment).
    ! grep -rqs 'bwrap' $out/bin/wfhelper || {
      echo "wfhelper: launcher is sandboxed; memory reads will fail with EPERM" >&2
      exit 1
    }

    runHook postInstall
  '';

  meta = {
    description = "Warframe companion: inventory, relics, rivens, market and in-game overlays (pinned AppImage)";
    homepage = "https://github.com/WFHelper/WFHelper";
    # The app is MIT; its bundled Barlow and Rajdhani fonts are OFL 1.1.
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "wfhelper";
  };
}
