# Seramate Sync protocol, version 1

WoW addons have no network access, so Seramate Sync draws its data on the screen, and the desktop app captures the
game window's top-left corner. This is the only live channel. Apart from the addon's settings and
[arena scoreboards](#saved-scoreboards) nothing is saved to disk, so any other change that no reader saw is lost once
the game closes or reloads.

Data only goes out. Frame kinds other than `1` are reserved for the inbound direction.

## Strip

The strip sits at the top-left of the game's client area while frames are pending and is hidden otherwise.

- One cell is 4×4 physical pixels. A row has 160 cells (640 px). A frame uses at most 24 rows (96 px).
- Cells run left to right, then top to bottom. Unused cells in the last row are black.
- A cell holds 3 bits: red is bit 2, green bit 1, blue bit 0. A channel is on at 128 or above.
- Sample the centre of each cell.

Bits are packed most significant first into frames:

| Offset | Size | Field |
|---|---|---|
| 0 | 2 | Magic `C7 53` |
| 2 | 1 | Protocol version, `1` |
| 3 | 1 | Kind, `1` = data |
| 4 | 2 | Message id, big-endian, wraps at 65536 |
| 6 | 1 | Part, from 1 |
| 7 | 1 | Number of parts |
| 8 | 2 | Payload length, big-endian, at most 1400 |
| 10 | n | Payload |
| 10+n | 4 | Adler-32 over bytes 2 to 9+n, big-endian |

There is no acknowledgement. Frames repeat, and `character` and `match` are sent again every five minutes, so a reader
drops frames that fail the checksum and waits for the next pass.

Join payloads of the same message id in part order, then decode the result: a part can end in the middle of
a UTF-8 character. A part starts a new message if its id matches but its part count differs, or if it
differs from the same part received earlier. Ids start at a random number after each login or `/reload`, so
discard incomplete messages after two minutes and drop anything that isn't valid JSON.

## Message

UTF-8 JSON:

```json
{"v":1,"session":"9f3a01c2","section":"character","rev":3,"at":1766600000,"guid":"Player-1403-0A1B2C3D","data":{}}
```

- `session` changes on every login and `/reload`. `rev` counts changes to a section within a session.
- `at` is when the section was collected, in Unix seconds.
- `data` is the section's full state and replaces the previous one. Same `session`, `section` and `rev` means same data.
- Sections `pvp`, `party`, `equipment` and `itemLevel` existed before 0.2.0, and `gear` before 0.3.0.
- `place` is quiet: a change is shown in one pass and at most every 30 seconds, and it repeats after
  loading screens, with the same `rev`, instead of every five minutes. A reader can miss one.
- A field the game didn't provide is left out. Readers must accept missing and unknown fields.

## Sections

### `character`

| Field | Type | Meaning |
|---|---|---|
| `guid`, `name` | string | |
| `realm`, `realmNormalized` | string | Display name, and the form without spaces used in `Name-Realm` |
| `region` | string | Region name as the game gives it |
| `class`, `race`, `faction` | string | Tokens, not localized |
| `classId`, `raceId`, `level` | number | |
| `sex` | number | 2 male, 3 female |
| `spec`, `role` | number, string | Current specialization id and its role |
| `lootSpec` | number | Only when it is set to something else than the current spec |
| `heroTalent` | number | Active hero talent tree id |
| `loadout` | string | Talent import string of the applied build |
| `pvpTalents` | array | Selected PvP talent ids, sorted |
| `inGuild`, `guild` | boolean, string | `inGuild` without `guild` means the name hasn't loaded yet |
| `title` | number | Current title id |
| `client` | object | `version`, `build`, `interface`, `locale` |

### `place`

Where the character is. A quiet section, read after a zone or subzone change and when the player stops moving. It isn't
sent while the player moves or is in combat, an encounter, a keystone or a PvP match, so check `at` before calling it
current.

| Field | Type | Meaning |
|---|---|---|
| `map` | number | `uiMapID` of the best map for the player |
| `x`, `y` | number | Percent of that map, to one decimal. Both or neither; the game gives none in instances |
| `zone`, `subzone` | string | Localized names. `subzone` is left out where there is none |
| `instance` | object | `id`, `type` (such as `arena`, `pvp`, `party`, `raid`, `scenario`) and localized `name`. Left out in the open world |

### `match`

What the last arena match did to the player's rating, sent when the match ends. Only the latest is repeated. A
correction has the same `endedAt` and a higher `rev`. Everything else about a match is in the combat log, and in the
[saved scoreboards](#saved-scoreboards). It is missing if the player left before the game showed the scores.

| Field | Type | Meaning |
|---|---|---|
| `endedAt` | number | When the match ended, in Unix seconds. Identifies the match |
| `players` | array | Only the player: `guid`, and after a rated match `rating` and `ratingChange` |

`rating` is the one from before the match, as the game's results screen has it. Before 0.3.0 this section was the whole
scoreboard, of battlegrounds too, with `mode`, `team`, `winner`, `teams`, and for everyone in `players` their name, class,
spec, totals and ratings. Without `mode` a reader for that finds the rating change and nothing it could take for a result.

## Saved scoreboards

The last arena matches are saved, for checking what was read from the combat log and for rating changes the strip didn't
get across. The game writes the file, `WTF/Account/<account>/SavedVariables/SeramateSync.lua`, when it closes, logs out or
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
| `endedAt` | number | As in [`match`](#match), and the same as `key`. A later reading of the same match replaces the entry |
| `duration` | number | Seconds |
| `map` | number | Instance id, as in the combat log's `ARENA_MATCH_START` |
| `mode` | string | `2v2`, `3v3`, `shuffle`, or unrated: `skirmish`, `brawl`, `arena`. Rated with `arena` means that the team size wasn't known |
| `winner` | number | Winning team, 0 or 1. Anything else is a draw. Not for `shuffle` |
| `team` | number | The player's own team. Not for `shuffle` |
| `rating`, `ratingChange` | number | The player's own, as in `match`. Only of rated matches |
| `players` | array | Everyone in the match, sorted by `guid`. Empty if the totals of any of them were secret |
| `players[].guid` | string | |
| `players[].spec` | number | Specialization id, left out when unknown |
| `players[].damage`, `.healing` | number | |
| `players[].rounds` | number | Rounds won, in `shuffle` |

- Every match in an arena instance is saved: rated, shuffle, skirmish, brawl and war game. Battlegrounds are not.
- Except when the player leaves before either their own rating change or everyone's totals can be read.
- Before 0.3.0 there were only `endedAt`, `map` and `players` with `guid`, `spec`, `damage` and `healing`.
- It doesn't depend on the strip being on.
