# codegraph — local code knowledge graph CLI and MCP server

## Purpose
Installs the pinned `codegraph` CLI/system package from
`colbymchenry/codegraph` (upstream `@colbymchenry/codegraph` npm platform
bundles) on both hosts through `attrs/programming`. OpenCode and Pi each
register the MCP server `codegraph serve --mcp` in their tracked configs.

## Ownership
- `default.nix` — `flake.nixosModules.codegraph` (`environment.systemPackages`)
  and per-system `packages.codegraph`.
- `_codegraph.pkg.nix` — pinned npm platform tarball, patchelf'd Node and
  kernel addon for NixOS.
- `_codegraph-smoke.cjs` — SDK smoke used by the package's `installCheckPhase`.

## Local Contracts
- **Nix-packaged and pinned, never the installer copy.** The upstream platform
  package bundles its own Node runtime built for `/lib64/ld-linux-x86-64.so.2`
  and lacking NixOS libstdc++; the derivation rewrites both ELFs with
  `patchelf` (interpreter + rpath for `node`, rpath only for the dlopen'd
  `lib/kernel/codegraph-kernel.node`) and verifies the native addon by indexing
  a tiny project in `installCheckPhase`. Never run `codegraph upgrade` or the
  curl installer here — bump `version` and both arch hashes together instead.
- **MCP entries use `codemode: false` on OpenCode and `exposure: "direct"` on
  Pi.** Those flags keep `codegraph_explore` on the model's native tool list;
  without them the tool is deferred/only callable through codemode. Upstream
  installer shape is documented in `src/installer/targets/opencode.ts` and
  `pi.ts`.
- **Instructions marker blocks stay in the agent AGENTS.md files.** The
  `<!-- CODEGRAPH_START -->` block tells subagents and non-MCP paths about
  `codegraph explore`; the OpenCode copy names the tool
  `codegraph_codegraph_explore`. Do not edit around the markers.

## Work Guidance
- Bump: set `version`, prefetch both `codegraph-linux-{x64,arm64}` tarballs
  with `nix store prefetch-file --json <url>`, update both SRI hashes, then
  `nix build --no-link .#packages.x86_64-linux.codegraph` and
  `nix-instantiate --parse modules/features/codegraph/default.nix`.
- Per-project indexes live in `<repo>/.codegraph/` (gitignored at repo root);
  users create them with `codegraph init`. Do not commit indexes.
- MCP config changes belong in `modules/features/opencode/home/opencode.json`
  and `modules/features/pi-coding-agent/home/agent/mcp.json`.

## Verification
- `nix-instantiate --parse modules/features/codegraph/default.nix`
- `nix build --no-link .#packages.x86_64-linux.codegraph`
- `nix eval --impure --json '.#nixosConfigurations.NIXPC.config.environment.systemPackages' --apply 'ps: builtins.length (builtins.filter (p: (p.pname or "") == "codegraph") ps)'`
  — must print `1`; same for ASAHI.
- `jq '.mcp.servers.codegraph' modules/features/opencode/home/opencode.json`
  and `jq '.mcpServers.codegraph' modules/features/pi-coding-agent/home/agent/mcp.json`
  — command/args/flags match the contracts above.

## Child DOX Index
None.
