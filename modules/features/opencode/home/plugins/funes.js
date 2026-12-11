// installed by `funes add opencode` — managed; reinstalling or updating overwrites this file.
// Converts each finished OpenCode turn out of opencode.db into the funes spool, indexes it,
// and publishes at session boundaries when a memory is bound. Marker files (db, spool,
// memory, swept, last-publish) live in the bundle dir, $FUNES_HOME/agents/opencode.

import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const AGENT = "opencode";
const PUBLISH_EVERY_MS = 30 * 60 * 1000;
const SWEEP_EVERY_MS = 60 * 60 * 1000;

function bundleDir() {
  const home = process.env.FUNES_HOME ?? path.join(os.homedir(), ".funes");
  return path.join(home, "agents", AGENT);
}

function read(file) {
  try {
    return fs.readFileSync(file, "utf8").trim();
  } catch {
    return null;
  }
}

function markerFresh(dir, name, maxAgeMs) {
  try {
    return Date.now() - fs.statSync(path.join(dir, name)).mtimeMs < maxAgeMs;
  } catch {
    return false;
  }
}

function touch(dir, name) {
  try {
    fs.writeFileSync(path.join(dir, name), "");
  } catch {}
}

// A JS runtime for the converter: the plugin may run inside OpenCode's embedded bun, whose
// execPath is the opencode binary itself, so PATH is searched rather than reused.
function jsRuntime() {
  const dirs = (process.env.PATH ?? "").split(path.delimiter).concat([
    "/opt/homebrew/bin",
    "/usr/local/bin",
    path.join(os.homedir(), ".local/bin"),
    path.join(os.homedir(), ".bun/bin"),
  ]);
  for (const name of ["node", "bun"]) {
    for (const dir of dirs) {
      const p = path.join(dir, name);
      try {
        fs.accessSync(p, fs.constants.X_OK);
        return p;
      } catch {}
    }
  }
  return null;
}

function exec(bin, args) {
  return new Promise((resolve) => {
    const child = spawn(bin, args, { stdio: "ignore" });
    child.on("close", resolve);
    child.on("error", () => resolve(1));
  });
}

function paths() {
  const dir = bundleDir();
  const spool = read(path.join(dir, "spool"));
  const db = read(path.join(dir, "db"));
  return spool && db ? { dir, spool, db } : null;
}

function workerEnv() {
  const env = { ...process.env };
  for (const name of (process.env.FUNES_HOOK_UNSET ?? "").split(/\s+/)) {
    if (name) delete env[name];
  }
  return env;
}

async function convertAndIndex(sessionId, publish) {
  const p = paths();
  const js = jsRuntime();
  if (!p || !js) return;
  const conv = path.join(p.dir, "convert.mjs");
  const args = [conv, p.db, p.spool];
  if (sessionId) args.push(sessionId);
  await exec(js, args);
  const publishFlag = publish ? ["--publish"] : [];
  spawn("sh", [path.join(p.dir, "scripts", "funes-index.sh"), ...publishFlag], {
    detached: true,
    env: workerEnv(),
    stdio: "ignore",
  }).unref();
}

export const FunesPlugin = async () => {
  if (!paths()) return {};

  // Startup sweep: sessions written while the plugin was absent still reach the spool.
  const dir = bundleDir();
  if (!markerFresh(dir, "swept", SWEEP_EVERY_MS)) {
    touch(dir, "swept");
    void convertAndIndex(null, false);
  }

  return {
    event: async ({ event }) => {
      if (event?.type !== "session.idle") return;
      const sessionId = event?.properties?.sessionID;
      const due = !markerFresh(dir, "last-publish", PUBLISH_EVERY_MS);
      if (due) touch(dir, "last-publish");
      await convertAndIndex(typeof sessionId === "string" ? sessionId : null, due);
    },
  };
};

export default {
  id: "funes.opencode",
  server: FunesPlugin,
  setup() {},
};
