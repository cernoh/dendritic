---
id: 01M9ZX4MJ8FN512ERNWY8KWV42
anchor: makeWrapper ${appDir}/wfhelper $out/bin/wfhelper
created: 2026-12-16T17:06:59Z
norm: '1'
---

No wrapAppImage/buildFHSEnv: bubblewrap creates a user namespace (uid_map 1000 1000 1) and a process in it cannot open /proc/<warframe pid>/mem (EPERM). Measured on NIXPC: native build opens it, bwrap build fails, both with ptrace_scope=0. The app blames kernel.yama.ptrace_scope; that is a misdiagnosis.
