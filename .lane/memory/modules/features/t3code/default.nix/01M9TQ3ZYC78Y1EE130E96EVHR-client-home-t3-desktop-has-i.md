---
id: 01M9TQ3ZYC78Y1EE130E96EVHR
anchor: programs.t3code.userSettings
created: 2026-12-14T16:45:35Z
norm: '1'
---

Client home (~/.t3-desktop) has its own theme wiring: upstream HM hardcodes ~/.t3/userdata, so feature adds a second matugen template output there plus an mkImpureConfigMerger activation (t3codeDesktopThemeSettings) writing defaultTheme=matugen into the client settings.json; without it the new desktop instance shows the built-in theme.
