# Seramate Sync protocol, version 2

WoW addons have no network access, so Seramate Sync draws its data on the screen, and the desktop app captures the
game window's top-left corner. This is the only live channel. Apart from the addon's settings and
[arena scoreboards](#saved-scoreboards) nothing is saved to disk, so any other change that no reader saw is lost once
the game closes or reloads.

Data only goes out. Frame kinds other than `1` are reserved for the inbound direction.

## Strip

The strip sits at the top-left of the game's client area while frames are pending and is hidden otherwise. It is made
as small and dark as a reader can still make out.

- One cell is one physical pixel. A row has 80 cells. A frame uses at most 8 rows, so a mark of 80×8 pixels.
- Cells run left to right, then top to bottom. Nothing is drawn past a frame's last cell: the game shows there.
- A cell holds 3 bits: red is bit 2, green bit 1, blue bit 0. The addon draws a lit channel at 64 of 255, an unlit one
  at 0.
- The game's brightness and gamma settings move both, so a reader takes the darkest and brightest channel among the
  first 8 cells, which have lit and unlit ones, and calls a channel lit from halfway between them. Closer than 24 apart,
  there is no strip.

Bits are packed most significant first into frames:

| Offset | Size | Field |
|---|---|---|
| 0 | 2 | Magic `C7 53` |
| 2 | 1 | Protocol version, `2` |
| 3 | 1 | Kind, `1` = data |
| 4 | 2 | Message id, big-endian, wraps at 65536 |
| 6 | 1 | Part, from 1 |
| 7 | 1 | Number of parts |
| 8 | 2 | Payload length, big-endian, at most 226 |
| 10 | n | Payload |
| 10+n | 4 | Adler-32 over bytes 2 to 9+n, big-endian |

There is no acknowledgement. A change of `character` is shown once more after a minute, and then every 15 minutes, with
the same message id. So a reader drops frames that fail the checksum, keeps the others, and waits for the next time.

Join payloads of the same message id in part order, then decode the result: a part can end in the middle of
a UTF-8 character. A part starts a new message if its id matches but its part count differs, or if it
differs from the same part received earlier. Ids start at a random number after each login or `/reload`, so
discard incomplete messages after two minutes and drop anything that doesn't decode.

## Message

CBOR (RFC 8949), with numbers for names so that it fits one frame:

```
[section, at, guid, {field: value, ...}]
```

- `section` is 1 for [`character`](#character), 2 for [`place`](#place).
- `at` is when the section was collected, in Unix seconds.
- `guid` is the character playing. `Player-1403-0A1B2C3D` is 8 bytes: the number and the id, 4 bytes each. A GUID that
  wouldn't come back the same from that is text.
- The map has the section's full state and replaces the previous one. Its keys are the numbers below. A number never
  gets another meaning. A field the game didn't provide is left out. Readers must accept missing and unknown fields.
- `place` is quiet: a change is shown only once and at most every 30 seconds, and it repeats after
  loading screens instead of every 15 minutes. A reader can miss one.

The addons up to 0.4.0 drew version 1: cells of 4×4 pixels, 160 in a row, in full colour, with JSON. The app still
reads it; this file's history describes it.

## Sections

### `character`

| Key | Field | Type | Meaning |
|---|---|---|---|
| 1 | `name` | text | |
| 2 | `realm` | text | Display name |
| 3 | `region` | text | Region name as the game gives it |
| 4 | `level` | number | |
| 5 | `spec` | number | Current specialization id |
| 6 | `heroTalent` | number | Active hero talent tree id |
| 7 | `loadout` | bytes or text | Talent import string of the applied build. As bytes: its length in letters, then 6 bits a letter of `A–Za–z0–9+/`, the last byte filled with zeros. One that can't be written so is text |
| 8 | `pvpTalents` | list | Selected PvP talent ids, sorted |
| 9 | `class` | text | Token, not localized. Only when there is no `spec` |

### `place`

Where the character is. A quiet section, sent when the map, zone or instance is another one as a new zone is entered,
and after loading screens. The subzone and coordinates are those of that moment: the player may have walked on since,
so check `at` before calling them current. It isn't sent in combat, an encounter, a keystone or a PvP match.

| Key | Field | Type | Meaning |
|---|---|---|---|
| 1 | `map` | number | `uiMapID` of the best map for the player |
| 2, 3 | `x`, `y` | number | Percent of that map, in tenths. Both or neither; the game gives none in instances |
| 4, 5 | `zone`, `subzone` | text | Localized names. `subzone` is left out where there is none |
| 6 | `instance` | map | 1 `id`, 2 `type` (such as `arena`, `pvp`, `party`, `raid`, `scenario`), 3 localized `name`. Left out in the open world |

## Saved scoreboards

The last arena matches are saved, for checking what was read from the combat log and for the rating
change, which the log doesn't have. The game writes the file, `WTF/Account/<account>/SavedVariables/SeramateSync.lua`, when it closes, logs out or
reloads.

```lua
SeramateSyncDB = {
  v = 1,
  settings = { ... },
  scoreboards = {
    ["Player-1403-0A1B2C3D"] = { -- the character that played
      { key = 1766600000, json = "{...}" }, -- oldest first, at most 100
    },
  },
}
```

`json` holds, with everything the game didn't tell left out:

| Field | Type | Meaning |
|---|---|---|
| `endedAt` | number | When the match ended, in Unix seconds. The same as `key`. A later reading of the same match replaces the entry |
| `duration` | number | Seconds |
| `map` | number | Instance id, as in the combat log's `ARENA_MATCH_START` |
| `mode` | string | `2v2`, `3v3`, `shuffle`, or unrated: `skirmish`, `brawl`, `arena`. Rated with `arena` means that the team size wasn't known |
| `winner` | number | Winning team, 0 or 1. Anything else is a draw. Not for `shuffle` |
| `team` | number | The player's own team. Not for `shuffle` |
| `rating`, `ratingChange` | number | The player's own: the rating from before the match, as the game's results screen has it, and what the match did to it. Only of rated matches |
| `players` | array | Everyone in the match, sorted by `guid`. Empty if the totals of any of them were secret |
| `players[].guid` | string | |
| `players[].spec` | number | Specialization id, left out when unknown |
| `players[].damage`, `.healing` | number | |
| `players[].rounds` | number | Rounds won, in `shuffle` |
| `players[].rating`, `.ratingChange` | number | As `rating` and `ratingChange` above, for each player. Only of rated matches, and left out where the game didn't tell |

- Every match in an arena instance is saved: rated, shuffle, skirmish, brawl and war game. Battlegrounds are not.
- Except when the player leaves before either their own rating change or everyone's totals can be read.
- Before 0.6.0 `players[]` had no `rating` and `ratingChange`.
- Before 0.3.0 there were only `endedAt`, `map` and `players` with `guid`, `spec`, `damage` and `healing`.
- It doesn't depend on the strip being on.
