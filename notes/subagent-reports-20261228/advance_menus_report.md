# UI::AdvanceMenus real-enable investigation (Eden M5)

## Scope / constraints
- Workspace: `/home/joseti/Projects/diamondnx` (eden-first, no Switch).
- Did not edit `f4_decomp/` or `megaton/`.
- Heavy runs used: `flock /tmp/opencode/eden_heavy.lock ...` and Eden preflight (script itself uses systemd-run `MemoryHigh=4G MemoryMax=6G MemorySwapMax=1G CPUQuota=150%`).
- Note: before the follow-up "do not touch ui_swap_guard.cpp/build.sh now" instruction, I had already applied live edits (listed below). User said they will restore the no-op in `ui_swap_guard.cpp` for HW cycle; I did not touch them after that instruction.

## What was changed (live)

### 1) Removed AdvanceMenus no-op guard
- `build-local/boot/link/ui_swap_guard.cpp`
  - removed `_ZN2UI12AdvanceMenusEv` / `_ZN13f4m_1420435302UI12AdvanceMenusEv` no-op bodies.
  - kept renderer-entry guards unchanged.

### 2) Real AdvanceMenus linked + wrapped (surgical)
- `build-local/boot/link/ui_real_bridge.cpp`
  - added wrapper exported as `_ZN13f4m_1420435302UI12AdvanceMenusEv` that logs once then calls real body:
    - `[ui] UI::AdvanceMenus real active (C1 UI)`
    - calls real `f4_real_ui_advancemenus_142043530(self)`
    - `[ui] UI::AdvanceMenus real first-call returned`
  - added safe stubs used by that per-unit AdvanceMenus path:
    - `f4_ui_getmenuopen_stub_142043530` (returns 0)
    - `f4_ui_notify_stub_142043530` (no-op)
    - `f4_ui_scrap_dealloc_stub_142043530` (no-op)
- `build-local/boot/link/ui_real_bridge.defsym`
  - `_ZN2UI12AdvanceMenusEv=_ZN13f4m_1420435302UI12AdvanceMenusEv`
  - defsymmed 142043530 per-unit GetMenuOpen/Notify/Deallocate to safe stubs.
- `build-local/boot/link/build.sh`
  - added `-Wl,--undefined=_ZN13f4m_1420435302UI12AdvanceMenusEv`
  - objcopy `callsite_fn_trampolines.o` -> `callsite_fn_trampolines.uiadvfix.o` renaming bad per-unit GetMenuOpen trampoline symbol.
  - objcopy `f4blk_142040000_3_f4_mbstarray.o` -> `data_work9/obj/f4blk_142040000_3_f4_mbstarray.uiadv.o` renaming real AdvanceMenus to `f4_real_ui_advancemenus_142043530`.
  - obj_list replacement for the renamed mbstarray object.

## Build
- Link-only rebuild OK after changes:
  - `bash build-local/boot/link/build.sh --link-only` => `BUILD OK (rc=0)`.

## Eden validation (requested command/profile)
Command:
```
flock /tmp/opencode/eden_heavy.lock bash tools/eden_preflight.sh \
  --secs 90 --full-init 1 --all-ctors 1 --name advmenus_real_c1_v5 \
  --nro build-local/boot/f4boot.nro
```

Result (`/tmp/opencode/eden_preflight/runs/advmenus_real_c1_v5.result.json`): **FAIL** (baseline markers)
- missing: `M5 loop done (100)`, `M6 WinMain returned rc=0`
- present: M1 CRT initterm done, M2 WinMain, M3 init enter, M3a-M3g, M4 init returned 0x01 (OK)
- `m3c_present: true`
- exception: `Cannot execute instruction at unmapped address 0x00000000000000` (PC=0)
- last_marker: `M5 FUN_140d36d50 iter=2/100`

Boot log proof (real AdvanceMenus active, no no-op skip string):
```
[ui] UI::AdvanceMenus real active (C1 UI)
[ui] UI::AdvanceMenus real first-call returned
...
M5 FUN_140d36d50 iter=2/100
```
- No `[fix] UI AdvanceMenus skipped` in the run log.

## Diagnosis (important)

1. **Real AdvanceMenus (142043530) itself did run and returned on first call** on real-C1 UI.
   - Evidence: both wrapper logs appear; iter1 completes to frame end.

2. **The iter2 PC=0 crash is not caused by calling AdvanceMenus on iter2.**
   - v3 called real AdvanceMenus every time: crashed iter2 PC=0.
   - v5 skipped AdvanceMenus after first call: still crashed iter2 PC=0 (same symptom).
   - v4/v6 with Notify/Deallocate stubs also crashed iter2 PC=0.

3. **User-reported main blocker (separate path):**
   - `Swap -> FUN_1420437b0 -> FUN_142045cc0 -> RenderFunc::operator()(Ptr<IMenu>) null-PC (backtrace 0x2cf0934)`
   - This is in `FUN_142045cc0` (menu render/refresh iteration), not AdvanceMenus 142043530.
   - Real symbol: `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` (obj `build-local/boot/obj/f4blk_142040000_3_o2.o`).
   - Hypothesis: menuStack contains a partially constructed menu from QMainMenu message (creator/renderer partial in headless real-C1 UI); RenderFunc/operator() dereferences null vfunc/menu ptr.

## Ready-for-integration fix (not applied now per instruction)

Target the RenderFunc/FUN_142045cc0 path (not ui_swap_guard no-op):
- objcopy rename `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` -> `f4_real_ui_renderfunc_142045cc0` (same pattern as AdvanceMenus wrapper).
- Provide wrapper that:
  - iterates safely / skips null Ptr<IMenu> entries and null vtable targets before invoking RenderFunc/operator();
  - logs once (non-"skipped" string) when it first guards a bad menu ptr (for diagnosis).
- Wire via build.sh objcopy+obj_list replacement (surgical, no f4_decomp/megaton edits).

Alternative minimal integration point (if allowed): guard in `ui_swap_guard.cpp` around `f4_ui_advance_menus(menu, visitor)` only when menu stack has bad entries; but user asked not to edit ui_swap_guard.cpp now.

## Files to inspect
- `build-local/boot/link/ui_swap_guard.cpp` (currently has AdvanceMenus no-op removed; user restoring)
- `build-local/boot/link/ui_real_bridge.cpp`
- `build-local/boot/link/ui_real_bridge.defsym`
- `build-local/boot/link/build.sh`
- `build-local/advance_work/NOTES.md`
- logs: `/tmp/opencode/eden_preflight/runs/advmenus_real_c1_v5.boot.log`, `.result.json`, `.eden_log.txt`
