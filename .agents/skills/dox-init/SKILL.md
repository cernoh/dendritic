---
name: "dox-init"
summary: "Initialize a DOX AGENTS.md hierarchy for a project — empty or populated"
type: "workflow"
description: "Initialize DOX: set up a hierarchical AGENTS.md tree for a project automatically, empty or populated — root rail vendored from agent0ai/dox plus child docs at durable boundaries. Use when the user says 'init DOX', 'set up DOX', 'dox-init', 'initialize the AGENTS.md tree', asks for AGENTS.md in a fresh/empty repo, or asks to document an existing codebase for agents. NOT for editing a single existing AGENTS.md section (do that in place, following the local DOX chain)."
---

# DOX Init

Set up [DOX](https://github.com/agent0ai/dox) — a root `AGENTS.md` rail plus
child `AGENTS.md` files at durable boundaries — in a target project. Works on
an empty project (root rail only) and a populated one (scan, propose
boundaries, scaffold, enrich, validate). The mechanical half is
`scripts/dox_init.py` (stdlib Python, no deps), runnable without a system
python3 via the bundled flake (`flake.nix` in this folder). The semantic
half — what each doc says — is yours, from evidence in the tree.

## Invocation

From this skill's folder (path adjusts to wherever the skill lives):

```bash
nix run ./.agents/skills/dox-init -- scan --root <DIR>
nix run ./.agents/skills/dox-init -- scaffold --root <DIR> [--apply]
nix run ./.agents/skills/dox-init -- check --root <DIR>
```

No Nix available: `python3 scripts/dox_init.py <cmd> --root <DIR>` from the
skill folder. Below, commands are written in the direct form; substitute the
`nix run` form when python3 is not on PATH.

## Steps

### 1. Locate the target root

Default: the git toplevel of the working directory, else the working
directory itself. Ask only when that is genuinely ambiguous (multiple repos
in play).

### 2. Scan

```bash
python3 scripts/dox_init.py scan --root <DIR>
```

Read the JSON: `classification` (`empty` | `populated`), `has_root_agents_md`,
`root_is_dox`, `proposed_boundaries[]` (path, parent, reason, manifest).

- Done when: you can name the branch below and every proposed boundary.

### 3. Branch

| Branch | Condition | Path |
|--------|-----------|------|
| Empty project | `classification: empty` | Step 4a |
| Populated, no root | `populated` + no root `AGENTS.md` | Step 4b |
| Root exists | `has_root_agents_md` (DOX or not) | Step 4c |

### 4a. Empty project

```bash
python3 scripts/dox_init.py scaffold --root <DIR> --apply
python3 scripts/dox_init.py check --root <DIR>
```

Creates one root `AGENTS.md`: project header + the vendored upstream rail
(`references/dox-template.md`, source: agent0ai/dox) with an index stating
no children exist yet. Done when: root exists, `check` passes, no child docs
were created. Do not invent child areas for directories with no files.

### 4b. Populated project, no root

1. Review `proposed_boundaries` against `references/boundaries.md`: demote
   pass-throughs the scanner kept, drop boundaries with no independent rules,
   add any real boundary the scanner missed (a subproject is usually a
   manifest — check `manifest` fields). Record each override in one line.
2. `scaffold --apply` — creates the root (with a real index generated from
   the boundaries) and one child skeleton per boundary lacking `AGENTS.md`.
   Never overwrites.
3. Enrich every scaffolded child per `references/boundaries.md` §"Filling a
   scaffolded child": Purpose/Ownership from manifests, READMEs, entry
   points; Verification from the canonical test/build command when one
   exists. Remove each `TODO(dox-init)` you resolve.
4. Done when: no `TODO(dox-init)` remains in any new file except ones you
   explicitly report as open questions, and every index entry's one-line
   blurb describes its folder (no bare TODO blurbs).

### 4c. Root (or children) already exist

`scaffold --apply` still creates skeletons for boundaries that have no
`AGENTS.md`, and skips everything that exists. Then merge by hand per
`references/boundaries.md` §"Merging into an existing root":

- Preserve all project-specific content verbatim; insert only missing rail
  sections; replace only the upstream `not yet indexed` placeholder.
- Non-DOX child docs keep every line — gain the missing child sections
  around their content.

Done when: `check` passes without having deleted a single project rule.

### 5. Validate, then close out

```bash
python3 scripts/dox_init.py check --root <DIR>   # must exit 0
```

Fix every problem it lists (missing sections, dangling index entries,
orphan children, leftover placeholder) and re-run until clean. Then report:
classification, boundaries created/kept/demoted (with reasons), files
written, any `TODO(dox-init)` left open and why, and the exact check command
+ exit status as evidence. If the target project has its own verify ladder
(CI, `flake check`, test suite), that is separate from `check` — run it only
when the DOX write touched code paths it covers.

## Rules that hold on every branch

- **Never overwrite an existing `AGENTS.md`** with scaffold output. Merge.
- **No invented rules.** Empty Work Guidance / Verification sections are the
  upstream-sanctioned state; a fabricated convention is worse than a gap.
- **One doc per boundary, indexed by its parent.** Every child appears in
  exactly one parent's Child DOX Index; every entry resolves to a real file.
- **Idempotent.** Re-running `scan`/`scaffold` on an initialized tree is a
  no-op plan (all skips) and `check` stays green. If it isn't, that's a bug
  to report, not work around silently.
- **Portable.** To use this skill in another project, copy the whole
  `dox-init/` folder into that project's `.agents/skills/` — or invoke it
  from here with `--root <DIR>` / `nix run <path-to-skill>`. The vendored
  template and the flake travel with the skill; no network is needed at
  init time beyond the flake's pinned nixpkgs input (already locked).

## References

| File | When to read it |
|------|-----------------|
| `references/dox-template.md` | The vendored upstream root rail (agent0ai/dox `AGENTS.md`, 2026-12-11). Scaffold source — do not hand-copy it into projects |
| `references/child-template.md` | Child skeleton shape; scaffold source |
| `references/boundaries.md` | Boundary signals/thresholds, demotion rules, merge procedure, enrichment evidence order, worked examples |
| `flake.nix` | `nix run` packaging (python3 + script + references); `nix flake check` inside this folder validates it |
| `scripts/dox_init.py --help` | `scan` / `scaffold` / `check` subcommands; `scaffold` is dry-run unless `--apply` |
