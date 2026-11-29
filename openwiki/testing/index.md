# Files

- [Subsystem probes](subsystem-probes.md) - The checks that catch a component which evaluates cleanly and is still broken at runtime — the CodeGraph SDK smoke, funes' scanner-flag pair through the shim, the headroom interpreter-repair drill, the herdr extension self-checks, the pi shim's --self-check, and the Wayfinder app's own test tasks.
- [The verification ladder](verification-ladder.md) - The cheap-to-expensive sequence a change climbs — nix-instantiate --parse, a targeted host eval, then nix flake check --impure — and how modules/verify.nix, the verify app and the three CI workflows turn that into gates, including which gates are deliberately stubbed in the pure sandbox.
