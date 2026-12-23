# The interface addon gives the busy queue a lock-free pool

Decided 2026-12-23. Status: accepted. `arm64` only. Issue #555. Follows ADR 0041.

Nearly half of the job workers' lock sleeps in busy scenes are on the lock of one deferred-update
queue (ADR 0041). The lock only gives each entry its place in an order. ADR 0041 made a replacement
wait for a real session's counts, and I have them now, from 0.3.0-dev.9: 45,292,381 appends and
52,067 drains, 28,897 of them with entries, 21,990 more calls gated, a largest batch of 7,917
entries, and no overlap in any of the four counts.

The probe can't see one thing: the code that appends fills its entry after the append has returned
it. From reading the game I expect every such fill to be done before a drain, because the threads
join first. I can't prove it for calls I can't follow in the code, so the design doesn't rely on it.

## Decision

- **A pool instead of the lock.** An append takes the next of 16,384 slots with one atomic
  increment. That is twice the largest batch I counted. Each slot has its own 128-byte cache line,
  and so do the counter the workers share and the state only the drain uses.
- **The drain keeps the lock** and runs the pool in order through the game's own two update
  functions. Nothing contends for the lock there. A slot never reaches the game's free list.
- **A marker says when an entry is whole.** An empty slot has values the game never writes in the two
  fields a caller can write last: an op that doesn't exist, and a signalling NaN. The drain waits
  until they are gone, with 64 pauses, a thread switch, then sleeps of 1 ms, and counts it as
  `waits`. After a second it logs that once. A real value could equal the NaN, so the drain then
  takes an entry whose op says it is that kind. For the other kind it goes on waiting.
- **What doesn't fit goes to the game's own queue**, under the game's lock, until a drain has emptied
  both. So the pool and then the list is the order they came in. An append that waited for the lock
  looks at the counter again first, since a drain may have emptied the pool meanwhile, and it sets the
  counter back to the pool's size, so the counter can't wrap.
- **A gate that closes during a drain stops it** before the next entry. The next drain goes on there.
  A drain called from inside a drain returns at once. The pool starts again from its first slot only
  if no append has come since the drain last looked.
- **Only over code I know.** The two patterns of ADR 0041 find the append and the drain, and every
  other address comes from the displacements in them. The four functions involved must match by length
  and by a 64-bit FNV-1a hash taken without those displacements. Addresses that several of them name
  have to agree and lie in the game's image, and the append may have only its two known callers. The
  queue has to be empty and its gates open. If anything differs, or memory, reach or page protection
  fails, neither function changes and `gw2-ui-scale.log` says why. Both are writable before either
  jump is written.
- **Off by default.** `GW2_UI_SCALE_QUEUE_LOCKFREE=1` or `queue_lockfree=1` turns it on, the variable
  winning over the ini, at `enabled=0` too. `dev-switches.conf` has it from version 33, in place of
  the probe, and a release never sets it.
- **One of the two.** The probe needs the same two functions, so it stays out while the pool is in,
  and the log says so. If the pool refuses, the probe can still go in.
- **Counted by the drain.** One line a minute and one at exit: `appends`, `drains`, `largest batch`,
  `spilled`, `waits`, `aborted` and `left`. An append into the pool does no second atomic for them.
- **The code stays plain**, as ADR 0041 says.

## What still needs a real session

Nobody has played with it yet. On my M5 Max I look for:

- `waits 0`. Anything above means a thread fills entries outside the join. The marker handled it, but
  I find that thread before the switch goes into a release.
- `aborted 0` and `left 0`.
- `spilled`, which says whether 16,384 slots are enough.
- The append gone from the lock sleeps in the heat log, and what that does to heat and frame time. The
  gain is an estimate until then: the workers still share one counter, and some of the sleeps may move
  to the next lock.

## Consequences

- A game update that changes any of the four functions turns the pool off until I have read them
  again, even if the change doesn't matter to it.
- The pool takes 2 MiB for the whole session.
- An entry that a closing gate catches in flight goes to the end of the queue, as in the game's own
  drain.
- If entries were left in the pool when the game shuts the queue down, the game's own check for an
  empty queue wouldn't see them. Every drain with open gates empties the pool, and `left` shows it.
- A dev build leaves the switch out, saying so, until it carries a `version.dll` that has it.
- `addon/ui-scale/test/test.c` covers each refusal with the image unchanged, the arguments of every
  op, batches around the pool's size, gates, nested drains, held-back stores and a reset against a
  late append. With `GW2_EXE` it checks the hashes against the real game. `stress.c` has a `queue`
  mode that Checks' `addon` job runs under the arm64 engine with 17 workers, in three processes. The
  tests failed, as they should, without the wait, without the second look, and with a reset that
  doesn't check for new appends.

## Alternatives I rejected

- **No marker, since the probe saw no overlap.** It can't see the fills, and one entry read too early
  would be a corrupt update in the game. The marker costs the drain a comparison an entry.
- **A cheaper lock.** The barging lock of ADR 0037 is already under this queue, and the sleeps are
  what is left with it.
- **A list for each thread.** The order across threads would change.
- **A pool that grows.** An append would have to wait for the growth, or look for the pool's address.
  Overflow into the game's own queue is simpler and costs what it costs today.
- **Checking the patterns alone.** They cover the start of two functions. The pool depends on all of
  both, and on how the two callers fill an entry.
- **The functions' code in this repository.** The hashes say the same without it.
