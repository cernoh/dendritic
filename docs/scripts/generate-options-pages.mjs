#!/usr/bin/env node
// Generate an `options` docs page for every feature under modules/features/.
//
// The script statically parses the feature's Nix files (no evaluation):
// option declarations assigned under `options.<path>` — dotted assignments,
// nested attrsets (`options.x = { ... }`), `lib.mkOption { type; default;
// description; }` and `lib.mkEnableOption "..."` — become one entry per
// option on /docs/modules/features/<name>/options, with its type, default
// value (or defaultText), and description.
//
// Authoring rules that keep this working (see modules/features/AGENTS.md):
// declare tunable knobs as real options with an explicit default and a
// description; do not generate declarations dynamically.
//
// The generated tree is gitignored and rebuilt by the predev/prebuild hooks
// (via `npm run generate` in docs/package.json), after
// generate-agents-pages.mjs. Run by hand: node scripts/generate-options-pages.mjs
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const docsDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = resolve(docsDir, '..');
const featuresDir = join(repoRoot, 'modules', 'features');
const outRoot = join(docsDir, 'content', 'docs', 'modules', 'features');

function humanize(name) {
  return name
    .split('-')
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1))
    .join(' ');
}

// ---------------------------------------------------------------------------
// Minimal Nix tokenizer: enough structure to find `options` declarations and
// slice expressions back out of the source verbatim. Strings and indented
// strings are single tokens; comments are dropped.

function tokenize(src) {
  const tokens = [];
  let i = 0;
  const push = (type, start, end) =>
    tokens.push({ type, value: src.slice(start, end), start, end });

  while (i < src.length) {
    const c = src[i];
    if (c === ' ' || c === '\t' || c === '\n' || c === '\r') {
      i++;
      continue;
    }
    if (c === '#') {
      while (i < src.length && src[i] !== '\n') i++;
      continue;
    }
    if (src.startsWith('/*', i)) {
      const end = src.indexOf('*/', i + 2);
      i = end === -1 ? src.length : end + 2;
      continue;
    }
    if (src.startsWith("''", i)) {
      const start = i;
      i += 2;
      while (i < src.length) {
        if (src.startsWith("''$", i) || src.startsWith("'''", i) || src.startsWith("''\\", i)) {
          i += 3;
          continue;
        }
        if (src.startsWith("''", i)) {
          i += 2;
          break;
        }
        i++;
      }
      push('string', start, i);
      continue;
    }
    if (c === '"') {
      const start = i;
      i++;
      let interpDepth = 0;
      while (i < src.length) {
        if (interpDepth === 0 && src[i] === '\\') {
          i += 2;
          continue;
        }
        if (src.startsWith('${', i)) {
          interpDepth++;
          i += 2;
          continue;
        }
        if (interpDepth > 0) {
          if (src[i] === '{') interpDepth++;
          else if (src[i] === '}') interpDepth--;
          i++;
          continue;
        }
        if (src[i] === '"') {
          i++;
          break;
        }
        i++;
      }
      push('string', start, i);
      continue;
    }
    if (/[A-Za-z_]/.test(c)) {
      const start = i;
      while (i < src.length && /[A-Za-z0-9_'./-]/.test(src[i]) && src[i] !== '.') i++;
      // Nix identifiers may contain '-' but a trailing '-' before '.' or
      // whitespace is usually an operator in prose; keep it simple.
      push('ident', start, i);
      continue;
    }
    if (/[0-9]/.test(c)) {
      const start = i;
      while (i < src.length && /[0-9a-zA-Z._]/.test(src[i])) i++;
      push('number', start, i);
      continue;
    }
    push('symbol', i, i + 1);
    i++;
  }
  return tokens;
}

function unquote(raw) {
  if (raw.startsWith("''")) {
    let body = raw.slice(2, -2);
    body = body.replace(/^'\n/, '').replace(/^\n/, '');
    const lines = body.split('\n');
    const indents = lines
      .filter((l) => l.trim() !== '')
      .map((l) => l.match(/^\s*/)[0].length);
    const min = indents.length ? Math.min(...indents) : 0;
    return lines.map((l) => l.slice(min)).join('\n').trim();
  }
  if (raw.startsWith('"')) {
    return raw
      .slice(1, -1)
      .replace(/\\"/g, '"')
      .replace(/\\n/g, '\n')
      .replace(/\\\\/g, '\\')
      .trim();
  }
  return raw;
}

function normalizeExpr(src, exprTokens) {
  if (exprTokens.length === 0) return '';
  const raw = src
    .slice(exprTokens[0].start, exprTokens[exprTokens.length - 1].end)
    .replace(/\s+/g, ' ')
    .trim();
  return raw.length > 200 ? `${raw.slice(0, 197)}…` : raw;
}

/** Collect expression tokens from pos until ';' at depth 0. Returns [tokens, nextPos]. */
function collectExpr(tokens, pos) {
  const out = [];
  let depth = 0;
  while (pos < tokens.length) {
    const t = tokens[pos];
    if (depth === 0 && (t.value === ';' || t.value === '}')) break;
    if (t.value === '{' || t.value === '[' || t.value === '(') depth++;
    else if (t.value === '}' || t.value === ']' || t.value === ')') depth--;
    out.push(t);
    pos++;
  }
  return [out, pos];
}

/**
 * Parse an attrset starting at tokens[pos] === '{'.
 * Calls emit(pathSegments, exprTokens) for each leaf entry, recursing into
 * nested attrsets. Returns the position just past the matching '}'.
 */
function parseAttrset(tokens, pos, basePath, emit, recurse = true) {
  pos++; // consume '{'
  while (pos < tokens.length && tokens[pos].value !== '}') {
    if (tokens[pos].value === ';') {
      pos++;
      continue;
    }
    // Entry path: segment (.segment)*
    const path = [];
    let tok = tokens[pos];
    if (tok.type !== 'ident' && tok.type !== 'string') {
      pos++; // inherit, dynamic attr names, etc: skip a token and resync
      continue;
    }
    path.push(tok.type === 'string' ? unquote(tok.value) : tok.value);
    pos++;
    while (tokens[pos]?.value === '.' && (tokens[pos + 1]?.type === 'ident' || tokens[pos + 1]?.type === 'string')) {
      const seg = tokens[pos + 1];
      path.push(seg.type === 'string' ? unquote(seg.value) : seg.value);
      pos += 2;
    }
    if (tokens[pos]?.value !== '=') {
      // Not an assignment (inherit etc): skip to ';'
      while (pos < tokens.length && tokens[pos].value !== ';' && tokens[pos].value !== '}') pos++;
      if (tokens[pos]?.value === ';') pos++;
      continue;
    }
    pos++; // consume '='
    const fullPath = [...basePath, ...path];
    if (recurse && tokens[pos]?.value === '{') {
      pos = parseAttrset(tokens, pos, fullPath, emit, recurse);
    } else {
      const [expr, next] = collectExpr(tokens, pos);
      emit(fullPath, expr);
      pos = next;
    }
    if (tokens[pos]?.value === ';') pos++;
  }
  return pos + 1; // consume '}'
}

function findOptions(src, file) {
  const tokens = tokenize(src);
  const results = [];
  const emit = (path, exprTokens) => {
    const exprText = normalizeExpr(src, exprTokens);
    const record = { path: path.join('.'), file, type: '', default: '', description: '' };

    const enableIdx = exprTokens.findIndex((t) => /(^|\.)mkEnableOption$/.test(t.value));
    const optionIdx = exprTokens.findIndex((t) => /(^|\.)mkOption$/.test(t.value));

    if (enableIdx >= 0) {
      const str = exprTokens.slice(enableIdx + 1).find((t) => t.type === 'string');
      record.type = 'boolean';
      record.default = 'false';
      record.description = str ? unquote(str.value) : '';
    } else if (optionIdx >= 0) {
      const braceIdx = exprTokens.findIndex((t, i) => i > optionIdx && t.value === '{');
      if (braceIdx >= 0) {
        const fields = {};
        // No recursion: field values (like a `{ }` or palette default) are
        // captured verbatim, not walked as nested option sets.
        parseAttrset(
          exprTokens,
          braceIdx,
          [],
          (fieldPath, fieldExpr) => {
            fields[fieldPath.join('.')] = fieldExpr;
          },
          false,
        );
        if (fields.type) record.type = normalizeExpr(src, fields.type);
        if (fields.defaultText) record.default = normalizeExpr(src, fields.defaultText);
        else if (fields.default) record.default = normalizeExpr(src, fields.default);
        if (fields.description) {
          const str = fields.description.find((t) => t.type === 'string');
          record.description = str ? unquote(str.value) : normalizeExpr(src, fields.description);
        }
      }
      if (!record.default && !record.type) record.default = exprText;
    } else {
      record.default = exprText;
    }
    // Link target: the line of the mkOption/mkEnableOption construct.
    const declTok = exprTokens[enableIdx] ?? exprTokens[optionIdx] ?? exprTokens[0];
    record.line = declTok ? src.slice(0, declTok.start).split('\n').length : 0;
    record.relFile = relative(repoRoot, file).split('\\').join('/');
    results.push(record);
  };

  for (let i = 0; i < tokens.length; i++) {
    const tok = tokens[i];
    if (tok.type !== 'ident' || tok.value !== 'options') continue;
    if (tokens[i - 1]?.value === '.') continue;

    const path = [];
    let pos = i + 1;
    if (tokens[pos]?.value === '.') {
      pos++;
      let ok = true;
      while (pos < tokens.length) {
        const seg = tokens[pos];
        if (seg.type !== 'ident' && seg.type !== 'string') {
          ok = false;
          break;
        }
        path.push(seg.type === 'string' ? unquote(seg.value) : seg.value);
        pos++;
        if (tokens[pos]?.value === '.' && (tokens[pos + 1]?.type === 'ident' || tokens[pos + 1]?.type === 'string')) {
          pos++;
          continue;
        }
        break;
      }
      if (!ok || tokens[pos]?.value !== '=') continue;
      pos++;
    } else if (tokens[pos]?.value === '=') {
      pos++;
    } else {
      continue;
    }

    if (tokens[pos]?.value === '{') {
      parseAttrset(tokens, pos, path, emit);
    } else {
      const [expr] = collectExpr(tokens, pos);
      emit(path, expr);
    }
  }
  return results;
}

// ---------------------------------------------------------------------------
// Page rendering

function collectNixFiles(dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name === 'home') continue;
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...collectNixFiles(full));
    else if (entry.isFile() && entry.name.endsWith('.nix')) out.push(full);
  }
  return out.sort();
}

/** Escape MDX-significant characters outside inline code spans. */
function escapeMdxProse(text) {
  return text
    .split(/(`+[^`]*?`+)/g)
    .map((part, i) => (i % 2 === 1 ? part : part.replace(/</g, '\\<').replace(/\{/g, '\\{')))
    .join('');
}

function inlineCode(text) {
  const maxRun = Math.max(0, ...[...text.matchAll(/`+/g)].map((m) => m[0].length));
  const fence = '`'.repeat(maxRun + 1);
  const pad = text.startsWith('`') || text.endsWith('`') ? ' ' : '';
  return `${fence}${pad}${text}${pad}${fence}`;
}

function renderPage(feature, featureDir, options) {
  const title = `${humanize(feature)} options`;
  const relFeature = `modules/features/${feature}`;
  const lines = [
    '---',
    `title: ${JSON.stringify(title)}`,
    '---',
    '',
    `{/* Generated by docs/scripts/generate-options-pages.mjs from the Nix files under ${relFeature}/. Do not edit; declare options in the feature's Nix files and regenerate. */}`,
    '',
    `Options declared by the modules in \`${relFeature}/\`. Importing the feature's module is what enables it; these options tune it where it is used.`,
    '',
  ];

  if (options.length === 0) {
    lines.push(
      'This feature declares no NixOS, Home Manager, or flake-parts options. ' +
        'Its behaviour is fixed in its Nix files; to change a value, edit the module itself.',
      '',
    );
  } else {
    for (const opt of options) {
      lines.push(`### ${inlineCode(opt.path)}`, '');
      if (opt.type) lines.push(`- **Type:** ${inlineCode(opt.type)}`);
      lines.push(`- **Default:** ${opt.default ? inlineCode(opt.default) : '— (no default; required)'}`);
      if (opt.description) {
        lines.push(`- **Description:** ${escapeMdxProse(opt.description.replace(/\s+/g, ' '))}`);
      }
      const sourceUrl = `https://github.com/cernoh/dendritic/blob/main/${opt.relFile}${opt.line ? `#L${opt.line}` : ''}`;
      lines.push(`- **Declared in:** [\`${opt.relFile}${opt.line ? `#L${opt.line}` : ''}\`](${sourceUrl})`, '');
    }
  }
  return { title, content: `${lines.join('\n')}\n` };
}

// ---------------------------------------------------------------------------

if (!existsSync(outRoot)) {
  console.error(`Generated tree missing at ${outRoot}; run generate-agents-pages.mjs first.`);
  process.exit(1);
}

const featureDirs = readdirSync(featuresDir, { withFileTypes: true })
  .filter((e) => e.isDirectory())
  .map((e) => e.name)
  .sort();

let pageCount = 0;
let optionCount = 0;
const featuresMetaPath = join(outRoot, 'meta.json');

for (const feature of featureDirs) {
  const featureDir = join(featuresDir, feature);
  const nixFiles = collectNixFiles(featureDir);
  if (nixFiles.length === 0) continue;

  let options = [];
  for (const file of nixFiles) {
    options.push(...findOptions(readFileSync(file, 'utf8'), file));
  }
  // Dedupe by path (the same option is often declared in both the NixOS and
  // Home Manager halves); keep the first declaration.
  const seen = new Set();
  options = options
    .filter((o) => (seen.has(o.path) ? false : (seen.add(o.path), true)))
    .sort((a, b) => a.path.localeCompare(b.path));

  const outDir = join(outRoot, feature);
  mkdirSync(outDir, { recursive: true });
  const { content } = renderPage(feature, featureDir, options);
  writeFileSync(join(outDir, 'options.mdx'), content);
  pageCount++;
  optionCount += options.length;

  // Insert "options" into the feature folder's meta.json after "index".
  const metaPath = join(outDir, 'meta.json');
  let meta;
  if (existsSync(metaPath)) {
    meta = JSON.parse(readFileSync(metaPath, 'utf8'));
  } else {
    meta = { title: humanize(feature), pages: [] };
  }
  if (!meta.pages.includes('options')) {
    const at = meta.pages.indexOf('index');
    meta.pages.splice(at === -1 ? 0 : at + 1, 0, 'options');
    writeFileSync(metaPath, `${JSON.stringify(meta, null, 2)}\n`);
  }

  // Ensure the feature itself is listed in the features folder meta, so the
  // options page is reachable even for features without an AGENTS.md.
  if (existsSync(featuresMetaPath)) {
    const parent = JSON.parse(readFileSync(featuresMetaPath, 'utf8'));
    if (!parent.pages.includes(feature)) {
      parent.pages.push(feature);
      parent.pages.sort((a, b) => (a === 'index' ? -1 : b === 'index' ? 1 : a.localeCompare(b)));
      writeFileSync(featuresMetaPath, `${JSON.stringify(parent, null, 2)}\n`);
    }
  }
}

console.log(`Generated ${pageCount} options pages (${optionCount} options) in ${relative(repoRoot, outRoot)}`);
