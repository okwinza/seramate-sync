# Seramate Sync

[![CI](https://github.com/okwinza/seramate-sync/actions/workflows/ci.yml/badge.svg)](https://github.com/okwinza/seramate-sync/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/okwinza/seramate-sync?sort=semver)](https://github.com/okwinza/seramate-sync/releases)

World of Warcraft retail addon for the [Seramate](https://seramate.com) desktop app. It does three things:

- Turns the combat log on when you enter an arena and off when you leave, which is what the app reads your matches
  from. A log that you or another addon started is left running.
- Tells the app which character you are playing, with its spec and talents, and where it is.
- Keeps your last arena scoreboards, so that the app can check its own numbers and fill in rating changes.

The app needs only the first for your matches. The rest is a convenience, and may be missing.

## Install

1. Download `SeramateSync-<version>.zip` from the newest of the [releases](https://github.com/okwinza/seramate-sync/releases).
2. Unzip it into `World of Warcraft/_retail_/Interface/AddOns/`.
3. If the game is running, type `/reload`.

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

Addons can't use the network, so the addon draws its data as a small dark mark in the game window's top-left corner,
at most 80 by 8 pixels. The app can read it while the game runs windowed or borderless, with nothing covering that
corner. It shows, each time for a fifth of a second:

- your character when it changes, once more a minute later, and then every 15 minutes
- your location when you enter another zone or instance, at most every 30 seconds, and after loading screens

Two things are saved to disk, in the addon's SavedVariables file: its settings, and each character's last 100 arena
matches. Those have the arena, the result, your rating and what the match did to it, and for each player the game id
(GUID), spec, damage, healing, rounds won and, in rated matches, rating and what the match did to it, but no names. The game writes the file when you log out, `/reload` or exit.

Nothing is read or shown in combat, encounters, keystones or PvP matches. Changes wait until they end.

[docs/PROTOCOL.md](docs/PROTOCOL.md) specifies the strip. The approach comes from
[wow-ai](https://github.com/chelinho139/wow-ai), see [THIRD_PARTY.txt](THIRD_PARTY.txt). Data only goes out
for now; the frame format has room for the other direction.

## Development

- `Core/`: scheduling, encoding, the strip and combat logging
- `Collect/`: one file per section of data
- `docs/RESEARCH.md`: what else could be exported
- `tools/reader.ps1`: prints what the strip shows as JSON, with the protocol's numbers for names. On Windows, run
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

The addon and the app are released on their own. `deps.json` says the oldest app the addon works with: raise
`minAppVersion` when a change needs a newer one. The app installs the newest release it is new enough for. A release
is never marked as GitHub's "latest", which apps up to 0.36.3 install whatever it needs; that stays on 0.4.0.
To withdraw a release, delete it or mark it as a pre-release.
