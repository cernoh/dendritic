---
type: "Reference"
title: "The Wayfinder dashboard"
openwiki_generated: true
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-f42031e039ba53f16803090a
    resource: repo://modules/features/wayfinder-dashboard/AGENTS.md
  - id: openwiki-source-2dd0172ce81dd627329cf074
    resource: repo://modules/features/wayfinder-dashboard/app/server.ts
  - id: openwiki-source-ab6b59199098193f2998bbd6
    resource: repo://modules/features/wayfinder-dashboard/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---


# The Wayfinder dashboard

`features/wayfinder-dashboard` is Wayfinder Relay: a mobile-first queue for
Wayfinder maps, with a live terminal per running ticket so an answer can be typed
from a phone. It is NIXPC-only, because it needs the desktop user's authenticated
`gh`, the live herdr socket and Pi.

The whole app is `app/server.ts` — one responsive page and a JSON API, no
framework, no dependency tree. State lives in
`~/.local/state/wayfinder-dashboard` (`DATA_ROOT`).

## The loop: GitHub → herdr → Pi

**GitHub remains canonical.** The app stores only project coordinates, ticket
sessions and grill history; maps, tickets, labels and assignees stay on GitHub.

**The frontier is derived, not stored.** `frontierOf()` keeps an issue only when
it is `state === "open"`, has **no assignees**, has
`issue_dependencies_summary.blocked_by === 0`, and carries a
`wayfinder:<type>` label that is not `wayfinder:map`. Sorted by issue number. The
ticket's question is extracted from a `## Question` section of the body, falling
back to the body itself, collapsed and truncated to 500 characters.

**Claim precedes work.** `startTicket()` runs
`gh issue edit <n> --repo <repo> --add-assignee @me` **before** herdr is asked for
anything. Only then does it `ensureWorkspace`, `tab create --no-focus` in the
project's space, `agent start <name> --kind pi --pane <root pane> --timeout
120000`, and `agent prompt` with a one-ticket brief that ends
"Do not resolve a second ticket in this session."

**One project is one herdr workspace.** `ensureWorkspace()` verifies the stored
`workspaceId` with `workspace get` and, if the herdr server was reset or the
workspace was dropped, recreates it with `workspace create --cwd … --label …
--no-focus` and rewrites the stored id. Closing a project's last tab makes herdr
drop the workspace, so this path is routine rather than exceptional.

## The recorded session is the whole authorization model

A launch writes a `Session` — `ticket`, `title`, `url`, `type`, `map`, `tabId`,
`paneId`, `agent`, `startedAt` — into the project. That record is the only thing
that makes a pane reachable:

```ts
async function ownedPane(projectId, paneId) {
  const session = project?.sessions?.find((e) => e.paneId === paneId);
  if (!session) throw new Error("Pane not registered for this project");
  if (project?.workspaceId && workspaceOf(paneId) !== project.workspaceId) {
    throw new Error("Pane is not in this project's Herdr space");
  }
  return session;
}
```

The second check is the same-space guard. herdr ids are workspace-qualified
(`w9:p6`), so `workspaceOf` is the prefix before the colon; a pane someone moved
to another space stops being drivable even though its session row still exists.

**The terminal is the herdr CLI, not a pty bridge.** Reads are
`pane read --source recent-unwrapped …` (clamped to 20–400 lines), typing is
`pane send-text`, special keys are `pane send-keys <pane> <keys…>`, and state is
`pane list --workspace`. Long lines wrap in CSS instead of resizing the pane, so a
phone shows wrapped text rather than the desktop column layout.

**A submitted line is two calls.** `POST …/panes/<paneId>` with `{ text }` sends
the text (`slice(0, 8000)`), and if the text ends with `\n` it then sends
`enter` separately. `{ keys }` accepts at most 8 entries, each validated by
`validKey`.

**Key input is an allowlist.** `validKey` accepts at most one modifier from
`ctrl|alt|shift` plus either a known key name or a single alphanumeric
character; anything else is refused before a byte is written, and herdr validates
again on its side.

**A closed tab is recoverable.** `POST …/sessions/<ticket>/restart` recreates the
tab in the project's space and starts a fresh Pi agent with a new agent name,
**without** re-claiming — the GitHub assignee is still there. The dashboard
offers it as "Restart tab in space" wherever a session reads `gone`, which is what
`paneStates` reports for any pane missing from `pane list --workspace` (or for
every session while herdr is offline).

**Bodyless calls must not be parsed.** `pane send-text`, `pane send-keys` and
`tab close` answer with no body, so they go through `herdr()`, never
`herdrJson()` — parsing their empty output throws *after* the bytes landed, which
reads as a failed send that actually succeeded.

## The mutation guard

`assertLocalMutation()` runs on every non-GET/HEAD request:

- `sec-fetch-site: cross-site` is rejected outright;
- a body must be `application/json`.

A bodyless `DELETE` therefore needs no headers, which is why closing a session is
a plain `DELETE …/sessions/<ticket>`.

All tracker values travel as `Deno.Command` argument arrays, never through a
shell; `validRepo` additionally constrains the repo to `owner/name`.

## Slash commands come from the installed pi

`GET /api/pi/commands` resolves `pi` from `PATH`, takes its real path, and reads
`docs/slash-commands.md` from the pi package root — **two levels above** the
resolved `bin/pi` (`${binary}/../../lib/node_modules/pi-monorepo/docs/slash-commands.md`).
One level lands on `bin/`. If the parse fails it falls back to a six-command list,
which is a diagnostic, not a feature: `curl -s localhost:8787/api/pi/commands | jq
length` must return about 25, and six means `pi` is off the server's `PATH` —
which is why the wrapper carries `pi-coding-agent` in `runtimeInputs`.

A phone user cannot remember command names, so the chips and the full sheet are
rendered from that route, with a `QUICK` shortlist pinned in the page. **A chip
only fills the box**: one tap inserts the text and Send submits it. A tap that
executed `/quit` or `/new` on a mis-tap would lose a session.

## The phone contracts

These are the parts of the page that exist because a phone is not a desktop. The
whole page is one TypeScript template literal, so a backtick inside a CSS or HTML
comment **breaks the file** — use plain quotes there.

| Contract | Why |
| --- | --- |
| viewport carries `interactive-widget=resizes-content` | Android and Brave do not shrink the layout viewport for the soft keyboard, so a `100dvh` terminal keeps full height and the dock, with Send, ends up behind the keyboard |
| `.dock` carries `padding-bottom: env(safe-area-inset-bottom,0px)` | the terminal view drops the shell padding, so the dock owns the safe-area inset or the gesture bar sits over the command row |
| `body.in-term` makes the shell `100dvh` flex, hides the header, and scrolls only the output | the terminal view is one screen; a scrolling page hides Send below the fold |
| the status is a short word, the long label in `title` | a long status squeezed the ticket title down to a single letter |
| input carries `autocapitalize=off`, `autocorrect=off`, `spellcheck=false` | phone keyboards otherwise turn `/model` into `/Model` and pi will not recognise it |
| `grid-template-columns: minmax(0,1fr)`, not `1fr` | a grid item defaults to `min-width:auto`, so one long `<select>` option or one unbreakable URL widens every card past the phone; pair with `overflow-wrap:anywhere` |
| every scrollable control gets a `scroll-margin-top` clearing the sticky header | auto-scroll otherwise parks it under the header where it cannot be tapped |

**The default map is the one with work.** On load the app fetches every open
map's frontier and selects the largest (ties by map number); the first map in API
order is often finished, which reads as a broken app. The choice is remembered
per project in `localStorage` and switching the dropdown uses the cached
frontiers, so a switch does not refetch.

Measured on a Pixel 9 at 412 × 915: `pageScroll === innerHeight`, Send on screen,
zero horizontal overflow, 536 px of output. With the keyboard open (412 × 575) the
page still does not scroll, Send sits at 459 and the output keeps 196 px. Assert
those numbers in browser QA.

## The two halves

The Home Manager half is a `systemd.user.service` on `default.target` with
`Wants`/`After = [ "herdr.service" ]` — it drives herdr, not `herdr-web`, so the
daemon is what it waits for. It carries an explicit `PATH` (`gh`, `herdr`,
`pi-coding-agent`, `git`, `openssh`, `coreutils`) and the theme as `M3_*`
environment variables from `self.scheme.hex.*`, with `app/server.ts` using system
colour keywords only as an undeployed fallback.

The NixOS half declares `services.wayfinder-dashboard.tailscaleServe` (default
`httpsPort = 18787`) and reads `bind`/`port` back from the Home Manager service,
so the proxy and the listener cannot disagree. It also injects the user module
through `home-manager.sharedModules`, asserts `services.tailscale.enable` when
publishing is on, and runs a oneshot `tailscale serve --bg --yes
--https=18787 http://127.0.0.1:8787` whose `ExecStop` removes only that port.

The wrapper unsets `LD_LIBRARY_PATH` and `LD_PRELOAD` before exec: Deno rejects
allow-listed subprocesses when a loader override is inherited (for example from
`nix shell`), and the service needs none.

## Verifying it

```sh
nix-instantiate --parse modules/features/wayfinder-dashboard/default.nix
cd modules/features/wayfinder-dashboard/app && deno fmt --check && deno task check && deno task test
curl -s localhost:8787/api/pi/commands | jq length     # ~25, not 6
```

Browser QA at 390 × 844 for project switching, the queue, the add-project form and
the terminal view, asserting `document.documentElement.scrollWidth === innerWidth`;
then re-run the terminal checks at 412 × 915 and 412 × 575 (an open soft
keyboard). No interactive control may measure under 42 px tall.

Bridge QA against a scratch pane: create one workspace, register a session by hand
in `projects.json`, then check that read returns its output, `{"text":"…\n"}`
submits one line, `{"keys":["enter"]}` submits, a foreign `paneId` is refused, a
bad key is refused, and `DELETE …/sessions/<n>` closes the tab. Point the scratch
session at a **nonexistent issue number** before using restart, so the Pi session
it starts cannot wander into real tracker work, and close the scratch workspace
afterwards.
