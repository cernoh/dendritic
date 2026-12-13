# Local version override for nixpkgs' `t3code` — delete once the pinned
# nixpkgs carries this version or newer.
#
# Why this exists: nixpkgs' package (see its `passthru.updateScript`, a
# `nix-update --use-github-releases` on `t3code.unwrapped`) is still at
# 0.1.8, so `nix flake update nixpkgs` cannot move this feature past
# 0.1.8 until nixpkgs merges a bump. This file reuses nixpkgs' own
# derivation — toolchain (Electron 44 / Node 26 / pnpm 12), build and
# install phases, and the `package.nix` wrapper (agent CLIs on PATH,
# cloudflared/telemetry/resource-monitor env) — and replaces only what
# a version bump changes:
#
#   - `version` + `src` (fetchFromGitHub tarball hash)
#   - `pnpmDeps` hash (fetchPnpmDeps fixed-output closure of the new
#     lockfile; workspace filter inherited from the old derivation)
#   - resource-monitor `cargoHash` (its Cargo.lock moved too)
#   - the old `postPatch` content, dropped: the 0.1.8 derivation substituted the Vite
#     host default (`localhost` -> `127.0.0.1`, `--replace-fail`) and
#     copied nixpkgs' SPDX templates into `.generated/…`. Upstream
#     0.1.16 already defaults the host to `127.0.0.1` itself
#     (`apps/web/vite.config.ts`) and commits its SPDX templates
#     (`third-party-licenses/spdx/v3.28.0/`), so both halves of the old
#     patch are now wrong — the substitution would fail the build.
#   - One source patch, applied in both `postPatch` slots (the main
#     derivation's and `fetchPnpmDeps`', which fetches from the raw src):
#     `apps/server`'s `"undici": "catalog:"`
#     becomes `8.12.4`. Upstream generates its lockfile with pnpm 12.26
#     (its `packageManager`), which resolves catalog specifiers before
#     the frozen-lockfile check; the pinned nixpkgs ships pnpm 12.9,
#     which compares raw specifiers and rejects `catalog:` against the
#     lockfile's concrete `8.12.4` (`ERR_PNPM_OUTDATED_LOCKFILE` in the
#     deps fetch). `8.12.4` must stay equal to `catalog.undici` in
#     upstream's `pnpm-workspace.yaml`.
#   - T3 Connect enabled: upstream's production public config (`.env.example`:
#     Clerk publishable key, JWT template name, CLI OAuth client ID, relay
#     URL — public identifiers baked into official builds, not secrets) is
#     exported in `preBuild`, so the server, desktop and web bundles embed
#     it. Without it every surface reports "T3 Connect is unavailable in
#     this build" (`apps/server/src/cloud/publicConfig.ts`:
#     `hasCloudPublicConfig`). Runtime env still overrides the baked values.
#     Linking an account (`t3 connect`, or the desktop's Connect settings —
#     a browser OAuth/device-grant flow) is a one-time user action and
#     stays outside Nix. Deletion caveat: stock nixpkgs builds bake no
#     public config, so re-check Connect after dropping this override.
#
# Bump recipe (next upstream release, while still needed):
#   1. `nix flake prefetch github:pingdotgg/t3code/v<VER>` -> new src hash
#   2. set both lockfile hashes to the fake hash below, build the HM
#      package (see AGENTS.md), and copy the `got: sha256-…` values from
#      the two fixed-output mismatch errors
#   3. re-check the drift points against the new source before building:
#      `scripts/update-release-package-versions.ts` exists,
#      `build:desktop` script, workspace package names
#      (`@t3tools/monorepo`, `t3`, `@t3tools/desktop`, `@t3tools/scripts`),
#      Electron/Node/pnpm majors vs the pinned nixpkgs, whether the
#      dropped `postPatch` assumptions still hold, and whether
#      `.env.example`'s T3 Connect public identifiers below still match
#   4. delete this file and use `pkgs.t3code` directly once the flake's
#      nixpkgs pin reaches the target version
{
  pkgs,
}:
let
  version = "0.1.16";
  src = pkgs.fetchFromGitHub {
    owner = "pingdotgg";
    repo = "t3code";
    tag = "v${version}";
    hash = "sha256-g7iwYrCBnxcIZ/oOC7JmHyY3Z32dVq6R5j0+1MJtw8M=";
  };
  # See the header: align the one catalog specifier pnpm 12.9 cannot
  # reconcile with the lockfile. Keep `8.12.4` in sync with
  # `catalog.undici` in upstream's `pnpm-workspace.yaml`. Applied in
  # both postPatches below (the fetcher uses the raw src, so a patch
  # only on the main derivation would not reach it).
  undiciPatch = ''
    substituteInPlace apps/server/package.json \
      --replace-fail '"undici": "catalog:"' '"undici": "8.12.4"'
  '';
  # T3 Connect production public config, verbatim from upstream
  # `.env.example` (the same values official release builds bake in).
  # Public identifiers, not secrets — the publishable key is designed to
  # ship in clients. Keep in sync with `.env.example` on every bump.
  connectPublicConfig = {
    clerkPublishableKey = "pk_live_Y2xlcmsudDMuY29kZXMk";
    clerkJwtTemplate = "t3-relay";
    clerkCliOAuthClientId = "hzxSgY2cH10sDU2r";
    relayUrl = "https://relay.t3.codes";
  };
  unwrapped = pkgs.t3code.passthru.unwrapped.overrideAttrs (old: {
    inherit version src;
    postPatch = undiciPatch;
    # Bake T3 Connect's public config into all three bundles (see the
    # header). Exported at the head of preBuild so the pnpm rebuild and
    # `build:desktop` vite configs all read it via `loadRepoEnv`.
    preBuild = ''
      export T3CODE_CLERK_PUBLISHABLE_KEY=${connectPublicConfig.clerkPublishableKey}
      export T3CODE_CLERK_JWT_TEMPLATE=${connectPublicConfig.clerkJwtTemplate}
      export T3CODE_CLERK_CLI_OAUTH_CLIENT_ID=${connectPublicConfig.clerkCliOAuthClientId}
      export T3CODE_RELAY_URL=${connectPublicConfig.relayUrl}
    ''
    + old.preBuild;
    pnpmDeps = pkgs.fetchPnpmDeps {
      pnpm = pkgs.pnpm_12;
      inherit (old) pname pnpmWorkspaces;
      inherit version src;
      fetcherVersion = 5;
      postPatch = undiciPatch;
      hash = "sha256-BOXiyB77KQ1Yp7/v5T50ptvXt66pxukpJD49RAS7X/k=";
    };
    meta = old.meta // {
      changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${version}";
    };
  });
  resourceMonitor = pkgs.t3code.passthru.resourceMonitor.overrideAttrs (old: {
    inherit version src;
    sourceRoot = "${src.name}/native/resource-monitor";
    cargoHash = "sha256-QartZALjE2BxgfKcV3CJjtG6oSNE/Vcbz2ESx1UrRbk=";
    meta = old.meta // {
      changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${version}";
    };
  });
in
pkgs.t3code.override {
  t3code-unwrapped = unwrapped;
  t3code-resource-monitor = resourceMonitor;
}
