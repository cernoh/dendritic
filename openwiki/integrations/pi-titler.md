---
type: integration
title: pi-titler
description: One llama.cpp router holding Qwen3-1.7B Q4_K_M on 127.0.0.1:8080 so pi session titles cost no API call — the preset/model-id agreement across three files, reasoning=off, load-on-startup, the pinned GGUF, and how losing the server degrades instead of breaking.
tags: [nix, llama-cpp, pi, titles, cuda, local-model]
verified:
  - by: openwiki/0.9.0
    at: 2026-11-29T20:38:54.907Z
sources:
  - id: openwiki-source-496a3940940313772eb9d2f1
    resource: repo://modules/features/pi-coding-agent/home/agent/AGENTS.md
  - id: openwiki-source-c925e4047a7204ca73686e92
    resource: repo://modules/features/pi-coding-agent/home/agent/agents/title-generator.md
  - id: openwiki-source-423df343c0bc37dac7b21082
    resource: repo://modules/features/pi-coding-agent/home/agent/models.json
  - id: openwiki-source-15769164251c5144cc25aa86
    resource: repo://modules/features/pi-coding-agent/home/agent/settings.json
  - id: openwiki-source-a9128270e939518b0b184cd9
    resource: repo://modules/features/pi-titler/AGENTS.md
  - id: openwiki-source-c4a1fc1891448d916ba10c61
    resource: repo://modules/features/pi-titler/default.nix
generated: { by: "pi", at: "2026-11-29T20:38:54.907Z" }
---

# pi-titler

`features/pi-titler` is one llama.cpp `llama-server` in router mode holding
`Qwen3-1.7B-Q4_K_M` on `127.0.0.1:8080`, so naming a pi session costs no API call.
A dendritic feature like any other: `import-tree` registers `default.nix`, and
`hosts/NIXPC` imports it, so the wrapper lands in that host's
`environment.systemPackages` and the server runs as a user unit. There is no
nested flake and nothing runs from the feature directory.

## The package

`perSystem` imports nixpkgs with its own `config` rather than taking the
per-system `pkgs`:

```nix
pkgs = import inputs.nixpkgs {
  inherit system;
  config = {
    cudaSupport = system == "x86_64-linux";
    allowUnfree = true;
  };
};
```

CUDA is a **nixpkgs config flag**, not an argument on `llama-cpp`, and it needs
`allowUnfree` because the CUDA redistributables are unfree. It is x86_64-only, so
aarch64 — ASAHI, Apple silicon — gets the CPU build. `inputs.nixpkgs` is the
host's tree, so there is no second `cudaPackages` and no second lockfile: a
nixpkgs bump is the top-level `flake.lock` and nothing else.

The GGUF is pinned by **commit and hash**, never `resolve/main`:

```
https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/d7f544eead698dbd1f15126ef60b45a1e1933222/Qwen3-1.7B-Q4_K_M.gguf
sha256-sTmUnFvXSTetjtjIzz2f+x6ZyGbIIyBNxCwNkfoYGJc=
```

Bump with `nix store prefetch-file --hash-type sha256 <url-at-that-commit>`.

The preset is generated, not hand-written:

```ini
version = 1

[Qwen3-1.7B-Q4_K_M]
model = <pinned gguf>
load-on-startup = true
jinja = true
reasoning = off
n-gpu-layers = 999
ctx-size = 16384
```

and the wrapper is:

```sh
exec ${pkgs.llama-cpp}/bin/llama-server \
  --models-preset <preset> --host 127.0.0.1 \
  --port "${PI_TITLER_PORT:-8080}" --parallel 1 --no-webui "$@"
```

## The four contracts that make it work

### 1. The preset section name IS the model id, and three files must agree

| File | Where |
| --- | --- |
| `modules/features/pi-titler/default.nix` | `modelId = "Qwen3-1.7B-Q4_K_M"`, used as the preset section name |
| `modules/features/pi-coding-agent/home/agent/models.json` | `providers."pi-titler".models[].id` |
| `modules/features/pi-coding-agent/home/agent/agents/title-generator.md` | frontmatter `model: pi-titler/Qwen3-1.7B-Q4_K_M` |

Renaming the model in `default.nix` is therefore a **three-file change**. The
provider name `pi-titler` is the other half of the pair in the agent's `model:`
line.

`models.json` declares the provider as a plain OpenAI-compatible endpoint:

```json
"pi-titler": {
  "baseUrl": "http://127.0.0.1:8080/v1",
  "api": "openai-completions",
  "apiKey": "pi-titler",
  "models": [{ "id": "Qwen3-1.7B-Q4_K_M", "reasoning": false, "maxTokens": 512, … }]
}
```

The `apiKey` is a placeholder, not a secret: the server requires none.

### 2. pi reaches it through `models.json`, never `llama.cpp`

pi's built-in `llama.cpp` provider answers `provider_not_found` here:
`pi auth check --provider llama.cpp` fails in every configuration tried — bare
`LLAMA_BASE_URL`, `-e builtin:llama.cpp`, and a stored credential in a pristine
`HOME` — so `--list-models` omits it and `--model llama.cpp/…` never resolves.
`models.json` has no discovery step to fail, and `/v1/chat/completions` is the
route the smoke test proves. Re-test that auth check before reconsidering the
built-in.

### 3. `reasoning = off` in the preset is load-bearing

Qwen3's chat template defaults `enable_thinking` on. With it on, the model spends
the whole 512-token budget deliberating and returns **empty content** with
`finish_reason: "length"`. Setting it server-side in the preset holds for clients
that send no chat-template kwargs, which is exactly the case that broke first.
`models.json` mirrors the same intent with `"reasoning": false` and
`maxTokens: 512`.

The regression test is one request sent **without** `chat_template_kwargs`: it
must return text, not an empty string.

### 4. Router mode with `--models-preset`, and why the alternatives fail

The preset is what gives the model `load-on-startup`, so it is resident before the
first title. Loading on demand races the title request's own 15-second timeout —
a title blocked on a cold load eats its own budget and loses. `--models-dir` would
work for serving but leaves the model unlisted by any client that enumerates the
router, and `--models-preset` is also what makes `/models` report
`status: loaded, source: preset`.

## The pi side

Two settings in
`modules/features/pi-coding-agent/home/agent/settings.json` make the title agent
the sole title source:

```json
"herdrTitleSync": { "agent": "title-generator" },
"sessions": { "autoTitle": { "enable": false, "tokenBudget": 512 } }
```

Setting `herdrTitleSync.agent` makes
`extensions/herdr-title-sync.ts` generate the title with that agent and forward
it to the herdr pane through `pane.report_metadata`. `sessions.autoTitle` is
turned **off** at the same time on purpose: with both on, `pi-sessions` keeps
writing titles and the two race. With autoTitle off, `/title` becomes the
extension's regenerate-this-session command and `/name` still pauses automatic
retitling.

`agents/title-generator.md` carries the prompt, with `model:
pi-titler/Qwen3-1.7B-Q4_K_M` and `thinking: off`. One detail in that prompt is
functional rather than stylistic: its closing `Example output format: Fix auth
redirect loop in dendritic` is what stops the model answering in kebab-case — an
explicit "no hyphens" rule does not correct it, only a concrete example does. And
it must stay the **only** example: a second example of the same shape makes the
model echo the example verbatim instead of titling the session, deterministically
through pi even when raw `curl` to the same server still produces titles.

## The unit

`flake.homeManagerModules.pi-titler` runs the wrapper as a `systemd.user.service`
on `default.target`, `Type = "simple"`, `Restart = "on-failure"` with
`RestartSec = 5`. `flake.nixosModules.pi-titler` adds the package to
`environment.systemPackages` **and** injects the user module through
`home-manager.sharedModules`, so importing the NixOS module is the whole enable
switch — the same host-scoped shape `herdr` and `hoard` use.

The server must stay resident. A title blocked on a cold load eats its own 15 s
timeout, which is why the preset carries `load-on-startup` rather than relying on
first-request loading.

## Losing the server degrades, it does not break

With no server listening, the model is unavailable and pi's `resolveModel` falls
through to the session's own model. A title is never lost — it is just paid for
again. That is also why the port is a soft default: `PI_TITLER_PORT` overrides the
wrapper, but `models.json` hardcodes `8080`, so a different port needs that file
edited too.

## Verifying it

```sh
nix-instantiate --parse modules/features/pi-titler/default.nix
nix eval .#packages.x86_64-linux.pi-titler.name --impure   # "pi-titler"
nix run .#pi-titler -- --list-devices                     # RTX 3050 named when CUDA is on
curl -s http://127.0.0.1:8080/models | head -c 200        # status loaded, source preset
pi --list-models | grep titler                            # pi-titler Qwen3-1.7B-Q4_K_M
```

A `pi-bolt` session that reports `Title agent failed: Connection error` is a
missing or dead server, not a model problem — check `systemctl --user status
pi-titler` before touching `models.json`.
