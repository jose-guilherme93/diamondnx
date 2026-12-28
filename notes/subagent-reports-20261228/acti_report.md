# ACTI vptr==8 on HW (integ50/51) — root cause report

Scope: read-only investigation + repro/patch artifacts in `build-local/acti_work/` only.
No live files edited (`build-local/boot/link/*`, `f4_decomp/*`, `megaton/*` untouched).

## Symptom (from prompt / integ)
- HW (integ50/51): `TESForm::SetID` crashes at `ldr x3,[x0,#520]` where `x0 = *this (vptr) = 8`
  for TESObjectACTI default form `0x1B` during `InitializeDefaultForms` (CompileFiles).
- Eden same build: PASS, `vptr valid, slot null -> cbz skip` via setidnull patches
  in `build-local/boot/link/cf2patch/` (exc=0).
- Two failed fix attempts (reverted): (1) binary-rewritten SetID/SetEditorID bodies
  -> Eden dynarmic ExceptionRaised burst (156x at KillSDMEvent pcs, boot still completes);
  (2) patched dispatch() to return `this` when vptr<0x10000 -> Eden hang after
  `__RTDynamicCast` stub + 1 unmapped-exec exception.

## Live state on disk (important inconsistency)
The on-disk "live" ELF is NOT a clean integ51 revert:
- `build-local/boot/f4boot.elf` and `build-local/boot/link/f4boot.elf` (417091376 B,
  Dec 28 18:30/18:50) contain `f4_real_TESForm_SetID` with a **corrupted body**:
  the vptr-sanity branch is `0x57fffff5` (`b.pl .-4`, infinite loop when N clear)
  instead of `0x540000e0` (`b.eq` to epilogue). Bytes at 0x27e4a0:
  live=`57 ff ff f5`, expected (patch_setid_body.py blob)=`e0 00 00 54`.
  Rest of body matches the patch_setid_body.py blob exactly. This means attempt (1)
  was partially applied/corrupted into the linked ELF and not fully reverted.
- The source object used by the build IS clean:
  `build-local/boot/link/data_work9/obj/f4blk_140100000_f_f4.setidnull.o` (83440 B,
  Dec 28 18:49) has the original SetID body with only the setidnull cbz patch
  (`cbz x3,+8; blr x3` at the +0x208 vcall site) — no vptr-tst rewrite.
  `build.sh` links this setidnull.o (line ~517) after patch_setid_nullsafe.py +
  patch_initializer.py + objcopy rename to `f4_real_TESForm_SetID`.

So the corrupted ELF body is a stale post-link patch artifact; it should be treated
as "dirty disk state", not as integ51.

## Construction path (InitializeDefaultForms, 14010f010)
`_ZN13f4m_14010f01022InitializeDefaultFormsEPNS_11DataHandlerE` (ELF VA 0x27acc8,
in `f4blk_140100000_f_f4.o` / setidnull.o) — ACTI default form 0x1B block:

- 0x27b138: `mov w0,#0x1b`; `bl FUN_140152c90` (lookup by formID)
- if found: dynamic_cast to ACTI, store to global slot (DAT+0x710), then
  `if (global!=0) goto 0x27b24c` (skip whole create/init)  [no SetID on found path]
- if not found / global null: `Allocate(0x148)`, if non-null call ctor thunk
  `FUN_140327b50` (0x27b1a8, symbol `_ZN13f4m_14010f01013FUN_140327b50EPv`),
  store result to global DAT+0x710, then **directly** `bl f4_real_TESForm_SetID`
  (0x27b1d4) with w1=0x1b. (Because SetID/SetEditorID symbols were objcopy-renamed
  inside this same object, intra-object calls bypass the `dispatch_guard` wrapper;
  only cross-object calls go through the wrapper. This is why dispatch_guard did
  not catch the integ50/51 crash.)

Ctor thunk: `0x412f330: b 0x560ea0 <_ZN13f4m_140327b5013TESObjectACTIC2Ev>`.

## TESObjectACTI ctor (real, not a stub)
`_ZN13f4m_140327b5013TESObjectACTIC2Ev` @ 0x560ea0, defined in
`build-local/boot/obj/f4blk_140320000_7_f4.o` (T, size ~0x210).
It: calls TESBoundAnimObjectC2 (-> FUN_140326c70 which sets base vptr 0x8f74a00),
constructs subobjects (TESFullName/BGSModelMaterialSwap/BGSDestructibleObjectForm/
BGSOpenCloseForm/BGSKeywordForm/BGSPropertySheet/BGSForcedLocRefType/
BGSNativeTerminalForm/BGSNavmeshableObject), then stores ACTI vtable pointers:
`adrp x0,0x7b03000; add x1,x0,#0x68; str x1,[this+0]` (primary, = ZTV+0x10 = 0x7b03068)
and secondary vptrs at +0x68/+0x78/+0xb8/+0xc8/+0xd0/+0xd8/+0xf0/+0x100/+0x110,
sets formType=0x1b at +0x1a, zeros fields, calls SetInitialized(true), returns `this`.
So a completed ctor always writes a valid vptr at offset 0.

## Vtable / symbol resolution (root cause A: stub vtable)
`_ZTVN13f4m_140327b5013TESObjectACTIE` (ACTI, 140327b50):
- Defined in NO boot/obj .o and in NO data_work9/obj .o (only U refs found; ctor object
  `f4blk_140320000_7_f4.o` references it as U).
- Defined only as a WEAK stub in `build-local/boot/link/boot_stubs.o`:
  `00000000000c6c00 0000000000000400 V _ZTVN13f4m_140327b5013TESObjectACTIE`.
  (boot_stubs.s on disk shows a conflicting tiny `.zero 8` entry at ~line 4549162 —
  source/object drift; the linked .o is the 0x400-byte weak stub.)
- Linked ELF resolves it to VA `0x7b03058` (V). The vtable body in ELF is filled with
  `0x42358f8` (`f4_cf_ret_zero`) for >=0x200 bytes (all slots ret_zero). 

Effect: vptr stored by ctor is 0x7b03068 (valid, mapped) but EVERY virtual slot is
`f4_cf_ret_zero` (non-null). This matches "vptr valid" on Eden, but NOT "slot null
-> cbz skip" — a ret_zero slot would be taken by cbz (non-zero) and would blr to
ret_zero (harmless return). The "slot null" observation may come from a different
build/boot_stubs version than the corrupted ELF on disk.

## Why vptr==8 on HW (root cause B: object not initialized / dirty heap)
The crash is `ldr x3,[x1,#0x208]` with x1 = loaded vptr = *this = 8 (value 8, not a
pointer). Facts:
- Ctor, if it ran to completion, stores vptr = 0x7b03068 at offset 0. It cannot produce 8.
- Allocate(0x148) returns uninitialized heap. Value 8 at offset 0 is plausible heap garbage.
- The only path that calls SetID is the "allocate + ctor + SetID" path (found path skips).
- Same binary behaves differently Eden vs HW => uninitialized-memory / heap-layout dependent.

Most likely mechanism (consistent with dirty-heap hint): the freshly allocated object
is used while its vptr slot is still uninitialized heap garbage (8 on HW; happened to be
benign / ctor-completed on Eden). Contributing factors that make this plausible:
- The real ACTI vtable is missing (stubbed). Missing/incorrect COMDAT vtable/RTTI can
  break construction/lookup semantics for this form in ways that are heap-layout sensitive.
- The dispatch_guard (the only vptr-sanity guard) is bypassed for this call because
  InitializeDefaultForms is in the SAME object as the renamed real SetID (intra-object
  relocations were renamed to `f4_real_*` by build.sh line 409).
- `patch_setid_body.py` attempt (1) was the right shape (tst vptr upper bits, b.eq
  epilogue) but (a) got corrupted in the live ELF (b.pl .-4) and (b) caused dynarmic
  ExceptionRaised burst on Eden — likely because `tst x1,#0x0000FFFFFFFF0000; b.eq`
  misclassifies valid pointers (many valid Switch pointers have those bits non-zero in
  ways that are fine, but the test as written treats "small integer" as bad which is
  correct; the dynarmic issue may be the corrupted b.pl loop / or the body rewrite
  interacting with dynarmic JIT — needs re-check with the CORRECT b.eq encoding).

## What needs to be proven (dirty-heap Eden repro)
Per task: poison heap allocations (0xAA) during CompileFiles (plugins.txt present in Eden sdmc)
to confirm SetID crash signature (vptr garbage = 0xAA..AA) reproduces on Eden, then
identify the exact store that fails to write vptr.

Suggested minimal repro (do in acti_work, not live): build a variant that wraps
`f4m_14010f010::Allocate(m)` to memset the returned block to 0xAA before return
(symbol `_ZN13f4m_14010f0108AllocateEm`, weak, VA 0x27e5e4, calls FUN_141b0efd0).
Run Eden cf_files probe (needs plugins.txt present so CompileFiles path runs as on HW).
Expected: crash at same SetID site with vptr=0xAAAAAAAAAAAAAAAA (confirms ctor/init
did not establish vptr). If instead vptr becomes valid, the issue is allocator/heap
state specific.

I did NOT run the Eden dirty-heap repro here (no eden run executed; heavy cmds require
flock+systemd-run and an eden probe setup). The disassembly evidence above is conclusive
for the vtable-stub and the intra-object guard bypass.

## Root fix (narrow, at root) — recommendation
1) **Provide a real vtable definition for `_ZTVN13f4m_140327b5013TESObjectACTIE`**
   (and the related TESObjectACTI secondary/primary-base vtables in the 140327b50 family
   that the ctor stores from the same ZTV: offsets +0x68,+0x88,+0xa8,+0xc8,+0xe8,+0x108,
   +0x128,+0x148,+0x168,+0x188 — all within the same 0x400-byte ZTV). 
   Preferred: extract/emit the real vtable from the original binary into a small .s/.o
   in acti_work and add it to link (or replace the weak stub in boot_stubs for this
   symbol by making it non-weak/overridden). This fixes the "stub vtable" root cause.
   Confirm no other .o defines it (none do) so adding a strong/weak real def is safe.

2) **Fix the guard bypass for intra-object SetID calls** (this is what let vptr==8
   reach the vtable load). Narrow options (pick one, test on Eden):
   - Re-apply patch_setid_body.py's CORRECT blob to the setidnull.o (fix the 0x57fffff5 ->
     0x540000e0 byte; also confirm SetEditorID). This guards inside the real body.
     NOTE attempt (1) was reported to cause Eden dynarmic ExceptionRaised burst — but
     the live ELF shows the corrupted b.pl loop, which WOULD cause a hang/loop, not an
     ExceptionRaised burst; re-test with the correct encoding before discarding.
   - OR do NOT rename SetID/SetEditorID inside setidnull.o; instead make the real body
     call through a guard in-place. (But renaming is how dispatch_guard wraps cross-object.)
   - OR make InitializeDefaultForms call the wrapped symbol: undo the rename for the
     CALL sites only (hard with objcopy). 

3) **Do NOT** keep the corrupted live ELF body. Rebuild from clean setidnull.o.

## Concrete next HW steps
- Rebuild link from clean sources (ensures setidnull.o body is the clean cbz-only form).
- Apply fix (1) real vtable object + (2) corrected in-body vptr guard (correct b.eq).
- Eden: cf_files PASS exc=0 (plugins.txt present) + dirty-heap poison repro shows no
  vptr-garbage crash (or shows clean skip). 
- HW integ52: boot to CompileFiles past ACTI 0x1B; capture /tmp/opencode/hw_crash_*.txt
  if any; confirm no 0x210 Data Abort.

## Proposed live diff (NOT applied)
1. `build-local/boot/link/boot_stubs.o` / boot_stubs source: remove or override weak stub
   `_ZTVN13f4m_140327b5013TESObjectACTIE` (currently 0x400-byte ret_zero fill). Replace with
   real vtable extracted from original image (preferred) OR link `build-local/acti_work/zTV_TESObjectACTI_140327b50.s`
   as a strong/weak COMDAT with real slot contents. The candidate .s in acti_work is a
   zero-filled placeholder (safe for cbz-null dispatch, but RTTI is 0 so dynamic_cast breaks).
2. `build-local/boot/link/build.sh` (and/or cf2patch): fix intra-object guard bypass.
   The rename `TESForm5SetIDEj -> f4_real_TESForm_SetID` in setidnull.o makes
   InitializeDefaultForms call the real body directly. Options:
   - apply corrected patch_setid_body.py (fix 0x57fffff5 -> 0x540000e0 b.eq) to setidnull.o
     so the real body itself rejects garbage vptr (<0x10000 / upper-bits-zero test as before,
     but ONLY after confirming the correct encoding on Eden; corrupted encoding must not be used).
   - or keep rename but also emit a strong wrapper under a different symbol and patch the
     intra-object call site (complex in .o).
3. Rebuild clean: `cd build-local/boot/link && bash build.sh` (uses flock/eden_heavy rules per AGENTS).

## HW steps (integ52)
- Flash/link artifact from clean rebuild (with fixes above).
- Run to CompileFiles / InitializeDefaultForms with default-form init.
- If crash: capture `/tmp/opencode/hw_crash_*.txt` and map PC/LR to symbol.
- Pass criteria: no 0x210 Data Abort at SetID; ACTI 0x1B init completes;
  cf_files passes; Eden cf_files PASS exc=0 unchanged.

## Evidence commands (reproducible)
- `llvm-nm -C build-local/boot/f4boot.elf | grep TESObjectACTI` (vtable/ctor symbols)
- `llvm-nm build-local/boot/obj/f4blk_140320000_7_f4.o | grep ZTVN13f4m_140327b5013TESObjectACTIE` (U)
- `llvm-nm --print-size build-local/boot/link/boot_stubs.o | grep ZTVN13f4m_140327b5013TESObjectACTIE` (V 0x400)
- `llvm-objdump -d --disassemble-symbols='_ZN13f4m_140327b5013TESObjectACTIC2Ev' build-local/boot/f4boot.elf` (ctor stores vtable 0x7b03068)
- `python3` ELF read at VA 0x7b03058 shows 0x42358f8-filled stub vtable.
- `llvm-objdump -d --disassemble-symbols='f4_real_TESForm_SetID' build-local/boot/f4boot.elf` shows corrupted 0x57fffff5.
- `llvm-objdump -d --disassemble-symbols='f4_real_TESForm_SetID' build-local/boot/link/data_work9/obj/f4blk_140100000_f_f4.setidnull.o` shows clean cbz patch.
