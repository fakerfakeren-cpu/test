---
name: roblox-horror
description: >
  Roblox horror game development, idea to launch. Combines the RoClicks game pipeline (process,
  phases, gates, GAME.md), the roblox-game reference library (Luau, architecture, security, data,
  performance, horror template, audits) and the RoClicks VFX skill. Use for any Roblox / Luau /
  Roblox Studio work on a horror game, or any Roblox game question in this project.
user-invocable: true
---

# Roblox horror: index

This file only routes. Every file below is copied unchanged from its source pack.

| Part | Source | Use it for | Entry point |
|---|---|---|---|
| `pipeline/` | RoClicks `roblox-game-pipeline` (MIT) | **The process.** Phases, gates, `GAME.md`, rules, QA, launch | `pipeline/PIPELINE.md` (`SK` = `pipeline/`) |
| `library/` | brockmartin `roblox-game-skill` | **The knowledge.** Luau, systems code, security, data, performance, horror template, audits | `library/LIBRARY.md` (paths in it are relative to `library/`) |
| `vfx/` | RoClicks `roblox-vfx` (MIT, adapted from Roqer) | **Phase 6, effects** | `vfx/VFX.md` (`SK` = `vfx/`) |

## How to use

1. Any "make / continue / plan the game" request: start with `pipeline/PIPELINE.md`.
2. Phase 4 (systems) and any code question: route through `library/LIBRARY.md`.
   The horror template is `library/templates/genre-horror.md` with `library/templates/game-scaffold.md`.
3. Phase 6 (VFX): `vfx/VFX.md`.
4. Audits and checklists: `library/workflows/` (security, performance, code review, monetization, publish).

## Not included

Companion skills the pipeline names but this project leaves out: `studify`, `roblox-ui-maker`,
`roblox-game-score`, `roblox-trailer`, meshlab. Per `pipeline/PIPELINE.md`, when one isn't
installed, do that phase directly with the same "produces" and gate.
`library/workflows/new-game.md` lists other genre templates; only the horror template is included.

## Where the sources disagree

- **Art style:** the pipeline defaults to stud style and meshlab models "unless the brief says
  otherwise". This is a horror game, so the brief says otherwise; ask the developer for the look.
- **Playtests:** `pipeline/references/rules.md` says never start a playtest (the developer
  playtests); `library/workflows/debug-loop.md` starts playtests. Follow `rules.md` unless the
  developer says otherwise.
- **Studio MCP:** the pipeline was written for the community `robloxstudio` server; the library
  supports both the community and official servers. Use whichever is connected.
- Generally: the developer's current request wins, then `pipeline/references/rules.md`, then the
  library.
