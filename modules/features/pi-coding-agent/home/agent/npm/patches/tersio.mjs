#!/usr/bin/env node
// Re-apply the local tersio patch to the global npm install after any update.
//
// Tersio is installed globally under the npm prefix (~/.npm-global here), not as
// a local pi package. A global npm update or `tersio update` restores pristine
// upstream files and `tersio doctor` goes back to reporting a phantom 150-file
// fault; this runs as pi npm `postinstall` so the patch follows those updates.
//
//   node patches/tersio.mjs           apply (idempotent)
//   node patches/tersio.mjs --check   verify only; exit 1 if missing
//
// One file per package, three concerns. This header covers the diagnose-shape
// fault; the path-install detection patch and the CodeGraph worker-entry patch
// have their own blocks below.
//
// The fault: `tersio doctor` and the dashboard compare every host that reads as
// installed against a *copied* add-on tree, but pi can be installed in two
// mutually exclusive shapes and only one of them has a tree:
//
//   package mode — a host reads `@krtclcdy/tersio` from an npm package install
//                  (the global install here), so the add-ons load from there
//                  and nothing is written to the host's extensions tree;
//   tree mode    — `tersio install --host pi` copies 150 files into
//                  ~/.pi/agent/extensions. Upstream warns when both exist:
//                  "pi also has a tersio package … or both copies load".
//
// With package mode the tree comparison has nothing to compare, so doctor
// reports "Add-on tree content: 150 declared files not written" as an issue and
// tells you to run `tersio doctor --fix extensions` — which does nothing,
// because that repair deliberately skips a tree where zero files are present
// (`present === 0` in doctor-fix.js). A row whose printed remedy cannot clear it
// is the bug this patch fixes, not a state to repair.
//
// The guard is "package install with no tree file on disk", not "package
// install", so a genuinely half-written tree is still caught: once one declared
// file exists the comparison runs as before. omp keeps its check — its plugin
// directory is the package itself, so every declared file is present there.
//
// Verified 2026-11-13 against tersio 2.25.20 (latest on npm): before, doctor
// reported 13 checks with 2 missing; after, 13 checks with 0 missing. See
// ~/.pi/agent/AGENTS.md ("Extension version pins" → tersio) for the install
// model.

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const PACKAGE =
	process.env.TERSIO_PACKAGE_DIR ??
	join(homedir(), ".npm-global", "lib", "node_modules", "@krtclcdy", "tersio");
const TERSIO = join(PACKAGE, "dist", "cli");
const checkOnly = process.argv.includes("--check");

if (!existsSync(PACKAGE)) {
	console.log(`tersio patch: ${PACKAGE} not installed; skipping`);
	process.exit(0);
}

const GUARD = `        // [local patch] Package-installed host, no tree file on disk: the
        // add-ons load from its npm package, so there is nothing to compare —
        // and a half-written tree still gets caught, since one present file
        // puts the comparison back.
        if (
            host.via === "package" &&
            host.id !== "dsh" &&
            treeFilesFor(treeId).every((rel) => !existsSync(path.join(base, ...rel.split("/"))))
        )
            continue;`;

// doctor.js — the per-file tree comparison ("Per-host add-on files").
const DOCTOR_COMPARE = {
	file: join(TERSIO, "doctor.js"),
	label: "doctor.js: tree comparison skip for package-installed pi",
	anchor: `        const treeId = host.id === 'omp' ? 'opencode' : host.id;
        const base = treeBaseFor(host);
        let onDisk = new Set(hostTreeFiles(base).filter((rel) => path.extname(rel) !== '.js'));`,
	replacement: `        const treeId = host.id === 'omp' ? 'opencode' : host.id;
        const base = treeBaseFor(host);
${GUARD}
        let onDisk = new Set(hostTreeFiles(base).filter((rel) => path.extname(rel) !== '.js'));`,
	verify: (text) => text.includes("[local patch] Package-installed host"),
};

// doctor.js — the "Add-on tree content" issue row.
const DOCTOR_UNWRITTEN = {
	file: join(TERSIO, "doctor.js"),
	label: "doctor.js: unwritten-tree issue skip for package-installed pi",
	anchor: `            const treeId = host.id === 'omp' ? 'opencode' : host.id;
            const base = treeBaseFor(host);
            for (const rel of treeFilesFor(treeId)) {`,
	replacement: `            const treeId = host.id === 'omp' ? 'opencode' : host.id;
            const base = treeBaseFor(host);
${GUARD.replace(/^ {8}/gm, "            ")}
            for (const rel of treeFilesFor(treeId)) {`,
	verify: (text) => text.includes("[local patch] Package-installed host", text.indexOf("unwrittenTreeFiles")),
};

// doctor.js — the Ponytail per-host compare, same package-install mismatch.
const DOCTOR_PONYTAIL = {
	file: join(TERSIO, "doctor.js"),
	label: "doctor.js: skip copied Ponytail tree compare for package-installed hosts",
	anchor: `    for (const host of hosts.filter((h) => h.installed && !isPluginHost(h.id))) {
        const copy = ponytailLoads[host.id];
        if (!copy)
            continue;
        for (const rel of copy.files) {`,
	replacement: `    for (const host of hosts.filter((h) => h.installed && !isPluginHost(h.id))) {
        const copy = ponytailLoads[host.id];
        if (!copy)
            continue;
        // [local patch] Path/package install with no copied Ponytail tree loads the bundled copy.
        if (host.via === 'package' && host.id !== 'dsh' && !existsSync(copy.dir))
            continue;
        for (const rel of copy.files) {`,
	verify: (text) => text.includes("[local patch] Path/package install with no copied Ponytail tree"),
};

// host-tree.js — the same comparison behind the dashboard's diagnosis.
const HOST_TREE = {
	file: join(TERSIO, "host-tree.js"),
	label: "host-tree.js: dashboard tree comparison skip for package-installed pi",
	anchor: `        const treeId = host.id === 'omp' ? 'opencode' : host.id;
        const base = host.id === 'omp' ? pluginExtDir : hostExtensionsDir(host.id);
        let onDisk = new Set(hostTreeFiles(base).filter((rel) => path.extname(rel) !== '.js'));`,
	replacement: `        const treeId = host.id === 'omp' ? 'opencode' : host.id;
        const base = host.id === 'omp' ? pluginExtDir : hostExtensionsDir(host.id);
${GUARD}
        let onDisk = new Set(hostTreeFiles(base).filter((rel) => path.extname(rel) !== '.js'));`,
	verify: (text) => text.includes("[local patch] Package-installed host"),
};

// Host detection — path/global package installs for Pi and OpenCode.
//
// Upstream `hosts.js` only recognizes Pi as installed when
// `~/.pi/agent/npm/node_modules/@krtclcdy/tersio` or a copied tree exists, and
// OpenCode only when opencode.json names `.../opencode/plugins/tersio` or its
// tree exists. A package source pointing at the global npm install satisfies
// neither, so `tersio doctor` reports both hosts not installed. Resolve the
// declared path source to the real package directory (package.json name must
// match) and let the existing `via: package` branch report it; the doctor's
// package-mode guard skips the missing copied-tree comparison.
const HOSTS_HELPERS = {
	file: join(TERSIO, "hosts.js"),
	label: "hosts.js: resolve path-sourced tersio package for pi and opencode",
	anchor: `/** A plugin entry can outlive its tree, so the host is declared even when the directory is gone. */
function opencodePluginDeclared() {
    const dir = opencodeConfigDir();
    for (const file of [
        path.join(dir, 'opencode.json'),
        path.join(dir, 'opencode.jsonc'),
    ]) {
        try {
            if (/[\\\\/]+opencode[\\\\/]+plugins[\\\\/]+tersio/.test(readFileSync(file, 'utf8')))
                return true;
        }
        catch {
            /* try the next file */
        }
    }
    return false;
}`,
	replacement: `// [local patch] Path-sourced package installs count as installed for pi and opencode.
function packageDirFromSource(source, baseDir) {
    if (typeof source !== 'string')
        return null;
    let raw = source.trim();
    if (!raw || /^(?:npm|git|git\\\\+|https?|ssh):/i.test(raw))
        return null;
    if (raw.startsWith('file://'))
        raw = raw.slice('file://'.length);
    if (raw === '~' || raw.startsWith('~/'))
        raw = path.join(HOME, raw === '~' ? '' : raw.slice(2));
    else if (!path.isAbsolute(raw))
        raw = path.resolve(baseDir, raw);
    try {
        const parsed = JSON.parse(readFileSync(path.join(raw, 'package.json'), 'utf8'));
        return parsed?.name === PACKAGE_NAME ? raw : null;
    }
    catch {
        return null;
    }
}
function piInstalledPackageDir(agentDir = piAgentDir()) {
    const local = piPackageDir(agentDir);
    if (existsSync(local))
        return local;
    return packageDirFromSource(piTersioSource(agentDir), agentDir);
}
function opencodeConfigFiles() {
    const dir = opencodeConfigDir();
    return [path.join(dir, 'opencode.json'), path.join(dir, 'opencode.jsonc')];
}
function opencodePackageDir() {
    for (const file of opencodeConfigFiles()) {
        let data;
        try {
            data = JSON.parse(readFileSync(file, 'utf8'));
        }
        catch {
            continue;
        }
        const plugins = Array.isArray(data?.plugins) ? data.plugins : [];
        for (const entry of plugins) {
            const source = typeof entry === 'string' ? entry : entry?.package;
            const resolved = packageDirFromSource(source, path.dirname(file));
            if (resolved)
                return resolved;
        }
    }
    return null;
}
/** A plugin entry can outlive its tree, so the host is declared even when the directory is gone. */
function opencodePluginDeclared() {
    if (opencodePackageDir())
        return true;
    for (const file of opencodeConfigFiles()) {
        try {
            if (/[\\\\/]+opencode[\\\\/]+plugins[\\\\/]+tersio/.test(readFileSync(file, 'utf8')))
                return true;
        }
        catch {
            /* try the next file */
        }
    }
    return false;
}`,
	verify: (text) => text.includes("[local patch] Path-sourced package installs count as installed"),
};

const HOSTS_PKGDIR = {
	file: join(TERSIO, "hosts.js"),
	label: "hosts.js: use resolved path package dirs in detect()",
	anchor: `        const pkgDir = host.id === 'omp'
            ? ompPackageDir()
            : host.id === 'pi'
                ? piPackageDir(agentDir)
                : host.id === 'pig'
                    ? pigPackageDir(pigDir)
                    : host.id === 'dsh'
                        ? dshPackageDir()
                        : null;`,
	replacement: `        // [local patch] Path-sourced tersio package installs count as installed.
        const pkgDir = host.id === 'omp'
            ? ompPackageDir()
            : host.id === 'pi'
                ? piInstalledPackageDir(agentDir)
                : host.id === 'pig'
                    ? pigPackageDir(pigDir)
                    : host.id === 'dsh'
                        ? dshPackageDir()
                        : host.id === 'opencode'
                            ? opencodePackageDir()
                            : null;`,
	verify: (text) => text.includes("[local patch] Path-sourced tersio package installs count as installed."),
};

// Coding-agent worker entry — the CodeGraph session worker.
//
// Upstream forks `worker.ts` and, because that file is a *package* install (so
// it sits under node_modules, where Node refuses to strip types), runs it with
// `bun` from PATH:
//
//   // Node refuses to strip types under node_modules, so an installed .ts worker needs bun instead.
//
// There is no bun in this flake, so every CodeGraph call dies instantly with
// `CodeGraph worker exited (1)` (the fork's stdio is `ignore`, so the
// ERR_UNSUPPORTED_NODE_MODULES_TYPE_STRIPPING that caused it is invisible).
// The same package ships the compiled worker in `dist/extensions/codegraph/`,
// which the host node runs happily — so a package install prefers it. Both
// copies of `client` are patched: pi loads `extensions/codegraph/client.ts`
// (its manifest names the .ts entry), the other hosts load the dist build.
//
// The candidate list covers both locations in one expression: a dist client
// finds its compiled sibling, a source client finds the twin two levels up.
// Upstream ships extensions/ and dist/ from the same build, so the worker's
// request ops match; if that ever skews, the symptom is a worker that starts
// and rejects an op — not this patch's silent exit.
const CODEGRAPH_WORKER_ENTRY = {
	anchor:
		"existsSync(sourceEntry) ? sourceEntry : fileURLToPath(new URL('./worker.js', import.meta.url))",
	replacement: `/* [local patch] CodeGraph worker: a package install ships only the .ts worker, and Node cannot
   strip types under node_modules (upstream expects bun there); use the compiled twin instead. */
(() => {
    const here = path.dirname(fileURLToPath(import.meta.url));
    const candidates = [
        fileURLToPath(new URL('./worker.js', import.meta.url)),
        path.join(here, '..', '..', 'dist', 'extensions', 'codegraph', 'worker.js'),
    ];
    if (sourceEntry.includes(\`\${path.sep}node_modules\${path.sep}\`)) {
        const compiledWorker = candidates.find((candidate) => existsSync(candidate));
        if (compiledWorker) return compiledWorker;
    }
    return existsSync(sourceEntry) ? sourceEntry : candidates[0];
})()`,
	verify: (text) => text.includes("[local patch] CodeGraph worker"),
};

const CODEGRAPH_WORKER_FILES = [
	{
		file: join(PACKAGE, "extensions", "codegraph", "client.ts"),
		label: "extensions/codegraph/client.ts: compiled worker entry (pi loads the .ts)",
	},
	{
		file: join(PACKAGE, "dist", "extensions", "codegraph", "client.js"),
		label: "dist/extensions/codegraph/client.js: compiled worker entry (other hosts)",
	},
];

let failed = false;

const PATCHES = [
	DOCTOR_COMPARE,
	DOCTOR_UNWRITTEN,
	DOCTOR_PONYTAIL,
	HOST_TREE,
	HOSTS_HELPERS,
	HOSTS_PKGDIR,
	// One entry per copy of `client`: the same anchor, different file.
	...CODEGRAPH_WORKER_FILES.map((file) => ({ ...CODEGRAPH_WORKER_ENTRY, ...file })),
];

for (const patch of PATCHES) {
	let text;
	try {
		text = readFileSync(patch.file, "utf8");
	} catch (error) {
		console.error(`tersio patch: cannot read ${patch.file}: ${error.message}`);
		failed = true;
		continue;
	}

	if (patch.verify(text)) {
		if (checkOnly) console.log(`ok   ${patch.label}`);
		else console.log(`keep ${patch.label} (already applied)`);
		continue;
	}

	if (checkOnly) {
		console.error(`FAIL ${patch.label} — patch is NOT applied`);
		failed = true;
		continue;
	}

	if (!text.includes(patch.anchor)) {
		console.error(`warn ${patch.label} — upstream anchor not found.`);
		console.error("     Upstream tersio changed shape; re-read the doctor failure and update");
		console.error("     patches/tersio.mjs rather than guessing at the new code.");
		failed = true;
		continue;
	}

	writeFileSync(patch.file, text.replace(patch.anchor, patch.replacement));
	console.log(`fix  ${patch.label}`);
}

if (checkOnly && failed) {
	process.exit(1);
}