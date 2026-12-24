#!/usr/bin/env node
// Re-apply the local pi-t3-bridge patches after any npm install.
//
// node_modules is gitignored, so every `npm install` restores pristine upstream
// files. This runs as `postinstall` for that reason.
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
//
// The NixOS hunk makes the delegated-child sandbox usable on NixOS:
// `BWRAP_PATHS` gains the root-owned system profile `/run/current-system/sw/bin/bwrap`,
// and bash/true resolve to that profile because NixOS has no /bin/bash or
// /bin/true. On macOS/Linux with /usr/bin/bwrap, the original paths still win.
//
// The steer hunk passes the session id into pi-ai's streamSimple options, so
// OpenCode's gateway receives x-opencode-session instead of answering 400
// MissingSessionID.

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const t3 = join(root, "node_modules", "pi-t3-bridge");
const checkOnly = process.argv.includes("--check");

const PATCHES = [
	{
		label: "pstack t3-sheet.mjs: CLI guard survives Pi-Bolt argv[1]",
		file: join(t3, "pstack", "skills", "setup-pstack", "scripts", "t3-sheet.mjs"),
		edits: [
			{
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
			},
		],
	},
	{
		label: "pstack sandbox.ts: NixOS bwrap, bash and true paths",
		file: join(t3, "src", "pstack", "sandbox.ts"),
		edits: [
			{
				anchor: `const BWRAP_PATHS = ["/usr/bin/bwrap", "/usr/local/bin/bwrap"];`,
				replacement: `// [local patch] NixOS has no /usr/bin/bwrap; the system profile path is
// root-owned and immutable like the two upstream candidates.
const BWRAP_PATHS = [
  "/usr/bin/bwrap",
  "/usr/local/bin/bwrap",
  "/run/current-system/sw/bin/bwrap",
];

// [local patch] NixOS provides no /bin/bash or /bin/true; the system profile
// carries both, and macOS keeps the original paths.
export const BASH = existsSync("/bin/bash")
  ? "/bin/bash"
  : "/run/current-system/sw/bin/bash";
export const TRUE = existsSync("/bin/true")
  ? "/bin/true"
  : "/run/current-system/sw/bin/true";`,
			},
			{
				anchor: `  "--",
  "/bin/bash",
  "-c",
  command,
];`,
				replacement: `  "--",
  BASH,
  "-c",
  command,
];`,
			},
			{
				anchor: `await run(bwrap, ["--ro-bind", "/", "/", "--", "/bin/true"], {`,
				replacement: `await run(bwrap, ["--ro-bind", "/", "/", "--", TRUE], {`,
			},
		],
	},
	{
		label: "pstack child.ts: use resolved BASH for child shell commands",
		file: join(t3, "src", "pstack", "child.ts"),
		edits: [
			{
				anchor: `import {
  chooseSandbox,
  real,
  sandboxLabel,
  unavailableReason,
  wrap,
} from "./sandbox.ts";`,
				replacement: `import {
  BASH,
  chooseSandbox,
  real,
  sandboxLabel,
  unavailableReason,
  wrap,
} from "./sandbox.ts";`,
			},
			{
				anchor: `    const { stdout } = await run(
      "/bin/bash",
      [`,
				replacement: `    const { stdout } = await run(
      BASH,
      [`,
			},
			{
				anchor: `const { stdout, stderr } = await run("/bin/bash", ["-c", wrapped], {`,
				replacement: `const { stdout, stderr } = await run(BASH, ["-c", wrapped], {`,
			},
		],
	},
	{
		label: "steer-judge.ts: OpenCode session header for the classifier call",
		file: join(t3, "src", "bridge", "steer-judge.ts"),
		edits: [
			{
				anchor: `        },
        { signal }
      )
      .result();`,
				replacement: `        },
        {
          // [local patch] OpenCode's gateway rejects requests without
          // x-opencode-session; pi-ai adds it from options.sessionId.
          cacheRetention: "none",
          sessionId: ctx.sessionManager.getSessionId(),
          signal,
        }
      )
      .result();`,
			},
		],
	},
];

let failed = false;

for (const patch of PATCHES) {
	let text;
	try {
		text = readFileSync(patch.file, "utf8");
	} catch (error) {
		console.error(`pi-t3-bridge patch: cannot read ${patch.file}: ${error.message}`);
		failed = true;
		continue;
	}

	let changed = false;
	let applied = true;

	for (const edit of patch.edits) {
		if (text.includes(edit.replacement)) {
			continue;
		}

		applied = false;

		if (checkOnly) {
			continue;
		}

		if (!text.includes(edit.anchor)) {
			console.error(`warn ${patch.label} — upstream anchor not found in ${patch.file}.`);
			console.error("     Upstream pi-t3-bridge changed shape; re-read the failure and");
			console.error("     update patches/pi-t3-bridge.mjs.");
			failed = true;
			continue;
		}

		text = text.replace(edit.anchor, edit.replacement);
		changed = true;
	}

	if (applied) {
		if (checkOnly) console.log(`ok   ${patch.label}`);
		else console.log(`keep ${patch.label} (already applied)`);
	} else if (checkOnly) {
		console.error(`FAIL ${patch.label} — patch is NOT applied`);
		failed = true;
	} else if (changed) {
		writeFileSync(patch.file, text);
		console.log(`fix  ${patch.label}`);
	}
}

if (checkOnly && failed) {
	process.exit(1);
}
