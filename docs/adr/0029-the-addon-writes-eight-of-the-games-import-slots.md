# The addon writes eight of the game's import slots

Decided 2026-11-29. Status: accepted. `arm64` only. Its default, off, superseded by ADR 0030 on
2026-11-30: the bodies are on in every build, and the addon goes in for every player.

On 0.2 every call from the game into a Windows DLL leaves FEX's translated code and comes back.
#175's session counted 36,800 such exits a frame on the game thread at the busy spot, about 16 ns
each, and 33,000 of them go to eight kernel32 functions of 3 to 45 native instructions: the thread
id (12,100 a frame from one assert in `GrLuid.cpp`), a TLS slot, the critical sections and the
SLists. Their round trips and entry thunks hold 2.05% of the game thread (the study
`advisor-plans/2026-11-28-native-exits/STUDY.md` in my workspace).

The interface addon is already an x86_64 DLL in the game's process, loaded before the game's
entry point, and already patches one code site for the cinematic dialogue (`cinema=1`) and one
import (`csspin=`). I decided that it may also write the game's import table for these eight, so
their calls run as translated x86 code and never leave (#404). ArenaNet approves no third-party
program, and the account is mine, so this is my call.

## Consequences

- `imports=0|1|count` in `gw2-ui-scale.ini`, and `GW2_UI_SCALE_IMPORTS` in the game's
  environment, which wins over the ini. Off by default, as my forks merge new behaviour.
  `imports=0` leaves the eight slots as they are, and the log says so. `csspin=`, a setting of
  its own and off by default too, still writes `InitializeCriticalSection`'s slot when set. `count` also counts each
  function's calls, for all threads and for the thread that loaded the addon (the game thread),
  and logs them every 5 s.
- A development build turns it on with `GW2_UI_SCALE_IMPORTS=1` in `dev-switches.conf` (version
  21 of the table, ADR 0009), which goes into the game's rule only while the addon's `version.dll`
  is in the game folder and names the variable. So it needs *Larger interface* on. A release
  ships it off.
- `imports=` is read but isn't a line of the shipped ini yet. `build.sh` refuses an ini key that
  the components archive's `version.dll` doesn't name, and that archive predates this. The line
  comes with the next archive.
- The slots are found by the import's name, never by address. A slot changes only while it holds
  what the first slot of that name holds, and that points into kernel32 or ntdll. Each slot gets a
  log line. The pointer it held is the body's way back.
- Each body does to the same memory what Wine's function does, since Wine's own code works on the
  same sections and lists at the same time. What would wait, wake or report goes to Wine:
  `EnterCriticalSection` on a section another thread holds, `LeaveCriticalSection` with a waiter
  (through ntdll's `RtlpUnWaitCriticalSection`), `TlsGetValue` for an index of 64 or more.
- The SList bodies go in only with the pop's fault guard, as Wine's own pop has: a vectored
  exception handler that knows the one load of the first entry's `Next` and starts the pop again.
  If the handler can't be added, the three SList slots stay as they are.
- Only the game's import table changes. Wine's code, Steam and every other DLL call kernel32 as
  before.
- The two SList bodies keep the caller's `rbx` in its home space and have unwind records that say
  so, so a stack walk through them gives the caller its `rbx` back.
- Checks' `addon` job runs the stress test, also when a pull request changes the engine or FEX
  pin it runs on (ADR 0013, amended).
- The frame rate of a session with it on depends on a DLL in the game folder. In my normal play,
  on and off: if it gives back less than 1% of the game thread, the switch stays off, and the same
  thing done inside FEX is dropped with it.

## Alternatives I rejected

- **The same bodies inside FEX, at the call site.** That would cover every x86 process and a
  player without the addon, but it is new code in the JIT's hottest file. Not before the addon
  form has a number from play.
- **x86 export bodies in Wine's DLLs.** My Wine builds ship only the unix side, and Wine's call
  checker would have to learn the new bytes in the same change.
- **Patching GW2's callers.** The assert and the lock guard are the game's code. The bodies give
  the same without touching it.

## Evidence

- #404, and #398 above it. The study, `advisor-plans/2026-11-28-native-exits/STUDY.md` in my
  workspace.
- Wine's functions: `dlls/ntdll/sync.c` (`RtlEnterCriticalSection` to `RtlLeaveCriticalSection`,
  the SList functions), `dlls/kernelbase/thread.c` (`TlsGetValue`), at the engine's `501796b0ed1`
  and the same at my fork's tip.
- The stress test, `addon/ui-scale/test/stress.c`, on my rented M1 on 2026-11-30: 10 million
  rounds under Mach9 0.4.0 with my FEX (4 s). Under 0.1.x's x86_64 Wine through Rosetta it passed
  with `freed=bodies`, kernel32's pop kept off the list whose entries get unmapped, since there
  Wine's own pop ended the program on the fault it guards against, with or without the addon.
  That Wine had no TLS index under 64 free, so only the index above was read there.
