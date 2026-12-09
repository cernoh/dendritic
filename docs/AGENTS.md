# docs — Fumadocs documentation site

## Purpose
Published documentation for this repository. The pages under `content/docs/`
were migrated from the former generated `openwiki/` tree; `docs/` is now the
documentation source of truth, published to GitHub Pages at
https://cernoh.github.io/dendritic/

## Ownership
- `content/docs/` — the documentation pages (`.mdx`), hand-authored.
- The Next.js/Fumadocs site itself in `docs/` — app code and site configuration.
- Deployment is owned by `.github/workflows/docs.yml` (see `.github/AGENTS.md`);
  this doc owns the site it builds and publishes.

## Local Contracts
- **Hand-authored now — no generator owns these pages.** Edit the `.mdx`
  files under `content/docs/` directly; do not regenerate them from OpenWiki.
  The generated `openwiki/` tree is no longer committed.
- **Static export only.** Next.js is configured with `output: 'export'`;
  GitHub Pages is static hosting only, so the site must remain a static
  export with no server runtime.
- **`basePath` comes from the environment.** `NEXT_BASE_PATH` is empty
  locally and `/dendritic` for the `cernoh/dendritic` project site on
  GitHub Pages.
- **Deployed by `.github/workflows/docs.yml`** on push to `main` touching
  `docs/**`, publishing the static export to GitHub Pages.

## Work Guidance
- Edit pages directly under `content/docs/`.
- Local development, from `docs/`: `npm run dev`
- Local build, from `docs/`: `npm run build`

## Verification
```sh
cd docs && npm run build
test -d out
```

## Child DOX Index
None.
