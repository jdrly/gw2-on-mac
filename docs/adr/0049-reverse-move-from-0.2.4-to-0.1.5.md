# 0.1.5 moves 0.2.4's install back by a rename

Decided 2026-12-24 by my dispatcher from a council's recommendation (#578), and mine to overrule.
Status: accepted. 0.1.x on `main`, from 0.1.5. It is the move ADR 0048 waits for before the feed may
offer 0.1.5 to a 0.2.4.

0.2.4 keeps its own folder, `GW2 on Mac arm64`, and its bottle was made by an arm64 Wine that the
CrossOver 26.3 engine can't open. So a player whom the feed takes from 0.2.4 to 0.1.5 would find an
app without a game, and 75 GB to download again. 0.2.0 had the same problem the other way round and
solved it with one rename, a journal and a record (ADR 0019 and 0020 on `arm64`). 0.1.5 does the same
in reverse: `gw2om.sh install move-back`, one click in the window.

## Consequences

- **Only the game is renamed, and nothing of the arm64 bottle is reused.** The Steam folder, or
  ArenaNet's game folder, moves with one `rename(2)`, never `cp`. The engine never starts in 0.2's
  bottle, and its registry, `system32`, `dosdevices`, engine, caches and `compatdb` files don't come
  along. The bottle is the one 0.1.x left when the game moved to 0.2, or a new one with `wineboot`
  and, on Steam's route, Valve's installer. Its empty Steam folder then gives way to 0.2's.
- **0.2's newer things win.** Its settings, ReShade folder and presets, the game's and Steam's
  folders in the profile, and the game's Documents folder are cloned in. The addons in the game folder
  come with it. `0.1-addons`, the files from the day of the move to 0.2, are never put back. What this
  app had before stays in `before-move-back`. Settings only 0.1.x has keep their value here.
- **A journal comes before the first change, and the record is the commit.** `move-undo` names the
  folder's two places and its inode, and its snapshot has 0.2's addon files and this app's own. The
  record `moved-from-0.2` is written once the game, the engine, the bottle and the registry are
  checked at the new place. Until then a failure, a cancel or a kill puts both apps back as they
  were, at once or at the next start. Both apps' install locks and session locks are held all along.
- **It refuses rather than guesses.** Two complete games, a running session on either side, another
  install or repair, an unfinished move on either side, another Steam library, a link on the way,
  another disk, a place that is taken, a bottle here without its registry, no Rosetta, a version there
  that isn't 0.2, or too little space (3 GB, or 1 GB with this app's own bottle and engine).
  Each has its own sentence, and nothing changes.
- **After the commit 0.2's leftovers go.** Without its game, 0.2's folder would look installed, and
  0.3.0 only moves an install from here when its own folder has no manifest, bottle or move record.
  So those are renamed aside first, by the inodes the record names, and then removed. No removal takes
  a folder with a game in it. A bottle with files that may be the player's own stays in
  `left-by-move-<id>`, and the window says so. A cleanup that fails leaves the move done and runs again
  at the next start, or in Uninstall, which removes nothing until it has run.
- **macOS 27 isn't offered the move.** 0.3.0 takes over 0.2.4's folder there as it is, so moving the
  game out of it would be a detour. The command refuses and names 0.3.0. Everything else goes on
  working there, as ADR 0048 says.
- Steam may ask to sign in once, because its registry isn't copied.

## Alternatives I rejected

- **Starting 0.2's bottle with the CrossOver engine.** Its system files are arm64, and Wine would
  update the bottle in place, so neither engine could be trusted with it afterwards.
- **Copying the game.** A clone takes no space on the same disk either, but the fallback for a clone is
  75 GB of copying, and two complete games would leave 0.2's as the one 0.3.0 finds.
- **Putting `0.1-addons` back, as 0.2's own Rollback does.** Rollback promises 0.1.x as it was that
  day. This is an update, and a player expects the addons of yesterday.
- **Leaving 0.2's folder for the player to delete.** On macOS 27, 0.3.0 would then start an install
  with no game in it.
- **Starting the move by itself.** It is one click, because the app can't know whether a player who
  opens 0.1.5 wants to leave 0.2.

## Evidence

- #578, and the GW2 on Mac workspace's `docs/research/council-blish-hud-sunset-024-2026-12-24.md`.
- `src/gw2om.sh`, "The move back", and `scripts/test-sandbox.sh`, "The move back from GW2 on Mac
  0.2", "what it refuses" and "stopped at every step": both routes, a new and a reused bottle, a
  failure and a kill at each step, a kill during the undo and during the cleanup,
  and Uninstall right after a kill.
- They use a stand-in Wine and a stand-in game. Nobody has moved a real 0.2.4 install yet, and that has
  to happen on my Mac before 0.1.5 goes out.
- On `arm64`: ADR 0019 (the move from 0.1.x) and 0020 (Rollback, the journal and the record).
