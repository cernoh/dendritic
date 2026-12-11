# DOX boundaries and merge rules

How `scripts/dox_init.py scan` proposes child AGENTS.md locations, when to
override it, and how to merge into roots that already exist. The script
proposes; the agent disposes — but every override must be evidence-based
(a manifest, a README, a test suite named in config), never taste.

## What counts as a durable boundary

A folder earns its own AGENTS.md when it has its own purpose, rules,
responsibilities, workflow, materials, or quality standards. The scanner
marks a folder as a boundary when any of these hold:

| Signal | Threshold | Why |
|--------|-----------|-----|
| Own manifest | `package.json`, `Cargo.toml`, `go.mod`, `pyproject.toml`, `Gemfile`, `composer.json`, `pom.xml`, `build.gradle(.kts)`, `flake.nix`, `mix.exs`, `pubspec.yaml`, `*.csproj` present (any depth) | A subproject with its own build/test cycle is a boundary by definition |
| Top-level area | depth 1, ≥5 meaningful files recursively | `src/`, `lib/`, `infra/` in a real project |
| Nested area | depth 2, ≥15 meaningful files recursively | Only when large enough to have local rules, not just files |
| Conventional area | depth 1 named `docs`, `.github`, `infra`, `deploy`, `scripts`, `examples`, ≥3 meaningful files | Tooling/docs trees agents must navigate differently |

`meaningful` excludes `.git/`, `node_modules/`, `target/`, `dist/`, `build/`,
`.venv/`, `__pycache__/`, `vendor/`, `.next/`, `out/`, `coverage/`, `.cache/`,
`.terraform/`, `.gradle/`, `.lane/`, symlinked dirs, and the trivial files
`README*`, `LICENSE*`, `.gitignore`, `AGENTS.md` itself.

Two automatic demotions keep the tree tight:

- **Pass-through**: a folder with no direct files and exactly one boundary
  child is a container, not a boundary (`apps/` over `apps/api/`). Drop it;
  the child parents up.
- **Pure container**: a folder with no direct files and ≥2 boundary children
  (`apps/` over `api/` + `web/`) is an index listing, not a doc. Drop it
  unless it has its own shared rules (then keep it and say which).

Depth cap: boundaries beyond depth 3 need a manifest. A leaf directory full
of source files under an existing boundary does not get its own doc.

## Classification

- **empty** — no meaningful files (at most `.git/`, a README/LICENSE stub).
  Scaffold creates the root rail only. No child docs, however many empty
  directories exist.
- **populated** — anything else. Scaffold creates root (if missing) plus one
  skeleton per proposed boundary without an AGENTS.md.

## Merging into an existing root

`scaffold` never overwrites an existing AGENTS.md. When the root (or a child)
already exists, merge by hand:

1. **Detect the rail.** A DOX root contains `## Core Contract`,
   `## Read Before Editing`, `## Child DOX Index`. A project root may prepend
   its own title, intro, and project-wide contracts above the rail — that is
   the house style, keep it verbatim.
2. **Insert only what's missing.** Add missing rail sections in upstream
   order, after the project's own preamble. Never duplicate a section the
   project already carries under a different name — rename the heading to
   the rail name and keep the content.
3. **Replace only the placeholder.** The upstream Child DOX Index ends with
   `This project is not yet indexed...` — replace that paragraph (and only
   that paragraph) with the real index. A project index that already lists
   children: append missing entries, fix stale ones, keep its formatting.
4. **Non-DOX child docs** (a folder AGENTS.md with no DOX sections): keep
   every line of content, add the missing child sections
   (Purpose/Ownership/Local Contracts/Work Guidance/Verification/Child DOX
   Index) around it, and move stray prose under the closest section.
   Deleting project rules to fit the shape is a hard error.
5. **Conflicts**: the closer doc wins locally, but no child may weaken the
   rail (Read Before Editing, Update After Editing, Closeout stay intact).

## Filling a scaffolded child

Evidence, in this order: the folder's manifest (`name`/`description` fields,
scripts), its README heading, entry-point files, test/build config at or
above it, CI workflows that touch it. Discovered facts only:

- `Purpose` — one or two bullets naming what lives there and why.
- `Ownership` — generated vs hand-written, upstream-synced, who edits it.
- `Local Contracts` — invariants visible in code/config (generated-file
  banners, interface names, data directories). Empty is correct when there
  are none.
- `Work Guidance` — project conventions the environment does not confess
  (naming schemes, gotchas). Leave empty rather than restating the layout.
- `Verification` — the canonical check command when one exists
  (`npm test`, `cargo test`, `nix flake check`). A heading with no command
  under it is the upstream-sanctioned empty state.
- Remove every `TODO(dox-init)` marker you fill; a marker left behind means
  that doc is unfinished — say so in the closeout report.

Index paths may be doc-relative (`sub/AGENTS.md` from the parent doc) or
project-root-relative (`apps/api/AGENTS.md` from anywhere); `check` accepts
both. Generated trees use doc-relative paths so each doc resolves on its own.

## Examples

Empty repo (`README.md` + `.git/` only):

```
AGENTS.md            # root rail, index: "No child DOX docs yet..."
```

Monorepo (`apps/api/package.json`, `apps/web/package.json`,
`packages/ui/package.json`, `docs/`, `.github/workflows/`):

```
AGENTS.md                    # index lists the five children below
apps/api/AGENTS.md           # manifest boundary; apps/ is a pass-through
apps/web/AGENTS.md
packages/ui/AGENTS.md
docs/AGENTS.md
.github/AGENTS.md
```

Single-package app (`src/` with 40 files, `tests/`, `package.json` at root):

```
AGENTS.md                    # index lists src/ and tests/
src/AGENTS.md
tests/AGENTS.md              # only if tests/ has own rules; else root owns it
```

The last case is the judgement call: a test tree that merely mirrors `src/`
stays under the root doc. The scanner proposes it at ≥15 files; demote it
unless its contents show separate conventions.
