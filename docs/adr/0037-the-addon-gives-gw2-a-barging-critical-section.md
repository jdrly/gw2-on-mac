# The interface addon gives GW2 a barging critical section behind a switch

Decided 2026-12-04. Status: accepted. `arm64` only. Issue #451. Extends ADR 0029.

In my 0.2.2-dev.8 busy Lion's Arch log, GW2's 17 job workers hit `lock_sleep` 88,635 times a second
(1,753.55 per frame, 28.06 ms/frame cumulative across workers), and the game thread hit 6,346
`alert_wake/s`, 6,018 `lspin_hit/s` and 743 `lock_sleep/s`, overwhelmingly on one critical section
(`0x1426b28f0` in `GrDevWin360.cpp`).

Wine's `RtlEnterCriticalSection` increments `LockCount` for every waiter and leaves `LockCount >= 0`
with `OwningThread == 0` during handoff. While a woken thread is still returning from the kernel,
every new caller sees `LockCount != -1`, misses the fast path and joins the wait queue. That builds
a lock convoy. On my M5 Max, a native 17-worker plus 1-game-thread convoy benchmark (40k game ops,
~150 ns hold) took 310.7 ms with 726,184 wakes under Wine's non-barging handoff and 8.6 ms with
8,945 wakes under a barging 3-state futex.

`Gw2-64.exe` imports `EnterCriticalSection`, `TryEnterCriticalSection`, `LeaveCriticalSection`,
`InitializeCriticalSection*` and `DeleteCriticalSection`, and does not import
`SleepConditionVariableCS`. My addon already replaces the first three in GW2's import table
(`addon/ui-scale/imports.S`, ADR 0029).

## Decision

- **Three states on `cs->LockCount`.** `-1` is unlocked, `0` is locked with no known waiters, `1`
  is locked with waiters possibly sleeping on `&cs->LockCount` via `ntdll!RtlWaitOnAddress`. The
  encoding matches `InitializeCriticalSection*` and `DeleteCriticalSection`.
- **Off by default behind `GW2_UI_SCALE_BARGE_CS=1` and `barge_cs=1`.** The environment variable
  wins over `gw2-ui-scale.ini`. It activates only when `imports` (`1` or `count`) is active,
  `ntdll.dll` exports both `RtlWaitOnAddress` and `RtlWakeAddressSingle`, and every import slot of
  `TryEnterCriticalSection`, `EnterCriticalSection` and `LeaveCriticalSection` in `Gw2-64.exe`
  points consistently into `kernel32.dll` or `ntdll.dll`. Otherwise the addon logs why and keeps
  the standard Wine-compatible bodies. `dev-switches.conf` is unchanged in this ticket.
- **Fast paths in `imports.S`.** `TryEnterCriticalSection` and `EnterCriticalSection` take `-1 -> 0`
  with `lock cmpxchg`, or increment `RecursionCount` with no atomic RMW when `OwningThread` already
  equals the current thread id. `LeaveCriticalSection` decrements `RecursionCount` with no atomic
  RMW while above 1, hands `RecursionCount <= 0`, `LockCount > 1` or `LockSemaphore != 0` untouched
  to `imp_old[Leave]`, and on final release clears `RecursionCount` and `OwningThread` then tries
  `cmpxchg(0 -> -1)` (done) or `cmpxchg(1 -> -1)` (calls `RtlWakeAddressSingle(&cs->LockCount)`),
  never writing `-1` over a `LockCount > 1`.
- **Contended barging slow path in `ui_scale.c`.** A contended `EnterCriticalSection` passes the
  thread id from `gs:[0x48]` and tail-calls `barge_cs_enter_slow`, keeping spin-acquires inside
  FEX with no native exit. It runs a bounded `pause` spin (2,048 turns for `imp_main_tid`, 128 for
  workers) attempting `cmpxchg(-1 -> 1)` so any sleeping waiter still gets a wake on release. If
  still busy, it transitions `0 -> 1` with `cmpxchg` and sleeps in `RtlWaitOnAddress(&cs->LockCount,
  &one, 4, NULL)` in a 3-state futex loop for zero lost wakeups.

## Consequences

- All three critical section slots are gathered and made writable before any pointer changes, so
  all three switch together or none of them switch, and `Enter` and `Leave` never mix protocols.
- Because `imp_install` runs from `DllMain` before `Gw2-64.exe`'s entry point starts, every
  critical section GW2 creates stays on the barging protocol from first use through final release.
  Any critical section shared with code calling Wine's `RtlEnterCriticalSection` directly would not
  match; `LockCount > 1` and `LockSemaphore != 0` fall back to Wine without exposing `-1`.
- `barge_cs=0` stays commented in the shipped `addon/ui-scale/gw2-ui-scale.ini` until the next
  components archive carries the rebuilt `version.dll`, as `build.sh` requires every active ini key
  to exist in the bundled DLL.
- `addon/ui-scale/test/test.c` exercises config parsing, install guards, rollback, single-threaded
  states and a 17-worker plus 1-main-thread pthread stress test natively. `addon/ui-scale/test/stress.c`
  adds a `barge` mode that `Checks`'s `addon` job runs under Mach9 0.4.0 and FEX alongside the
  unchanged standard `imports=count` run.
- Enabling `GW2_UI_SCALE_BARGE_CS=1` in `dev-switches.conf` waits for the 0.2.3-dev.6 integration
  PR, and play in Lion's Arch decides whether it moves to a default.

## Alternatives I rejected

- **Patching Wine's `RtlEnterCriticalSection` in my Wine fork.** Every process in the bottle,
  including Steam and Wine's own DLLs, would switch protocols at once, and every uncontended call
  from `Gw2-64.exe` would still pay a FEX exit unless the addon also changed `imports.S`.
- **Spinning workers as long as the game thread.** ADR 0026 showed a long worker spin moves lock
  time onto the game thread. Workers get a short spin (128 turns) to catch ~150 ns holds without
  starving the game thread (2,048 turns).
