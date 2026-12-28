# RenderFunc / dispatcher M5 iter2 null-PC fix (advance_work variant)

## Scope
- Workspace: `/home/joseti/Projects/diamondnx` (eden-first, no Switch).
- Did **not** edit `f4_decomp/` or `megaton/`.
- Did **not** edit live `build-local/boot/link/build.sh` or live `build-local/boot/link/ui_swap_guard.cpp` (main session mid HW cycle).
- Added only new advance_work/link staging files (no live edits):
  - `build-local/advance_work/ui_renderfunc_guard.cpp`
  - `build-local/advance_work/ui_renderfunc_guard.o` (prebuilt)
  - `build-local/advance_work/f4blk_142040000_5_f4.renderfunc_guard.o` (objcopy-renamed)
  - `build-local/advance_work/ui_swap_guard.variant.cpp` (reference copy)
  - `build-local/advance_work/renderfunc_guard.buildsh.patch` (integration patch)
  - `build-local/advance_work/RENDERFUNC_GUARD_INTEGRATION.txt`
  - staged copies (new files): `build-local/boot/link/ui_renderfunc_guard.o`, `build-local/boot/link/data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o`

## Crashes targeted

1. `Swap -> FUN_1420437b0 -> FUN_142045cc0 -> RenderFunc::operator()(Ptr<IMenu>) null-PC` (backtrace 0x2cf0934)
2. `FUN_142043a80 dispatcher -> FUN_142045c00 -> FUN_1420452d0 null call` (same real-C1 UI + partially-created MainMenu)

## Root cause (confirmed by disassembly)

### Crash 1 (confirmed)
Real function: `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` (`UI::FUN_142045cc0(const RenderFunc&)`), defined in `build-local/boot/obj/f4blk_142040000_5_f4.o` (T, 0x240 bytes).

Disassembly (`llvm-objdump`) shows:
- locks `DAT_1465774b0E` (read lock)
- iterates `this+0x190` BSTArray<Scaleform::Ptr<IMenu>> (begin/end/iter++)
- for each Ptr<IMenu>, calls `RenderFunc::operator()(const Ptr<IMenu>&)`

`RenderFunc::operator()` (weak in same .o) does:
- `menu = Ptr::operator->()` (raw ptr at offset 0)
- `vptr = *menu`; loads `slot40 = vptr[+0x40]`; `blr slot40` with (self, 1, QEmptyString())  **<-- null-PC when slot is null**
- if result true and menu display enabled: loads `slot30 = vptr[+0x30]`; `blr slot30` **<-- null-PC when slot is null**

So a partially-created MainMenu in the menu stack (Ptr non-null, but vtable/slots null or invalid) causes `blr x20/x1` to PC=0. This matches the reported "RenderFunc::operator()(Ptr<IMenu>) null-PC".

Call path wiring: `f4blk_142040000_3_o2.o` calls per-unit trampoline name `_ZN13f4m_1420437b013FUN_142045cc0EPNS_4MenuERKNS_18MenuRefreshVisitorE` (provided by `callsite_fn_trampolines.o`), which forwards to the real `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE`. Wrapping the real symbol covers all callers.

### Crash 2 (partially mitigated / diagnosed)
`FUN_142043a80` is defined in `f4blk_142040000_3_o2.o` and calls per-unit trampoline `_ZN13f4m_142043a8013FUN_142045c00EPNS_11MenuManagerEPNS_18MenuRefreshVisitorE` (trampoline forwards to `_ZN13f4m_142045c0020Dispatcher_142045c0013FUN_142045c00EPv` in `f4blk_142040000_5_o2.o`). Dispatcher calls `FUN_1420452d0` (`f4blk_142040000_5_o2.o` defines it). The "null call" is consistent with same class of problem: partially-created menu object / bad vptr/slot during dispatcher walk.

Current mitigation already present in `ui_swap_guard.cpp`: `f4_ui_dispatch_noop` replaces `_ZN13f4m_142043a8013FUN_142043a80EPNS_11MenuManagerE` (logs `[fix] Swap FUN_142043a80 dispatcher skipped (partial menu headless)`). This prevents the chain. Kept in variant.

## Fix delivered (variant, ready to integrate)

### A) FUN_142045cc0 RenderFunc guard (main fix)
Files:
- `build-local/advance_work/ui_renderfunc_guard.cpp` (source)
- `build-local/advance_work/ui_renderfunc_guard.o` (compiled with local toolchain)
- `build-local/advance_work/f4blk_142040000_5_f4.renderfunc_guard.o` (objcopy-renamed real)

Mechanism (same surgical pattern as uiadv/mbstarray):
1. objcopy renames real symbol in 5_f4.o:
   `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` -> `f4_real_ui_renderfunc_142045cc0`
2. `ui_renderfunc_guard.cpp` exports original symbol name as wrapper.
3. Wrapper scans `self+0x190` BSTArray<Ptr<IMenu>> using the same per-unit weak helpers (`IsEmpty`/`QSize`, names taken from disasm relocs). For each non-null menu ptr it checks:
   - menu ptr sane (>0x10000, <0x0001000000000000)
   - vptr sane
   - vptr[+0x40] and vptr[+0x30] sane (the two slots RenderFunc::operator() blr's)
4. If any bad: logs once `[ui] FUN_142045cc0 guard: bad menu vptr/vfunc slot, skip render pass` and returns (skips whole render pass).
5. Otherwise delegates to `f4_real_ui_renderfunc_142045cc0`.

Why whole-pass skip: simple, safe, no need to reimplement lock/iterator/Ptr copy semantics; a bad menu makes the pass unsafe. Logging is one-shot and non-"skipped by old no-op" string (new diagnostic).

Symbol check (nm verified):
- wrapper .o: defines `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` (T), undefined `f4_real_ui_renderfunc_142045cc0`, `IsEmpty`, `QSize`, `f4_boot_log`.
- renamed 5_f4.o: defines `f4_real_ui_renderfunc_142045cc0` (T), still defines weak `IsEmpty`/`QSize`/iterator/Ptr helpers.

### B) Swap/dispatcher guards (variant reference)
- `build-local/advance_work/ui_swap_guard.variant.cpp` keeps renderer-chain guards, keeps `FUN_142043a80` dispatcher no-op and `FUN_142043af0` tail no-op (dispatcher/tail null-call paths on partial menu). It also documents that FUN_142045cc0 is now guarded at the real-symbol level by (A).
- Note: live ui_swap_guard.cpp already skips Swap AdvanceMenusRender and no-ops dispatcher/tail; the variant keeps that defensive posture.

## Integration (when HW cycle allows)
See `build-local/advance_work/RENDERFUNC_GUARD_INTEGRATION.txt` and `renderfunc_guard.buildsh.patch`.

Summary:
- add objcopy rename step for `f4blk_142040000_5_f4.o` -> `data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o`
- add obj_list replacement: `'f4blk_142040000_5_f4.o': obj + '/f4blk_142040000_5_f4.renderfunc_guard.o'`
- add `"$here/ui_renderfunc_guard.o"` to LINK_OBJS
- (optional but recommended) compile `ui_renderfunc_guard.cpp` in build.sh

## Eden proof status
- **Not run in this pass.** Main session is mid HW cycle; I did not take the Eden heavy lock or run preflight.
- Proof completed: source compiles (`aarch64-none-elf-g++ -O2 -fno-exceptions -fno-rtti -fPIC -D__SWITCH__ -march=armv8-a`), objcopy rename verified, symbol wiring verified by `nm`.
- Recommended Eden proof command once integrated (under lock/limits):
  `flock /tmp/opencode/eden_heavy.lock bash tools/eden_preflight.sh --secs 90 --full-init 1 --all-ctors 1 --name renderfunc_guard_m5 --nro <variant-nro>`
  Pass criteria: no PC=0 in FUN_142045cc0/RenderFunc path; M5 iter2+ progresses; ideally 100 M5 iterations PASS with real AdvanceMenus (if separately re-enabled).

## Remaining blocker / next root-cause step
- Dispatcher/tail (`FUN_142043a80`/`FUN_142045c00`/`FUN_1420452d0`, `FUN_142043af0`/`FUN_1420461d0`) still no-opped. Same underlying issue: partially-created MainMenu in real-C1 UI has incomplete vtable/render state.
- Deeper root cause to confirm: which menu creator/registration path leaves MainMenu vptr/slots null (UIMessageQueue ProcessMessages -> menu creator/factory for MainMenu; `TMenuFactory` / 140b08260 alias seen in callsite_aliases.defsym). Fixing creator/registration would allow removing guards; current wrapper is a safe containment.

## Files to inspect
- `build-local/advance_work/ui_renderfunc_guard.cpp`
- `build-local/advance_work/RENDERFUNC_GUARD_INTEGRATION.txt`
- `build-local/advance_work/ui_swap_guard.variant.cpp`
- `build-local/boot/link/ui_swap_guard.cpp` (live, untouched)
- `build-local/boot/link/build.sh` (live, untouched)
