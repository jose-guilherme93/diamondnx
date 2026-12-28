# Scaleform HeapPT vf1 chain — sfheap2 variant (Eden-proven, rh0)

Date: 2026-12-27/28. Workdir: `build-local/sfheap2_work/` (copy/variant only).
No Switch contact. No edits to live `build-local/boot/**`, `f4_decomp/`, `megaton/`
(live `f4boot.elf` still 21:51, `sfheapabi.o`/`scaleform_glue.o`/`boot/obj/*` untouched;
`boot/link/build.sh` 22:19 timestamp predates my edits and was only read).
Base: `sfheap_work` variant sources + **current live** link (live `LINK_OBJS`/`LDFLAGS`/
obj_list replacements verbatim, live prebuilt `link/*.o` + `data_work9/obj/*.o` reused
read-only). Variant build: `build-local/sfheap2_work/build_sfheap2.sh`
(`SFHEAP2_REAL_ROOTHEAP=0` default = rh0; `=1` = rh1 stretch).

## Result

- **rh0 (fake-heap backing retained, vf1 ENABLED): PASS 13/13 in Eden** —
  `sfheap2_rh0final`: STATUS PASS, M5x100 + M6 clean, 0 exceptions, with log
  evidence the real HeapRoot init chain completed (not skipped, see §3).
- **rh1 (fake heap cleared so `FUN_142120560` creates the real root heap):
  FAIL/HANG pinpointed** inside `AllocBookkeeper.Alloc(totalSize)` in
  `HeapRoot::CreateHeap` (see §4). Do not integrate rh1 until that next layer
  (SysAllocMapper/syMemMapper) is fixed. rh0 is the integration candidate.

## 1. The vf1 chain (mapped from vtables/disasm, live ELF)

```
Scaleform::GFx::System::Init(desc, sysAlloc=BSScaleformAllocatorPaged*)
  = FUN_142040960(desc, alloc)                       [142040000_0_o2]
    FUN_1421229e0(desc, alloc)                       [orig. body = 3-byte ret;
                                                      units entry size 3 — glue logging no-op is faithful]
    alloc->vf1(desc)                                 [slot1 = SysAllocBase::initHeapEngine]
      = FUN_142121300(this=alloc, desc)              [142120000_1_o2, boot/obj, unchanged]
          FUN_1422f1540()                            [AllocLite tables init, unchanged]
          FUN_1422f36e0(DAT_14657cab0, this)         [HeapRoot storage, x1=sysAlloc]
            FUN_1422f37e0(this, sysAlloc)            [SysAllocWrapper ctor, 3_gs]
              sysAlloc->GetInfo(&i)                  [MUST be slot3/+0x18]
            FUN_14241d520(&HeapRoot+0x168, HeapRoot, 0x8000, 0x2000)
                                                     [Starter = Granulator ctor, d_gs]
              pSysAlloc(wrapper)->GetInfo(&i)        [slot3]
            FUN_14241e510(&HeapRoot+0x230, HeapRoot, 0x8000)
                                                     [Bookkeeper ctor, e_gs]
              pSysAlloc(wrapper)->GetInfo(&i)        [slot3]
            FUN_14211e2e0(&HeapRoot+0x888, 0)        [RootLock CS init, glue]
            DAT_1465819f0->m0 = &HeapRoot+0x168; DAT_146591a08 = HeapRoot
          FUN_142120560(desc)                        [142120000_0_o2]
            EnterCS(RootLock); if (DAT_146577eb0) return 0   [rh0: fake retained]
            else DAT_146577eb0 = HeapRoot::CreateHeap("Global",0,&desc)  [rh1: hangs, §4]
```

Vtable facts (live ELF, verified by reading `.data`): `SysAllocBase` =
slot0 dtor, slot1 `initHeapEngine` (=`FUN_142121300` in every SysAlloc* vtable),
slot2 `shutdownHeapEngine` (=`FUN_142121400`), slot3 `GetInfo`, slot4 `Alloc`.
Decomp GetInfo impls confirm slot3: wrapper `FUN_1422f42c0` calls
`pSysAlloc->vf3(info)` (+0x18), granulator `FUN_1422f4290`, mapper
`FUN_1422ef410(this,info)` fills MinAlign/Granularity. Alloc impls confirm slot4:
allocator `FUN_142112ef0` → mapper `FUN_1422ef070(this,size,align)`,
wrapper `FUN_1422f39a0(this,size,align)` → `pSysAlloc->vf4`. (Prior sfheap report
called ef0 "GetInfo"; it is the slot4 **Alloc** forwarder. Its x1 forward was
correct but incomplete — see fix 3.)

## 2. Bugs fixed (core HeapPT patch)

1. **GetInfo dispatched to Alloc slot (the hang).** The reasoned `*_gs` ctors
   declared `SysAllocBase{~dtor, initHeapEngine, shutdownHeapEngine}` +
   `SysAllocPaged::GetInfo`. Under GCC/Itanium the dtor takes 2 slots, so
   GetInfo landed at index 4 (+0x20) = **Alloc** in the MSVC datablob vtables.
   `SysAllocWrapper` ctor and `Bookkeeper` ctor therefore called
   `Alloc(&info)` → allocator Alloc → mapper Alloc with size=&stack-info
   (huge) → hang in `SysAllocMapper::Alloc` (`FUN_1422ef070`/`FUN_1422efac0`).
   Eden rh0v2 run proved this stepwise: wrapper ctor survived only after the
   slot3 fix; the next hang was the same bug in the Granulator/Starter ctor.
   Fix in all four ctors (drop one pre-GetInfo virtual so GetInfo = slot3,
   verified `ldr x2,[x0,#24]` in each patched object):
   `f4blk_1422f0000_3_gs.cpp` (SysAllocWrapper ctor, drop `fn2`),
   `f4blk_142410000_e_gs.cpp` (Bookkeeper ctor, drop `shutdownHeapEngine`),
   `f4blk_142410000_d_gs.cpp` (Granulator/Starter ctor, drop `shutdownHeapEngine`),
   `f4blk_1422f0000_4_gs.cpp` (AllocEngine ctor, drop `shutdownHeapEngine`; rh1 path).
   Caveat: allocator slot3 in the datablob is `f4_fn_unresolved` (ret), so
   GetInfo on the BS allocator is currently a no-op returning zeroed Info
   (callers memset first; Granularity clamps to 0x1000, Granulator-Init in the
   wrapper ctor is skipped). Safe and sufficient for HeapRoot construction;
   wiring a real BS-allocator GetInfo (→ mapper slot3) is a follow-up.
2. **`FUN_1422f36e0` dropped x1.** Caller `FUN_142121300` passes
   x0=HeapRoot storage, x1=sysAlloc; decomp signature kept only x0 and it
   survived only by register preservation (first call, no clobber). Patched
   copy (`f4blk_1422f0000_3_o2.cpp`) now saves x1 (`mov x20,x1` verified) and
   forwards it through a 2-arg asm-labelled call to the existing thunk symbol
   `_ZN13f4m_1422f36e013FUN_1422f37e0EPv` (→ SysAllocWrapper ctor). Mangled
   names unchanged.
3. **Alloc forwarders dropped args.**
   - `FUN_142112ef0` (allocator Alloc, live `sfheapabi`): sfheap fix forwarded
     x1=size; its tail-call clobbered x2=align with the fn pointer. Patched
     copy forwards x1 **and** x2 (uses x3 for the fn ptr; verified
     `mov x1,x1; mov x2,x2; ldr x3,[x3,#32]`). `FUN_142112f00` unchanged from
     live (x1 forward kept). **Live sfheapabi fix not regressed — extended.**
   - `FUN_1422f39a0` (wrapper Alloc slot4, in `3_o2`): decomp dropped size
     (clobbered by fn-ptr load) and align. Patched to forward
     `(amount, align-from-x2)` and return the underlying Alloc result
     (return-type change does not alter mangling; verified symbol unchanged).
4. **`FUN_1421229e0`/HeapRoot wiring.** Original `FUN_1421229e0` is a 3-byte
   ret, so no HeapRoot work belongs there — all wiring is in vf1 above.
   Glue `f4_sf_heap_init_real` (existing sfheap hook) now logs entry/exit and,
   only under `SFHEAP2_REAL_ROOTHEAP=1`, clears `DAT_146577eb0`. Default rh0
   keeps the live fake heap (`isvc_stubs.o` `f4_sf_heap_init`, unchanged).
5. `FUN_142120560` (`f4blk_142120000_0_o2.cpp`): logging only, no behavior change.
   `HeapRoot::CreateHeap` (`f4blk_1422f0000_3_f4.cpp`, norm base): instrumentation
   only (logs enter/locker/Bookkeeper-Alloc/MemoryHeapPT/AllocEngine substeps).

## 3. Eden proof (rh0, vf1 enabled)

First rh0 build on live alone PASSed 13/13 **vacuously** — current live
`data_work9` 6_o2 skips `FUN_140d3ce10`/InitializeStaticServices in preflight
(`[headless] skip FUN_140d3ce10`), so System::Init never ran (zero `[sf2]`
lines). Variant-only execution forcing (below) was therefore added and the
run repeated; stepwise hangs pinpointed bugs 1 (wrapper→starter) before PASS.

Variant-only forcing (NOT core patch, see §5): patched copy of **live**
`data_work9/src/f4blk_140d30000_6_o2.cpp` replaces only the skip site with
`f4_sf_heap_init()` + `f4_init_static_services()` (as in proven sfheap_work),
keeping all live work8/work9 guards (M3f force, LoadQueuedPriority skip, M5
speed guard — missing guards were sfheap_work Run2's likely M5 timeout);
patched copy of live `f4blk_140d30000_c_o2.isvc.cpp` returns after step 8
(steps 9–31 incl. step-9 UI3DSceneManager hang skipped) and skips step 6
(InputDeviceManager), matching the proven promote version.

Final run (must-use wrapper, 40s): `sfheap2_rh0final` — **STATUS PASS, 13/13,
M5 loop done (100), M6 WinMain returned rc=0, exceptions: none**.
Boot-log evidence (`/tmp/opencode/eden_preflight/runs/sfheap2_rh0final.boot.log`):

```
[isvc] 2 constructing BSScaleformManager
[sf2] System::Init: real path enter
[sf2] FUN_1421229e0(System::Init hook) entered
[sf2] FUN_1421229e0: fake-heap backing retained (DAT_146577eb0 set)
[sf2] System::Init: after FUN_1421229e0 hook, calling SysAlloc vf1(initHeapEngine)
[sf2] HeapRoot ctor FUN_1422f36e0 enter (forwarding x1=sysAlloc to SysAllocWrapper)
[sf2] SysAllocWrapper ctor: calling sysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: SysAllocWrapper ctor returned
[sf2] Granulator/Starter ctor: calling pSysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: Starter FUN_14241d520 returned
[sf2] Bookkeeper ctor: calling pSysAlloc->GetInfo (slot3) → returned → done
[sf2] HeapRoot: Bookkeeper FUN_14241e510 returned
[sf2] HeapRoot: RootLock CS FUN_14211e2e0 returned
[sf2] HeapRoot ctor FUN_1422f36e0 done (DAT_146591a08 set)
[sf2] FUN_142120560: RootLock entered; DAT_146577eb0 already set (fake retained), returning 0
[sf2] System::Init: SysAlloc vf1 returned (HeapRoot init chain completed)
[sf] BSScaleformManager: BSScaleformRenderer/Loader/FontLib/FontMap constructed
[isvc] steps 3–8 ok → M5x100 → M6 PASS
```

Commands (each run): `find … -size +50M -delete` first (2 old logs deleted;
final check: 0 files >50MB), then
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sfheap2-<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc '… eden_preflight.sh --nro <nro> --name <run> --secs 40 --full-init 1 --all-ctors 1'`.

## 4. rh1 (real root heap) — hang pinpointed, not solved

`SFHEAP2_REAL_ROOTHEAP=1` clears `DAT_146577eb0` in the FUN_1421229e0 glue, so
`FUN_142120560` calls `HeapRoot::CreateHeap`. Instrumented run `sfheap2_rh1c`
(last logs, boot.log tail):

```
[sf2] FUN_142120560: calling HeapRoot CreateHeap FUN_1422f3ca0 (real root heap)
[sf2] HeapRoot::CreateHeap enter
[sf2] HeapRoot::CreateHeap: RootLock locker scope done
[sf2] HeapRoot::CreateHeap: calling AllocBookkeeper.Alloc(totalSize)   ← HANGS HERE
```

Exact chain (disasm, rh1 ELF): `CreateHeap` → `AllocBookkeeper.Alloc(0x850→aligned)`
(`FUN_14241e5d0`: AlignSize → AllocBitSet::Alloc miss → `allocSegment(headerSize)`)
→ `allocSegment` (`FUN_14241e9a0`: `pSysAlloc->Alloc(size, 0x1000)` at slot4,
args correct) → wrapper `FUN_1422f39a0` (patched, forwards) → allocator
`FUN_142112ef0` (patched, forwards x1+x2) → `SysAllocMapper::Alloc`
`FUN_1422ef070` → `FUN_1422efac0`. Next suspect: mapper state — mapper ctor
(`FUN_1422eef60`) initializes field[2] by calling the BS-allocator
`sysMemMapper` subobject (+0x10, vtable `DAT_142eb92c8`) slot0, which in the
datablob is `f4_fn_unresolved` (ret), leaving garbage mapper fields for
`efac0`'s range search/grow. Fixing rh1 needs a real SysMemMapper
implementation/wiring (or a real BS-allocator GetInfo first) — out of scope
for the rh0 integration below. `AllocEngine` ctor (also slot3-fixed) is never
reached in rh1.

## 5. Exact integration diff vs live (rh0 core — apply this)

Patches in `build-local/sfheap2_work/patches/` (vs pristine bases noted).
Compile all with the closure flags in `build_sfheap2.sh` (`-std=c++17 -O2 -g -w
-D__SWITCH__ -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
-ffunction-sections -fdata-sections -fpermissive -fext-numeric-literals
-I…/libnx/include -I boot/link -I boot -I arm64-port/shims -I arm64-port/norm/inc
-include …/intrin.h`). No mangled-name changes (verified by nm); no objcopy needed.

| # | Live base (source → object) | Patch | Integration |
|---|---|---|---|
| 1 | promote `f4blk_142040000_0_o2.cpp` → `boot/obj/f4blk_142040000_0_o2.o` (store-only body) | `f4blk_142040000_0_o2.cpp.patch` (vs sfheap_work pristine: FUN_1421229e0 decl/call + vf1 re-enabled + logs; vs promote the same body replacement) | recompile, replace object (boot/obj or data_work9 repl entry as for sfheapabi) |
| 2 | `f4_decomp…/f4blk_1422f0000_3_o2.cpp` → `boot/obj/…_3_o2.o` | `f4blk_1422f0000_3_o2.cpp.patch` (36e0 x1 forward + 39a0 Alloc forward + logs) | recompile, replace |
| 3 | `f4blk_1422f0000_3_gs.cpp` → `boot/obj/…_3_gs.o` | `f4blk_1422f0000_3_gs.cpp.patch` (drop fn2 → GetInfo slot3 + logs) | recompile, replace |
| 4 | `f4blk_142410000_e_gs.cpp` → `boot/obj/…_e_gs.o` | `f4blk_142410000_e_gs.cpp.patch` (drop shutdown → slot3 + logs) | recompile, replace |
| 5 | `f4blk_142410000_d_gs.cpp` → `boot/obj/…_d_gs.o` | `f4blk_142410000_d_gs.cpp.patch` (drop shutdown → slot3 + logs) | recompile, replace |
| 6 | `f4blk_1422f0000_4_gs.cpp` → `boot/obj/…_4_gs.o` | `f4blk_1422f0000_4_gs.cpp.patch` (AllocEngine slot3 + logs) | recompile, replace |
| 7 | live sfheapabi source (sfheap_work `f4blk_142110000_2_o2.cpp`) → `link/data_work9/obj/f4blk_142110000_2_o2.sfheapabi.o` | `f4blk_142110000_2_o2.cpp.patch` (ef0 forwards x1+x2; f00 unchanged) | recompile, replace sfheapabi object (keep build.sh repl key) |
| 8 | norm `f4blk_142120000_0_o2.cpp` → `boot/obj/…_0_o2.o` | `f4blk_142120000_0_o2.cpp.patch` (FUN_142120560 logs only) | recompile, replace (logs optional) |
| 9 | norm `f4blk_1422f0000_3_f4.cpp` → `boot/obj/…_3_f4.o` | `f4blk_1422f0000_3_f4.cpp.patch` (CreateHeap logs only) | recompile, replace (logs optional; enables rh1 diagnosis) |
| 10 | promote `scaleform_glue.cpp` → `boot/link/scaleform_glue.o` (prebuilt; build.sh does not recompile it) | `scaleform_glue_vs_live.patch` (add `f4_sf_heap_init_real` only, macro default 0) | add block, recompile over `boot/link/scaleform_glue.o` (or add compile step to build.sh) |

Defsym (the only one): in `build-local/boot/link/renderer_defsyms.txt` line 318
change `-Wl,--defsym,_ZN13f4m_14204096013FUN_1421229e0EPvS0_=f4_sf_noop2` to
`…=f4_sf_heap_init_real`. (Variant build filters the old line and appends the
new one; in live just edit the line.)

**Do not regress:** keep live `isvc_stubs.o` fake heap and default
`SFHEAP2_REAL_ROOTHEAP=0` (do not clear `DAT_146577eb0`); keep live sfheapabi
x1 forwarding (extended in #7, f00 untouched).

**Variant-only (do not integrate as part of the HeapPT patch):**
`f4blk_140d30000_6_o2.cpp.patch` (live data_work9 6_o2: skip→real
InitializeStaticServices) and `f4blk_140d30000_c_o2.isvc.cpp.patch` (live link
c_isvc: return after step 8, skip step 6). These exist only so Eden preflight
actually executes System::Init; current live deliberately skips
InitializeStaticServices in this profile. Integrate them only if live wants
step-2 execution in preflight (separate decision; steps 9–31 remain skipped).

Validation after integrating #1–#10 (without variant forcing, System::Init
still won't run in preflight — expect live-identical PASS; with forcing,
expect the §3 `[sf2]` chain + PASS):
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=sfheap2-check-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro <nro> --name sfheap2_check --secs 40 --full-init 1 --all-ctors 1'`

## 6. Artifacts (`build-local/sfheap2_work/`)

- `build_sfheap2.sh` (variant build; rh0/rh1 via env var, outputs
  `out_sfheap2/f4boot_rh{0,1}.{elf,nro}`, logs `build_rh*.log`)
- `src/*.cpp` (patched copies, 12 files incl. variant-only 6_o2/c_isvc),
  `src/pristine/` (bases), `patches/*.patch` (13 files incl. vs-live glue)
- `build_obj/*.o` (12 patched objects), `out_sfheap2/obj_list.txt`
- NRO sha256: rh0 `c0c95b38…551b` (191,692,856 B), rh1 `c1ab587b…4884`
- Eden runs: `sfheap2_rh0v3` + `sfheap2_rh0final` PASS 13/13 (final object set);
  `sfheap2_rh0v2` FAIL (hang in Starter ctor — bug 1, d_gs); `sfheap2_rh1c`
  FAIL (hang in `AllocBookkeeper.Alloc`, §4); early `sfheap2_rh0` PASS was
  vacuous (no System::Init execution — see §3).
- Cleanup: Eden logs >50MB deleted before each run (2 found/deleted); none remain.
