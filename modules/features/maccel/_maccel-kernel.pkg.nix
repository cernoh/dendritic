# Patched maccel out-of-tree kernel module.
#
# Upstream's module.nix installs `maccel.ko` with a raw `cp` in a custom
# installPhase. On current nixpkgs (kernel config: MODULE_COMPRESS_XZ=y,
# MODULE_SIG_ALL=y) that bypasses kbuild's `modules_install` step, which is
# what writes `maccel.ko.xz` and the per-module `maccel.ko.cer` certificate.
# The NixOS `linux-*-modules` aggregator then builds `modules.dep` from the
# raw module and dies concatenating every `.ko.cer` into `modules.cer`:
#   cat: kernel/drivers/usb/maccel.ko.cer: No such file or directory
#
# This derivation keeps upstream's build flags and source, but builds through
# the Makefile's `build` target and installs through kbuild's
# `modules_install`, so compression and signing happen exactly as they do for
# nixpkgs' own out-of-tree modules (hid-tmff2, nvidia-open, ...).
{
  lib,
  stdenv,
  kernel,
  kernelModuleMakeFlags,
  src,
}:
let
  pkgbuild = builtins.readFile (src + "/PKGBUILD");
  version = builtins.head (builtins.match ".*pkgver=([^[:space:]]+).*" pkgbuild);

  kdir = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";

  makeFlags = kernelModuleMakeFlags ++ [
    "KVER=${kernel.modDirVersion}"
    "KDIR=${kdir}"
    "DRIVER_CFLAGS=-DFIXEDPT_BITS=64"
  ];
in
stdenv.mkDerivation {
  pname = "maccel-dkms";
  inherit version src;

  nativeBuildInputs = kernel.moduleBuildDependencies;
  inherit makeFlags;

  buildPhase = ''
    runHook preBuild
    cd driver
    make ${lib.escapeShellArgs makeFlags} build
    runHook postBuild
  '';

  # kbuild's modules_install wants M to point at the directory holding the
  # object files / Makefile (driver/), and writes .ko.xz + .ko.cer there.
  installPhase = ''
    runHook preInstall
    make -C ${kdir} M="$PWD" \
      ${lib.escapeShellArgs makeFlags} \
      INSTALL_MOD_PATH="$out" \
      INSTALL_MOD_DIR=kernel/drivers/usb \
      modules_install
    runHook postInstall
  '';

  meta = with lib; {
    description = "Mouse acceleration driver and kernel module for Linux.";
    homepage = "https://www.maccel.org/";
    license = licenses.gpl2Plus;
    platforms = platforms.linux;
  };
}
