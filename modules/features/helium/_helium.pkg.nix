# helium package — imputnet/helium's Linux binary tarball, repacked for Nix.
#
# Helium is not in nixpkgs, and upstream's helium-linux README lists its
# official formats as a Debian repo, a Fedora COPR, an AppImage, and the
# binary tarball on GitHub releases — "packaging not listed here is not
# officially maintained". A Nix build from source would mean compiling all
# of Chromium, so this derivation repacks the official signed tarball the
# way nixpkgs repacks Brave/Vivaldi: `autoPatchelfHook` onto this flake's
# libraries, upstream's own `helium-wrapper` launcher kept in front of the
# ELF, desktop entry and icon installed from the tarball.
#
# Why not the AppImage: the tarball is a real ELF tree, so it patches onto
# Nix libraries and keeps Chromium's sandbox intact. The AppImage would
# need an extracted runtime (or `appimage-run`) around a squashfs stub.
# Why not Flatpak: upstream refuses it outright — packaging Chromium as a
# Flatpak breaks its sandbox (helium-linux README). Why not a community
# flake (cjavad/nixpille-helium, amaanq/helium-flake): both repackage this
# same tarball, but against their own locked nixpkgs; cjavad's current lock
# builds a binary whose loader mixes glibc 2.42 (its libm) with an alsa-lib
# requiring GLIBC_2.43, so it does not start. Owning the derivation (the
# hoard/wfhelper pattern) pins it to this flake's nixpkgs in one rev, and
# the installCheck below turns a loader failure into a build failure.
#
# The tarball's `helium-wrapper` is upstream's launcher: it exports
# CHROME_VERSION_EXTRA (placeholder "custom", with a comment inviting
# packagers to replace it — done here), CHROME_WRAPPER and an
# LD_LIBRARY_PATH rooted at the tarball dir, then execs the sibling
# `helium` ELF. We wrap the wrapper, never the bare ELF, so those exports
# survive. The generated $out/bin/helium is a shell wrapper
# (wrapGAppsHook3 over makeShellWrapper, amaanq/helium-flake's trick) so
# the ozone flags below expand $NIXOS_OZONE_WL / $WAYLAND_DISPLAY at
# launch instead of being baked in at build time. NIXOS_OZONE_WL is set
# by wayland-base on both hosts; WAYLAND_DISPLAY scopes it to an actual
# Wayland session.
#
# To bump: take the new release's `helium-<version>-{x86_64,arm64}_linux.tar.xz`
# assets from imputnet/helium-linux releases (signed with key
# BE67 7C19 89D3 5EAB 2C5F 26C9 3516 01AD 01D6 378E — see the upstream
# README), prefetch each (`nix store prefetch-file <url>`), and update
# `pinnedVersion` and both hashes together. The installCheck greps the
# version out of `helium --version`, so a half-finished bump fails loudly.
#
# `_` prefix: raw package definition, skipped by import-tree and called
# from features/helium/default.nix.
{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  makeShellWrapper,
  autoPatchelfHook,
  wrapGAppsHook3,
  qt6,
  glib,
  gdk-pixbuf,
  gtk3,
  nspr,
  nss,
  dbus,
  atk,
  at-spi2-atk,
  cups,
  expat,
  libxcb,
  libxkbcommon,
  at-spi2-core,
  libx11,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,
  mesa,
  cairo,
  pango,
  systemdLibs,
  alsa-lib,
  libdrm,
  libGL,
  libva,
  pipewire,
  libpulseaudio,
}:
let
  pinnedVersion = "0.23.1.1";

  arch = if stdenv.hostPlatform.isAarch64 then "arm64" else "x86_64";

  # SRI hashes of the upstream release tarballs. The x86_64 hash is
  # cross-checked by two independent packagers (amaanq/helium-flake's
  # versions.json and cjavad/nixpille-helium's sources.json agree) — a
  # bump should re-derive both rather than trusting either.
  hashes = {
    "x86_64-linux" = "sha256-LCA5bPq+nVVFA/bHVLfWRuAV2fJgeAsJVl79h2xsV50=";
    "aarch64-linux" = "sha256-+/csSg0rPhnc0z7wLy6Vhlz/qrqPzNiGrNta7DZlNCc=";
  };
in
stdenv.mkDerivation {
  pname = "helium";
  version = pinnedVersion;

  src = fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${pinnedVersion}/helium-${pinnedVersion}-${arch}_linux.tar.xz";
    hash =
      hashes.${stdenv.hostPlatform.system}
        or (throw "helium: unsupported system ${stdenv.hostPlatform.system}");
  };

  nativeBuildInputs = [
    makeWrapper
    autoPatchelfHook
    # The binary wrapper would expand $NIXOS_OZONE_WL at build time; the
    # shell wrapper keeps the expansion at launch, where the session env
    # actually has it (amaanq/helium-flake's reason for the same override).
    (wrapGAppsHook3.override { makeWrapper = makeShellWrapper; })
  ];

  buildInputs = [
    glib
    gdk-pixbuf
    gtk3
    nspr
    nss
    dbus
    atk
    at-spi2-atk
    cups
    expat
    libxcb
    libxkbcommon
    at-spi2-core
    libx11
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    mesa
    cairo
    pango
    systemdLibs
    alsa-lib
    libdrm
    qt6.qtbase
  ];

  dontWrapQtApps = true;
  dontWrapGApps = true;

  # The tarball bundles Qt5 shims for backwards compat; we provide Qt6.
  autoPatchelfIgnoreMissingDeps = [
    "libQt5Core.so.5"
    "libQt5Gui.so.5"
    "libQt5Widgets.so.5"
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/helium $out/bin $out/share/applications $out/share/pixmaps
    cp -r ./* $out/opt/helium/

    # Upstream's launcher invites packagers to replace this placeholder so
    # a bug report names the distro. Ours is this flake.
    substituteInPlace $out/opt/helium/helium-wrapper \
      --replace-fail 'CHROME_VERSION_EXTRA="custom"' 'CHROME_VERSION_EXTRA="dendritic"'

    install -m 444 $out/opt/helium/helium.desktop $out/share/applications/helium.desktop
    install -m 444 $out/opt/helium/product_logo_256.png $out/share/pixmaps/helium.png

    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix LD_LIBRARY_PATH : "${
        lib.makeLibraryPath [
          libGL
          libva
          pipewire
          libpulseaudio
          gtk3
        ]
      }"
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"
    )

    # Wrap upstream's launcher, not the bare ELF: helium-wrapper sets
    # CHROME_WRAPPER and its own LD_LIBRARY_PATH before exec'ing helium.
    makeWrapper $out/opt/helium/helium-wrapper $out/bin/helium \
      "''${gappsWrapperArgs[@]}"
  '';

  installCheckPhase = ''
    runHook preInstall
    HOME="$PWD" $out/bin/helium --version | tee version.txt
    grep -Fq "Helium ${pinnedVersion}" version.txt
    runHook postInstall
  '';

  meta = {
    description = "A private, fast, and honest web browser";
    homepage = "https://github.com/imputnet/helium-linux";
    license = lib.licenses.gpl3Only;
    mainProgram = "helium";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
