# wfhelper package — the pinned upstream AppImage, packaged with appimageTools.
#
# WFHelper is an Electron/Svelte Warframe companion. Upstream publishes a single
# x86_64 Linux AppImage per release and no Linux tarball, so the release asset is
# the only installable artifact. There is no flake input and no overlay: this
# derivation exposes `self.packages.<system>.wfhelper` directly, the way
# `features/hoard` does for its desktop AppImage.
#
# Packaging follows the Nixpkgs manual's appimageTools recipe
# (https://nixos.org/manual/nixpkgs/stable/#sec-pkgs-appimageTools):
#   - `extract` unpacks the squashfs payload in the build sandbox. It reads the
#     ELF section table for the offset, so the dynamically-linked runtime stub is
#     never executed; `postExtract` rewrites the bundled desktop entry;
#   - `wrapAppImage` runs that extracted tree as `AppRun` inside a buildFHSEnv
#     sandbox, so no FUSE module or setuid helper is needed. The manual requires
#     `wrapAppImage` (not `wrapType2`) whenever `postExtract` is used, because
#     `wrapType2` re-extracts the source and ignores the postExtract commands.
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
  fetchurl,
  appimageTools,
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
    # inside the extracted tree, so point the menu entry at this wrapper. Keep
    # `--no-sandbox` (upstream passes it for AppArmor); a direct CLI launch can
    # pass it too if the host disables unprivileged user namespaces.
    postExtract = ''
      substituteInPlace $out/wfhelper.desktop \
        --replace-warn 'Exec=AppRun --no-sandbox %U' 'Exec=wfhelper --no-sandbox %U'
    '';
  };
in
appimageTools.wrapAppImage {
  inherit pname version src;

  # Run the extracted tree (with the rewritten desktop entry) instead of letting
  # appimage-exec re-extract the AppImage into the user cache on every launch.
  contents = extracted;

  extraInstallCommands = ''
    mkdir -p $out/share/applications $out/share/icons
    install -D -m 0644 ${extracted}/wfhelper.desktop \
      $out/share/applications/wfhelper.desktop
    cp -r ${extracted}/usr/share/icons/hicolor $out/share/icons/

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
