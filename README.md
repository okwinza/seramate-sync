# Seramate Sync

[![CI](https://github.com/okwinza/seramate-sync/actions/workflows/ci.yml/badge.svg)](https://github.com/okwinza/seramate-sync/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/okwinza/seramate-sync)](https://github.com/okwinza/seramate-sync/releases/latest)

World of Warcraft retail addon that links the running game to the [Seramate](https://seramate.com) desktop app in
real time. The app sees:

- which character you are playing, with its spec and talents
- the gear it wears
- where it is: zone, map coordinates, and the instance if it is in one
- the scoreboard of a match when it ends, up to 40 players

It also turns the combat log on when you enter an arena and off when you leave. A log that you or another
addon started is left running.

## Install

1. Download `SeramateSync-<version>.zip` from the [latest release](https://github.com/okwinza/seramate-sync/releases/latest).
2. Unzip it into `World of Warcraft/_retail_/Interface/AddOns/`.
3. Restart the game. `/reload` doesn't find new addons.

The addon also turns on Advanced Combat Logging (Options > Network), which adds positions and health to the log.
It stays on when you leave the arena. `/ssync log off` keeps the addon from changing it.

## Commands

| Command | Does |
|---|---|
| `/ssync` | Shows what was read, why anything is missing, and whether the game is logging |
| `/ssync now` | Reads and sends everything again |
| `/ssync on`, `/ssync off` | Toggles the pixel strip |
| `/ssync log on`, `/ssync log off` | Toggles the combat log in arenas |

## How it works

Addons can't use the network, so the addon draws its data as a small block of colored cells in the game window's
top-left corner. The app can read it while the game runs windowed or borderless, with nothing covering that corner.
It shows:

- for about a second when your character changes or a match ends, and briefly every five minutes
- for a fifth of a second when you stop somewhere new, at most every 30 seconds
- for a moment when you change gear, and after loading screens

Two things are saved to disk, in the addon's SavedVariables file: its settings, and each character's last 100 arena
scoreboards. Those have no names, only each player's game id (GUID), spec, damage and healing. The app checks its own
totals against them. Anything else that the app doesn't see on screen, it doesn't get.

Nothing is read or shown in combat, encounters, keystones or PvP matches. Changes wait until they end.

[docs/PROTOCOL.md](docs/PROTOCOL.md) specifies the strip. The approach comes from
[wow-ai](https://github.com/chelinho139/wow-ai), see [THIRD_PARTY.txt](THIRD_PARTY.txt). Data only goes out
for now; the frame format has room for the other direction.

## Development

- `Core/`: scheduling, encoding, the strip and combat logging
- `Collect/`: one file per section of data
- `docs/RESEARCH.md`: what else could be exported
- `tools/reader.ps1`: prints what the strip shows as JSON. On Windows, run
  `powershell -ExecutionPolicy Bypass -File tools/reader.ps1`, then `/ssync now` in game.

A section belongs here only if the app needs it while the game runs. To add one, create a file in `Collect/`
that calls `ns.Collect.register` (documented in `Core/collect.lua`), list it in `SeramateSync.toc`, and describe
its fields in `docs/PROTOCOL.md`.

Checks:

- `luacheck Core Collect`
- `lua5.1 tests/run.lua`
- `tests/roundtrip.ps1` (Windows with WSL) encodes in Lua, draws the strip as images and decodes it with the reader

## Releasing

1. Put the new version's notes at the top of `CHANGELOG.md` under `## <version>`, and merge to `main`.
2. `git tag v1.2.3 && git push origin v1.2.3`

The tag runs CI, then builds the zip and publishes it as a GitHub release with those notes. The version comes
from the tag, so no file needs editing. A tag with `alpha` or `beta` in its name becomes a pre-release.
