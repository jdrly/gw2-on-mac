# The interface addon gives GW2 a barging critical section behind a switch

Decided 2026-12-04. Amended 2026-12-05 (#464, #469), 2026-12-06 (#473, #485) and 2027-01-02 (#735). Status: accepted. `arm64` only. Issue #451. Extends ADR 0029.

In my 0.2.2-dev.8 busy Lion's Arch log, GW2's 17 job workers hit `lock_sleep` 88,635 times a second
(1,753.55 per frame, 28.06 ms/frame cumulative across workers), and the game thread hit 6,346
`alert_wake/s`, 6,018 `lspin_hit/s` and 743 `lock_sleep/s`, overwhelmingly on one critical section
of the game's.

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

- **Exact sleeper count and wake bit on `cs->LockCount` (#464).** `LockCount = S - 1`, where
  `S = (sleepers << 2) | (wake << 1) | locked`: `-1` (`S=0`) is unlocked with 0 sleepers, `0`
  (`S=1`) is locked with 0 sleepers, `4k - 1` (odd) is unlocked with `k` sleepers, `4k` is locked
  with `k` sleepers and a wake already in flight, and `4k + 2` is locked with `k` sleepers and
  `wake=1` so the next release calls `ntdll!RtlWakeAddressSingle(&cs->LockCount)`. The initial
  `-1` state matches `InitializeCriticalSection*`, and `LockSemaphore` stays `NULL` for
  `DeleteCriticalSection`.
- **Off by default behind `GW2_UI_SCALE_BARGE_CS=1` and `barge_cs=1`.** The environment variable
  wins over `gw2-ui-scale.ini`. It activates only when `imports` (`1` or `count`) is active,
  `ntdll.dll` exports both `RtlWaitOnAddress` and `RtlWakeAddressSingle`, and every import slot of
  `TryEnterCriticalSection`, `EnterCriticalSection` and `LeaveCriticalSection` in `Gw2-64.exe`
  points consistently into `kernel32.dll` or `ntdll.dll`. Otherwise the addon logs why and keeps
  the standard Wine-compatible bodies. `dev-switches.conf` is unchanged in this ticket.
- **Fast paths in `imports.S`.** Bits 63..62 of `cs->SpinCount` (byte `+39`, mask `0xc0`, always
  `00` after Wine's `InitializeCriticalSection*` and ignored by `DeleteCriticalSection`) hold a
  section's permanent protocol: `00` undecided, `11` transient claim (`CLAIM_TAG`), `10` barging
  (`BARGE_TAG`), `01` Wine (`WINE_TAG`). On first use an undecided section transitions exclusively
  `00 -> 11`: if `LockCount` takes `-1 -> 0`, the claimant sets `OwningThread` and `RecursionCount`
  and publishes `BARGE_TAG` (`10`); if `LockCount` is already `>= 0` (or first call is a legacy
  `Leave`), it publishes `WINE_TAG` (`01`) permanently so no delayed caller or waiter handoff can
  cross protocols. Only `BARGE_TAG` (`10`) enters the fast paths; `TryEnterCriticalSection` returns
  `FALSE` promptly during `CLAIM_TAG` (`11`). Tagged `TryEnterCriticalSection` and
  `EnterCriticalSection` take `-1 -> 0` (or any odd unlocked state `odd -> odd + 1`, preserving
  sleepers) with `lock cmpxchg`, or increment `RecursionCount` with no atomic RMW when
  `OwningThread` already equals the current thread id. Tagged `LeaveCriticalSection` decrements
  `RecursionCount` with no atomic RMW while above 1, hands `RecursionCount <= 0` untouched to
  `imp_old[Leave]`, and on final release clears `RecursionCount` and `OwningThread` then tries
  `cmpxchg(0 -> -1)` with no wake call when there are no sleepers, tail-calling
  `barge_cs_leave_slow` otherwise to clear `locked` and `wake` and call
  `RtlWakeAddressSingle(&cs->LockCount)` only when `wake` was set.
- **Contended barging slow path in `ui_scale.c`.** A contended `EnterCriticalSection` passes the
  thread id from `gs:[0x48]` and tail-calls `barge_cs_enter_slow`, keeping spin-acquires inside
  FEX with no native exit. It runs a bounded `pause` spin (15 us initially and 256 turns post-wake
  for the active game thread; 768 turns initially and 128 post-wake for workers) before parking in
  `RtlWaitOnAddress(&cs->LockCount, &expected, 4, NULL)` with an exact sleeper count and wake bit
  packed into `LockCount` (#464).
- **The game thread's first spin is timed with the TSC (#735).** It was 2,048 turns of `pause`. FEX
  makes a `yield` of a `pause`, which takes Apple's cores no time, so on my M5 Max the 2,048 turns
  were over in 0.5 us, and the thread went to sleep on holds that end a few microseconds later. Now
  it reads the TSC at each turn and stops after 15 us (`BARGE_SPIN_MAIN_US`). The TSC's rate is from
  ADR 0038's calibration, which `imp_install` runs once for both features: `barge_cs=1` without
  `fast_qpc=1` spends its 10 to 30 ms at startup too, and leaves `QueryPerformanceCounter` as it is.
  A TSC that stands still ends the spin after 131,072 turns (`BARGE_SPIN_MAIN_MAX`), 60 us there and
  4 times the turns that 15 us take, so the limit doesn't shorten the spin on a faster core. A TSC
  that goes back ends it at once. Where the calibration refuses, the log says why and the spin is
  the 2,048 turns. The workers' spins and the one after a wake stay counted in turns.
- **Dynamic game-thread identification (#469, #473, #485).** `DllMain` runs on `Gw2-64.exe`'s
  initial startup thread (`THREAD_PRIORITY_NORMAL`), the 17 job workers run at
  `THREAD_PRIORITY_ABOVE_NORMAL` (`+1`), background helpers run at `THREAD_PRIORITY_NORMAL` (`0`),
  and GW2 runs its real game thread plus a few light helper threads at `THREAD_PRIORITY_HIGHEST`
  (`+2`, Mach importance +9, base priority 40). `imp_main_tid` starts at `DllMain`'s thread id as a
  fallback for single-thread callers until a `THREAD_PRIORITY_HIGHEST` thread is seen.
  `barge_cs_enter_slow` caches each thread's eligibility (worker or highest, from
  `prio != THREAD_PRIORITY_ERROR_RETURN && prio >= THREAD_PRIORITY_HIGHEST`) in a fixed
  cache-line-aligned lock-free table keyed by tid, with zero per-call syscalls on the hot path.
  Every `THREAD_PRIORITY_HIGHEST` thread receives `BARGE_SPIN_MAIN_US` (15 us) and
  `BARGE_SPIN_WAKE_MAIN` (256) immediately and logs
  `barge_cs: thread <tid> at HIGHEST, spin 15 us/256` in `gw2-ui-scale.log`. Keeping the long spin
  on every `HIGHEST` thread gives the game thread 15 us initially and 256 post-wake turns from its
  first contended enter without waiting for leadership to settle, while the extra spin on the few
  light `HIGHEST` helpers is negligible (in my 0.2.3-dev.8 session, one slept on locks 1,635 times
  in 326 s and another never waited). Only the
  `HIGHEST` thread with the most contended enters at `HIGHEST` leads `barge_highest_leader` (kept on
  its own 64-byte cache line, publishing every 64th enter once settled) and `imp_main_tid`, and once
  the leader reaches `BARGE_SETTLE_HITS` (64 contended enters at `HIGHEST`, with a 25% plus 64
  overtake margin after settling) it logs `barge_cs: game thread <tid>` once. `ABOVE_NORMAL` workers
  and `NORMAL` helpers stay on `BARGE_SPIN_WORKER` (768) and `BARGE_SPIN_WAKE_WORKER` (128).
- **A thread's priority is read at most 17 times (#735).** `GetThreadPriority` is a call to the
  wineserver, which took 50 to 129 us in the session I sampled, and every thread made it at every
  1,024th contended enter for as long as the game ran. Now it is made at a thread's contended enters
  1, 2, 4, 8 and so on up to 65,536 (`BARGE_PRIO_LAST`), and the class of that last read stays. A
  priority that changes after n contended enters counts after n more at the latest, so a thread may
  start at one priority and settle at another. The game thread gets to its last read in about 7 s of
  play like that session's. None of the `HIGHEST` threads in my logs of 8 sessions ever left that
  priority. A new thread that gets an ended thread's id goes on with its count, so it can keep the
  old one's class. Wine gives an id out again only when 256 others are free, the threads that get to
  65,536 live as long as the game, and the wrong class only means the other spin.

## Consequences

- All three critical section slots are gathered and made writable before any pointer changes, so
  all three switch together or none of them switch, and `Enter` and `Leave` never mix protocols.
- A section's protocol is fixed once via `SpinCount[63:62]` before any barging wait or Wine
  delegation can proceed, with no table, no capacity limit and `LockSemaphore` untouched. Low 32
  bits of `SpinCount` stay untouched.
- `barge_cs=0` stays commented in the shipped `addon/ui-scale/gw2-ui-scale.ini` until the next
  components archive carries the rebuilt `version.dll`, as `build.sh` requires every active ini key
  to exist in the bundled DLL.
- `addon/ui-scale/test/test.c` exercises config parsing, install guards, rollback, single-threaded
  states and a 17-worker plus 1-main-thread pthread stress test natively. `addon/ui-scale/test/stress.c`
  adds a `barge` mode that `Checks`'s `addon` job runs under Mach9 0.4.0 and FEX alongside the
  unchanged standard `imports=count` run. Its `spin` mode (#735) measures the game thread's spin and
  counts the reads of its priority there, because only the engine shows what a turn costs.
- Enabling `GW2_UI_SCALE_BARGE_CS=1` in `dev-switches.conf` waits for the 0.2.3-dev.6 integration
  PR, and play in Lion's Arch decides whether it moves to a default.

## Alternatives I rejected

- **Patching Wine's `RtlEnterCriticalSection` in my Wine fork.** Every process in the bottle,
  including Steam and Wine's own DLLs, would switch protocols at once, and every uncontended call
  from `Gw2-64.exe` would still pay a FEX exit unless the addon also changed `imports.S`.
- **Spinning workers as long as the game thread.** ADR 0026 showed a long worker spin moves lock
  time onto the game thread. Workers get a shorter spin (768 turns initial, 128 post-wake) to catch
  ~150 ns holds without starving the game thread (15 us initial, 256 turns post-wake).
- **More turns of `pause` for the game thread instead of 15 us (#735).** A turn's time depends on
  the CPU and on what FEX makes of the loop, which is how 2,048 turns became 0.5 us unnoticed.
- **Reading the priority once, or no more once it is `HIGHEST` (#735).** A thread's first contended
  enter can come before it has its priority, and one that starts at `HIGHEST` and settles lower
  would keep the long spin.
