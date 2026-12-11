import { createMDX } from 'fumadocs-mdx/next';

const withMDX = createMDX();

/** @type {import('next').NextConfig} */
const config = {
  output: 'export',
  trailingSlash: true,
  reactStrictMode: true,
  images: {
    unoptimized: true,
  },
  // Project site on GitHub Pages: https://cernoh.github.io/dendritic/
  // Empty locally, /dendritic in CI (see .github/workflows/docs.yml).
  basePath: process.env.NEXT_BASE_PATH || undefined,
};

export default withMDX(config);
