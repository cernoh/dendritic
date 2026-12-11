# lane package — pinned prebuilt release tarball from lukeed/lane.
#
# Upstream distributes platform tarballs as GitHub release assets
# (`lane-<target>.tar.gz`, each with a `.sha256` sidecar). We fetch the
# asset for the current system directly — no flake input, no Rust build.
# Building from source is possible (`cargo install --git …`, Rust 1.85+)
# but buys nothing here: lane is a small single binary upstream already
# ships as its supported channel (the `curl https://lane.lukeed.com | sh`
# installer installs this same tarball), and a source build would mean
# vendoring Cargo.lock as an FOD for a pin we already have by hash.
#
# Strictly pinned: `pinnedVersion` with a per-system SRI hash taken from
# the release's `.sha256` sidecars (hex → SRI via
# `printf %s <hex> | xxd -r -p | base64`, confirmed against the tarballs).
# Currency is a pin bump, never an activation fetch — the OpenCode
# plugin-lane strategy (features/opencode) shells out to this exact CLI
# surface (`new --base … [--dirty] -- <name>`, `ls --json`, `rm -- …`),
# so the binary must not move under a live integration. Bump recipe:
# download the new release's four `.sha256` sidecars, convert, update
# `pinnedVersion`, and re-run the plugin test suite against the new
# binary (see features/lane/AGENTS.md Verification).
#
# Linux assets are musl-static (`ldd` reports "statically linked" for
# v0.2.0 x86_64), so unlike funes there is NO patchelf interpreter/rpath
# rewrite: nothing to patch, and the binary runs as-is on NixOS. Darwin
# assets are included only so `packages.lane` evaluates on every system
# in parts.nix; neither host is Darwin.
#
# `_` prefix: raw package definition — import-tree must not auto-import
# it as a flake-parts module; features/lane/default.nix callPackages it.
{
  lib,
  stdenv,
  fetchurl,
}:
let
  pinnedVersion = "0.2.0";

  pinnedSources = {
    "x86_64-linux" = {
      url = "https://github.com/lukeed/lane/releases/download/v${pinnedVersion}/lane-x86_64-unknown-linux-musl.tar.gz";
      hash = "sha256-52dDBVzzlaXlsC2V2JagUEonxp4PcD2SKHiGDsPenNQ=";
    };
    "aarch64-linux" = {
      url = "https://github.com/lukeed/lane/releases/download/v${pinnedVersion}/lane-aarch64-unknown-linux-musl.tar.gz";
      hash = "sha256-hWbO71lJWVfqoBKZcLaqbh2IgE+ARNVHMKioX/XqJlg=";
    };
    "x86_64-darwin" = {
      url = "https://github.com/lukeed/lane/releases/download/v${pinnedVersion}/lane-x86_64-apple-darwin.tar.gz";
      hash = "sha256-OUfLo6c7RwHAD7H2djEhd/nhLYvusQp8FMA5e64UOHs=";
    };
    "aarch64-darwin" = {
      url = "https://github.com/lukeed/lane/releases/download/v${pinnedVersion}/lane-aarch64-apple-darwin.tar.gz";
      hash = "sha256-iTpImtKLHJpzDzNNUDhTuL/75oAih8js0Iw5jZZZzoI=";
    };
  };

  system = stdenv.hostPlatform.system;

  srcInfo =
    pinnedSources.${system}
      or (throw "lane has no upstream release asset for ${system}; upstream publishes x86_64/aarch64 linux-musl and darwin only");
in
stdenv.mkDerivation {
  pname = "lane";
  version = pinnedVersion;
  src = fetchurl {
    inherit (srcInfo) url hash;
  };

  # The tarball holds exactly one file, `lane`, at its root — no
  # top-level directory, so the default unpackPhase's sourceRoot
  # resolution fails ("unpacker appears to have produced no
  # directories"). Unpack by hand in installPhase instead (the funes
  # shape, minus its patchelf: this binary is musl-static).
  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    tar -xzf $src
    mkdir -p $out/bin
    install -m 0755 lane $out/bin/lane
    runHook postInstall
  '';

  # Catches a wrong asset, a truncated fetch, or a binary that cannot
  # exec on this system — all three link/fetch fine and die on first run.
  # Skipped when cross-compiling (the install check cannot exec the
  # target binary), matching the aarch64-on-x86_64 eval-only path.
  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck
    got=$($out/bin/lane --version)
    if [ "$got" != "lane ${pinnedVersion}" ]; then
      echo "lane: expected 'lane ${pinnedVersion}', got '$got'" >&2
      exit 1
    fi
    runHook postInstallCheck
  '';

  meta = {
    description = "Copy-on-write Git worktrees with memory that survives them (prebuilt binary, pinned release)";
    homepage = "https://github.com/lukeed/lane";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
    mainProgram = "lane";
  };
}
