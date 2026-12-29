---
id: 01MA1WA3K73CGPPJXDHPS038Q6
anchor: const PATCH
created: 2026-12-17T11:30:59Z
norm: '1'
---

Pi-Bolt (compiled Bun) sets argv[1] to the virtual /$bunfs/root/pi: existsSync is true, realpathSync lstat throws ENOENT, so upstream t3-sheet.mjs top-level CLI guard kills pstack.ts at load. PATCH wraps that resolution in try/catch; postinstall + patch:check.
