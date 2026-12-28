# sfheap5 — rh0 HeapPT core rebased on current live (integ40) + forcing blocker#2 fixed (variant PASS)

Date: 2026-12-28. Workdir: `build-local/sfheap5_work/` (COPY-only from `sfheap4_work`).
NO Switch contact. NO edits to `f4_decomp/`, `megaton/`, or live `build-local/boot/link/**`
(real paths resolve to HDBACKUP; only read). All patched sources in `build-local/sfheap5_work/src/`
(`src/pristine/` = current live bases snapshot 14:12, copied read-only).

## Goal 1 result — core rh0 integration: PASS 13/13 (Eden), twice

Variant: `out_sfheap5/f4boot_rh0_force0.nro` (191,717,432 B), `build_sfheap5.sh`
(default `SFHEAP2_REAL_ROOTHEAP=0`, `SFHEAP3_FORCE_ISVC=0` = NO forcing, live `6_o2/c_isvc` kept).

- Run `sfheap5_rh0_core`: **PASS** 13/13, clean, last `M6 canonical return 0`.
- Rebuilt with final script, run `sfheap5_rh0_core2`: **PASS** 13/13, clean.
  (`/tmp/opencode/eden_preflight/runs/sfheap5_rh0_core{,2}.{boot.log,result.json}`)

Rebase delta vs sfheap4 (integ32): variant build script updated to CURRENT live `build.sh`
(77 LINK_OBJS as of 14:12): added repls `f4g_142110ad0.initmovie.o`,
`f4blk_1420a0000_8_f4.initmovie.o`, `f4blk_142200000_3_o2.logguard.o` (+existing ctrlmapguard)
and LINK objs `initmovie_guard.o`, `logstate_guard.o` (live prebuilt, read-only). BeginSWF
normal (`swf3/obj/f4blk_142200000_2_o2.o`, 13:59 src/14:11 obj), exec_loadprocess, movieview
probe and CS-magic/pInput `pal_win32.o` (12:43) enter via the reused live prebuilt objects.
The 9 non-glue rh0 sources are byte-identical to sfheap4 pristine (verified `diff` vs current
live locations); `scaleform_glue.cpp` patched file still applies cleanly to current
`saved_work/.../scaleform_glue.cpp` (Dec 26). Patches regenerated vs current pristine in `patches/`.

NOTE (live moved again mid-run): at 14:43 another session landed `c1next_guard.o` +
`audio_shim.o` in LINK (79 objs) and 8 new repl entries
(`f4blk_140030000_b_o2, f4blk_1420a0000_f_f4, f4blk_1420b0000_9_o2, f4blk_1420f0000_1_o2,
f4blk_1420f0000_4_o2, f4blk_142920000_c_o2, f4g_141c963b0, f4g_1420d05e0` c1next renames).
Our variant does not include those yet (prebuilt objs exist in live; mechanical 2-obj + 8-repl
sync before applying). rh0 objects/sources/defsym below are unaffected/composable.

## Goal 2 — forcing blocker #2: diagnosed, narrow variant fixes, forcing now PASSes Eden

Forcing = `SFHEAP3_FORCE_ISVC=1` (real `InitializeStaticServices` steps 1–8 in `6_o2` +
`c_isvc` steps 6/9–31 skip) so preflight executes real `System::Init`. Variant-only regardless.

### 2a. sfheap4 GetMember site (symbolized on sfheap4 ELF, confirmed on current ELF)
`Scaleform::GFx::Value::ObjectInterface::GetMember` (`_ZNK13f4m_1420a8060...9GetMemberEPvPKcPS2_b`):
`blr x3` at **+0xd8** where `x3 = *( *(void**)objData + 0x28 )` = AS3::Object vptr **slot5**
(`GetProperty`; decomp `f4blk_1420a0000_8_f4.cpp:1309`). Harness garbage = `objData`
(`menuObj.data.object`, MainMenu+0x20 Value set by LoadMovie→CreateInstance stub): its
vptr/slot5 held heap data → heap-exec storm `pc=0x2137746E90..`. On current base the live
`initmovie_guard` (bad-`this` check) pre-empts this site (see fix2 log: `self=0x0`).

### 2b. Malformed fake-heap object (slot semantics) — root cause on current base
The global fake MemoryHeap is malformed in two compounding ways:
1. **8-byte heap object + self-alias**: sfheap4 `isvc_stubs_fixed` heap object is a single
   pointer variable (`&g_f4_sf_heap`, 8 B); real `MemoryHeapPT` is ~0xD8 B
   (vptr, pPrev/pNext, SelfSize@+0x18, RefCount@+0x20, Info@+0x38…, pEngine@+0xC8).
   Field writes at +8..+0xF0 alias adjacent `.bss` (the vtable array), and
   `CreateHeap → self` makes every sub-heap alias the same object.
2. **Sane-looking Alloc slot10 → real factory on bogus-vptr menus**: factory guards
   (`ui_dispatch_guard.cpp`) delegate to the real `TMenuFactory::CreateMenu` when heap
   Alloc slot `+0x50` is a sane pointer — always true for the fake heap. Real factory
   allocates MainMenu/ButtonBarMenu via fake Alloc (calloc) and C1 installs an IMenu
   vptr into a **weak 8-byte ZTV stub** in `.bss` (`_ZTV...IMenu/ButtonBarMenu` `V` size 8,
   boot_stubs). Every vcall then reads adjacent `.bss` words as slots:
   slot1 (`ProcessMessage`) = `1`/`-16`/data-ptr, slot10 (`ReleaseMenu`) = data-ptr,
   slot11 = data-ptr (`0x87FD9330`/`0x8782ECA0`, offset `0x6B00CA0` string area).
   Also `DAT_1458de410` (BSScaleformManager singleton) = `0x0` in forcing (ctor never
   stores it), so `LoadMovie` is always guard-skipped (`singleton=0x0` logged in fix2+).

### 2c. Fix chain (all variant-only, in `src/`; forcing PASSes only with the full chain)
| step | change | crash it retired |
|---|---|---|
| base1 (`force1` + sfheap4 fixed stubs) | — | `CallProcessMessage` `blr *(vptr+8)` slot1=`1`, LR `CallProcessMessage+0x38` (`0x2CFD4F4`), R02=1. FAIL M3g. (`..._base1.{elf,nro}` preserved) |
| fix2 | `isvc_stubs_fixed2`: 0x100 heap objects, distinct `CreateHeap`, aligned Alloc; deepened `initmovie_guard_fixed` (objData/vptr/slot5 exec-perm checks, `%p` logs); `ui_dispatch_guard_fixed`: factories forced to proven core static-pool path | moved crash to `CallProcessMessage` on ButtonBar pool menu, slot1=`0xFFFF...F0` |
| fix3 | + `CallProcessMessage` slot range-check patch (`callprocess_patch.s/.bin`, section-replace in copied `...dispatchguard.pmguard.o`): slot∈[0x10000,0x100000000) else return 0 | passed data slot `0x86B9CCA0` (range too wide) → executed string data |
| fix4 | bound tightened to `<0x85100000` (module text max guest `0x850440C0`, max T offset `0x4C500C0`) | next slot11 in `AddToMenuStack+0x1c4` (`blr *(vptr+0x58)`, data `0x8782ECA0`) — reached because return-0 → PM calls AddToMenuStack |
| fix5 | fail path returns **1** (handled) → PM `cmp w0,#1` skips AddToMenuStack entirely | next slot10 in `IMenu::ReleaseMenu` (`FUN_14210f5f0+0x24`, `blr *(vptr+0x50)`, data `0x87FD9330`) via `RemoveMenuEntry+0x78` |
| fix6 | + ReleaseMenu cave patch (`releasemenu_cave.s/.bin` + `f4blk_142100000_f_o2_text_patched.bin`, appended cave in copied `f4blk_142100000_f_o2.o`, only `blr`→`b cave` at +0x20, relocs untouched): slot10 range-check, fail → epilogue | **PASS 13/13** |

Fix6 Eden (`sfheap5_rh0_force1_fix6`): **STATUS PASS**, exceptions none, `M6 canonical`.
Chain in bootlog: HeapPT GetInfo slot3 ×3, RootLock, `CreateHeap -> distinct heap object`,
Loader/FontLib constructed, factories static-pool (`[fix2] ...forced invalid`), reached M4/M5/M6.
Artifacts: `out_sfheap5/f4boot_rh0_force1_fix6.{elf,nro}` (md5 nro `c533e041...`).
Honesty: forcing PASS is with guard-skipped LoadMovie/GetMember and slot-guarded menu
dispatch (menus are static-pool/headless stubs) — it proves the rb0/forcing boot path no
longer crashes on Eden; it does NOT prove a functional Scaleform movie/menu yet.
Singleton `DAT_1458de410=0` remains as the next real-behavior gap (LoadMovie never runs).

## Exact live diff (core rh0, 10 files + 1 defsym) — NO forcing, apply this

Patched sources in `build-local/sfheap5_work/src/`; patches vs current pristine in `patches/*.patch`.
Copy/patch into live source locations, recompile with closure flags (below), place object:

1. `saved_work/scaleform/promote/sources/f4blk_142040000_0_o2.cpp` → `boot/obj/f4blk_142040000_0_o2.o`
   (`patches/f4blk_142040000_0_o2.cpp.patch`: System::Init hook call + `apArg2->vf1(apArg1)` + logs)
2. `sfheap_work/src/f4blk_142110000_2_o2.cpp` → `boot/link/data_work9/obj/f4blk_142110000_2_o2.sfheapabi.o`
   (`patches/f4blk_142110000_2_o2.cpp.patch`: FUN_142112ef0 forwards x1=size AND x2=align via x3)
3. `f4_decomp/src/f4staging/f4blk_1422f0000_3_o2.cpp` → `boot/obj/f4blk_1422f0000_3_o2.o`
   (`patches/f4blk_1422f0000_3_o2.cpp.patch`: HeapRoot ctor x1=sysAlloc; Wrapper Alloc forwards amount+align)
4. `f4_decomp/src/f4staging/f4blk_1422f0000_3_gs.cpp` → `boot/obj/f4blk_1422f0000_3_gs.o`
   (`patches/f4blk_1422f0000_3_gs.cpp.patch`: SysAllocWrapper ctor GetInfo slot3)
5. `f4_decomp/src/f4staging/f4blk_142410000_e_gs.cpp` → `boot/obj/f4blk_142410000_e_gs.o`
   (`patches/f4blk_142410000_e_gs.cpp.patch`: Bookkeeper ctor GetInfo slot3)
6. `f4_decomp/src/f4staging/f4blk_142410000_d_gs.cpp` → `boot/obj/f4blk_142410000_d_gs.o`
   (`patches/f4blk_142410000_d_gs.cpp.patch`: Granulator/Starter ctor GetInfo slot3)
7. `f4_decomp/src/f4staging/f4blk_1422f0000_4_gs.cpp` → `boot/obj/f4blk_1422f0000_4_gs.o`
   (`patches/f4blk_1422f0000_4_gs.cpp.patch`: AllocEngine ctor GetInfo slot3)
8. `arm64-port/norm/src/f4staging/f4blk_142120000_0_o2.cpp` → `boot/obj/f4blk_142120000_0_o2.o`
   (`patches/f4blk_142120000_0_o2.cpp.patch`: FUN_142120560 logging only)
9. `arm64-port/norm/src/f4staging/f4blk_1422f0000_3_f4.cpp` → `boot/obj/f4blk_1422f0000_3_f4.o`
   (`patches/f4blk_1422f0000_3_f4.cpp.patch`: CreateHeap instrumentation only)
10. `saved_work/scaleform/promote/sources/scaleform_glue.cpp` → recompile over `boot/link/scaleform_glue.o`
    (`patches/scaleform_glue.cpp.patch`: adds `f4_sf_heap_init_real`; `SFHEAP2_REAL_ROOTHEAP=0` default retains fake heap)

Defsym in `build-local/boot/link/renderer_defsyms.txt` line 318:
`-Wl,--defsym,_ZN13f4m_14204096013FUN_1421229e0EPvS0_=f4_sf_noop2` → `...=f4_sf_heap_init_real`

Closure flags: `-std=c++17 -O2 -g -w -D__SWITCH__ -march=armv8-a+crc+crypto -mtune=cortex-a57
-mtp=soft -fPIE -ffunction-sections -fdata-sections -fpermissive -fext-numeric-literals
-I $DEVKITPRO/libnx/include -I build-local/boot/link -I build-local/boot
-I build-local/arm64-port/shims -I build-local/arm64-port/norm/inc
-include build-local/arm64-port/shims/intrin.h` (+`-DSFHEAP2_REAL_ROOTHEAP=0` for scaleform_glue).
Keep live `isvc_stubs.o` fake heap as-is for core. No other live link changes.

### Forcing-only (NOT for live core integration)
`src/f4blk_140d30000_6_o2.cpp`, `src/f4blk_140d30000_c_o2.isvc.cpp`,
`src/isvc_stubs_fixed2.cpp`, `src/initmovie_guard_fixed.cpp`, `src/ui_dispatch_guard_fixed.cpp`,
`src/callprocess_patch.{s,bin}`, `src/releasemenu_cave.{s,bin}`,
`src/f4blk_142100000_f_o2_text_patched.bin`; build with `SFHEAP3_FORCE_ISVC=1 bash build-local/sfheap5_work/build_sfheap5.sh`.
The slot bound `0x85100000` is an NRO-load heuristic for the variant only — do not ship to live
without replacing it with an exec-perm (svcQueryMemory) check. Consider separately (post-review)
whether the deepened GetMember guard / factory static-pool forcing belong in live HW guards.

## HW steps (manual, no Switch contact from agent)
1. Sync variant base to newest live (add `c1next_guard.o`+`audio_shim.o` LINK and the 8 repl
   entries from current live `build.sh` into `build_sfheap5.sh`), rebuild core, Eden PASS 13/13.
2. Apply exact live diff above (10 objects + defsym, NO forcing files), rebuild live
   (`bash build-local/boot/link/build.sh`), Eden-smoke the live NRO (expect PASS 13/13;
   core keeps live `6_o2/c_isvc`, so System::Init still does not run — live-equivalent).
3. HW only after Eden PASS on the exact live NRO. Confirm no early crash / same markers.
4. Forcing variant: do NOT HW-test until reviewed; next gap is BSScaleformManager singleton
   (`DAT_1458de410=0` → LoadMovie guarded off) and real IMenu vtables (weak ZTV stubs).

## Artifacts
- `build_sfheap5.sh` (`SFHEAP3_FORCE_ISVC=0/1`), `src/` core(10)+forcing(2)+fix2(3)+patch bins, `src/pristine/`, `patches/` (16).
- `out_sfheap5/f4boot_rh0_force0.{elf,nro}` core PASS (`_corepass1.nro` = first PASS copy);
  `f4boot_rh0_force1_base1.*` forcing baseline FAIL; `f4boot_rh0_force1_fix6.*` forcing PASS.
- Eden: `sfheap5_rh0_core` PASS, `sfheap5_rh0_core2` PASS, `sfheap5_rh0_force1` FAIL slot1=1,
  `..._fix2` FAIL slot1=-16, `..._fix3` FAIL data-exec, `..._fix4` FAIL slot11 data,
  `..._fix5` FAIL slot10 data, `..._fix6` **PASS 13/13**. Heavy runs used flock +
  systemd-run MemoryHigh=11G MemoryMax=13G MemorySwapMax=4G CPUQuota=600%. Logs >50MB pruned (runs dir 16M).
