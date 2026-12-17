#!/usr/bin/env node
// Check pinned GitHub release versions in this repo against GitHub's latest
// releases. See scripts/AGENTS.md for scope and contracts.
//
// Usage:
//   node scripts/check-github-releases.mjs [--report-only]
//
// Exit status: 0 when every discovered pin matches its repo's latest release,
// 1 when any pin is outdated or a API lookup fails, unless --report-only.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const argv = process.argv.slice(2);
if (argv.includes('--help') || argv.includes('-h')) {
  console.log('Usage: node scripts/check-github-releases.mjs [--report-only]');
  console.log('');
  console.log('Scans modules/**/*.nix and flake.nix for pinned GitHub release tags,');
  console.log('compares each repository with GitHub releases/latest, and prints');
  console.log('pinned vs latest tag with the owning file.');
  console.log('');
  console.log('  --report-only   always exit 0 (reports outdated pins without failing)');
  process.exit(0);
}
const reportOnly = argv.includes('--report-only') || argv.includes('--no-fail');

const skipDirs = new Set([
  '.git',
  '.jj',
  '.worktrees',
  '.codegraph',
  '.pi',
  'artifacts',
  'node_modules',
  'result',
  'sessions',
]);

function collectNixFiles(dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (skipDirs.has(entry.name)) continue;
      out.push(...collectNixFiles(join(dir, entry.name)));
    } else if (entry.isFile() && entry.name.endsWith('.nix')) {
      out.push(join(dir, entry.name));
    }
  }
  return out;
}

const files = [];
const flakePath = join(repoRoot, 'flake.nix');
if (existsSync(flakePath)) files.push(flakePath);
const modulesDir = join(repoRoot, 'modules');
if (existsSync(modulesDir)) files.push(...collectNixFiles(modulesDir));

// Strip full-line Nix comments before extracting pins so prose examples do not
// become phantom packages.
function stripLineComments(text) {
  return text
    .split('\n')
    .map((line) => (line.trimStart().startsWith('#') ? '' : line))
    .join('\n');
}

function collectBindings(text) {
  const strings = new Map();
  const aliases = new Map();
  for (const match of text.matchAll(/\b([A-Za-z_][A-Za-z0-9_'-]*)\s*=\s*"([^"]*)"/g)) {
    strings.set(match[1], match[2]);
  }
  for (const match of text.matchAll(/\b([A-Za-z_][A-Za-z0-9_'-]*)\s*=\s*([A-Za-z_][A-Za-z0-9_'-]*)\s*;/g)) {
    if (!strings.has(match[1])) aliases.set(match[1], match[2]);
  }
  return { strings, aliases };
}

function resolveName(name, bindings, seen = new Set(), depth = 0) {
  if (seen.has(name) || depth > 8) return undefined;
  const nextSeen = new Set(seen).add(name);
  if (bindings.strings.has(name)) {
    const value = bindings.strings.get(name);
    return value.replace(/\$\{([A-Za-z_][A-Za-z0-9_'-]*)\}/g, (whole, ref) =>
      resolveName(ref, bindings, nextSeen, depth + 1) ?? whole,
    );
  }
  if (bindings.aliases.has(name)) {
    return resolveName(bindings.aliases.get(name), bindings, nextSeen, depth + 1);
  }
  return undefined;
}

function resolveString(raw, bindings) {
  return raw.replace(/\$\{([A-Za-z_][A-Za-z0-9_'-]*)\}/g, (whole, ref) =>
    resolveName(ref, bindings, new Set(), 0) ?? whole,
  );
}

const urlPatterns = [
  {
    kind: 'release asset',
    re: /https:\/\/github\.com\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+)\/releases\/download\/([^/\s"'`]+)\//g,
  },
  {
    kind: 'release tag',
    re: /https:\/\/github\.com\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+)\/releases\/tag\/([^/\s"'`]+)/g,
  },
  {
    kind: 'tag archive',
    re: /https:\/\/github\.com\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+)\/archive\/refs\/tags\/([^/\s"'`]+?)\.tar\.gz/g,
  },
];

const fetchFromGitHubRe = /\bfetchFromGitHub\s*\{((?:[^{}]|\$\{[^{}]*\})*)\}/g;

const repos = new Map();
const unresolved = [];

function addPin(owner, repo, rawTag, file, kind) {
  const entry = {
    repo: `${owner}/${repo}`,
    owner,
    repoName: repo,
    ref: relative(repoRoot, file),
    kind,
  };
  if (!rawTag || rawTag === 'latest' || /[$]/.test(rawTag)) {
    unresolved.push({ ...entry, rawTag });
    return;
  }
  let repoEntry = repos.get(entry.repo);
  if (!repoEntry) {
    repoEntry = { owner, repoName: repo, pins: new Map() };
    repos.set(entry.repo, repoEntry);
  }
  let pin = repoEntry.pins.get(rawTag);
  if (!pin) {
    pin = { tag: rawTag, refs: new Set(), kinds: new Set() };
    repoEntry.pins.set(rawTag, pin);
  }
  pin.refs.add(entry.ref);
  pin.kinds.add(kind);
}

for (const file of files) {
  const rawText = readFileSync(file, 'utf8');
  const text = stripLineComments(rawText);
  const bindings = collectBindings(text);

  for (const { kind, re } of urlPatterns) {
    for (const match of text.matchAll(re)) {
      const [, owner, repo, rawTag] = match;
      const tag = resolveString(rawTag, bindings);
      addPin(owner, repo, tag, file, kind);
    }
  }

  for (const blockMatch of text.matchAll(fetchFromGitHubRe)) {
    const block = blockMatch[1];
    const owner = block.match(/\bowner\s*=\s*"([^"]+)"/)?.[1];
    const repo = block.match(/\brepo\s*=\s*"([^"]+)"/)?.[1];
    const tag = block.match(/\btag\s*=\s*"([^"]+)"/)?.[1];
    if (owner && repo && tag) {
      addPin(
        resolveString(owner, bindings),
        resolveString(repo, bindings),
        resolveString(tag, bindings),
        file,
        'fetchFromGitHub tag',
      );
    }
  }
}

if (unresolved.length > 0) {
  for (const item of unresolved) {
    console.warn(`warning: could not resolve tag for ${item.repo} in ${item.ref} (${item.rawTag || 'empty'})`);
  }
}

const rows = [];
for (const repoEntry of repos.values()) {
  for (const pin of repoEntry.pins.values()) {
    rows.push({
      repo: `${repoEntry.owner}/${repoEntry.repoName}`,
      owner: repoEntry.owner,
      repoName: repoEntry.repoName,
      pinned: pin.tag,
      refs: [...pin.refs].sort().join(', '),
      kinds: [...pin.kinds].sort().join(' + '),
    });
  }
}
rows.sort((a, b) => a.repo.localeCompare(b.repo) || a.pinned.localeCompare(b.pinned));

function getToken() {
  const envToken = (process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '').trim();
  if (envToken) return envToken;
  try {
    const token = execFileSync('gh', ['auth', 'token'], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    return token || null;
  } catch {
    return null;
  }
}

async function ghGet(url, token) {
  const headers = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'dendritic-check-github-releases',
  };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(url, { headers });
  let data = null;
  try {
    data = await res.json();
  } catch {
    // non-JSON error body
  }
  return { res, data };
}

function apiError(res, data) {
  const message = data?.message ? `: ${data.message}` : `: HTTP ${res.status}`;
  const remaining = res.headers.get('x-ratelimit-remaining');
  if ((res.status === 403 || res.status === 429) && remaining === '0') {
    return `GitHub API rate limit reached${message}. Authenticate with \`gh auth login\` or set GITHUB_TOKEN.`;
  }
  return `GitHub API error${message}`;
}

const token = getToken();
const latestCache = new Map();

async function latestTag(owner, repo) {
  const key = `${owner}/${repo}`;
  if (latestCache.has(key)) return latestCache.get(key);
  const encoded = `${encodeURIComponent(owner)}/${encodeURIComponent(repo)}`;
  const lookup = (async () => {
    const { res, data } = await ghGet(`https://api.github.com/repos/${encoded}/releases/latest`, token);
    if (res.ok && data?.tag_name) return { tag: data.tag_name };
    if (res.status === 404) {
      const fallback = await ghGet(`https://api.github.com/repos/${encoded}/releases?per_page=5`, token);
      if (fallback.res.ok && Array.isArray(fallback.data)) {
        const release = fallback.data.find((entry) => !entry.draft);
        if (release?.tag_name) return { tag: release.tag_name };
      }
      if (!fallback.res.ok && fallback.res.status !== 404) {
        return { error: apiError(fallback.res, fallback.data) };
      }
      return { error: 'no GitHub releases found' };
    }
    return { error: apiError(res, data) };
  })();
  latestCache.set(key, lookup);
  return lookup;
}

function normalizeVersion(tag) {
  return tag.replace(/^[^0-9]*/, '');
}

// Small concurrency limit keeps unauthenticated lookups friendly.
async function mapLimit(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  async function worker() {
    while (next < items.length) {
      const index = next++;
      results[index] = await fn(items[index], index);
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

if (rows.length === 0) {
  console.error('No pinned GitHub releases found under modules/ or flake.nix.');
  process.exit(reportOnly ? 0 : 1);
}

const results = await mapLimit(rows, 4, async (row) => {
  const latest = await latestTag(row.owner, row.repoName);
  if (latest.error) return { ...row, latest: null, error: latest.error, status: 'ERROR' };
  const upToDate =
    row.pinned === latest.tag ||
    normalizeVersion(row.pinned) === normalizeVersion(latest.tag);
  return {
    ...row,
    latest: latest.tag,
    error: null,
    status: upToDate ? 'ok' : 'OUTDATED',
  };
});

const repoWidth = Math.max(4, ...results.map((row) => row.repo.length));
const pinnedWidth = Math.max(6, ...results.map((row) => row.pinned.length));
const latestWidth = Math.max(6, ...results.map((row) => (row.latest ?? '—').length));
const statusWidth = Math.max(6, ...results.map((row) => row.status.length));

console.log(`Checking ${results.length} pinned GitHub release(s) in ${repos.size} repositor${repos.size === 1 ? 'y' : 'ies'}...`);
console.log('');
console.log(
  [
    'REPO'.padEnd(repoWidth),
    'PINNED'.padEnd(pinnedWidth),
    'LATEST'.padEnd(latestWidth),
    'STATUS'.padEnd(statusWidth),
    'REF',
  ].join('  '),
);
console.log(
  [
    '-'.repeat(repoWidth),
    '-'.repeat(pinnedWidth),
    '-'.repeat(latestWidth),
    '-'.repeat(statusWidth),
    '---',
  ].join('  '),
);
for (const row of results) {
  console.log(
    [
      row.repo.padEnd(repoWidth),
      row.pinned.padEnd(pinnedWidth),
      (row.latest ?? '—').padEnd(latestWidth),
      row.status.padEnd(statusWidth),
      row.refs,
    ].join('  '),
  );
}

const errors = results.filter((row) => row.status === 'ERROR');
if (errors.length > 0) {
  console.log('');
  for (const row of errors) console.error(`error: ${row.repo}: ${row.error}`);
}

const outdated = results.filter((row) => row.status === 'OUTDATED');
const ok = results.filter((row) => row.status === 'ok');
console.log('');
console.log(
  `Summary: ${ok.length} up to date, ${outdated.length} outdated, ${errors.length} error(s).`,
);
if (unresolved.length > 0) console.log(`${unresolved.length} pin(s) had unresolved tags (see warnings).`);
if (outdated.length > 0) {
  console.log('Outdated:');
  for (const row of outdated) {
    console.log(`  ${row.repo}: ${row.pinned} -> ${row.latest} (${row.refs})`);
  }
}

if (!reportOnly && (outdated.length > 0 || errors.length > 0)) process.exit(1);
