#!/usr/bin/env node
// Re-apply the local pi-t3-bridge patch after any npm install.
//
// node_modules is gitignored, so every `npm install` restores the pristine
// upstream package and pstack.ts fails to load under Pi-Bolt. This runs as
// `postinstall` for that reason.
//
//   node patches/pi-t3-bridge.mjs           apply (idempotent)
//   node patches/pi-t3-bridge.mjs --check   verify only; exit 1 if missing
//
// The pstack extension imports pstack/skills/setup-pstack/scripts/t3-sheet.mjs.
// Its top-level CLI guard resolves process.argv[1] with realpathSync() whenever
// existsSync(argv[1]) is true. Under Pi-Bolt (compiled Bun binary) argv[1] is
// the virtual `/$bunfs/root/pi`: existsSync reports true, then realpathSync
// calls lstat and throws ENOENT (`lstat '/$bunfs/root/pi'`), so the whole
// pstack.ts extension fails to load. Guard the resolution with try/catch.

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const SRC = join(
	root,
	"node_modules",
	"pi-t3-bridge",
	"pstack",
	"skills",
	"setup-pstack",
	"scripts",
	"t3-sheet.mjs",
);
const checkOnly = process.argv.includes("--check");

const PATCH = {
	label: "pstack t3-sheet.mjs: CLI guard survives Pi-Bolt argv[1]",
	anchor: `const invoked = process.argv[1] && existsSync(process.argv[1]) ? realpathSync(process.argv[1]) : null;`,
	replacement: `// [local patch] Pi-Bolt is a compiled Bun binary: process.argv[1] is its
// virtual /$bunfs entry, which existsSync reports and realpathSync then fails
// to lstat (ENOENT), aborting every import of this module from pstack.ts.
let invoked = null;
if (process.argv[1] && existsSync(process.argv[1])) {
  try {
    invoked = realpathSync(process.argv[1]);
  } catch {
    invoked = null;
  }
}`,
	verify: (text) => text.includes("[local patch] Pi-Bolt is a compiled Bun binary"),
};

let failed = false;

let text;
try {
	text = readFileSync(SRC, "utf8");
} catch (error) {
	console.error(`pi-t3-bridge patch: cannot read ${SRC}: ${error.message}`);
	process.exit(checkOnly ? 1 : 0);
}

if (PATCH.verify(text)) {
	if (checkOnly) console.log(`ok   ${PATCH.label}`);
	else console.log(`keep ${PATCH.label} (already applied)`);
} else if (checkOnly) {
	console.error(`FAIL ${PATCH.label} — patch is NOT applied`);
	failed = true;
} else if (!text.includes(PATCH.anchor)) {
	console.error(`warn ${PATCH.label} — upstream anchor not found in t3-sheet.mjs.`);
	console.error("     Upstream pi-t3-bridge changed shape; re-read the failure and");
	console.error("     update patches/pi-t3-bridge.mjs.");
	failed = true;
} else {
	writeFileSync(SRC, text.replace(PATCH.anchor, PATCH.replacement));
	console.log(`fix  ${PATCH.label}`);
}

if (checkOnly && failed) {
	process.exit(1);
}
