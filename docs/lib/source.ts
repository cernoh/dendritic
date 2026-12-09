import { llms, loader } from 'fumadocs-core/source';
import { docsRoute } from './shared';
import { defineDocs } from 'fumadocs-mdx/macro';
import { metaSchema, pageSchema } from 'fumadocs-core/source/schema';

const docs = defineDocs({
  dir: 'content/docs',
  docs: {
    schema: pageSchema,
  },
  meta: {
    schema: metaSchema,
  },
});

// See https://fumadocs.dev/docs/headless/source-api for more info
export const source = loader({
  baseUrl: docsRoute,
  source: docs.toFumadocsSource(),
  plugins: [],
});

// Markdown representations for agents: /llms.txt, /llms-full.txt and the
// per-page .md files served under /llms.mdx/ (see app/llms.mdx route).
// https://www.fumadocs.dev/docs/next/integrations/llms
export const docsLlms = llms(source, {
  // 'raw' (the .mdx source verbatim) rather than 'processed': processed
  // renders the compiled page, which executes any MDX expressions the
  // generated module pages contain. Frontmatter is stripped so the copy
  // starts at the page title.
  renderPage: async (page) => {
    const raw = await page.data.getText('raw');
    const body = raw
      .replace(/^---\n[\s\S]*?\n---\n+/, '')
      .replace(/\{\/\*[\s\S]*?\*\/\}\n+/g, '');
    return `# ${page.data.title} (${page.url})\n\n${body}`;
  },
});
