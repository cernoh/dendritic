import { docsLlms } from '@/lib/source';

export const revalidate = false;

export async function GET() {
  // serve() rather than index(): only serve() marks the links in the
  // index as Markdown files instead of HTML pages.
  return (await docsLlms.serve('/llms.txt')) ?? new Response('Not found', { status: 404 });
}
