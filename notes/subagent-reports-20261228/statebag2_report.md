# statebag2_work — StateBag per-slot vtable wiring + real 8190 MemoryContext + Eden

Date: 2026-12-28
Workdir: `build-local/statebag2_work/` (COPY-only). No edits to `build-local/boot/link/` live, no edits to `f4_decomp/`, no edits to `megaton/`.

## Base
- Copied from CURRENT live `build-local/boot/link/swf3/*` (keeps live `exec_loadprocess_0_f4.cpp` / streamlayout).
- Copied statebag_work probe/8_f4/defsyms as starting point; then modified.

## What changed (workdir only)

1. **Real 8190 MemoryContext creation restored** (`swf3/f4blk_1421f0000_8_f4.cpp`):
   - 8190 no longer forwards to 8270 with null memContext.
   - Real shape: `debugHeap = (GetLoadFlags() & 0x400u) != 0; memContext = CreateMemoryContext("MovieView", memParams, debugHeap); if (memContext) { mv = CreateInstance(memContext,...); memContext->FUN_14210ec90(); return mv; }` (name simplified vs decomp String/GetShortFilename; core MemoryContext creation+release preserved).
   - 8270 kept as real worker (from decomp 1421f8270, unchanged logic).
   - defsym added: `_ZN13f4m_1421f81909Scaleform12RefCountImpl13FUN_14210ec90Ev=_ZN13f4m_142040b0013FUN_14210ec90EPv` (plus existing 8270/Release defsyms).

2. **StateBagImpl real bodies (decomp-based)** (`swf3/f4g_142109ff0_statebag_setstate.cpp`):
   - Copied decomp source `f4_decomp/src/f4global/f4g_142109ff0.cpp` into workdir (decomp NOT edited). Kept real `StateBagImpl::SetState` (142109ff0) body.
   - Added singular `GetStateAddRef(State::StateType)` and plural `GetStatesAddRef(...)` following the exact 1421017d0 plural decomp pattern (Lock guard, HashSet GetAlt/AddRef, pDelegate fallback). Also added `GetAlt` to the decomp HashSetBase (needed by lookup; Set/RemoveAlt already present).
   - Workdir-only compat tweaks: `__int64`/`__declspec(noalias)` gcc compat; Ptr made non-refcounting (leak-safe for boot probe) to avoid unresolved Release/AddRef symbol deps in this TU; State/StateBagImplBase dtor/refcount stand-ins.
   - Exported C vtable wrappers (aarch64 ABI-compatible): `f4_sb2_SetState_142109ff0`, `f4_sb2_GetStateAddRef_singular`, `f4_sb2_GetStatesAddRef_plural`, `f4_sb2_dtor_stub`, `f4_sb2_slot0_null`.

3. **Per-slot vtable mapping (surgical .quad only, no global .set repoint of 1421016c0)** (`f4_datablob_aliased_statebag2.s`):
   - Base: live `build-local/boot/link/f4_datablob_aliased.s`.
   - Only these quads changed (StateBagImpl primary/secondary vtable region ~0x355305/0x355314):
     - 355306 `f4_fn_1420fb170` -> `f4_sb2_dtor_stub` (primary slot 1)
     - 355307 `f4_fn_1420418e0` -> `f4_sb2_SetState_142109ff0` (primary slot 2, SetState)
     - 355308 `f4_fn_1420413a0` -> `f4_sb2_GetStateAddRef_singular` (primary slot 3, GetStateAddRef singular)
     - 355309 `f4_fn_1420413f0` -> `f4_sb2_GetStatesAddRef_plural` (primary slot 4)
     - 355315 `f4_fn_1420fb188` -> `f4_sb2_dtor_stub` (secondary slot 1)
     - 355316 `f4_fn_142109ff0` -> `f4_sb2_SetState_142109ff0` (secondary slot 2, real SetState)
     - 355317 `f4_fn_1421016c0` -> `f4_sb2_GetStateAddRef_singular` (secondary slot 3, GetStateAddRef singular) — **surgical quad only; `.set f4_fn_1421016c0` global alias left as Manager::GetResource**.
     - 355318 left as `f4_fn_1421017d0` (already aliased to real `StateBagImpl::GetStatesAddRef` plural symbol in live datablob).
   - Intentionally NOT changed: global 1421016c0 alias; other vtable uses of 1420413a0/1420418e0/1420413f0/1420fb170/1420fb188/142109ff0 outside these specific slots.

4. **Probe** (`swf3/menu_swf_probe3.cpp`): copied from statebag_work (direct-call CreateInstance_8190(memParams, initFirstFrame=true) on non-null CreateMovie; logs return / Advance-inside-CreateInstance evidence).

5. **Build script**: `build_statebag2.sh` (workdir-only; reads live objs/defsyms read-only, compiles work swf3 objs, assembles patched datablob, links to `out/f4boot.elf|nro`).

## Build
- `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sb2_build3_... -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% bash -lc '.../build_statebag2.sh'` => `BUILD OK (rc=0)`.
- Output: `build-local/statebag2_work/out/f4boot.elf` (373M), `build-local/statebag2_work/out/f4boot.nro` (183M).
- Symbols present: `f4_sb2_SetState_142109ff0`, `f4_sb2_GetStateAddRef_singular`, `f4_sb2_GetStatesAddRef_plural`, `f4_sb2_dtor_stub`, `f4_sb2_slot0_null` (T, ELF).

## Eden evidence

### statebag2_2 (surgical-quad build) — FAIL (hang before SWF3 CreateMovie probe)
- Cmd: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sb2_eden2_... ... bash -lc '.../tools-local/eden_preflight.sh --nro build-local/statebag2_work/out/f4boot.nro --name statebag2_2 --secs 45 --outdir /tmp/opencode/eden_preflight/runs'`
- Result: `STATUS: FAIL | FAIL first_missing=M3f last=[M3e] ... eden_rc=137 timeout=True app_clean_exit=False app_hung=True` (M1..M4/M3c present, M3f onward missing). No exceptions/fatal/unhandled.
- Boot log tail (ends at line 797, no further progress):
  - `[IGDT] GD before menu_swf3_probe_after_archives (BA2 registration done)`
  - `[SWF3] === probe_after_archives entry stored_loader=0x0 probed=0 ===`
  - `[SWF3] set_archives_ready (stored loader=0x0 probed=0)`
  - `[isvc-stub] fake Scaleform MemoryHeap installed`
  - `[SWF3] fake heap slots 2-9,11,13 patched (CreateHeap=self, Alloc8/9, Free13)`
- Missing: the next expected probe log (`[SWF3] no loader stored yet; constructing BSScaleformManager ...`) never appears. Hang occurs after `swf3_patch_fake_heap()` returns, before probe_after_archives logs / calls `swf3_mgr_ctor()`. No `CreateMovie` / `SB_WORK` lines.
- Comparison: statebag_1 (previous work, same probe shape) did reach `no loader stored yet; constructing BSScaleformManager...` and then `CreateMovie => ...` / CreateInstance crash.

### statebag2_1 (earlier bad build: global .set repoints for 1420413a0/0418e0/0413f0/0fb170/0fb188/109ff0) — FAIL (same hang point)
- Same symptom/hang point. Confirms the hang is not just the global-.set mistake; but the global-.set version was also wrong (repointed many unrelated vtable uses) and was discarded. statebag2_2 keeps only surgical quad patches.

## What this means / remaining blockers

- The requested per-slot vtable mapping (only the 2 StateBagImpl vtables at ~355305/355314) is applied in the build, and 8190 now does real MemoryContext creation. **But Eden did not reach the SWF3 CreateInstance probe** (hang before BSScaleformManager ctor / CreateMovie), so there is no CreateInstance non-null / Advance(0) evidence from this run.
- This hang is earlier than the previous statebag_1 crash (which reached CreateInstance then crashed). It may be caused by an unintended side effect of the linked statebag TU / wrappers / datablob quad patch in the boot path before SWF3 probe (needs diagnosis: confirm whether a StateBag vtable in that range is used during early boot; also confirm the wrapper function signatures/layout match the actual object when called through adjusted-this vtable slots). The wrapper currently treats `self` as `StateBagImpl*` (correct for the main vtable 355314; risky for secondary/base-subobject vtable 355305 if `this` is adjusted).
- Still-missing (per task / known): **AS3Support::CreateMovie** and **MovieImpl::Init(MovieDefImpl*)** decomp ports (no decomp symbols found in f4_decomp). `MovieImpl::Advance` is already real (`T` in ELF). These block CreateInstance returning a non-null view even after GetStateAddRef is correct.
- 8190 MemoryContext: restored to real CreateMemoryContext call (no null memContext). Heap name simplified to `"MovieView"` (String/GetShortFilename omitted).

## Next debug steps (narrow)
1. Disassemble/correlate the hang site (last seen: after patch_fake_heap return in `menu_swf3_probe_after_archives`); check whether a patched StateBagImpl vtable slot is dispatched during this window (e.g. BSScaleformManager/Loader StateBag init) and whether the 355305 secondary-vtable slots require `this` adjustment.
2. If 355305 needs adjustor thunks, restore proper adjustor semantics for the primary/base-subobject vtable (or only patch 355314 main vtable + confirm which vtable is actually used by GetASSupport path). Keep 1421016c0 global alias untouched.
3. Port AS3Support::CreateMovie and MovieImpl::Init(MovieDefImpl*) once GetStateAddRef is validated (locate real decomp/VA; 1422ed/1422ee range has AS3Support ctor/vtable but no CreateMovie decomp found by name).
4. Re-run Eden (flock+systemd-run, 45s) expecting `[SB_WORK] CreateInstance_8190 => <non-null>` and `initFirstFrame=true => Advance(0)` + PASS 13/13.

## Files in workdir (key)
- `swf3/f4g_142109ff0_statebag_setstate.cpp` (copied decomp 142109ff0 + singular/plural bodies/wrappers)
- `swf3/f4blk_1421f0000_8_f4.cpp` (8190 real MemoryContext + 8270 worker)
- `swf3/menu_swf_probe3.cpp` (direct-call probe)
- `swf3/defsyms_swf3b.txt` (adds 8190 FUN_14210ec90 defsym)
- `f4_datablob_aliased_statebag2.s` (surgical quad patch)
- `build_statebag2.sh`
- `out/f4boot.elf`, `out/f4boot.nro`

## HW
Not run (Eden-first; user on Switch). When Switch free: integrate safe pieces on current live, keep `vk_init_eager`+`job_threads_coop` OFF, no high `f4boot_loop_n`; copy `link/f4boot.nro -> HDBACKUP/boot/` and `link/f4boot.elf -> boot/`; stepwise InitTES.
