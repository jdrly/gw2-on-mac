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
  CPUID for RDTSC (`0x1` EDX bit 4) and invariant TSC (`0x80000007` EDX bit 8), and checks that
  `QueryPerformanceFrequency` is within 100 kHz to 10 GHz. When CPUID leaf `0x15` reports non-zero
  denominator, numerator and crystal frequency (FEX returns `1`, `1 << TSCScale` and `CNTFRQ_EL0`),
  it takes the exact integer `tsc_hz = ecx * ebx / eax` and cross-checks it over a 2 ms bounded
  spin against real `QueryPerformanceCounter` (must agree within 5%). When leaf `0x15` is absent or
  zero, it runs a two-half 20 ms bounded calibration against real `QueryPerformanceCounter` and
  requires the two 10 ms halves to agree within 2%. Any missing feature, stalled clock, frequency
  outside 1 MHz to 100 GHz, or disagreement refuses to enable `fast_qpc`.
- **128-bit fixed-point scaling in `imports.S`.** Calibration picks the largest `qpc_shift` in
  `0..63` such that `qpc_mul = round((qpf << qpc_shift) / tsc_hz)` fits in 64 bits. On Apple
  Silicon under FEX (`qpf = 10 MHz`, `tsc_hz = 1.536 GHz`), `qpc_shift = 63` and `qpc_mul =
  60,047,995,031,606,613`, leaving less than 2 ns of rounding drift over 10 years and no 128-bit
  overflow even at `UINT64_MAX` TSC delta. The hot path in `imports.S` checks `rcx == NULL` (tail
  jumping to `imp_old[8]` to keep kernel32/ntdll error and exception behaviour), executes `rdtsc`,
  subtracts `qpc_base_tsc` with a branchless `cmovb` clamp at 0, runs `mul [rip + qpc_mul]` and
  `shrd rax, rdx, cl`, adds `qpc_base_qpc`, stores to `[rcx]`, and returns `1` (`TRUE`) with zero
  divisions and zero native exits.
- **Call counting.** `imports=count` includes `QueryPerformanceCounter` at index 8 alongside the
  original eight imports whenever `fast_qpc` is installed.

## Consequences

- Only `Gw2-64.exe`'s own `QueryPerformanceCounter` IAT slot changes; Wine's DLLs, Steam and other
  processes still call `kernel32` as before.
- `fast_qpc=0` stays commented in the shipped `addon/ui-scale/gw2-ui-scale.ini` until the next
  components archive carries the rebuilt `version.dll`, as `build.sh` requires every active ini key
  to exist in the bundled DLL.
- `addon/ui-scale/test/test.c` covers config parsing, CPUID leaf `0x15` and fallback calibration,
  every refusal path, 128-bit overflow safety across days and years, negative-delta clamping, host
  drift bounds, multi-threaded monotonicity and `NULL` delegation. `addon/ui-scale/test/stress.c`
  adds a `qpc` mode that `Checks`'s `addon` job runs under Mach9 0.4.0 and FEX alongside the
  default and `barge` modes.
- Wiring `GW2_UI_SCALE_FAST_QPC=1` into `dev-switches.conf` waits for the 0.2.3-dev.6 integration
  PR, and play verifies that `qpc` in `heat-*.log` drops from about 443k/s to near zero with normal
  frame pacing.

## Alternatives I rejected

- **Patching `NtQueryPerformanceCounter` in my Wine fork.** Every call from `Gw2-64.exe` would
  still pay the ARM64EC FEX-to-native exit into `kernel32` and `ntdll.dll`.
- **Using `rdtscp` instead of `rdtsc`.** FEX rejects `rdtscp` as an unimplemented opcode on Win32
  when `SupportsCPUIndexInTPIDRRO` is false. `rdtsc` is always available and matches what Windows
  ARM64EC's own user-space QPC emits (`_CycleCounter(false)`).
