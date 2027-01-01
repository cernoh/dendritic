// SDK smoke for the codegraph bundle: verifies the bundled Node can load the
// native kernel addon and index a tiny TypeScript project.
//
// Usage: node --liftoff-only _codegraph-smoke.cjs <bundle>/lib/dist/index.js <empty-project-dir>
const fs = require('node:fs');
const path = require('node:path');

const entry = process.argv[2];
const root = process.argv[3];

(async () => {
  const Graph = require(entry).CodeGraph;
  if (typeof Graph?.init !== 'function' || typeof Graph.open !== 'function')
    throw new Error('CodeGraph SDK is incompatible');
  for (const method of [
    'indexAll',
    'sync',
    'getStats',
    'getNodesByName',
    'getCallers',
    'getImpactRadius',
    'watch',
    'unwatch',
    'close',
  ]) {
    if (typeof Graph.prototype[method] !== 'function') throw new Error(`CodeGraph SDK is incompatible: ${method}`);
  }
  fs.mkdirSync(path.join(root, '.git'), { recursive: true });
  fs.writeFileSync(path.join(root, 'sample.ts'), 'export function sample() { return 1; }');
  const graph = await Graph.init(root);
  try {
    await graph.indexAll();
    if ((await graph.getStats()).fileCount < 1) throw new Error('CodeGraph smoke index is empty');
  } finally {
    graph.close();
  }
})().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
