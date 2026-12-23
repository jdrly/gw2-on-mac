# The interface addon counts a busy queue before I replace its lock

Decided 2026-12-23. Status: accepted. `arm64` only. Issue #551. Extends ADR 0029 and follows ADR
0037. ADR 0043 is the replacement, and dev builds have it instead of the probe from version 33 on.

In my 0.3.0-dev.8 session's busy scenes, nearly half of the job workers' lock sleeps were on one
critical section of the game's. The workers append small entries to a deferred-update queue under
it, and the queue is drained once their parallel phase is over. The lock only gives each entry its
place in an order, which one atomic increment into a fixed array could do.

Two things that replacement depends on can't be read from the code: how many entries a drain finds,
which sizes the array, and whether an append ever overlaps a drain, which it would have to survive.

## Decision

- **Count first, replace later.** The addon gets a probe that only counts. I write the lock-free
  array only if a real session shows that appends and drains don't overlap, and I size it from that
  session's largest batch. The replacement gets its own issue, switch and decision.
- **Two detours that call straight through.** One is on the append and one on the drain. Each calls
  the game's own function with its arguments and returns its result. The probe writes nothing of the
  game's but the two jumps, and its counters are atomics, so it adds no lock.
- **What it counts.** Appends, drains, drains with entries, and calls the drain's own gate turned
  away, which end no batch. Entries per drain as minimum, average, maximum and a histogram (up to
  16, 64, 256, 1,024, 4,096 and above). For overlap: appends that entered during a drain, appends
  that returned during one, drains with an append in flight at their entry or exit, and drains whose
  gate closed before they returned. Each side counts itself in before it looks at the other, so an
  overlap is seen by at least one of them.
- **Both or neither, and exactly one match.** Each function is found by a masked byte pattern, as
  the cinema text and the launcher are. If either pattern matches no place or more than one, if a
  gate variable falls outside the game's image, or if memory, reach or page protection fails for
  either function, neither changes and `gw2-ui-scale.log` says why. Both are writable before either
  jump is written.
- **Off by default.** `GW2_UI_SCALE_QUEUE_PROBE=1` or `queue_probe=1` turns it on, the variable
  winning over the ini. `dev-switches.conf` has it from version 32, so dev builds measure and
  releases don't. It works at `enabled=0` too, since the addon runs that way while the larger
  interface is off.
- **Little to log.** One summary line a minute while something was counted, and one at exit. A
  crash loses at most the last minute.
- **The code stays plain.** It is open source, commented, and logged by name.

## Consequences

- A clean overlap count is not the whole proof. The code that appends fills its entry after the
  append has returned it, outside both functions, so the probe can't see a drain that reads an entry
  still being filled. The replacement has to settle that on its own.
- The probe reads the drain's gate right before the drain does. If the gate opens between the two
  reads, a drain that ran counts as turned away and its entries go to the next batch. A gate that
  closes meanwhile shows in its own count.
- The probe costs a few atomic operations an append on a cache line every worker writes, so a
  session with it on is not a measurement of frame rate or heat.
- A game update can stop a pattern from matching. The probe then stays out and the game runs as it
  would without it.
- `queue_probe` stays commented in the shipped ini, and a dev build leaves the switch out, saying
  so, until a components archive carries a `version.dll` that has it.
- `addon/ui-scale/test/test.c` covers the pattern scanner (no match, one, two), every refusal, the
  histogram's bounds and each kind of overlap. `addon/ui-scale/test/stress.c` has a `probe` mode
  that Checks' `addon` job runs under the arm64 engine, through the written jumps, with 17 workers.

## Alternatives I rejected

- **Writing the replacement at once.** A wrong array size falls back to the lock and saves nothing,
  and an overlap I assumed away would corrupt the queue. Counting costs one dev build.
- **Counting in my Wine fork.** Wine sees the lock but not what is done under it, so it can count
  neither the entries of a drain nor an overlap.
- **Hiding the detours: obfuscated code, disguised names, patterns decoded at run time.** Anyone who
  runs the addon should be able to read what it changes in the game's process. Hiding it would look
  like what it isn't, make a bad patch harder to find, and give nothing in return.
- **Falling back to a fixed address or the nearest match.** After a game update that would put a
  jump into the wrong function.
