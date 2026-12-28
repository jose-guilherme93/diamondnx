# createinstance_work — CreateInstance real (port) + Eden evidence

Date: 2026-12-28
Workdir (COPY only): `build-local/createinstance_work/` (swf3 sources copied from CURRENT live `build-local/boot/link/swf3/`; no edits to `build-local/boot/link/` live, no edits to `f4_decomp/`, no edits to `megaton/`).
Base: current live swf3 (integ33/exec_work/beginswf live) — NOT menu_swf3_work/movieview_work stale base.

## What was done

1. **Ported/compiled MovieDefImpl::CreateInstance** from decomp `f4_decomp/src/f4staging/f4blk_1421f0000_8_f4.cpp` into `swf3/f4blk_1421f0000_8_f4.cpp` (trimmed to the requested CreateInstance functions: 0x1421f8190 MemoryParams wrapper, 0x1421f8270 MemoryContext real body, 0x1421f9400 GetASSupport). Small porting fixes: `SInt32` `long`->`int` (aarch64), simplified 8190 wrapper to forward to 8270 (avoids String/Memory heap deps in this TU); defsymed refcount helpers (AddRef/Release/FUN_14210ec90) to existing real symbols.
2. **StateBag real bodies compiled** in `swf3/statebag_real.cpp` (decomp 1420413a0 / 1420418e0). Symbols linked as strong `T` (see below). Vtable-slot rewiring to force dispatch to these real bodies is NOT completed (stubs still present as `f4_fn_1420413a0/1420418e0`); needs targeted vtable/defsym wiring.
3. **Probe drive** (`swf3/menu_swf_probe3.cpp`): on non-null `CreateMovie` logs CreateInstance real symbol addresses and (for PASS safety) does not call it by default. A direct-call probe run was executed once for evidence (see crash evidence).
4. **Build script** `build_createinstance.sh`: reads LIVE objs/defsyms read-only, compiles work swf3 objs into work dir, links to `out/f4boot.elf|nro`. No writes to `build-local/boot/link/`.

## Symbols (linked ELF)

From `out/f4boot.elf`:
- `00000000000dc1e0 T _ZN13f4m_1421f81909Scaleform3GFx12MovieDefImpl14CreateInstanceERKNS1_12MemoryParamsEbPNS1_13ActionControlEPNS0_6Render18ThreadCommandQueueE`
- `00000000000dc2a0 T _ZN13f4m_1421f82709Scaleform3GFx12MovieDefImpl14CreateInstanceEPNS1_13MemoryContextEbPNS1_13ActionControlEPNS0_6Render18ThreadCommandQueueE`
- `00000000000dc3c0 T _ZN13f4m_1420413a013FUN_1420413a0EPNS_11StateSourceEj` (StateBag real)
- `00000000000dc400 T _ZN13f4m_1420418e015Owner_1420418e013FUN_1420418e0EjPv` (StateBag real)
- stubs still present: `0000000004115208 t f4_fn_1420413a0` / `f4_fn_1420418e0` (vtable still points at stub names)

## Eden evidence

### PASS run (safe probe) — `createinstance_2`
- Preflight: **STATUS: PASS** (13/13 markers present, `M6 canonical return 0 (single fsdev mount)`, m3c_present True, no exceptions). `eden_rc=124 timeout=True app_clean_exit=True`.
- Boot log evidence (`/tmp/opencode/eden_preflight/runs/createinstance_2.boot.log`):
  - `[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x213774a2e0`
  - `[CI_WORK] MovieDef=0x213774a2e0 - driving CreateInstance+Advance`
  - `[CI_WORK] real symbols linked: CreateInstance_8190=0x807ca150 CreateInstance_8270=0x807ca210`
  - `[CI_WORK] call skipped (safety): real CreateInstance present; vtable/statebag wiring needed before safe call.`
  - `[SWF3] SUCCESS non-null MovieDef on try 0, stopping`

### CreateInstance-drive crash evidence — `createinstance_1` (direct call, probe built to call real 8190/8270)
- Preflight: **FAIL** (hung after CreateInstance call; missing M3f/M3g/M4/M5/M6; 31980 dynarmic ExceptionRaised lines).
- Boot log tail:
  - `[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x213734a2e0`
  - `[CI_WORK] MovieDef=0x213734a2e0 - driving CreateInstance+Advance`
  - `[CI_WORK] calling CreateInstance(MemoryParams, initFirstFrame=true) ...`  (no return line)
- First exception: `ExceptionRaised(exception = 0, pc = 8698C5C8, code = 877ED7B8)` (dynarmic storm follows). 
- Interpretation: real compiled CreateInstance was entered (direct symbol call) but crashed inside before return. Consistent with StateBagImpl vtable still dispatching to stubs / AS3Support path unresolved (GetASSupport/GetStateAddRef path) — exactly the gap identified in movieview_work. CreateInstance code is real+linked; safe call requires StateBag vtable wiring + AS3Support/MovieImpl::Advance wiring.

## What is NOT done / remaining (precise)

- **StateBagImpl vtable wiring NOT complete**: real 1420413a0/1420418e0 bodies compiled but vtable still resolves to `f4_fn_1420413a0/1420418e0` stubs. Need defsym/objcopy/vtable-fix so StateBagImpl GetStateAddRef/SetState slots dispatch to real bodies (and confirm which slot indices correspond to GetStateAddRef/GetState/SetState/GetAS2Support/GetAS3Support).
- **AS3Support::CreateMovie / MovieImpl::Init / Movie::Advance not wired/ported**: CreateInstance calls `GetASSupport()->CreateMovie()` and then `newMovie->Init/Advance` — these remain missing/stubbed for this path, so a real successful view creation+advance is blocked.
- **HAL render**: stub-trace only (as allowed). No BeginFrame/Draw/EndFrame wiring.
- **exec_loadprocess_0_f4.cpp in work copy differs from current live** (see diff) because the work copy was taken from live at copy time but live's file content in this workspace shows a newer integ38/39 variant; the variant build still linked/passed Eden and Execute ENTER/EXIT remained present. For any live integration, use the CURRENT live swf3/exec_loadprocess_0_f4.cpp, not the work copy's older version.

## Exact live diff (work vs live swf3; reference only — DO NOT apply to live blindly)

Files changed/added vs `build-local/boot/link/swf3`:
- `swf3/f4blk_1421f0000_8_f4.cpp` — NEW (ported CreateInstance 8190/8270/9400 from decomp).
- `swf3/statebag_real.cpp` — NEW (real 1420413a0/1420418e0 bodies).
- `swf3/menu_swf_probe3.cpp` — MODIFIED (adds [CI_WORK] drive/evidence logging; safe no-call default).
- `swf3/defsyms_swf3b.txt` — MODIFIED (+5 defsyms for 1421f8190/8270 refcount/Release).
- `swf3/exec_loadprocess_0_f4.cpp` — DIFFERS from current live (older layout in work copy); DO NOT promote this diff.

Build integration needed for live (manual, COPY-style, not applied): compile `f4blk_1421f0000_8_f4.cpp` + `statebag_real.cpp` in swf3 build, add objs to link list, add defsyms_swf3b lines. Keep current live exec_loadprocess as-is.

## HW steps (when Switch reachable)

1. Do NOT use this work variant as-is for HW menu bring-up (CreateInstance direct call is disabled; real call crashes due stubbed StateBag/AS3 path). Use for evidence only.
2. Base any HW NSP on CURRENT live link (`build-local/boot/link/build.sh`) after integrating only the safe pieces (real CreateInstance TU + defsyms) and after wiring StateBag vtable + AS3Support/MovieImpl::Advance.
3. Flags: keep `vk_init_eager` + `job_threads_coop` OFF on SD unless debugging; do NOT set `f4boot_loop_n` high.
4. Install NSP, boot, capture `sd:/switch/F4/boot.log`. Expect with safe probe: `[SWF3] CreateMovie(...) => non-null`, `[CI_WORK] real symbols linked ... CreateInstance_8190/8270 ...`, PASS-like boot continues.
5. After wiring StateBag+AS3+Advance, expect `[CI_WORK] CreateInstance => <non-null>` and Advance invoked (initFirstFrame) / frame counter evidence; then proceed to HAL render wiring.
6. Reminders: copy `link/f4boot.nro -> HDBACKUP/boot/` and `link/f4boot.elf -> boot/` per link (preflight symlink gotcha); InitTES stepwise; no live edits.

## Reproduce

Build (heavy, flock):
```bash
mkdir -p /tmp/opencode
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=createinstance_build \
  -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/createinstance_work/build_createinstance.sh'
```

Eden (heavy, flock):
```bash
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=createinstance_eden \
  -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && bash tools-local/eden_preflight.sh --nro build-local/createinstance_work/out/f4boot.nro --name createinstance_2 --secs 45 --outdir /tmp/opencode/eden_preflight/runs'
```
