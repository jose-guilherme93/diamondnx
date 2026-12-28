# sfheap3 — rh0 HeapPT vf1 chain on current live bases (Eden-proven)

Date: 2026-12-28. Workdir: `build-local/sfheap3_work/` (copy of `sfheap2_work`).
NO Switch contact. NO edits to `f4_decomp/`, `megaton/`, or live `build-local/boot/**`
(live `f4boot.elf` unchanged; live `link/`/`obj/`/`data_work9/obj` only read).

## Result

- **Core rh0 variant (no forcing): PASS 13/13 in Eden** — `sfheap3_rh0_core`
  (`f4boot_rh0_force0.nro`, sha256 `3e841300…bbca`, 191,721,528 B).
  STATUS PASS, M5x100 + M6 clean, 0 exceptions, missing none (13 present).
  Eden rc=124 timeout=True app_clean_exit=True.
- **Forced variant (rh0 + 6_o2/c_isvc forcing): FAIL on current live** — `sfheap3_rh0_force1`
  (`f4boot_rh0_force1.nro`, sha256 `db98b9ed…585a`). The `[sf2]` HeapRoot init chain
  completed fully (same markers as sfheap2 PASS: wrapper/granulator/bookkeeper GetInfo
  slot3 all returned, RootLock done, FUN_142120560 retained fake heap, vf1 returned,
  System::Init done) — so the core HeapPT patch works. Crash happened AFTER
  `System::Init: real path done (SysAlloc stored)`, inside BSScaleformManager ctor
  continuation (before `[sf] BSScaleformManager: ... constructed` log), as a null
  instruction fetch (`unmapped address 0x00000000000000`, `last_marker_seen: [M3e] before 140d3ce10`).
  See §4.

## 1. What was re-verified (live moved since sfheap2)

Live changes named in task: menu_integ swf3 integrated, sfrend, layout, formloadwrap.
I diffed every sfheap2 pristine/base against the current live base:

| File (core) | Current live base | Diff vs sfheap2 pristine | Action |
|---|---|---|---|
| `f4blk_142040000_0_o2.cpp` | `saved_work/scaleform/promote/sources/f4blk_142040000_0_o2.cpp` | **DIFFERS** (promote is the store-only body; sfheap2 pristine was the intermediate real-path-no-vf1 form). The sfheap2 patched src already equals promote+intended change (confirmed: diff is only FUN_142040960 body). | kept patched src; refreshed pristine to current promote; regenerated patch `patches/f4blk_142040000_0_o2_vs_live_promote.patch`. |
| `f4blk_142110000_2_o2.cpp` | `sfheap_work/src/f4blk_142110000_2_o2.cpp` (sfheapabi base) | identical | reuse as-is |
| `f4blk_1422f0000_3_o2.cpp` | `f4_decomp/src/f4staging/f4blk_1422f0000_3_o2.cpp` | identical | reuse |
| `f4blk_1422f0000_3_gs.cpp` | `f4_decomp/src/f4staging/f4blk_1422f0000_3_gs.cpp` | identical | reuse |
| `f4blk_1422f0000_4_gs.cpp` | `f4_decomp/src/f4staging/f4blk_1422f0000_4_gs.cpp` | identical | reuse |
| `f4blk_1422f0000_3_f4.cpp` | `arm64-port/norm/src/f4staging/f4blk_1422f0000_3_f4.cpp` | identical | reuse |
| `f4blk_142410000_d_gs.cpp` | `f4_decomp/src/f4staging/f4blk_142410000_d_gs.cpp` | identical | reuse |
| `f4blk_142410000_e_gs.cpp` | `f4_decomp/src/f4staging/f4blk_142410000_e_gs.cpp` | identical | reuse |
| `f4blk_142120000_0_o2.cpp` | `arm64-port/norm/src/f4staging/f4blk_142120000_0_o2.cpp` | identical | reuse |
| `scaleform_glue.cpp` | `saved_work/scaleform/promote/sources/scaleform_glue.cpp` | identical | reuse (patch = `scaleform_glue_vs_live.patch`) |

Forcing-only bases (NOT in core): `data_work9/src/f4blk_140d30000_6_o2.cpp` and
`link/f4blk_140d30000_c_o2.isvc.cpp` — both identical to sfheap2 pristine (no live drift).

Live link/build drift accounted for in `build_sfheap3.sh` (rebased on current
`build-local/boot/link/build.sh`): adds `formload_bridge.o`, `ui_sfrend_guard.o`,
`bsfile_tes.formloadwrap.o`, full swf3 obj block + swf3 defsyms LAST, and the
current obj_list replacements (layout/sfrend/scatter10200/refptr/bstfind/bbguard,
swf3 142200000_2_o2/142120000_6_o2/f4g_142110430/1412a0000_1_o2/140d30000_e_o2, etc.).
The defsym drop/re-add for `FUN_1421229e0` is preserved (only the `=f4_sf_noop2` line
is filtered; `=f4_sf_heap_init_real` appended after swf3 defsyms).

## 2. Build

Script: `build_sfheap3.sh` (current-live-link based). Core build:
`bash build-local/sfheap3_work/build_sfheap3.sh` (default `SFHEAP2_REAL_ROOTHEAP=0`,
`SFHEAP3_FORCE_ISVC=0`).

Closure flags (from sfheap2, unchanged): `-std=c++17 -O2 -g -w -D__SWITCH__
-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE -ffunction-sections
-fdata-sections -fpermissive -fext-numeric-literals -I $DEVKITPRO/libnx/include
-I build-local/boot/link -I build-local/boot -I build-local/arm64-port/shims
-I build-local/arm64-port/norm/inc -include build-local/arm64-port/shims/intrin.h`.
scaleform_glue also gets `-DSFHEAP2_REAL_ROOTHEAP=$REAL_ROOTHEAP`.

Recompiled (core): the 9 C++ units + `scaleform_glue.cpp`. NOT compiled in core: 6_o2, c_isvc.
Link: rc=0, elapsed 23s. Symbols confirm defsym + patched bodies:
`f4_sf_heap_init_real == _ZN13f4m_14204096013FUN_1421229e0EPvS0_` @ 0xc8f10;
`FUN_142040960`, `FUN_142112ef0`, `FUN_142120560`, `SysAllocWrapperC1`,
`FUN_1422f36e0`, `FUN_1422f39a0`, `BookkeeperC1` present.

## 3. Eden proof (core rh0, no forcing)

Command (per limits):
`find /tmp/opencode/eden_preflight/runs -type f -size +50M -delete; flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sfheap3-core-<ts> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro build-local/sfheap3_work/out_sfheap3/f4boot_rh0_force0.nro --name sfheap3_rh0_core --secs 40 --full-init 1 --all-ctors 1'`

Result: **STATUS PASS** (sfheap3_rh0_core). profile=baseline, eden_rc=124 timeout=True
app_clean_exit=True app_hung=False, last_marker=`M6 canonical return 0 (single fsdev mount)`,
missing_markers=none (13 present), exceptions/fatal/unhandled: none.
Logs: `/tmp/opencode/eden_preflight/runs/sfheap3_rh0_core.{boot.log,log,eden_log.txt,result.json}`.

Note: core variant keeps live 6_o2/c_isvc, so preflight skips `InitializeStaticServices`
(same as current live) — this PASS is non-regressing/live-equivalent, not a System::Init
execution proof. System::Init execution is proven by the forced run (§4) which completed
the full [sf2] chain before an unrelated post-Init crash.

## 4. Forcing decision (variant-only 6_o2 / c_isvc) — EVIDENCE

Built forced variant: `SFHEAP3_FORCE_ISVC=1 bash build-local/sfheap3_work/build_sfheap3.sh`
(link rc=0). Same core patches + 6_o2 patched to call `f4_sf_heap_init()` + real
`f4_init_static_services()` + c_isvc returns after step 8 / skips step 6 (identical to
sfheap2 forcing patches; bases unchanged).

Eden (same limits): **FAIL** (`sfheap3_rh0_force1`). Boot log shows the full HeapPT chain
executed and completed:
```
[isvc] 2 constructing BSScaleformManager
[sf2] System::Init: real path enter
[sf2] FUN_1421229e0(System::Init hook) entered
[sf2] FUN_1421229e0: fake-heap backing retained (DAT_146577eb0 set)
[sf2] System::Init: after FUN_1421229e0 hook, calling SysAlloc vf1(initHeapEngine)
[sf2] HeapRoot ctor FUN_1422f36e0 enter (forwarding x1=sysAlloc to SysAllocWrapper)
[sf2] SysAllocWrapper ctor: calling sysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: SysAllocWrapper ctor FUN_1422f37e0 returned
[sf2] Granulator/Starter ctor: calling pSysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: Starter FUN_14241d520 returned
[sf2] Bookkeeper ctor: calling pSysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: Bookkeeper FUN_14241e510 returned
[sf2] HeapRoot: RootLock CS FUN_14211e2e0 returned
[sf2] HeapRoot ctor FUN_1422f36e0 done (DAT_146591a08 set)
[sf2] FUN_142120560: RootLock entered; DAT_146577eb0 already set (fake heap retained), returning 0
[sf2] System::Init: SysAlloc vf1 returned (HeapRoot init chain completed)
[sf2] System::Init: real path done (SysAlloc stored)
<boot log ends here>
```
Eden exception: `Cannot execute instruction at unmapped address 0x00000000000000` (null PC),
`first_missing=M3f`, `last_marker_seen=[M3e] before 140d3ce10`. Crash is after System::Init
returns, inside BSScaleformManager construction continuation (before
`[sf] BSScaleformManager: ... constructed`), i.e. post-HeapPT, not inside the HeapPT chain.

**Why this differs from sfheap2:** sfheap2 forced PASSed 13/13 on the old live context.
The forcing patches/bases are byte-identical here; what changed is live context. Notably
current live replaces `f4g_142110430.o` with `swf3/obj/f4g_142110430.o` ("swf3: BSScaleformManager
promote src + probe hook") and adds the swf3 integrated block/defsyms — i.e. the very object
whose constructor is on the crash stack. This points to a swf3-BSScaleformManager/current-live
interaction under forced ISVC, not to the rh0 HeapPT patch.

**Recommendation (forcing): DO NOT INTEGRATE now.** 
- Core rh0 HeapPT patch: safe, PASS 13/13, no regression.
- Forcing (6_o2/c_isvc): NOT safe on current live (null-PC crash post-System::Init in
  BSScaleformManager ctor path under forced ISVC). It was safe on old pre-swf3 live, so it
  needs a dedicated re-validation/fix against the swf3-era BSScaleformManager (f4g_142110430)
  before integration. Keep as optional/variant-only hunk (`SFHEAP3_FORCE_ISVC=1`) for diagnosis.
- Integrating forcing would also change live preflight behavior (runs real InitializeStaticServices
  steps 1-8) which is a separate product decision; the crash makes it moot for now.

## 5. Exact live diff (core rh0, 10 files + 1 defsym) — NO forcing

Apply these to live (copy/patch into the corresponding source locations, recompile with the
closure flags above, place objects as noted). No mangled-name changes.

1. `saved_work/scaleform/promote/sources/f4blk_142040000_0_o2.cpp` → recompile, replace
   `boot/obj/f4blk_142040000_0_o2.o` (or data_work9 repl). Patch: `patches/f4blk_142040000_0_o2_vs_live_promote.patch`
   (real System::Init path: call FUN_1421229e0 hook + call `apArg2->vf1(apArg1)` + logs; stores DAT_146577498).

2. `sfheap_work/src/f4blk_142110000_2_o2.cpp` (live sfheapabi base) → recompile, replace
   `link/data_work9/obj/f4blk_142110000_2_o2.sfheapabi.o`. Patch: `patches/f4blk_142110000_2_o2.cpp.patch`
   (FUN_142112ef0 forwards x1=size AND x2=align via x3 fn ptr; FUN_142112f00 unchanged).

3. `f4_decomp/src/f4staging/f4blk_1422f0000_3_o2.cpp` → `boot/obj/f4blk_1422f0000_3_o2.o`.
   Patch: `patches/f4blk_1422f0000_3_o2.cpp.patch` (36e0 saves/forwards x1=sysAlloc to SysAllocWrapper ctor;
   39a0 Alloc forwards amount+align, returns result).

4. `f4_decomp/src/f4staging/f4blk_1422f0000_3_gs.cpp` → `boot/obj/f4blk_1422f0000_3_gs.o`.
   Patch: `patches/f4blk_1422f0000_3_gs.cpp.patch` (SysAllocWrapper ctor: drop fn2 so GetInfo is slot3, +logs).

5. `f4_decomp/src/f4staging/f4blk_142410000_e_gs.cpp` → `boot/obj/f4blk_142410000_e_gs.o`.
   Patch: `patches/f4blk_142410000_e_gs.cpp.patch` (Bookkeeper ctor: drop shutdown so GetInfo is slot3).

6. `f4_decomp/src/f4staging/f4blk_142410000_d_gs.cpp` → `boot/obj/f4blk_142410000_d_gs.o`.
   Patch: `patches/f4blk_142410000_d_gs.cpp.patch` (Granulator/Starter ctor: slot3).

7. `f4_decomp/src/f4staging/f4blk_1422f0000_4_gs.cpp` → `boot/obj/f4blk_1422f0000_4_gs.o`.
   Patch: `patches/f4blk_1422f0000_4_gs.cpp.patch` (AllocEngine ctor: slot3).

8. `arm64-port/norm/src/f4staging/f4blk_142120000_0_o2.cpp` → `boot/obj/f4blk_142120000_0_o2.o`.
   Patch: `patches/f4blk_142120000_0_o2.cpp.patch` (FUN_142120560 logging only).

9. `arm64-port/norm/src/f4staging/f4blk_1422f0000_3_f4.cpp` → `boot/obj/f4blk_1422f0000_3_f4.o`.
   Patch: `patches/f4blk_1422f0000_3_f4.cpp.patch` (CreateHeap instrumentation only).

10. `saved_work/scaleform/promote/sources/scaleform_glue.cpp` → recompile over
    `boot/link/scaleform_glue.o` (or add compile step). Patch: `patches/scaleform_glue_vs_live.patch`
    (adds `f4_sf_heap_init_real` which logs and, only under `SFHEAP2_REAL_ROOTHEAP=1`, clears
    `DAT_146577eb0`; default 0 = retain fake heap).

Defsym (1 line): in `build-local/boot/link/renderer_defsyms.txt` line 318 change
`-Wl,--defsym,_ZN13f4m_14204096013FUN_1421229e0EPvS0_=f4_sf_noop2`
to
`-Wl,--defsym,_ZN13f4m_14204096013FUN_1421229e0EPvS0_=f4_sf_heap_init_real`.

No other defsym/link changes. Keep live `isvc_stubs.o` fake heap and `SFHEAP2_REAL_ROOTHEAP=0`.
Do NOT include forcing 6_o2/c_isvc.

## 6. HW steps (when safe/manual)

1. Build live with the 10 core changes + defsym above (no forcing).
2. Smoke on Eden first (should be PASS 13/13, non-regressing): 
   `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sfheap3-hwcheck-<ts> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro <live_nro> --name sfheap3_livecheck --secs 40 --full-init 1 --all-ctors 1'`
3. Manual HW only if Eden PASS: deploy NRO as usual (no Switch contact from this agent). Confirm
   no early crash; check boot log for absence of regressions (System::Init won't run without forcing).
4. To *observe* the [sf2] chain on HW, a separate forcing-enabled build is required — but forcing
   currently crashes post-System::Init on current live (§4), so do NOT HW-test forcing until the
   BSScaleformManager/swf3 interaction is resolved.

## 7. Artifacts

- `build_sfheap3.sh` (current-live based; `SFHEAP3_FORCE_ISVC=0/1`).
- `src/` patched sources (10 core + 2 forcing kept separate) + `src/pristine/` (refreshed 142040000_0_o2).
- `patches/` incl. new `f4blk_142040000_0_o2_vs_live_promote.patch`.
- `out_sfheap3/f4boot_rh0_force0.{elf,nro}` (core, PASS), `f4boot_rh0_force1.{elf,nro}` (forcing, FAIL post-Init).
- Eden runs: `sfheap3_rh0_core` PASS 13/13; `sfheap3_rh0_force1` FAIL (null PC after completed HeapPT chain).
- Eden logs >50MB: none found/deleted.
