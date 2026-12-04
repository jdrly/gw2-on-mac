# The interface addon gives GW2 a user-space QueryPerformanceCounter behind a switch

Decided 2026-12-04. Status: accepted. `arm64` only. Issue #452. Extends ADR 0029.

In my 0.2.2-dev.8 play log (`dev8-1114`), the game thread `0670` called `QueryPerformanceCounter`
443,148 times a second (8,767 times a frame, 181.8 million calls in one session). Every call left
FEX's translated code through `kernel32`, `kernelbase`, `ntdll.dll`, Wine's Unix syscall bridge and
`ntdll.so!NtQueryPerformanceCounter` down to `mach_continuous_time()`.

On my M5 Max, `mach_continuous_time()` takes 12.15 ns natively on top of about 25 to 40 ns of
ARM64EC exit and Wine Unix syscall overhead. Guest `rdtsc` compiles in FEX to `mrs cntvct_el0`
shifted by `TSCScale` (`24 MHz << 6 = 1,536 MHz` with `SmallTSCScale` on), and `mrs cntvct_el0`
takes 0.88 ns without leaving JIT code.

`Gw2-64.exe` imports `KERNEL32.dll!QueryPerformanceCounter` directly through its IAT, and Wine's
`QueryPerformanceFrequency` is fixed at 10,000,000 Hz (`TICKSPERSEC`).

## Decision

- **Off by default behind `GW2_UI_SCALE_FAST_QPC=1` and `fast_qpc=1`.** The environment variable
  wins over `gw2-ui-scale.ini`. It activates only when `imports` (`1` or `count`) is active,
  calibration passes every check, and `Gw2-64.exe`'s `QueryPerformanceCounter` import slot points
  into `kernel32.dll` or `ntdll.dll`. Otherwise the addon logs why and leaves the import untouched.
  `dev-switches.conf` and `src/gw2om.sh` are unchanged in this ticket.
- **Calibration and sanity checks at addon init.** Before touching the IAT, `qpc_calibrate` checks
  CPUID for RDTSC (`0x1` EDX bit 4), invariant TSC (`0x80000007` EDX bit 8), and an ordered
  counter-read instruction: `rdtscp` (`0x80000001` EDX bit 27, used on x86_64) or `serialize`
  (`0x7` EDX bit 14, always advertised by FEX, which lowers `serialize` to `isb` + `dmb st`). It
  also checks that `QueryPerformanceFrequency` is within 100 kHz to 10 GHz. When CPUID leaf `0x15`
  reports non-zero denominator, numerator and crystal frequency (FEX returns `1`, `1 << TSCScale`
  and `CNTFRQ_EL0`), it takes the exact integer `tsc_hz = ecx * ebx / eax` and verifies the
  resulting `(mul, shift)` over a 10 ms bounded spin against real `QueryPerformanceCounter` (must
  stay within 0.4%). When leaf `0x15` is absent or zero, it runs a two-half 20 ms bounded
  calibration (halves must agree within 0.4%) followed by a 10 ms end-to-end drift verification
  (must stay within 0.4%). Any missing feature, stalled clock, frequency outside 1 MHz to 100 GHz,
  or drift above 0.4% refuses to enable `fast_qpc`.
- **Ordered counter read and 128-bit fixed-point scaling in `imports.S`.** Calibration picks the
  largest `qpc_shift` in `0..63` such that `qpc_mul = round((qpf << qpc_shift) / tsc_hz)` fits in
  64 bits. On Apple Silicon under FEX (`qpf = 10 MHz`, `tsc_hz = 1.536 GHz`), `qpc_shift = 63` and
  `qpc_mul = 60,047,995,031,606,613`, leaving less than 2 ns of rounding drift over 10 years and no
  128-bit overflow even at `UINT64_MAX` TSC delta. The hot path in `imports.S` uses `serialize` +
  `rdtsc` under FEX (or `rdtscp` on x86_64) so `CNTVCT_EL0` cannot speculate ahead of a lock
  acquire on a cross-thread handoff. It checks `rcx == NULL` and checks `tsc < qpc_base_tsc` (e.g.
  after a hardware counter reset on hibernation), tail-jumping to `imp_old[8]` in both cases so
  Wine handles error behaviour and hibernation offsets without freezing QPC. Otherwise it runs
  `mul [rip + qpc_mul]` and `shrd rax, rdx, cl`, adds `qpc_base_qpc`, stores to `[rcx]`, and
  returns `1` (`TRUE`) with zero divisions and zero native exits.
- **Call counting.** `imports=count` includes `QueryPerformanceCounter` at index 8 alongside the
  original eight imports only when the QPC IAT slot actually patched (`imp_fast_qpc_active`).

## Consequences

- Only `Gw2-64.exe`'s own `QueryPerformanceCounter` IAT slot changes; Wine's DLLs, Steam and other
  processes still call `kernel32` as before.
- `fast_qpc=0` stays commented in the shipped `addon/ui-scale/gw2-ui-scale.ini` until the next
  components archive carries the rebuilt `version.dll`, as `build.sh` requires every active ini key
  to exist in the bundled DLL.
- `addon/ui-scale/test/test.c` covers config parsing, CPUID leaf `0x15` and fallback calibration,
  every refusal path (including 2.5% CPUID mismatch, 0.89% fallback drift, missing ordering
  instructions and partial `VirtualProtect` failure), 128-bit overflow safety across days and
  years, counter-reset delegation, host drift bounds, multi-threaded monotonicity and `NULL`
  delegation. `addon/ui-scale/test/stress.c` adds a `qpc` mode that `Checks`'s `addon` job runs
  under Mach9 0.4.0 and FEX alongside the default and `barge` modes, exercising the assembly path
  directly for multi-year deltas, acquire/release handoffs, `NULL` and counter-reset delegation.
- Wiring `GW2_UI_SCALE_FAST_QPC=1` into `dev-switches.conf` waits for the 0.2.3-dev.6 integration
  PR, and play verifies that `qpc` in `heat-*.log` drops from about 443k/s to near zero with normal
  frame pacing.

## Alternatives I rejected

- **Patching `NtQueryPerformanceCounter` in my Wine fork.** Every call from `Gw2-64.exe` would
  still pay the ARM64EC FEX-to-native exit into `kernel32` and `ntdll.dll`.
- **Bare `rdtsc` without `serialize` under FEX.** Pinned FEX lowers bare `rdtsc` to an
  unsynchronized `mrs cntvct_el0`, which ARM64 can speculate before a lock acquire completes and
  return an older timestamp than the previous owner. Using `serialize` + `rdtsc` under FEX (and
  `rdtscp` where CPUID advertises it) keeps the counter strictly ordered after acquires.
