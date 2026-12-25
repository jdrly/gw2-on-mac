# ArenaNet's own client downloads the whole game

Decided 2026-12-25. Status: accepted. `arm64` only. Issue #643.

A player with an ArenaNet account had to find `Gw2Setup-64.exe` on ArenaNet's site, drop it into the
window and click through its installer. The app then guessed that the game was there from 1 GB of
`Gw2.dat`. ArenaNet's installer is the game's client under another name, and the client has a switch
of its own, `-image`, that downloads the whole game and quits.

## Decision

- **The app fetches the installer from ArenaNet's address, over https alone.** `curl` gets
  `--proto =https --proto-redir =https`, limits on size, time and redirects, and none of the player's
  curl settings. There is no other address and no http. This happens before the engine goes in, so
  when it fails nothing has to be undone, and the dropped installer and existing files are still there.
- **Nothing runs before `check-setup` accepts it.** The file gets its name in the cache only after the
  check, out of a folder only that run knows. The client in the game's folder is checked again before
  every start, since it replaces itself, and the cached installer takes the place of one that doesn't
  pass.
- **`check-setup` pins the authorities.** It used to accept any certificate that named ArenaNet, a
  self-made one too. The certificate must now be issued by one of the two authorities ArenaNet has
  used (`SIGNER_CAS`), with that authority's signature checked. It also refuses a link and anything
  after the signature. It reads the signature by position from its bytes. It used to search `openssl
  asn1parse`'s text, and there ArenaNet's own signature passed on another program, with the real
  parts hidden and other values where the search found them first. A dropped installer goes through
  the same check, and the checked copy is what runs.
- **The script supervises the download.** `install arenanet --download` stays running through `-image`
  and the finishing touches. A stop there, a failure or a quit keeps everything and leaves
  `stage=image`. The same command resumes, Repair keeps it, and Play and `finish` refuse it. A stop
  before that rolls back as in every install.
- **The end has a rule of its own.** The client leaves no record. The game is complete when a run ends
  with status 0, added less than 100 MB, and `Gw2.dat` has at least 40 GB. So a fresh download takes
  two runs at least, and a window the player closed early doesn't pass for a finished download.
- **A dropped installer runs as before**, with its own window and the 1 GB rule, and *Stop waiting*
  belongs to it and to Steam.

## Consequences

- When ArenaNet moves to a third authority, `check-setup` refuses its files until I add that one. It
  says so, and existing files still work.
- Dates and revocation aren't checked. The installer's certificate has expired, and its signature
  carries a timestamp from before that.
- What `-image` does under Wine is read from the client's switches and tested with a stand-in only. A
  clean install and one update of the client itself on a Mac come before a release.
- The Steam route is untouched. Since [ADR 0057](0057-native-macos-steam-direct-cutover.md) it downloads
  the game this way too.
