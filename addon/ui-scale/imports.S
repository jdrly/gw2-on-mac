/* x86 bodies for eight kernel32 imports of Gw2-64.exe (imports=, #404; docs/adr/0029).
 *
 * On the arm64 engine every call from the game into a Windows DLL leaves FEX's translated code,
 * about 16 ns a call, and 33,000 calls a frame on the game thread go to functions of 3 to 45
 * native instructions (advisor-plans/2026-11-28-native-exits/STUDY.md in my workspace). These
 * bodies do the same work as translated x86 code, so the call never leaves. ui_scale.c points the
 * exe's import slots at them (imports=1) or at the counting entries below (imports=count).
 *
 * Each body does to the same memory what Wine's function does (dlls/ntdll/sync.c,
 * RtlEnterCriticalSection to RtlLeaveCriticalSection and the SList functions; kernelbase's
 * TlsGetValue; kernel32's GetCurrentThreadId), written from the layouts, since native code works
 * on the same critical sections and lists at the same time:
 *   TEB (gs:)             +0x48 the thread id, +0x68 the last error, +0x1480 the 64 TLS slots
 *   RTL_CRITICAL_SECTION  +8 LockCount (-1 free), +12 RecursionCount, +16 OwningThread
 *   SLIST_HEADER (16 B)   low qword: Depth bits 0-15, Sequence bits 16-63; high qword:
 *                         HeaderType, Init and Reserved bits 0-3, the first entry bits 4-63
 * Where Wine's function would wait, wake or report, the body jumps to the import's old pointer
 * (imp_old) or to ntdll's RtlpUnWaitCriticalSection, with nothing changed that Wine's function
 * wouldn't have changed by then. No body moves rsp or calls anything: the SList bodies keep rbx in
 * the caller's home space, so a restart after a fault needs no stack work. Those two have unwind
 * records (.seh_savereg) say where rbx is, so a stack walk or an unwind that passes through one of
 * them gives the caller its rbx back. */
  .intel_syntax noprefix
  .text

  .globl imp_bodies, imp_counted, imp_barge_cs, imp_barge_cs_counted, imp_fast_qpc, imp_fast_qpc_counted
  .globl imp_slist_pop_load, imp_slist_pop_retry, imp_qpc_scale

/* GetCurrentThreadId: the TEB's ClientId.UniqueThread */
imp_GetCurrentThreadId:
  mov eax, dword ptr gs:[0x48]
  ret

/* TlsGetValue(index): the last error cleared, then the slot. An index of 64 or more is in
 * the expansion slots: kernel32's own function. */
imp_TlsGetValue:
  cmp ecx, 64
  jae 1f
  mov dword ptr gs:[0x68], 0
  mov eax, ecx
  mov rax, qword ptr gs:[0x1480 + rax * 8]
  ret
1:jmp qword ptr [rip + imp_old + 8]

/* TryEnterCriticalSection(cs): LockCount from -1 to 0 takes it. Else, if this thread owns it,
 * one more recursion. Else FALSE. */
imp_TryEnterCriticalSection:
  mov r8d, dword ptr gs:[0x48]
  xor edx, edx
  mov eax, -1
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1f
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  mov eax, 1
  ret
1:cmp qword ptr [rcx + 16], r8
  jne 2f
  lock inc dword ptr [rcx + 8]
  inc dword ptr [rcx + 12]
  mov eax, 1
  ret
2:xor eax, eax
  ret

/* EnterCriticalSection(cs): the same two ways in. A section another thread holds goes to ntdll's
 * own function whole (its spin, then its wait), since nothing here has changed it. */
imp_EnterCriticalSection:
  mov r8d, dword ptr gs:[0x48]
  xor edx, edx
  mov eax, -1
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1f
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  xor eax, eax
  ret
1:cmp qword ptr [rcx + 16], r8
  jne 2f
  lock inc dword ptr [rcx + 8]
  inc dword ptr [rcx + 12]
  xor eax, eax
  ret
2:jmp qword ptr [rip + imp_old + 24]

/* LeaveCriticalSection(cs): one recursion less. The last one clears the owner, and a LockCount
 * still at 0 or more after its decrement means a waiter: RtlpUnWaitCriticalSection(cs) wakes it
 * and returns STATUS_SUCCESS to the caller. A section not entered (RecursionCount 0 or less) goes
 * to ntdll's own function, which reports it. */
imp_LeaveCriticalSection:
  mov eax, dword ptr [rcx + 12]
  cmp eax, 1
  jl 3f
  je 1f
  dec eax
  mov dword ptr [rcx + 12], eax
  lock dec dword ptr [rcx + 8]
  xor eax, eax
  ret
1:mov dword ptr [rcx + 12], 0
  mov qword ptr [rcx + 16], 0
  lock dec dword ptr [rcx + 8]
  js 2f
  jmp qword ptr [rip + imp_unwait]
2:xor eax, eax
  ret
3:jmp qword ptr [rip + imp_old + 32]

/* Barging exact-sleeper critical section bodies (barge_cs=1, #451, #464; docs/adr/0037).
 * LockCount = S - 1, where S = (sleepers << 2) | (wake << 1) | locked:
 *   -1 (0xffffffff, S=0)    = unlocked, wake=0, 0 sleepers
 *    0 (0x00000000, S=1)    = locked,   wake=0, 0 sleepers
 *    4*k - 1 (odd,  S=4k)   = unlocked, wake=0, k sleepers (k >= 1)
 *    4*k     (even, S=4k+1) = locked,   wake=0, k sleepers (wake already in flight)
 *    4*k + 2 (even, S=4k+3) = locked,   wake=1, k sleepers (next Leave wakes one and clears wake)
 * Unlocked states are always odd and acquiring adds +1 (preserving wake and sleepers).
 * LockSemaphore stays NULL (untouched for DeleteCriticalSection safety). SpinCount bits 63..62
 * (byte +39, mask 0xc0) hold the section's permanent protocol: 00 undecided, 11 claiming, 10
 * barging (0x80), 01 Wine (0x40). Only 10 takes the fast path; all other states delegate to C
 * helpers so a section's protocol is fixed once and never switches across concurrent calls or
 * handoffs. */

/* TryEnterCriticalSection(cs): barging sections (0x80) take -1 -> 0 (or any odd -> odd+1,
 * preserving sleepers) or increment RecursionCount with no atomic RMW. Other states tail-call
 * barge_cs_untagged_try_enter(cs, tid). */
imp_barge_TryEnterCriticalSection:
  movzx eax, byte ptr [rcx + 39]
  and eax, 0xc0
  cmp eax, 0x80
  jne 3f
  mov r8d, dword ptr gs:[0x48]
  xor edx, edx
  mov eax, -1
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1f
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  mov eax, 1
  ret
1:test al, 1
  jnz 4f
  cmp qword ptr [rcx + 16], r8
  jne 2f
  inc dword ptr [rcx + 12]
  mov eax, 1
  ret
2:xor eax, eax
  ret
3:mov edx, dword ptr gs:[0x48]
  jmp barge_cs_untagged_try_enter
4:lea edx, [rax + 1]
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1b
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  mov eax, 1
  ret

/* EnterCriticalSection(cs): barging sections (0x80) take -1 -> 0 (or any odd -> odd+1,
 * preserving sleepers) or increment RecursionCount with no atomic RMW; contended calls tail-call
 * barge_cs_enter_slow(cs, tid). Other states tail-call barge_cs_untagged_enter(cs, tid). */
imp_barge_EnterCriticalSection:
  movzx eax, byte ptr [rcx + 39]
  and eax, 0xc0
  cmp eax, 0x80
  jne 3f
  mov r8d, dword ptr gs:[0x48]
  xor edx, edx
  mov eax, -1
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1f
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  xor eax, eax
  ret
1:test al, 1
  jnz 4f
  cmp qword ptr [rcx + 16], r8
  jne 2f
  inc dword ptr [rcx + 12]
  xor eax, eax
  ret
2:mov edx, r8d
  jmp barge_cs_enter_slow
3:mov edx, dword ptr gs:[0x48]
  jmp barge_cs_untagged_enter
4:lea edx, [rax + 1]
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 1b
  mov qword ptr [rcx + 16], r8
  mov dword ptr [rcx + 12], 1
  xor eax, eax
  ret

/* LeaveCriticalSection(cs): non-barging sections tail-call barge_cs_untagged_leave(cs) so any
 * undecided Wine section is permanently marked WINE_TAG before releasing. Barging nested leave
 * decrements RecursionCount with no atomic RMW; final release clears RecursionCount and
 * OwningThread, then tries fast cmpxchg(0 -> -1) for the 0-sleeper case (zero wake call, zero
 * native exit). Any other state tail-calls barge_cs_leave_slow(cs), which unlocks in x86 code and
 * calls RtlWakeAddressSingle only when the WAKE bit was set. */
imp_barge_LeaveCriticalSection:
  movzx eax, byte ptr [rcx + 39]
  and eax, 0xc0
  cmp eax, 0x80
  jne 4f
  mov eax, dword ptr [rcx + 12]
  cmp eax, 1
  jl 3f
  je 1f
  dec eax
  mov dword ptr [rcx + 12], eax
  xor eax, eax
  ret
1:mov dword ptr [rcx + 12], 0
  mov qword ptr [rcx + 16], 0
  xor eax, eax
  mov edx, -1
  lock cmpxchg dword ptr [rcx + 8], edx
  jne 2f
  xor eax, eax
  ret
2:jmp barge_cs_leave_slow
3:jmp qword ptr [rip + imp_old + 32]
4:jmp barge_cs_untagged_leave

/* InterlockedPopEntrySList(list): the first entry, its Next the new first, Depth - 1, Sequence
 * + 1, in one cmpxchg16b. The load of the entry's Next faults when another thread popped the entry
 * and freed it meanwhile. Wine's function catches that and goes round again; here ui_scale.c's
 * vectored handler sends a fault at imp_slist_pop_load, and only there, to imp_slist_pop_retry,
 * which reads the header again. rsp and r8 are as they were at the fault. */
  .seh_proc imp_InterlockedPopEntrySList
imp_InterlockedPopEntrySList:
  mov qword ptr [rsp + 8], rbx
  .seh_savereg %rbx, 8
  .seh_endprologue
  mov r8, rcx
imp_slist_pop_retry:
  mov rax, qword ptr [r8]
  mov rdx, qword ptr [r8 + 8]
1:mov r9, rdx
  and r9, -16
  jz 2f
imp_slist_pop_load:
  mov r10, qword ptr [r9]
  and r10, -16
  mov rbx, rax
  add rbx, 0x10000
  mov bx, ax
  dec bx
  mov rcx, rdx
  and ecx, 15
  or rcx, r10
  lock cmpxchg16b xmmword ptr [r8]
  jne 1b
2:mov rax, r9
  mov rbx, qword ptr [rsp + 8]
  ret
  .seh_endproc

/* InterlockedPushEntrySList(list, entry): entry's Next the old first, entry the new first, Depth
 * + 1, Sequence + 1, in one cmpxchg16b. Returns the old first entry. */
  .seh_proc imp_InterlockedPushEntrySList
imp_InterlockedPushEntrySList:
  mov qword ptr [rsp + 8], rbx
  .seh_savereg %rbx, 8
  .seh_endprologue
  mov r8, rcx
  mov r9, rdx
  and r9, -16
  mov rax, qword ptr [r8]
  mov rdx, qword ptr [r8 + 8]
1:mov r10, rdx
  and r10, -16
  mov qword ptr [r9], r10
  mov rbx, rax
  add rbx, 0x10000
  mov bx, ax
  inc bx
  mov rcx, rdx
  and ecx, 15
  or rcx, r9
  lock cmpxchg16b xmmword ptr [r8]
  jne 1b
  mov rax, r10
  mov rbx, qword ptr [rsp + 8]
  ret
  .seh_endproc

/* QueryDepthSList(list): Depth */
imp_QueryDepthSList:
  movzx eax, word ptr [rcx]
  ret

/* QueryPerformanceCounter(lpPerformanceCount): user-space body behind fast_qpc=1 (#452;
 * docs/adr/0038). Two ordered counter-read entries, chosen by CPUID at calibration:
 *   - imp_QueryPerformanceCounter_serialize (CPUID 0x7 EDX bit 14): FEX lowers serialize to
 *     isb + dmb st, ordering CNTVCT_EL0 after any preceding lock acquire so cross-thread handoffs
 *     never go backward.
 *   - imp_QueryPerformanceCounter_rdtscp (CPUID 0x80000001 EDX bit 27): ordered counter read on
 *     x86_64 (and ARM64 if TPIDRRO is available).
 * Scales delta_tsc by 64x64->128-bit mul + right shift (qpc_shift in 0..63), adds qpc_base_qpc,
 * stores to [rcx], and returns TRUE (1). If rcx == NULL, or if tsc < qpc_base_tsc (e.g. after
 * a counter reset on hibernation), delegates to imp_old[8] (imp_old + 64). */
imp_QueryPerformanceCounter_rdtscp:
  test rcx, rcx
  jz imp_qpc_null
  mov r9, rcx
  rdtscp
  jmp imp_qpc_scale

imp_QueryPerformanceCounter_serialize:
  test rcx, rcx
  jz imp_qpc_null
  mov r9, rcx
  .byte 0x0f, 0x01, 0xe8  /* serialize */
  rdtsc
imp_qpc_scale:
  shl rdx, 32
  or rax, rdx
  sub rax, qword ptr [rip + qpc_base_tsc]
  jb imp_qpc_fallback
  mul qword ptr [rip + qpc_mul]
  mov ecx, dword ptr [rip + qpc_shift]
  shrd rax, rdx, cl
  add rax, qword ptr [rip + qpc_base_qpc]
  mov qword ptr [r9], rax
  mov eax, 1
  ret
imp_qpc_fallback:
  mov rcx, r9
imp_qpc_null:
  jmp qword ptr [rip + imp_old + 64]

/* imports=count: each call counted, then the body. imp_calls counts every thread's calls,
 * imp_main_calls the calls of imp_main_tid (starts at the loading thread; barge_cs promotes
 * GW2's game thread), updated without a lock by the active main thread. */
.macro counted i, body
imp_count_\body:
  mov eax, dword ptr gs:[0x48]
  cmp eax, dword ptr [rip + imp_main_tid]
  jne 1f
  inc qword ptr [rip + imp_main_calls + 8 * \i]
1:lock inc qword ptr [rip + imp_calls + 8 * \i]
  jmp imp_\body
.endm
  counted 0, GetCurrentThreadId
  counted 1, TlsGetValue
  counted 2, TryEnterCriticalSection
  counted 3, EnterCriticalSection
  counted 4, LeaveCriticalSection
  counted 5, InterlockedPopEntrySList
  counted 6, InterlockedPushEntrySList
  counted 7, QueryDepthSList
  counted 8, QueryPerformanceCounter_serialize
  counted 8, QueryPerformanceCounter_rdtscp
  counted 2, barge_TryEnterCriticalSection
  counted 3, barge_EnterCriticalSection
  counted 4, barge_LeaveCriticalSection

  .section .rdata, "dr"
  .p2align 3
/* in the order of imp_names in ui_scale.c */
imp_bodies:
  .quad imp_GetCurrentThreadId, imp_TlsGetValue, imp_TryEnterCriticalSection, imp_EnterCriticalSection
  .quad imp_LeaveCriticalSection, imp_InterlockedPopEntrySList, imp_InterlockedPushEntrySList, imp_QueryDepthSList
imp_counted:
  .quad imp_count_GetCurrentThreadId, imp_count_TlsGetValue, imp_count_TryEnterCriticalSection
  .quad imp_count_EnterCriticalSection, imp_count_LeaveCriticalSection, imp_count_InterlockedPopEntrySList
  .quad imp_count_InterlockedPushEntrySList, imp_count_QueryDepthSList
imp_barge_cs:
  .quad imp_barge_TryEnterCriticalSection, imp_barge_EnterCriticalSection, imp_barge_LeaveCriticalSection
imp_barge_cs_counted:
  .quad imp_count_barge_TryEnterCriticalSection, imp_count_barge_EnterCriticalSection, imp_count_barge_LeaveCriticalSection
imp_fast_qpc:
  .quad imp_QueryPerformanceCounter_serialize, imp_QueryPerformanceCounter_rdtscp
imp_fast_qpc_counted:
  .quad imp_count_QueryPerformanceCounter_serialize, imp_count_QueryPerformanceCounter_rdtscp
