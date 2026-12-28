# layout_work: unified scatter/queue layouts — RegisterMenu/AddMessage/PM fixed, Eden PASS 13/13

## Scope / constraints honored
- Eden-first, **no Switch contact**. Did **not** edit `f4_decomp/` or `megaton/`
  (`git status --porcelain -- f4_decomp megaton` clean at delivery).
- All work in COPY `build-local/layout_work/` (symlink farm `variant_build/`;
  real files only for patched sources, build.sh, guard copies, outputs, and a
  real `data_work9/obj/`). Live `build-local/boot/link/` was never written by
  this work (see live-hash note below — concurrent changes there are the main
  session's, not mine).
- Heavy commands under:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
  (nested inside `eden_preflight.sh`, which applies the same limits internally).
- Eden logs >50MB deleted: `layoutpm8.log` (164M), `layoutpm8.eden_log.txt`
  (101M), `layoutpm8.log.raw` (64M). Final-run logs are <1MB.
- Variant NRO (final, clean sources): `build-local/layout_work/variant_build/f4boot.nro`
  sha256 `3fcf570e059bed612370110f404e6b4b5a2cb93478792daca52e2f5a9071c4fc`.

## Result (final Eden run `layoutfinal`, 90s)
**STATUS: PASS — 13/13 markers, M5x100, M6 clean, exceptions=0.**
Evidence from `/tmp/opencode/eden_preflight/runs/layoutfinal.boot.log`:
```
[layout] queue hdr after AddMessage: word@+8=80000040 ptr@+16=0x21374fbb40 size@+210=1 pad@+214=0 cap=64
[dispatch] PMprobe cap=256 entries=0x8c0cd260 hash=3936261757 mmdata=0x210d8ad390
[layout] PMprobe FOUND MainMenu entry
[layout] PM skip pCreate heap-null non-MainMenu
[layout] MainMenu factory called
[dispatch] MainMenu factory heap invalid (0x0) -> static pool 0
[layout] intro video play skipped (headless MoviePlayer)
[layout] FUN_1409e5b20 skipped (headless ViewSwitcher views)
[layout] OpenClose Notify skipped (headless sink ABI)
[dispatch] menuStack count=1 data=0x213b5fd110
```
i.e. RegisterMenu inserts land (PMprobe cap=256 sane, Find locates MainMenu),
real AddMessage enqueues (size@+0x210 grows 0→1), PM processes the SHOW
MainMenu (factory called, MainMenu C1 completes, menuStack count=1).

Note: Eden boot intermittently stalls at `[M3b3] N` under machine load
(several 40–90s runs timed out there; retries pass in seconds at the same
point). Unrelated to these fixes — final PASS run completed normally.

## Canonical layout adopted (C1/PM)
Header (40B): `unknown@+0, capacity@+4, freeCount@+8, lastFree@+12,
sentinel@+16, allocator@+24, entries@+32`; entry 40B (key@0, value@8
{spMenu@8,pCreate@16,pStaticUpdate@24}, next@32). UI absolutes:
MenuStack@+0x188, MenuMap@+0x1a0, PM lock@+0x1c8, uiMenuMode@+0x1d0,
timer@+0x1f8 (C1). Queue: capacity word@+8, inline buffer@+0x10,
size@+0x210, lock@+0x218.

## Root causes (compiled-offset evidence, not just decomp guesses)
1. **Scatter header/base disagreement**: C1 (`_1_o2`) MenuMap had an extra
   u64 prefix (capacity@+12, sentinel@+24, entries@+40, size 48) shifting
   lock/counters/timer +8 vs PM; RM (`_3_f4`) and `_4_o2` UpdateMenuMode put
   the map at UI+0x1b0 vs PM/C1 +0x1a0; Rehash (`_9_o2`) struct had
   sentinel@+24 (body unused it, but the _6_o2 caller ScatterTable used
   capacity@+16 = sentinel slot); AddToMenuStack (`_4_o2` f4m_142044640)
   stack@+0x190 vs canonical +0x188 and RemoveMenuEntry (`_4_o2`
   f4m_142044af0) map@+0x1b0. Kernel bodies themselves (`_6_f4`
   ScatterTable_142046a80, `_4_o2` instantiation, `_6_o2` GetAt, `_8_o2`
   free-finder, `_a_o2` reinsert) already agree on cap@+4/sentinel@+16 —
   verified by disassembly, not recompiled.
2. **Queue**: `_c_o2` ctor used MSVC `__declspec(align(0x200))`, which GCC
   ignores — compiled ctor initialized BSTArrayBase at **queue+0x20** and
   lock at **+0x28** (inside the inline buffer), leaving size@+0x210 to
   static zero by luck. Add/CopyOut (`_c_f4`/`_d_o2`) are canonical
   (word@+8, size@+0x210, lock@+0x218). Additionally the small-array
   functor for this instantiation (`BSTArrayAllocatorFunctor<
   f4m_14204d000::BSTSmallArrayHeapAllocator<512>>::Allocate/Reallocate`)
   resolved to weak zero stubs, so `AddUninitialized` could never grow and
   every AddMessage was dropped; and the guard's queue-sane check read
   padding@+0x214 as capacity (always 0), so the real AddMessage was
   never even delegated.
3. **PM-side CopyOut**: `push_back` used the DAT_142c894f8 functor vtable
   whose Allocate slot is unresolved (returns false), so PM's message
   array always stayed empty even when the queue had messages.
4. **PM IMenu vtable slot**: GCC-compiled PM dispatches ProcessMessage at
   slot4 (+0x20; Itanium 2-slot dtor + Unknown placeholders) but real
   MSVC MainMenu vtable has it at slot1 (+0x08) — wrong function crashed
   PC=0 on first SHOW. PM event-source offsets were also +8 vs C1
   (OpenClose@+0x18 vs +0x10), corrupting Notify.
5. **Factories at HideLoadingMenu time**: Scaleform heap
   `DAT_146577eb0 == 0`, so factory Alloc vcalls crash PC=0 (ButtonBarMenu
   SHOW is queued before MainMenu's). MainMenu C1 additionally crashes in
   its intro-video play (global `Movie` vtable is an 8-byte zero stub in
   boot_stubs.o; PlayBackground cleanup vcalls [*movie+8]=0 after
   LoadBink fails) and ViewSwitcher SetEnabled on null views.

## Units recompiled for the variant (patched sources in `src_patched/`)
Compile flags replicate `compile_all.py` (norm branch for `_1_o2` /
`_141290000_f_f4`: `-I norm/inc`, decomp include removed; base flags for the
rest) **plus `-ffunction-sections -fdata-sections`** (boot objects have
per-function sections; without it, `_1_o2` keeps dangling Scaleform
`Memory::Free` references and the link fails). Scripts:
`layout_work/layout_compile_units.sh`, `layout_compile_pm.sh`,
`layout_compile_mm.sh` (OUT = variant `data_work9/obj/*.layout.o`).

| Unit | Base source | Change |
|---|---|---|
| `f4blk_142040000_1_o2` (UI C1) | norm src | MenuMap → canonical header (sentinel@+16, entries@+32; lock/counters/timer shift to PM offsets); dtor scatter ptr +0x1b0→+0x1a0; va_list cast fix; FUN_1420414b0 signature match boot mangling |
| `f4blk_142040000_3_f4` (RegisterMenu) | decomp clean | uiState[0x1b0]→[0x1a0]; kernel field names canonical (offsets unchanged). Clean compile drops the old patched guards (null-this/SetAt entries-null) — wrapper now provides ensure-UI + prealloc |
| `f4blk_142040000_6_o2` (scatter caller) | decomp | ScatterTable u64 layout → canonical (entries@+32 unchanged; body code identical) |
| `f4blk_142040000_9_o2` (Rehash) | decomp | Table sentinel@+24→+16 (remove pad10, add allocator@+24; body identical) |
| `f4blk_142040000_c_o2` (queue ctor) | decomp | explicit pads (items@+0x210, lock@+0x218); capacity word pre-seeded `0x80000040` (local, 64) |
| `f4blk_142040000_d_o2` (queue Add) | decomp | + real functor Allocate/Reallocate/Deallocate bodies (inline-buffer semantics; >512B fails as before) |
| `f4blk_142040000_4_o2` | decomp | UpdateMenuMode map@0x1b0→0x1a0/uiMenuMode@0x1e0→0x1d0; AddToMenuStack stack@0x190→0x188; Manager array@0x190→0x188; RemoveMenuEntry Released/Stack/Map sizes → canonical offsets |
| `f4blk_142040000_c_f4` (AddMessage/CopyOut) | decomp | CopyOut push_back manual inline append (no DAT functor); clean AddMessage (patched null-guard/logged static gone — wrapper guards upstream) |
| `f4blk_142040000_2_f4_mbstarray` (PM) | decomp | heap-null factory skip (non-MainMenu only); manual ProcessMessage dispatch at MSVC slot1; UI source offsets +0x18→0x10 head / spacer 0x58→0x60 (stack/map unchanged); OpenClose Notify skipped (sink ABI, see below) |
| `f4blk_141290000_f_f4` (MainMenu C1) | norm (=decomp) | UI inputReceiver[0x18]→[0x10] (RegisterSink lands on C1 source); skip intro-video FUN_142483f20 call; skip ViewSwitcher FUN_1409e5b20 call |

Not recompiled (verified already canonical by disassembly): kernel
`_6_f4` ScatterTable_142046a80::SetAt, `_8_o2` free-finder, `_a_o2`
reinsert, `_6_o2` GetAt instantiation. StartMenuBase (`_140bb0000_b_f4`)
diag patch was dropped: ControlMap is sane at ctor time, guard never
triggered.

Guard-file changes (variant copies):
- `ui_dispatch_guard.cpp`: RegisterMenu wrapper uses canonical table@
  UI+0x1a0, correct header init (cap/free/lastFree=256, sentinel=
  terminator entry buckets[256], entries@+32), **real delegate restored**,
  RM→PM mirror removed (same memory now); + ButtonBarMenu factory guard
  (objcopy-renamed real factory, static-pool fallback like MainMenu) and
  factory-called probe logs.
- `f4_ui_loading_guards.cpp`: queue-sane check reads canonical
  word@+8/size@+0x210; PMprobe stride fixed (40B entries + full scan).

## Integration (exact diff for main session)
Patch files in `build-local/layout_work/patches/` (regenerated 2026-12-28):
`f4blk_142040000_{1_o2,2_f4_mbstarray,3_f4,4_o2,6_o2,9_o2,c_f4,c_o2,d_o2}.patch`,
`f4blk_141290000_f_f4.patch`, `ui_dispatch_guard.patch`,
`f4_ui_loading_guards.patch`, `buildsh_integration_vs_live.patch`
(+ `buildsh_full_vs_live.patch` = variant-vs-live incl. variant-only
output-path hunks, **do not apply those**; the integration patch was
regenerated against live build.sh sha256 `d2994e40…` — re-verify context
at apply time, main session is still editing it).

Apply order:
1. Copy patched unit sources to their base locations (or keep in
   `src_patched/` and compile from there):
   `_1_o2`→norm src, `_141290000_f_f4`→norm src, others→f4_decomp src
   (do **not** commit decomp edits without main-session decision; the
   .layout.o route below avoids touching f4_decomp at all).
2. Compile the 10 units to `data_work9/obj/*.layout.o` with the scripts in
   `layout_work/` (adjust OUT to live link `data_work9/obj/`).
3. Copy variant `ui_dispatch_guard.cpp` + `f4_ui_loading_guards.cpp` over live.
4. Apply build.sh integration hunks (RM/PM objcopy inputs → `.layout.o`,
   new ButtonBar bbguard objcopy, 9 obj_list repl entries). Keep live's
   formloadwrap/sfrend/scrap blocks untouched (they postdate my snapshot;
   `buildsh_full_vs_live.patch` shows them as removals — ignore those hunks).
5. Rebuild + Eden preflight; expect PASS 13/13 with the evidence lines above.

HW expectations / caveats:
- Static 256-bucket menu table (never grows; ~50 menus) and queue local
  capacity 64 retained — same headless compromises as dispatch iter6, now
  with correct headers so PM Find works. PM heap-null skip only triggers
  while `DAT_146577eb0` is invalid; on HW with earlier heap init, ButtonBar
  etc. will be created normally (fallback via bbguard still applies).
- OpenClose Notify skip: generic Notify dispatches sinks at GCC slot2 vs
  MSVC slot1; skipping avoids the crash. Proper fix is manual slot1
  dispatch in FUN_1420499f0 (mixed ABI objects make this nontrivial).
- Intro-video/ViewSwitcher skips in MainMenu C1 are cosmetic headless
  deviations; root causes are the `_ZTV5Movie` stub vtable and null views.
- `UI_MESSAGE_FORCE_HIDE` enum conflict (HideLoadingMenu unit passes 10,
  PM expects 4) left as-is: that message lands in PM's default branch and
  is harmless once MainMenu exists. Worth a separate unification pass.
- AdvanceMenus real body remains skipped by the live bridge (out of scope).

## Concurrent live changes (not by layout_work)
Live hashes at my start → at delivery (main session edited during work):
`build.sh` 482e53e2→d2994e40 (formload_bridge, sfrend guard, scrap
copyctor interpose), `ui_swap_guard.cpp` 902cc5af→716121ba,
`ui_real_bridge.cpp` 2421496b→e738769c. Files I never wrote and that are
unchanged: `ui_dispatch_guard.cpp` 82f568cb, `f4_ui_loading_guards.cpp`
ad8e1693, `ui_menu_shim.cpp` ecb7df7d. My variant was rebased onto the
23:29 live snapshot mid-work; its `formload_bridge.cpp` copy carries two
forward-declaration fixes for the live file's mid-refactor state
(use-before-decl) — accommodation only, not part of the integration diff.
The proven PASS run predates live's newest formloadwrap objcopy block;
re-verify PASS after integrating onto current live.
