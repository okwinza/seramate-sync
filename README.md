# Seramate Sync

World of Warcraft retail addon that sends your character, PvP ratings, gear, party and match scoreboards to the
[Seramate](https://seramate.com) desktop app.

Addons can't use the network or write files, so the data leaves the game in two ways:

- **Pixel strip**: a small block of colored cells in the game window's top-left corner, shown for a few
  seconds after something changes. The desktop app reads it off the screen.
- **SavedVariables**: the same data, written by the game on logout and `/reload`.

[docs/PROTOCOL.md](docs/PROTOCOL.md) specifies both. The approach comes from
[wow-ai](https://github.com/chelinho139/wow-ai).

Data only goes out for now. The frame format has room for the other direction.

## In game

- `/ssync` shows what was collected and why anything is missing
- `/ssync now` sends everything again
- `/ssync on` and `/ssync off` toggle the strip. SavedVariables are always written.

Nothing is collected or shown in combat, encounters, keystones or PvP matches. Changes wait until they end.

## Try it

1. Copy the repo to `World of Warcraft/_retail_/Interface/AddOns/SeramateSync` and restart the game. New
   addons aren't found by `/reload`.
2. On Windows, run `powershell -ExecutionPolicy Bypass -File tools/reader.ps1`. It prints each message as JSON.
3. Type `/ssync now` in game.

The game must run windowed or borderless, with nothing covering its top-left corner.

## Layout

- `Core/`: scheduling, encoding and the strip
- `Collect/`: one file per section of data
- `docs/RESEARCH.md`: what else could be exported
- `tools/reader.ps1`: development reader

To add a section, create a file in `Collect/` that calls `ns.Collect.register` (documented in
`Core/collect.lua`), list it in `SeramateSync.toc`, and describe its fields in `docs/PROTOCOL.md`.

## Tests

- `lua5.1 tests/run.lua`
- `tests/roundtrip.ps1` (Windows with WSL) encodes in Lua, draws the strip as images and decodes it with the reader
