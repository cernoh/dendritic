import { docsLlms } from '@/lib/source';

export const revalidate = false;

// Per-page Markdown for agents, served under /llms.mdx<page>.md
// (e.g. /llms.mdx/docs/quickstart.md) so the URLs cannot clash with the
// HTML page routes in the static export.
export async function generateStaticParams() {
  const files = await docsLlms.files();
  return files
    .filter((file) => file.endsWith('.md'))
    .map((file) => ({ slug: file.replace(/^\//, '').split('/') }));
}

export async function GET(
  _request: Request,
  { params }: { params: Promise<{ slug?: string[] }> },
) {
  const { slug } = await params;
  const response = await docsLlms.serve(`/${(slug ?? []).join('/')}`);
  return response ?? new Response('Not found', { status: 404 });
}
