---
id: 01M9ZX4MJ66N9FPZJBEYW79KKT
anchor: dontAutoPatchelf = true;
created: 2026-12-16T17:06:59Z
norm: '1'
---

Manual patchelf of wfhelper + chrome_crashpad_handler only: autoPatchelfHook would walk the 672MB Electron tree including other-arch node_modules ELFs (koffi/onnxruntime) and the legacy GTK2 tray libs in usr/lib whose deps nixpkgs lacks.
