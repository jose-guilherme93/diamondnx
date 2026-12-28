# statebag_work — StateBag vtable wiring + CreateInstance drive (Eden)

Date: 2026-12-28
Workdir: `build-local/statebag_work/` (COPY-only). Base: CURRENT live `build-local/boot/link/swf3/` (kept live `exec_loadprocess_0_f4.cpp`; did NOT use createinstance_work's older exec copy). No edits to `build-local/boot/link/` live, no edits to `f4_decomp/`, no edits to `megaton/`.

## What was done

1. **StateBag vtable wiring (datablob patch, as requested)** — patched `f4_datablob_aliased.s` (work copy) and assembled to `build-local/statebag_work/f4_datablob_aliased_statebagfix.o` (linked instead of live `f4_datablob_aliased.o`).
   - `.set f4_fn_1420413a0, f4_fn_unresolved` -> `_ZN13f4m_1420413a013FUN_1420413a0EPNS_11StateSourceEj` (real 1420413a0 body)
   - `.set f4_fn_1420418e0, f4_fn_unresolved` -> `_ZN13f4m_1420418e015Owner_1420418e013FUN_1420418e0EjPv` (real 1420418e0 body)
   - also redirected unresolved stubs `f4_fn_1420fb170/1420fb188/142109ff0` to safe no-op stubs (`f4_statebag_stub_*`) compiled in `statebag_real.cpp` (prevents jump-to-unresolved-ret in those slots; not full decomp impls).
2. **CreateInstance port compiled+linked** (`swf3/f4blk_1421f0000_8_f4.cpp`, from decomp 1421f8190/1421f8270; 8190 simplified to forward to 8270 with null memContext) + defsyms_swf3b additions (5 defsyms) — same as createinstance_work.
3. **StateBag real bodies compiled** (`swf3/statebag_real.cpp`, decomp 1420413a0/1420418e0).
4. **Probe** (`swf3/menu_swf_probe3.cpp`): direct-call enabled (not safe-skip). On non-null CreateMovie it calls `CreateInstance_8190(memParams_zeroed, initFirstFrame=true, 0, 0)` and logs return; notes initFirstFrame=true => Advance(0) executed inside CreateInstance on non-null return.

## Symbols (statebag_2 ELF `build-local/statebag_work/out/f4boot.elf`)

- `00000000000dc450 T _ZN13f4m_1420413a013FUN_1420413a0EPNS_11StateSourceEj` (real body linked)
- `00000000000dc490 T _ZN13f4m_1420418e015Owner_1420418e013FUN_1420418e0EjPv` (real body linked)
- `00000000000dc270 T _ZN13f4m_1421f81909Scaleform3GFx12MovieDefImpl14CreateInstanceERKNS1_12MemoryParamsEbPNS1_13ActionControlEPNS0_6Render18ThreadCommandQueueE`
- `00000000000dc330 T _ZN13f4m_1421f82709Scaleform3GFx12MovieDefImpl14CreateInstanceEPNS1_13MemoryContextEbPNS1_13ActionControlEPNS0_6Render18ThreadCommandQueueE`
- Patched datablob .o: `U` refs to the two real mangled 1420413a0/1420418e0 symbols (no longer `.set` to f4_fn_unresolved).
- Existing/related symbols: `MovieImpl::Advance` is real `T` (`_ZN13f4m_1420fc2509Scaleform3GFx9MovieImpl7AdvanceEfjb` present in live nm). `AS3Support` ctor/vtable exist. No `AS3Support::CreateMovie` symbol found; no `MovieImpl::Init(MovieDefImpl*)` symbol found.

## Eden evidence

### statebag_2 (direct-call probe enabled) — FAIL (crash inside CreateInstance)
- Run: `tools-local/eden_preflight.sh --nro build-local/statebag_work/out/f4boot.nro --name statebag_2 --secs 45 --outdir /tmp/opencode/eden_preflight/runs` (flock+systemd-run MemoryHigh=11G/Max=13G/SwapMax=4G/CPUQuota=600%).
- Result: `STATUS: FAIL | FAIL first_missing=M3f last=[M3e] ptrs 8b8=88536293 8d0=88536293 8e8=88536293 900=88536293 4388=0 e510=0 46f0=0 5fe10=0 3be8=2137efbb40 2d0e0=8cae3a40` (M1..M4 present, M3c present, missing M3f onward). `eden_rc=124 timeout=True`.
- Boot log (`/tmp/opencode/eden_preflight/runs/statebag_2.boot.log`):
  - `[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x2137f4a260`
  - `[SB_WORK] MovieDef=0x2137f4a260 - driving CreateInstance(initFirstFrame=true)`
  - `[SB_WORK] real symbols: CreateInstance_8190=0x80fb1270 CreateInstance_8270=0x80fb1330`
  - `[SB_WORK] calling CreateInstance_8190(memParams, initFirstFrame=true) ...` (no return line)
- First exception: `ExceptionRaised(exception = 0, pc = 876645C8, code = 884C5758)` followed by dynarmic exception storm.
- Symbolication: slide = 0x80fb1270 - 0x00dc270 = 0x80ed5000; crash offset = 0x876645C8 - 0x80ed5000 = 0x678f5c8 => ` _ZTIN13f4m_1421f11d09Scaleform12RefCountBaseINS0_3GFx14LoadUpdateSyncELi264EEE` (RTTI/typeinfo DATA symbol, not code). Same offset in statebag_1. => bad vtable dispatch jumped to data.

### statebag_1 — same crash
- Same signature: `first_missing=M3f`, crash PC offset 0x678f5c8 (same typeinfo symbol). Probe entered CreateInstance and crashed before return.

## Why still not PASS / not non-null

The requested wiring (1420413a0/1420418e0 -> real decomp bodies) was applied, but these two decomp bodies are **not semantically the GetStateAddRef/SetState interface impls needed by the StateBagImpl vtable for this call path**:
- `1420418e0` decomp body: member forwarder `void(this, uint32, void*)` calling `target->Slot2(arg1,arg2)` (SetState-shaped signature).
- `1420413a0` decomp body: `void(source, uint32 state)` calling `target->SetState(state)` (void return) — wrong for a GetStateAddRef slot (which must return `State*`).
- The StateBagImpl vtable (datablob around 0x355307 / 0x352981) contains mixed/adjustor slots: primary `[0]=1420413e0 [1]=1420fb170 [2]=1420418e0 [3]=1420413a0 [4]=1420413f0` / secondary `[0]=1420413e0 [1]=1420fb188 [2]=142109ff0(SetState, real decomp exists at f4g_142109ff0.cpp) [3]=1421016c0 [4]=1421017d0(GetStatesAddRef plural, aliased)`. 
- `f4_fn_1421016c0` is currently aliased in datablob to `_ZN13f4m_1421016c09Scaleform17Manager_1421016c021GetResource_1421016c0Ei` (a Manager::GetResource symbol) — **wrong for a StateBag GetState/GetStateAddRef slot** (pre-existing alias issue; not changed here because global rename would affect other 1421016c0 uses).
- `1420fb170/1420fb188/142109ff0` were unresolved stubs; redirected here to safe no-op C stubs (not full decomp).

Net: GetASSupport() -> GetStateAddRef(State_AS3Support) likely dispatches through a miswired/wrong-signature slot, returning garbage; CreateInstance then dereferences it -> jump-to-data crash. This matches the typeinfo-symbol PC.

## Remaining blockers (precise)

1. **Correct StateBagImpl GetState/GetStateAddRef slot mapping + real bodies.** Need real decomp bodies for the actual GetStateAddRef (singular, returns `State*`) and GetState used by this vtable (primary 1420fb170/1420413a0? secondary 1420fb188/1421016c0) and wire them per-slot (not global alias of 1421016c0). 142109ff0 real SetState decomp exists in `f4_decomp/src/f4global/f4g_142109ff0.cpp` and should be ported (currently no-op stub).
2. **AS3Support::CreateMovie** — no symbol found in ELF nm; needs decomp port (AS3Support is 1422ed/1422ee range; vtable exists). This is required after GetAS3Support() returns a real AS3Support.
3. **MovieImpl::Init(MovieDefImpl*)** — no symbol found; `MovieImpl::Advance` IS already real (`T _ZN13f4m_1420fc250...AdvanceEfjb`).
4. **8190 MemoryContext** — ported wrapper passes null memContext (simplified). Real 8190 builds MemoryContext via `CreateMemoryContext(heapName, memParams, debugHeap)`. Needed for a real CreateMovie call.
5. After (1)-(4): re-run direct-call probe for non-null view + initFirstFrame Advance(0) evidence.

## Files changed (workdir only)

- `build-local/statebag_work/swf3/statebag_real.cpp` (NEW) — real 1420413a0/1420418e0 + safe stubs for 1420fb170/1420fb188/142109ff0.
- `build-local/statebag_work/swf3/f4blk_1421f0000_8_f4.cpp` (NEW) — MovieDefImpl::CreateInstance 8190/8270 port.
- `build-local/statebag_work/swf3/menu_swf_probe3.cpp` (MOD) — direct-call CreateInstance probe (enabled).
- `build-local/statebag_work/swf3/defsyms_swf3b.txt` (MOD) — +5 defsyms for CreateInstance TU.
- `build-local/statebag_work/build_statebag.sh` (NEW) — build script (copies live read-only, uses patched datablob).
- `build-local/statebag_work/f4_datablob_aliased_statebagfix.s` (NEW, work copy) — 5 `.set` replacements (2 real + 3 safe stubs).
- NOT changed: `build-local/boot/link/` live, `f4_decomp/`, `megaton/`.

## Exact live diff / integration (manual, do NOT apply blindly)

- Compile `swf3/f4blk_1421f0000_8_f4.cpp` + `swf3/statebag_real.cpp`; add to link obj list.
- Add defsyms_swf3b +5 lines.
- Patch datablob aliases for 1420413a0/1420418e0 (and properly for 1420fb170/1420fb188/1421016c0/142109ff0 once real bodies are identified) OR recompile those functions and redefine.
- Keep current live `exec_loadprocess_0_f4.cpp` as-is.
- Probe: keep direct-call only behind a confirmed-safe path.

## HW steps (Eden-first; HW only when user frees Switch)

1. Eden (done, FAIL): direct-call probe crashes inside CreateInstance (bad StateBag GetStateAddRef dispatch). Do not HW-test this variant.
2. Next Eden after fixing (1)-(4): run preflight (flock+systemd-run, 45s) expecting `[SB_WORK] CreateInstance_8190 => <non-null>` and `initFirstFrame=true => Advance(0) executed inside CreateInstance` and PASS 13/13.
3. HW (only when user frees Switch): base on CURRENT live link; integrate safe pieces only. NSP install, boot, capture `sd:/switch/F4/boot.log`. Flags: keep `vk_init_eager`+`job_threads_coop` OFF on SD unless debugging; do NOT set `f4boot_loop_n` high. Copy `link/f4boot.nro -> HDBACKUP/boot/` and `link/f4boot.elf -> boot/` per link (preflight symlink gotcha). InitTES stepwise.
4. Cleanup: Eden logs >50MB deleted for statebag_2 (`.log/.log.raw/.eden_log.txt` removed; kept boot.log/result.json/meta.json).
