# The move from 0.1.x renames only the game's folder

Decided 2026-12-25. Status: accepted. `arm64` only. Issue #664. It supersedes
[ADR 0020](0020-the-move-renames-the-game-and-rollback-renames-it-back.md) for what a new move
renames. Everything else in ADR 0020 still holds.

ADR 0020 renamed 0.1.x's whole Steam folder into the new bottle, because 0.2.x played through that
Windows Steam and needed its login, its settings and its record of the game. Since
[ADR 0057](0057-native-macos-steam-direct-cutover.md) no Windows Steam starts here. A move that
brings one takes files nothing reads, a saved login among them, and leaves 0.1.x without its Steam.

## Decision

- **A new move renames one folder: `Guild Wars 2`.** With a Steam account that is
  `steamapps/common/Guild Wars 2` in 0.1.x's bottle, and with an ArenaNet account the folder 0.1.x's
  `state` names, as before. It is a rename on one volume, with no copy and no APFS clone. 0.1.x's
  `steam.exe`, login, config, `userdata` and `appmanifest_1284210.acf` aren't touched, and the
  profile's `AppData/Local/Steam` isn't cloned any more.
- **The folder keeps its path in `drive_c`.** The game stays at
  `C:\Program Files (x86)\Steam\steamapps\common\Guild Wars 2`, so a path in the settings of ReShade,
  arcdps or Blish HUD still leads there. The bottle has only the empty folders above it. `game_dir`
  in `state` names the place, since there is no Steam record here to find it by.
- **The guards of ADR 0020 stay.** The rename runs under the install lock and the session's lock,
  with nothing of either app's Wine running, no link on the way and both places on one volume.
  `move-undo` is written first and names both places and the folder's inode. A failure, a cancel or a
  kill finds the folder by that inode and renames it back.
- **`move-undo` has a version.** This version writes `version=2`. A record without the line is from
  0.2.x and has the same keys. A record of any other version is refused and nothing changes, because
  I can't know what a later version did.
- **0.1.x must not start while its game is here.** Its Steam still has a record that says the game is
  installed, so it could download it again into the old place. The move says so at its end
  (`@warn`), and `status` has the sentence as `move_warning` while the game is here. I don't
  block 0.1.x, since that would mean writing into its folders.
- **Rollback puts the folder back at its exact place**, after the same checks: the recorded inode,
  a `Gw2.dat` in it, 0.1.x's place free, one volume, no link. If 0.1.x downloaded the game again
  meanwhile, its place is taken and Rollback refuses.
- **What 0.2.x moved stays as it is.** An install with the whole Steam folder plays from
  `steamapps/common/Guild Wars 2` in place. Its record names the Steam folder and the game's path
  in it, and Rollback, Move in and Start fresh follow the record, so they rename that whole folder.
  A move 0.2.x left unfinished is undone the same way before anything else happens. I don't convert
  these installs.

## Rejected

- **Moving the game to `Program Files/Guild Wars 2`**, where a new install has it. It would break
  every `C:\` path an addon keeps, for a tidier folder.
- **An APFS clone, so 0.1.x keeps a game too.** ADR 0020 says why: the first patch on either side
  starts to take the space twice.
- **Turning a 0.2.x install into the new form at its first start.** It would be a second rename of
  the player's only copy, and it gains nothing.

## Consequences

- After Rollback, 0.1.x has its own Steam, signed in as it was. If this app patched the game
  meanwhile, that Steam's record is older than the files, and it may check or update them.
- The bottle has a `Steam` folder with no Steam in it. It holds only the game.
- `scripts/sandbox/move.sh` checks both forms: the new move with its failures, kills and Rollback, and
  an install and an interrupted move as 0.2.x left them.
