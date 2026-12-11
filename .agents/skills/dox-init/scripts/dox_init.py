#!/usr/bin/env python3
"""Scan, scaffold, and check a DOX AGENTS.md tree.

DOX (https://github.com/agent0ai/dox) is a hierarchy of AGENTS.md files:
a root rail plus child docs at durable boundaries. This helper does the
mechanical half — inventory, boundary proposal, skeleton generation, tree
validation. Semantic content (what each doc says) is the calling agent's
job; see ../SKILL.md and ../references/boundaries.md.

Usage:
    dox_init.py scan     [--root DIR]   JSON inventory + proposed boundaries
    dox_init.py scaffold [--root DIR] [--apply]
                                        plan (default) or write new AGENTS.md
                                        files only; never overwrites
    dox_init.py check    [--root DIR]   validate sections + index integrity

Python >= 3.8, stdlib only. Prefer the bundled flake when no python3 is on
PATH: `nix run .agents/skills/dox-init -- <cmd> ...` (see ../flake.nix).
"""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

IGNORED_DIRS = {
    ".git", "node_modules", "target", "dist", "build", ".venv", "venv",
    "__pycache__", ".tox", "vendor", ".next", "out", "coverage", ".cache",
    ".terraform", ".gradle", ".lane", "Pods", ".mypy_cache", ".pytest_cache",
}
TRIVIAL_NAMES = {"LICENSE", "LICENSE.md", "LICENSE.txt", ".gitignore", "AGENTS.md"}
MANIFEST_NAMES = {
    "package.json", "Cargo.toml", "go.mod", "pyproject.toml", "Gemfile",
    "composer.json", "pom.xml", "build.gradle", "build.gradle.kts",
    "flake.nix", "mix.exs", "pubspec.yaml", "deno.json",
}
CONVENTIONAL = {".github", "docs", "infra", "deploy", "scripts", "examples"}

ROOT_SECTIONS = [
    "## Core Contract",
    "## Read Before Editing",
    "## Hierarchy",
    "## Closeout",
    "## Child DOX Index",
]
CHILD_SECTIONS = ["## Purpose", "## Ownership", "## Local Contracts", "## Child DOX Index"]
PLACEHOLDER = "This project is not yet indexed"

FALLBACK_ROOT = """# DOX framework

- DOX is highly performant AGENTS.md hierarchy installed here
- Agent must follow DOX instructions across any edits

## Core Contract

- AGENTS.md files are binding work contracts for their subtrees
- Work products, source materials, instructions, records, assets, and durable
  docs must stay understandable from the nearest applicable AGENTS.md plus every
  parent AGENTS.md above it

## Read Before Editing

1. Read the root AGENTS.md
2. Identify every file or folder you expect to touch
3. Walk from the repository root to each target path
4. Read every AGENTS.md found along each route
5. If a parent AGENTS.md lists a child AGENTS.md whose scope contains the path,
   read that child and continue from there
6. Use the nearest AGENTS.md as the local contract and parent docs for repo-wide
   rules
7. If docs conflict, the closer doc controls local work details, but no child
   doc may weaken DOX

Do not rely on memory. Re-read the applicable DOX chain in the current session
before editing.

## Update After Editing

Every meaningful change requires a DOX pass before the task is done.

## Hierarchy

- Root AGENTS.md is the DOX rail: project-wide instructions, global preferences,
  durable workflow rules, and the top-level Child DOX Index
- Child AGENTS.md files own domain-specific instructions and their own Child DOX Index
- Each parent explains what its direct children cover and what stays owned by the parent
- The closer a doc is to the work, the more specific and practical it must be

## Child Doc Shape

- Create a child AGENTS.md when a folder becomes a durable boundary with its own
  purpose, rules, responsibilities, workflow, materials, or quality standards
- Work Guidance must reflect the current standards of the project or user
  instructions; if there are no specific standards or instructions yet, leave it
  empty
- Verification must reflect an existing check; if no verification framework
  exists yet, leave it empty and update it when one exists

Default section order:
- Purpose
- Ownership
- Local Contracts
- Work Guidance
- Verification
- Child DOX Index

## Style

- Keep docs concise, current, and operational
- Document stable contracts, not diary entries

## Closeout

1. Re-check changed paths against the DOX chain
2. Update nearest owning docs and any affected parents or children
3. Refresh every affected Child DOX Index
4. Remove stale or contradictory text
5. Run existing verification when relevant
6. Report any docs intentionally left unchanged and why

## User Preferences

When the user requests a durable behavior change, record it here or in the
relevant child AGENTS.md

## Child DOX Index

This project is not yet indexed. Before continuing you must scan the project, build the DOX tree and replace this message with the actual index. Go deep and scan files recursively to properly evaluate complexity and create nested DOX files where needed.
"""

FALLBACK_CHILD = """# {{name}} — DOX child

{{relpath}}/ — {{purpose_hint}}

## Purpose

- TODO(dox-init): what lives here and why.

## Ownership

- This doc owns `{{relpath}}/`; the nearest parent AGENTS.md owns everything
  above it.

## Local Contracts

## Work Guidance

## Verification

## Child DOX Index

{{child_index}}
"""


def is_trivial(rel: str) -> bool:
    name = rel.rsplit("/", 1)[-1]
    return name in TRIVIAL_NAMES or name.lower().startswith("readme")


def is_manifest(rel: str) -> bool:
    name = rel.rsplit("/", 1)[-1]
    return name in MANIFEST_NAMES or name.endswith(".csproj")


def collect_files(root: Path):
    """Tracked + untracked files via git when available, else a pruned walk."""
    if (root / ".git").exists():
        try:
            out = subprocess.run(
                ["git", "-C", str(root), "ls-files", "--cached", "--others",
                 "--exclude-standard"],
                capture_output=True, text=True, timeout=60,
            )
            if out.returncode == 0:
                files = []
                for line in out.stdout.splitlines():
                    line = line.strip()
                    if not line:
                        continue
                    parts = Path(line).parts
                    if any(p in IGNORED_DIRS for p in parts[:-1]):
                        continue
                    files.append(line.replace(os.sep, "/"))
                return files
        except Exception:
            pass
    files = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [
            d for d in dirnames
            if d not in IGNORED_DIRS
            and not (Path(dirpath) / d).is_symlink()
        ]
        for fn in filenames:
            rel = (Path(dirpath) / fn).relative_to(root).as_posix()
            files.append(rel)
    return sorted(files)


def propose_boundaries(root: Path, files):
    meaningful = [f for f in files if not is_trivial(f)]
    agents_dirs = {
        f[: -len("/AGENTS.md")] for f in files if f.endswith("/AGENTS.md")
    }

    counts = {}
    direct = {}
    manifests = {}
    for f in meaningful:
        parts = f.split("/")[:-1]
        for i in range(len(parts) + 1):
            d = "/".join(parts[:i])
            counts[d] = counts.get(d, 0) + 1
        d = "/".join(parts)
        direct[d] = direct.get(d, 0) + 1
        if is_manifest(f):
            manifests[d] = manifests.get(d, f.rsplit("/", 1)[-1])

    candidates = {}
    for d in sorted(counts):
        if not d:
            continue
        depth = d.count("/") + 1
        name = d.rsplit("/", 1)[-1]
        if d in manifests:
            candidates[d] = f"manifest:{manifests[d]}"
        elif depth == 1 and counts[d] >= 5:
            candidates[d] = f"top-level area ({counts[d]} files)"
        elif depth == 1 and name in CONVENTIONAL and counts[d] >= 3:
            candidates[d] = f"conventional area ({counts[d]} files)"
        elif depth == 2 and counts[d] >= 15:
            candidates[d] = f"nested area ({counts[d]} files)"
        if d in agents_dirs and d not in candidates:
            candidates[d] = "existing AGENTS.md"

    # Demote pass-throughs and pure containers (no direct files).
    changed = True
    while changed:
        changed = False
        for d in list(candidates):
            if direct.get(d, 0) > 0:
                continue
            children = [
                c for c in candidates
                if c.startswith(d + "/") and c.count("/") == d.count("/") + 1
            ]
            if children:
                del candidates[d]
                changed = True

    def parent_of(d: str) -> str:
        parts = d.split("/")[:-1]
        for i in range(len(parts), 0, -1):
            anc = "/".join(parts[:i])
            if anc in candidates:
                return anc
        return ""

    boundaries = []
    for d in sorted(candidates):
        boundaries.append({
            "path": d,
            "parent": parent_of(d),
            "reason": candidates[d],
            "files": counts.get(d, 0),
            "manifest": manifests.get(d),
            "has_agents_md": d in agents_dirs,
        })
    return boundaries, agents_dirs, len(meaningful)


def scan(root: Path):
    files = collect_files(root)
    boundaries, agents_dirs, n_meaningful = propose_boundaries(root, files)
    root_agents = root / "AGENTS.md"
    root_is_dox = False
    if root_agents.is_file():
        text = root_agents.read_text(encoding="utf-8", errors="replace")
        root_is_dox = "## Core Contract" in text and "## Child DOX Index" in text
    existing = sorted(
        (d + "/AGENTS.md") if d else "AGENTS.md" for d in agents_dirs
    )
    if root_agents.is_file() and "AGENTS.md" not in existing:
        existing = ["AGENTS.md"] + existing
    return {
        "root": str(root),
        "classification": "empty" if n_meaningful == 0 else "populated",
        "meaningful_files": n_meaningful,
        "total_files": len(files),
        "has_root_agents_md": root_agents.is_file(),
        "root_is_dox": root_is_dox,
        "existing_agents_md": existing,
        "proposed_boundaries": boundaries,
    }


def load_template() -> str:
    here = Path(__file__).resolve().parent.parent / "references" / "dox-template.md"
    if here.is_file():
        text = here.read_text(encoding="utf-8")
        lines = text.splitlines()
        if lines and lines[0].startswith("<!-- dox-init:source"):
            lines = lines[1:]
        return "\n".join(lines).strip() + "\n"
    return FALLBACK_ROOT


def load_child_template() -> str:
    here = Path(__file__).resolve().parent.parent / "references" / "child-template.md"
    if here.is_file():
        return here.read_text(encoding="utf-8")
    return FALLBACK_CHILD


def manifest_name(root: Path, boundary: dict):
    m = boundary.get("manifest")
    if not m:
        return None
    p = root / boundary["path"] / m
    if m == "package.json" and p.is_file():
        try:
            data = json.loads(p.read_text(encoding="utf-8", errors="replace"))
            return data.get("name") or data.get("description")
        except Exception:
            return None
    if m == "Cargo.toml" and p.is_file():
        text = p.read_text(encoding="utf-8", errors="replace")
        match = re.search(r'name\s*=\s*"([^"]+)"', text)
        return match.group(1) if match else None
    return None


def boundary_blurb(root: Path, b: dict) -> str:
    name = manifest_name(root, b)
    if name:
        return f"TODO(dox-init): {name} — replace with what lives here"
    return "TODO(dox-init): replace with what lives here"


def index_lines(root: Path, boundaries, parent: str, indent: str = ""):
    lines = []
    for b in boundaries:
        if b["parent"] != parent:
            continue
        rel = b["path"]
        child_rel = rel[len(parent) + 1:] if parent else rel
        target = f"{child_rel}/AGENTS.md"
        lines.append(
            f"{indent}- `{rel}/` — {boundary_blurb(root, b)} → `{target}`"
        )
    return lines


def scaffold(root: Path, apply: bool):
    info = scan(root)
    boundaries = info["proposed_boundaries"]
    plan = {
        "root": str(root),
        "classification": info["classification"],
        "apply": apply,
        "writes": [],
        "skips": [],
    }
    new_files = {}

    root_agents = root / "AGENTS.md"
    if root_agents.is_file():
        plan["skips"].append("AGENTS.md (exists — merge by hand, see SKILL.md)")
    else:
        text = load_template()
        project = root.resolve().name or "project"
        header = f"# {project} — DOX rail\n\nTODO(dox-init): one-line project summary.\n\n"
        text = header + text
        if info["classification"] == "empty":
            index = (
                "No child DOX docs yet. Create the first child AGENTS.md when a "
                "folder becomes a durable boundary (own purpose, rules, or "
                "workflow), list it here, and re-run this skill's check."
            )
        else:
            lines = index_lines(root, boundaries, "")
            listed = {b["path"] for b in boundaries if b["parent"] == ""}
            for b in boundaries:
                if b["path"] not in listed and b["parent"]:
                    lines.append(
                        f"- `{b['path']}/` — {boundary_blurb(root, b)} "
                        f"→ `{b['path']}/AGENTS.md`"
                    )
            index = "\n".join(lines) if lines else "No child DOX docs yet."
        if PLACEHOLDER in text:
            idx = text.index(PLACEHOLDER)
            line_start = text.rindex("\n", 0, idx) + 1
            line_end = text.find("\n", idx)
            text = text[:line_start] + index + text[line_end:]
        else:
            text = text.rstrip() + "\n\n" + index + "\n"
        new_files["AGENTS.md"] = text

    child_tpl = load_child_template()
    for b in boundaries:
        rel = f"{b['path']}/AGENTS.md"
        if (root / rel).is_file():
            plan["skips"].append(f"{rel} (exists)")
            continue
        kids = index_lines(root, boundaries, b["path"], indent="")
        child_index = "\n".join(kids) if kids else "No child DOX docs yet."
        content = (
            child_tpl.replace("{{name}}", b["path"].rsplit("/", 1)[-1])
            .replace("{{relpath}}", b["path"])
            .replace("{{purpose_hint}}", boundary_blurb(root, b)
                     .removeprefix("TODO(dox-init): "))
            .replace("{{child_index}}", child_index)
        )
        new_files[rel] = content

    plan["writes"] = sorted(new_files)
    if apply:
        for rel, content in sorted(new_files.items()):
            dest = root / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(content, encoding="utf-8")
    return plan


def index_refs(text: str):
    """Backticked AGENTS.md refs inside the Child DOX Index section."""
    m = re.search(r"^## Child DOX Index\s*$", text, re.M)
    if not m:
        return []
    rest = text[m.end():]
    nxt = re.search(r"^## ", rest, re.M)
    section = rest[: nxt.start()] if nxt else rest
    refs = []
    for mm in re.finditer(r"`([^`]+AGENTS\.md)`", section):
        refs.append(mm.group(1).strip())
    return refs


def resolve_candidates(base: Path, ref: str):
    """Accept doc-relative and project-root-relative index paths."""
    return {
        os.path.normpath((base / ref).as_posix()).replace(os.sep, "/"),
        os.path.normpath(ref).replace(os.sep, "/"),
    }


def check(root: Path):
    problems = []
    root_agents = root / "AGENTS.md"
    if not root_agents.is_file():
        return ["root AGENTS.md missing — run scaffold first"]

    info_files = collect_files(root)
    agents_files = sorted(
        f for f in info_files if f == "AGENTS.md" or f.endswith("/AGENTS.md")
    )
    if "AGENTS.md" not in agents_files:
        agents_files = ["AGENTS.md"] + agents_files

    texts = {}
    for rel in agents_files:
        p = root / rel
        if not p.is_file():
            problems.append(f"{rel}: listed by scan but missing on disk")
            continue
        texts[rel] = p.read_text(encoding="utf-8", errors="replace")

    for rel, text in texts.items():
        required = ROOT_SECTIONS if rel == "AGENTS.md" else CHILD_SECTIONS
        for sec in required:
            if sec not in text:
                problems.append(f"{rel}: missing section `{sec}`")
        if PLACEHOLDER in text:
            problems.append(
                f"{rel}: upstream placeholder still present — replace the "
                "Child DOX Index with the real index"
            )
        base = Path(rel).parent
        for ref in index_refs(text):
            if not any((root / c).is_file() for c in resolve_candidates(base, ref)):
                problems.append(f"{rel}: index entry `{ref}` does not resolve")

    for rel in agents_files:
        if rel == "AGENTS.md":
            continue
        d = rel[: -len("/AGENTS.md")]
        parts = d.split("/")
        ancestor = None
        for i in range(len(parts) - 1, -1, -1):
            cand = ("/".join(parts[:i]) + "/AGENTS.md") if i else "AGENTS.md"
            if cand in texts:
                ancestor = cand
                break
        if ancestor is None:
            problems.append(f"{rel}: no ancestor AGENTS.md found")
            continue
        anc_base = Path(ancestor).parent
        refs = set()
        for r in index_refs(texts[ancestor]):
            refs.update(resolve_candidates(anc_base, r))
        if rel not in refs:
            problems.append(
                f"{rel}: not listed in parent {ancestor} Child DOX Index"
            )
    return problems


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("scan", "scaffold", "check"):
        sp = sub.add_parser(name)
        sp.add_argument("--root", default=".", help="project root (default: cwd)")
        if name == "scaffold":
            sp.add_argument("--apply", action="store_true",
                            help="write files (default: dry-run plan only)")
    args = ap.parse_args(argv)
    root = Path(args.root).expanduser().resolve()
    if not root.is_dir():
        print(f"error: --root {root} is not a directory", file=sys.stderr)
        return 2

    if args.cmd == "scan":
        print(json.dumps(scan(root), indent=2))
        return 0
    if args.cmd == "scaffold":
        print(json.dumps(scaffold(root, args.apply), indent=2))
        return 0
    problems = check(root)
    if problems:
        print("DOX check FAILED:")
        for p in problems:
            print(f"  - {p}")
        return 1
    print(f"DOX check OK ({root})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
