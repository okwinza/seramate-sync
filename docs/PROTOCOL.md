# Seramate Sync protocol, version 1

WoW addons have no network and no file access, so Seramate Sync sends data out in two ways:

| Channel | Sections | When | Use |
|---|---|---|---|
| Pixel strip | `character` and `match` | Live, within seconds of a change | The desktop app captures the game window's top-left corner |
| SavedVariables | All | Written by the game on logout and `/reload` | Catches up on what the strip missed, except changes in the last second before |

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

There is no acknowledgement. Frames repeat, and both sections are sent again every five minutes, so a reader
drops frames that fail the checksum and waits for the next pass.

Join payloads of the same message id in part order, then decode the result: a part can end in the middle of
a UTF-8 character. A part starts a new message if its id matches but its part count differs, or if it
differs from the same part received earlier. Ids start at a random number after each login or `/reload`, so
discard incomplete messages after two minutes and drop anything that isn't valid JSON.

## Message

UTF-8 JSON:

```json
{"v":1,"session":"9f3a01c2","section":"pvp","rev":3,"at":1766600000,"guid":"Player-1403-0A1B2C3D","data":{}}
```

- `session` changes on every login and `/reload`. `rev` counts changes to a section within a session.
- `at` is when the section was collected, in Unix seconds.
- `data` is the section's full state and replaces the previous one. Same `session`, `section` and `rev` means same data.
- A field the game didn't provide is left out. Readers must accept missing and unknown fields.

## SavedVariables

`WTF/Account/<account>/SavedVariables/SeramateSync.lua` holds one table:

```lua
SeramateSyncDB = {
  v = 1,
  settings = { strip = true, arenaLog = true }, -- a missing arenaLog means true
  startedLog = true, -- only while a combat log that the addon started is running
  characters = {
    ["Player-1403-0A1B2C3D"] = {
      pvp = { session = "9f3a01c2", rev = 3, at = 1766600000, json = "{...}" },
      match = {
        { key = 1766600000, session = "9f3a01c2", rev = 1, at = 1766600001, json = "{...}" },
      },
    },
  },
}
```

`json` is the section's `data`, encoded as on the wire. `match` holds a list instead: the last 100 matches,
oldest first, with `endedAt` as `key`.

## Sections

### `pvp`

| Field | Type | Meaning |
|---|---|---|
| `season` | number | Current season, 0 between seasons |
| `displaySeason` | number | Season number the game's UI shows |
| `brackets` | object | Keys `2v2`, `3v3`, `rbg`, `shuffle`, `blitz` |
| `brackets.*.rating` | number | Current rating. 0 is a real zero |
| `brackets.*.tier`, `.tierEnum` | number | Tier row id and tier enum |
| `brackets.*.rank` | number | Ladder rank, if the game gives one. Spec rank for `shuffle` and `blitz` |
| `brackets.*.lastWeekBest` | number | Last week's best rating |
| `brackets.*.wonToday` | boolean | Won this bracket today |
| `brackets.*.season`, `.week` | object | `best`, `played`, `won`; for `shuffle` also `rounds`, `roundsWon` |
| `brackets.*.spec` | number | `shuffle` and `blitz` only: spec id the rating belongs to |
| `brackets.*.mostPlayed` | object | `shuffle` and `blitz` only: `season` and `week`, each `{spec, played}`. `played` counts rounds for `shuffle`, games for `blitz` |
| `honor` | object | `level`, `progress`, `progressMax`, `amount`, `earned`, `cap`, `weekEarned`, `weekCap` |
| `conquest` | object | `amount`, `earned`, `cap`, `weekEarned`, `weekCap` |
| `warMode` | boolean | War Mode is chosen, active here or not |

`shuffle` and `blitz` cover the current spec only. Keep one copy per `spec` to build up the others.
Right after a match the ratings can lag behind by one revision.

### `party`

| Field | Type | Meaning |
|---|---|---|
| `kind` | string | `none`, `party` or `raid`. Only `party` has `members` |
| `members` | array | Player included, sorted by `guid` |
| `members[].guid`, `.name`, `.realm` | string | |
| `members[].class`, `.race`, `.faction` | string | Tokens such as `MAGE`, not localized |
| `members[].raceId`, `.level`, `.honorLevel` | number | |
| `members[].role` | string | `TANK`, `HEALER` or `DAMAGER` |
| `members[].leader`, `.online` | boolean | |
| `members[].me` | boolean | `true` for the player, otherwise absent |

Specs of the other members need an inspect, so they are left out. This is the party the player formed. Groups the game makes for a match or a dungeon finder run aren't exported.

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

### `itemLevel`

| Field | Type | Meaning |
|---|---|---|
| `overall`, `equipped`, `pvp` | number | Averages, to two decimals. Part of `character` before 0.1.2 |

### `equipment`

An array with one entry per filled slot, sorted by slot. It is only sent once every item has loaded, so a
slot that isn't listed is empty.

| Field | Type | Meaning |
|---|---|---|
| `slot` | number | Inventory slot id, 1 to 17 and 19 |
| `id` | number | Item id |
| `item` | string | `item:...` string with enchant, gems, bonus ids and crafted stats |
| `itemLevel`, `quality` | number | |
| `enchant` | number | Enchant id |
| `gems` | array | Gem item ids |

### `match`

The scoreboard of the last finished match, sent when the match ends. Matches with more than 40 players are
skipped. A correction for the same match has the same `endedAt` and a higher `rev`. The strip only repeats the
latest match, so take the full list from SavedVariables.

| Field | Type | Meaning |
|---|---|---|
| `endedAt` | number | When the match ended, in Unix seconds. Identifies the match |
| `duration` | number | Seconds |
| `mode` | string | `2v2`, `3v3`, `shuffle`, `blitz`, `rbg`, or unrated: `skirmish`, `arena`, `battleground`, `brawl` |
| `map` | number | Instance id, as in the combat log's `ARENA_MATCH_START` |
| `winner` | number | Winning team, 0 or 1. Anything else is a draw. Not meaningful for `shuffle` |
| `team` | number | The player's own team |
| `teams` | array | `team`, `rating`, `ratingNew`, `mmr`. In `shuffle`, team 1's `mmr` is the average for the player's role |
| `players` | array | Everyone in the match, sorted by `guid` |
| `players[].guid`, `.name`, `.realm` | string | |
| `players[].class` | string | Token |
| `players[].spec` | number | Specialization id |
| `players[].specName` | string | Localized name, only when the id couldn't be worked out |
| `players[].team`, `.honorLevel` | number | |
| `players[].damage`, `.healing`, `.killingBlows`, `.honorableKills`, `.deaths` | number | |
| `players[].rating`, `.ratingChange` | number | As the game's results screen shows them |
| `players[].mmrBefore`, `.mmrAfter` | number | |
| `players[].stats` | array | Mode-specific columns as `id` and `value`, such as rounds won or flag captures |
