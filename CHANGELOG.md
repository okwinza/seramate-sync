# Changelog

## 0.6.0

- The saved scoreboards of rated matches have every player's rating and what the match did to it, not only yours.

## 0.5.0

- The strip is now a small dark mark in the corner, at most 80 by 8 pixels, instead of a bright line of 640. Your
  character is one picture of 0.2 seconds.
- Your location is shown when you enter another zone or instance and after loading screens, no longer for every
  subzone.
- It needs Seramate app 0.36.4 or newer. The app installs it by itself once it is that new; older apps keep 0.4.0.

## 0.4.0

- The colored strip in the corner shows far less. It no longer blinks each time you stop moving, only when you enter
  another zone or subzone and after loading screens.
- It is never taller than 8 pixels. Before, it was about 50 for your character. What doesn't fit is shown in several
  pictures one after the other, so your character takes about 0.8 seconds.
- Less is sent about your character: guild, title, race, faction, loot spec and game version are gone. The
  strip also stays away when those change.
- What an arena match did to your rating is no longer on it. The app takes that from the addon's saved file, which the game
  writes when you log out, `/reload` or exit.
- Changes show once instead of three times, and once more after a minute. They repeat every 15 minutes instead of 5.

## 0.3.0

- Keeps trying to read the scoreboard for as long as you are in the arena after a match, up to 30 seconds. Before, a match
  was lost if its scores weren't readable at once.
- Saves more about each of your last 100 arena matches: the result, your rating and what the match did to it, and
  everyone's rounds won in Solo Shuffle. Still no names.
- The strip shows less: after an arena match only your own rating change instead of the whole scoreboard, nothing after
  battlegrounds, and no longer your gear.

## 0.2.0

- The addon is only a live link to the Seramate desktop app now. It no longer reads your ratings or party, and no longer
  saves characters and matches to its SavedVariables file. What was saved there is removed at your next login. Your
  settings stay.
- The one exception: each character's last 100 arena scoreboards are saved, with only the players' game ids, specs, damage
  and healing. The app uses them to check its own damage and healing totals.
- Each picture on the strip shows for 0.2 seconds instead of 0.3.
- The app now gets your character's zone and map coordinates, so Sera knows where you are, and your gear. The strip shows
  for a moment when you change zone or stop moving, at most every 30 seconds, and when you change gear.

## 0.1.2

- The colored strip in the corner shows for about a second at login instead of five, and no longer when your gear,
  ratings or party change. Those are only saved to the SavedVariables file now.

## 0.1.1

- Turns Advanced Combat Logging on by itself, so matches include positions and health. `/ssync log off` disables
  that too.

## 0.1.0

First release.

- Shares your character, gear, PvP ratings, party and match scoreboards with the Seramate desktop app, through a
  pixel strip in the window's corner and the addon's SavedVariables file.
- Turns the combat log on in arenas and off again outside. `/ssync log off` disables that.
- `/ssync` shows what was collected and what is missing.
