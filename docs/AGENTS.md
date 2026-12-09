# docs — Fumadocs documentation site

## Purpose
Published documentation for this repository. The pages under `content/docs/`
were migrated from the former generated `openwiki/` tree; `docs/` is now the
documentation source of truth, published to GitHub Pages at
https://cernoh.github.io/dendritic/

## Ownership
- `content/docs/` — the documentation pages (`.mdx`), hand-authored, except
  `content/docs/modules/`, which is generated (see Local Contracts).
- `scripts/generate-agents-pages.mjs` — converts every `modules/**/AGENTS.md`
  into a page under `content/docs/modules/` mirroring its path.
- The Next.js/Fumadocs site itself in `docs/` — app code and site configuration.
- Deployment is owned by `.github/workflows/docs.yml` (see `.github/AGENTS.md`);
  this doc owns the site it builds and publishes.

## Local Contracts
- **Hand-authored pages have no generator.** Edit the `.mdx` files under
  `content/docs/` directly (outside `modules/`); do not regenerate them from
  OpenWiki. The generated `openwiki/` tree is no longer committed.
- **`content/docs/modules/` is generated, never hand-edited.** It is
  gitignored and rebuilt from `modules/**/AGENTS.md` by
  `scripts/generate-agents-pages.mjs`, which runs automatically before
  `npm run dev` and `npm run build` (`predev`/`prebuild`). To refresh it by
  hand: `node scripts/generate-agents-pages.mjs` from `docs/`. Each
  `AGENTS.md` becomes its directory's `index.mdx`; `node_modules` trees are
  skipped. The script escapes MDX-significant prose (`<`, `{`, and pipes
  inside table code spans) — a build error like `x is not defined` on a
  module page means a new construct escaped that handling; fix the script,
  not the generated page.
- **Feature `options` pages are generated from the feature's Nix files.**
  `npm run generate` additionally runs `scripts/generate-options-pages.mjs`,
  which statically parses every `*.nix` under `modules/features/<name>/`
  (outside `home/`) for declarations under `options.<path>` — dotted or
  nested attrsets, `lib.mkOption { type; default; description; }`,
  `lib.mkEnableOption "..."` — and writes
  `content/docs/modules/features/<name>/options.mdx` listing each option's
  path, type, default (or `defaultText`), and description, with the
  declaration linked to its line on GitHub (`blob/main/<file>#L<n>`).
  Feature pages
  link to it; features declaring no options get a page saying so. The
  parser reads source text, not evaluation: dynamically generated
  declarations are invisible to it. Authoring rules that keep declarations
  parseable and the pages truthful are in `modules/features/AGENTS.md`
  ("Declare tunable knobs as options").
- **Every page is copyable as Markdown for agents.** `lib/source.ts` exports
  `docsLlms` (raw `.mdx` source, frontmatter stripped); static routes serve
  `/llms.txt` (index linking each page's `.md`), `/llms-full.txt` (every page
  in one file), and per-page Markdown under `/llms.mdx<page>.md`. Docs pages
  render `MarkdownCopyButton` + `ViewOptionsPopover` under the title. Keep
  `renderPage` on `getText('raw')`: `'processed'` renders the compiled page
  and executes MDX expressions from the generated module pages.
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
test -f out/llms.txt && test -f out/llms-full.txt
test -f out/llms.mdx/docs/quickstart.md
test -f out/docs/modules/features/fish/index.html
test -f out/docs/modules/features/mango/options/index.html
```

## Child DOX Index
None.
