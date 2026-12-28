# advbody: real UI::AdvanceMenus body runs safely every call (Eden PASS 13/13)

## Scope / constraints honored
- Eden-first, **no Switch contact**. Did NOT edit `f4_decomp/` or `megaton/`.
- Did NOT touch live `build-local/boot/link/` — sha256 verified before/after,
  identical: `build.sh 482e53e2…`, `ui_real_bridge.cpp 2421496b…`,
  `ui_real_bridge.defsym 829dbb84…`.
- All work in COPY `build-local/advbody_work/variant_build/` (symlink farm to
  live link dir; real files only for `build.sh`, `ui_real_bridge.cpp`, and
  compiler/objcopy outputs; real `data_work9/obj/` dir of symlinks).
- Heavy commands under:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
- Eden logs >50MB deleted: `advbody_m5.log` (158MB), `advbody_m5.eden_log.txt`
  (101MB), `advbody_m5.log.raw` (64MB) from the iter1-hang run removed; all
  later runs' logs <150KB.

## Root causes (both verified in disassembly of the linked objects)

### 1. Layout mismatch (as tasked)
Real body `f4m_142043530` (`f4blk_142040000_3_f4_mbstarray.o`):
- copy source BSTArrayHeap<Ptr<IMenu>> at `self+0x120` — the copy ctor
  (`FUN_1420458d0`, `f4blk_142040000_5_f4.o`) reads size@src+0x10, HeapArray
  begin/end read data@src+0;
- BSTimer at `self+0x190` (Update fields +8..+56; body reads timer+20 float /
  timer+24 qword = `self+0x1a4/+0x1a8` as advance-vcall args).
Canonical (C1 unit `f4blk_142040000_1_o2.o`): same HeapArray type at
`self+0x188` (data@+0x188, size@+0x198, object 0x18), MenuMap@+0x1a0..0x200,
UITimer@`self+0x200` (init call there; 0x48 object).
Mirror ranges overlap canonical stack/map (body timer [0x190,0x1d8) ⊃
stack+8.. and map head) — **not disjoint-safe by themselves**; safe only via
snapshot/restore (below).

### 2. Scrap dst size@+24 never published (the actual hang/crash mechanism)
Eden mirror-only run hung at M5 iter1 inside the body with an **empty**
mirrored view (canon size=0). Diagnostic pre-calls of every body callee
(AutoMemContext C1/D1, BSTimer::Update, QPauseMenu, copy ctor, QInstance —
all logged ok, timer fields all zero) still hung in the body. Remaining
un-pre-called steps are the body's own scrap begin/end/D1 (adv unit), which
read the copied-array element count at **dst+24**. But:
- copy ctor (`FUN_1420458d0`) writes dst+0/+8/+16(w)=0 and calls
  BSTArrayBase ctor at dst+0x14;
- real BSTArrayBase ctor (`_ZN13f4m_141b10d0013FUN_141b10d00…` @ELF 0x2633150)
  zeroes **only** `[base+0]` (dst+20);
- InitialReserve→Reserve(`FUN_141b10d50`) with count 0 returns immediately,
  writing nothing.
So dst+24 is **uninitialized stack garbage in the body frame** → begin/end/D1
iterate a garbage count over a null/garbage data pointer (Eden hang; HW Ptr
deref crash even with empty view — explains the HW report; advance2/dispatch
Eden passes got a lucky zero stack slot). Fix: interpose the copy ctor
(trampoline rename, as with other guards) and publish count at dst+24.

## Variant (final, in `build-local/advbody_work/variant_build/`)
- NRO `f4boot.nro` sha256 **`f46697bdec118b773caae7d57d69e83a6e9ccce035483725aff297fa1fcbbfbe`**
  (183M; ELF BuildID in build log `/tmp/opencode/advbody_build5.out`).
- `ui_real_bridge.cpp` wrapper `f4_ui_advance_menus_wrap` (symbol
  `_ZN13f4m_1420435302UI12AdvanceMenusEv`, real body
  `f4_real_ui_advancemenus_142043530(self)` every call):
  1. snapshot canonical [0x188,0x200) (stack+map), view [0x120,0x138),
     canonical stack object (0x18) and timer (0x48) into locals;
  2. sanity: canon size>1024 or size>0 with insane data → mirror empty
     (once-log); else per-entry validity (menu sane+aligned, vptr sane,
     vptr+0x28 and vptr+0x70 slots sane — same predicate family as the
     FUN_1420452d0 dispatcher guard) truncating mirrored size at first
     invalid entry (once-log);
  3. mirror stack object → view [0x120,0x138) (data null iff eff 0,
     size@+0x130 = eff), mirror canonical timer [0x200,0x248) →
     body timer [0x190,0x1d8);
  4. call real body;
  5. extract body timer → restore canonical [0x188,0x200) + view
     [0x120,0x138) → write body timer back to canonical [0x200,0x248).
- `f4_scrap_copyctor_wrap` (original copy-ctor symbol; real trampoline
  renamed in build.sh): count = src size@+0x10 (≤1024 else 0), call real
  copy ctor, then `*(u32*)(dst+24) = count`.
- `build.sh`: **one functional line** (below). Variant-only `$here/f4boot.{elf,nro}`
  output-path tail hunks are in `buildsh_full_vs_live.patch` — skip at integration.

Symbols (variant ELF): wrapper `_ZN13f4m_1420435302UI12AdvanceMenusEv`,
`f4_real_ui_advancemenus_142043530`, copy-ctor wrapper (orig. mangled name),
`f4_real_scrap_copyctor_142043530` (trampoline → FUN_1420458d0).

## Eden evidence
| run | config | result |
|---|---|---|
| `advbody_m5` (90s) | mirror only, no copy-ctor fix | **FAIL** hang iter1 inside body; log ends `[advbody] … calling real body`, exceptions=0 |
| `advbody_diag` (60s) | + first-call pre-calls of all body callees | **FAIL** same hang; every pre-call logged ok (timer all zero, QPauseMenu/QInstance/copy-ctor ok) → hang isolated to body-internal scrap iteration |
| `advbody_m5b` (90s) | + copy-ctor dst+24 fix | **PASS 13/13**, M5x100, M6 clean, exceptions=0 |
| `advbody_synth` (60s) | + temporary 1 dummy menu injected (see below) | **PASS 13/13**, copy-ctor count=1, body returned |
| `advbody_final90` (90s) | final clean NRO `f46697bd…` | **PASS 13/13**, `ok=true`, `app_clean_exit=True`, `app_hung=False`, `exception_count=0` (`advbody_final90.result.json`) |
| `advbody_final40` (40s) | same final NRO | **PASS 13/13** (stable) |

Final boot-log evidence (every run):
```
[ui] UI::AdvanceMenus real active (C1 UI)
[advbody] AdvanceMenus: canon size=0 eff=0 data=0x0 mirrored view@+0x120 timer +0x200->+0x190; calling real body
[advbody] scrap copy-ctor: dst size@+24 unpublished by real ctor -> set to src count=0
[advbody] AdvanceMenus real body returned (timer written back to +0x200, canonical stack/map + view restored)
[ui] UI::AdvanceMenus real first-call returned
```
No `[dispatch] … SKIPPED (HW Ptr crash guard)` line; body entered **and returned**.

### Menu on the stack
Real canonical stack is empty in Eden (`menuStack count=0 data=0x0` — MainMenu
creation still blocked by the PM-cap/scatter/queue per-unit layout disease
documented in dispatch_report; fixing that is out of advbody scope). To still
exercise the per-entry path, a **temporary synthetic** build injected one
dummy menu (all-noop vtable, flags@+88=0) on first call: copy-ctor published
count=1, both body loops ran over the entry (gate vcall returned 0, advance/
cache skipped on flags), scrap D1 released via noop, body returned, Eden
PASS (NRO sha256 `c0bdeb9c…`, `advbody_synth.boot.log`). Synthetic code was
then **removed**; final rebuild is bit-identical to the pre-synth PASS build
(same sha256 `f46697bd…`) and re-confirmed PASS above. Not in the diff below.

## Known limitations (accepted, same tradeoffs as dispatch snapshot/restore)
- Restore of canonical [0x188,0x200) undoes any stack/map writes menu vcalls
  make during AdvanceMenus. Invisible with an empty stack; revisit when menu
  creation becomes live.
- Entry validity is the codebase's sane-range heuristic, not a mapped-memory
  proof. The dst+24 fix removes the garbage-count mechanism regardless.
- Timer writeback assumes canonical UITimer embeds BSTimer at +0 (C1 init
  call + Update field offsets agree). GetHighPrecisionTime remains the
  existing weak stub returning 0 (unchanged from live).
- **HW not tested** (Eden-first per instructions). The dst+24 mechanism
  explains the HW Ptr crash with empty view, but main must HW-cycle the
  integrated live build before trusting it on device.

## EXACT LIVE DIFF
Apply both hunks; nothing else. Full patches:
`build-local/advbody_work/ui_real_bridge.patch`,
`build-local/advbody_work/buildsh_full_vs_live.patch` (skip its tail hunks).

### (1) build.sh — one functional line in step [2c3d/4]
```diff
 ${OBJCOPY:-aarch64-none-elf-objcopy} \
   --redefine-sym _ZN13f4m_1420435302UI11GetMenuOpenERKNS_13BSFixedStringE=f4_bad_getmenuopen_142043530 \
+  --redefine-sym _ZN13f4m_1420435308BSTArrayINS_9Scaleform3PtrINS_5IMenuEEENS_21BSScrapArrayAllocatorEEC1IS4_21BSTArrayHeapAllocatorEERKNS0_IT_T0_EE=f4_real_scrap_copyctor_142043530 \
   "$here/callsite_fn_trampolines.o" \
   "$here/callsite_fn_trampolines.uiadvfix.o" || exit $?
```

### (2) ui_real_bridge.cpp — replace the AdvanceMenus wrapper (live lines 75–128)
Verbatim new code is in the variant file
(`build-local/advbody_work/variant_build/ui_real_bridge.cpp`, sha256
`e738769c4539a4be3332594f7e7b7657e027cd678c682021bdd55bc851727472`) and in
`ui_real_bridge.patch`. Summary of the replacement:
- add `f4_advbody_ptr_sane` / `f4_advbody_entry_valid` helpers;
- add `f4_scrap_copyctor_wrap` under the original copy-ctor mangled symbol
  (declares `f4_real_scrap_copyctor_142043530`) publishing dst+24;
- wrapper: invalid-self guard → snapshot → canon sanity + per-entry
  truncation → mirror stack (data@+0x120, size@+0x130) → mirror timer
  +0x200→+0x190 → **`f4_real_ui_advancemenus_142043530(self)` every call**
  (removing the view-size skip **and** the HW skip block) → timer writeback
  + canonical/view restore. First-call logs as quoted above.

## Recommendation
Integrate (1)+(2) live in one shot, rebuild live `build.sh`, Eden-verify that
exact live NRO once (expect the five `[advbody]`/`[ui]` lines above + PASS
13/13), then HW cycle. If HW regresses, revert (2) only (restore HW skip)
while keeping (1) harmless — but note the dst+24 fix alone would still leave
the body skipped on HW.
