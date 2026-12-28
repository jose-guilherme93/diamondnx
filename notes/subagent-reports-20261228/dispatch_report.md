# dispatch_work: why MainMenu creation is partial + dispatcher re-enable variant

## Scope / constraints honored
- Eden-first, no Switch contact. Did NOT edit `f4_decomp/` or `megaton/`.
- Did NOT touch live `build-local/boot/link/` (sha256 verified before/after:
  build.sh b538a0d7..., ui_swap_guard.cpp 25760250..., f4_ui_loading_guards.cpp f8dcc936...,
  ui_real_bridge.cpp ee60c5a4...). All work in COPY
  `build-local/dispatch_work/variant_build/` (symlink farm to live link dir;
  real files only for the 3 patched sources, build.sh, new ui_dispatch_guard.cpp,
  compiler/objcopy outputs; real `data_work9/obj/` dir).
- Heavy commands under:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
- Eden logs >50MB: dispatch2_m5.log (158MB) deleted; rest <1MB.

## Root-cause chain (static evidence, live ELF + boot log)

### Creation path (intended)
`Main::Swap -> FUN_1420437b0(UI) -> FUN_142044c80 = UI::ProcessMessages`
(f4blk_142040000_2_f4_mbstarray.cpp:577, real symbol
`_ZN13f4m_1420424302UI15ProcessMessagesEv` @ELF 0x2ceb758).
On `UIM_SHOW` for a name: `MenuMap.Find(name)` → `UIMenuEntry{spMenu=null,
pCreate}` → `spMenu.Take(pCreate(message))` → `menuEntry.spMenu->MenuName=...`
→ `MenuMap.SetAt(...)` → `spMenu->ProcessMessage(SHOW)` → `AddToMenuStack`.
MainMenu `pCreate` = `TMenuFactory<MainMenu,&g_pMainMenuName>::CreateMenu`
(f4blk_1412a6bc0, @ELF 0x1cce100): `DAT_146577eb0->Alloc(0x3E8)` then
`MainMenu::MainMenu(UIMessage&)` (FUN_14129ff30, real C1 @ELF 0x1cc0ddc) which
calls `StartMenuBase::StartMenuBase` (C2) first, then sets primary vptr
`DAT_142d8ad48` (+0x10 `DAT_142d8ae18`, +0x228 `DAT_142d8ae68`).
Registration wrappers: `FUN_1412a6200` (f4blk_1412a0000_6_o2.cpp:62) and
`FUN_142acdf60` (f4blk_142ac0000_d_o2.cpp:435) both do
`if (!DAT_1458d0898) create UI; UI::RegisterMenu("MainMenu", FUN_1412a6bc0, 0)`.
Prompt's FUN_140b08260 is the analogous ButtonBarMenu factory
(`TMenuFactory<ButtonBarMenu>::CreateMenu`, f4blk_140b00000_8_f4.cpp:188);
its callsite trampoline -> real factory verified correct. MainMenu factory
trampolines likewise verified correct in ELF:
`_ZN13f4m_1412a620013FUN_1412a6bc0E... -> 0x1cce100`,
`_ZN13f4m_1412a6bc08MainMenu13FUN_14129ff30E... -> 0x1cc0ddc (C1)`,
RegisterMenu trampoline -> real `UI::RegisterMenu` @0x2ceee18.
Static MainMenu vtable (DAT_142d8ad48 in ELF) slots are ALL non-null
(slot7/+0x38 = `IMenu::PassesRenderConditionText` @0x2e76610). So "partial"
is a runtime creation failure, not a static vtable hole.

### Step 1 lost: registration (two patched guards in f4blk_142040000_3_f4.o)
That object was compiled from a patched source (not present in f4_decomp;
decomp/RegisterMenu at f4blk_142040000_3_f4.cpp:165 is clean) containing:
- `UI::RegisterMenu`: `if (this<=0xffff) { log once "[fix] UI NULL:
  RegisterMenu ignorado"; return; }`
- `BSTScatterTableBase::SetAt`: `if (entries==null) { log once
  "[fix] BSTScatterTable sem entries: SetAt ignorado"; return; }`
  (bypasses the real `while(!Kernel::SetAt) Rehash();` path).
Eden boot log (hweden_baseline) shows BOTH firing in M1 CRT init:
`[fix] UI NULL: RegisterMenu ignorado` BEFORE `[ui] constructing UI via
real C1`, then `[fix] BSTScatterTable sem entries: SetAt ignorado`
immediately after. UI C1 only zeroes menuTable (+0x1b0, entries=null), so
even post-construction registrations drop their first insertion.
=> menuMap never reliably gains the MainMenu entry (pCreate never stored).

### Step 2 lost: SHOW message (guards in f4_ui_loading_guards.cpp)
- Plain `FUN_14204b970()` (InterfaceStrings::QMainMenu getter, real:
  `_ZN13f4m_14204b97013FUN_14204b970Ev` interns "MainMenu") overridden to
  return empty BSFixedString `""`. Boot log: `FUN_14204cb90 ... menu=
  type=1` (SHOW with empty name).
- Plain `FUN_14204cb90`, f4m_1400fb360 `UIMessageQueue::AddMessage`, and
  f4m_140b04c70 / f4m_140bc5fb0 AddMessage wrappers are log-only no-ops:
  nothing is enqueued (real body @0x2cfb378 never called).
=> even a correctly named SHOW never reaches the queue.

### Step 3 lost: ProcessMessages never runs from Swap
`ui_swap_guard.cpp` calls `f4_ui_process_messages` via asm label
`_ZN13f4m_1420437b013FUN_142044c80EPNS_4MenuE`, which in the linked ELF is
a WEAK STUB in boot_stubs.o (`mov w0,#0; fmov d0,xzr; ret` @0x454564c).
No defsym maps it to real `UI::ProcessMessages`. The f4m_1400fb360
ProcessMessages guard likewise no-ops the HideLoadingMenu path.
=> menuMap entries (if any) never become menuStack entries via Swap.

Net: in the live build MainMenu is (almost certainly) NEVER created;
menuStack is empty, which is why real AdvanceMenus + RenderFunc guard
currently pass vacuously (advance2: no guard-skip log). The historical
PC=0 crashes (notes 25) came from configurations where a menu object did
reach the stack (direct construction paths during TES init) while its
creation chain above was broken, and from FUN_142043980's renderer deref.

### Dispatcher exact null slot
Real `FUN_142043a80` (f4blk_142040000_3_o2.cpp:271): `FUN_142043980(mgr)`
(ScreenSpace_SetRenderTarget; ends with vcall on
`DAT_1458de410->renderer` — invalid headless) -> `FUN_142045c00(mgr,&visitor)`
-> `FUN_14211b9b0()` (ScaleformDisplayDebugText; null-safe Instance check).
`FUN_142045c00` (f4blk_142040000_5_o2.cpp:803) iterates menuStack (+0x190),
AddRef/Release resolve to harmless weak stubs, then per entry
`FUN_1420452d0` (@0x2cf2168): `x3 = *(vptr+0x38); blr x3` with
`(listener, 2, &BSFixedString)`. Slot +0x38 = vptr[7].
**Exact null slot: menu vptr+0x38 in FUN_1420452d0** (and vptr itself).
Tail `FUN_142043af0` separately blocked: FUN_1420461d0 calls
`item->ShouldRender(5,...)` + renderer BeginScene/EndScene via
`DAT_1458de410->renderer` (null headless), FUN_1420462d0 calls
ShouldRender(6)/Render, then FUN_14204d8e0(renderer+96 slot+0x30).
Tail stays no-op in variant for that renderer reason (see below).

## Additional root causes found via variant iterations

### Per-unit UI layout disagreement (the deep "partial" cause)
Decomp units were compiled with inconsistent reasoned `UI` layouts:
- UI C1 (f4blk_142040000_1_o2): arrays init @+0x18..+0x188; MenuStack
  BSTArray @+0x188 (data@+0x188, size@+0x198), MenuMap zeroed @+0x1a8
  (terminator sentinel @+0x1b8, entries @+0x1c8), UITimer @+0x200.
- ProcessMessages (f4blk_142040000_2_f4_mbstarray): MenuStack@+0x188 ✓,
  MenuMap@+0x1a0, ProcessMessagesLock@+0x1c8. Entries@map+32, cap@map+4.
- RegisterMenu (f4blk_142040000_3_f4): MenuMap@+0x1b0.
- Dispatcher FUN_142045c00 (f4blk_142040000_5_o2): stack data@+0x190,
  count@+0x1a0 (reads PM-map size field as count!).
- AdvanceMenus (f4blk_142040000_3_f4_mbstarray): stack copy source @+0x120,
  UITimer @+0x190. Its timer writes (+0x190..+0x1d8) scribble the canonical
  MenuMap header; its copy iteration treats an unrelated C1 array as menus.
Canonical layout adopted in variant = C1/PM: stack@+0x188 (size@+0x198),
map mirror RM(+0x1b0)→PM(+0x1a0) with PM capacity@+4 fixed from
(term−entries)/40. Dispatcher loop replicated over canonical stack;
AdvanceMenus body snapshot/restores +0x188..+0x210 and only delegates
when its view array is empty (see Eden2/3 hangs).

### BSStringPool interning stubs (all BSFixedString keys null)
`FUN_141b43b50` (lookup), `FUN_141b43190` (create), `FUN_141b43230`
(CreateAfter), `FUN_141b432d0` (indirect link), `FUN_141b45330` (chained
text), `FUN_141b42fd0` (release) have NO real bodies in boot/obj — only
weak stubs returning 0 in boot_stubs.o (verified: no object defines them).
GetEntry<char> therefore always returns null entry → every real
BSFixedString (registration keys, InterfaceStrings getters) has
pData=null → MenuMap hash/eq collapse (all keys null), SHOW-by-name
impossible. Variant implements these six from decomp bodies
(f4blk_141b40000_3_o2.cpp:41,75,108; f4g_141b43db0.cpp:197) over the real
pool table (`FUN_141b42ef0`) + real `Entry::Allocate`
(_ZN13f4m_141b433a012BSStringPool5Entry8AllocateEjj, kept by reference).
Release is decref-only (leak, no unlink/free) — documented deviation.
Evidence Eden3: `[ui-guard] FUN_14204b970 -> real MainMenu data=0x210dcad390`
(non-null after fix; was 0x0 in Eden2).

### Swap ProcessMessages was a weak stub
`_ZN13f4m_1420437b013FUN_142044c80EPNS_4MenuE` @ELF is a weak stub
(`mov w0,#0; ret`) in boot_stubs.o. Variant ui_swap_guard calls real
`_ZN13f4m_1420424302UI15ProcessMessagesEv` instead.

## Variant (dispatch_work) contents
Farm `build-local/dispatch_work/variant_build/` (symlinks to live link dir;
real: build.sh, ui_swap_guard.cpp, f4_ui_loading_guards.cpp,
ui_real_bridge.cpp, ui_dispatch_guard.cpp + outputs; real data_work9/obj).
- `ui_dispatch_guard.cpp` (new): FUN_1420452d0 slot guard (validate
  listener/vptr/vptr+0x38 sane, else return 1; delegate renamed real);
  RegisterMenu ensure-UI + RM→PM mirror; ScatterSetAt Rehash-if-null;
  BSStringPool lookup/create/create-after/indirect/chained/release;
  MainMenu factory heap-valid delegate else static-pool + real C1;
  FUN_14289cb60Ev trampoline (see concurrent-live note).
- `ui_swap_guard.cpp`: real ProcessMessages label; FUN_142043a80 wrapper
  replicating body: ScreenSpace only if renderer chain valid (same
  predicate as existing entry guards), canonical dispatcher loop
  (lock DAT_1465774b0 via real LockForRead/UnlockRead trampolines,
  per-entry FUN_1420452d0 wrapper), ScaleformDisplayDebugText.
  Tail FUN_142043af0 remains no-op (see below).
- `f4_ui_loading_guards.cpp`: AddMessage plain/ns/140b04c70/140bc5fb0 →
  real; QMainMenu/QButtonBar/QStreamingInstall getters → real interned;
  f4m_1400fb360 ProcessMessages → real. Probes (iter4): queue sizes,
  PM-view Find walk for MainMenu.
- `ui_real_bridge.cpp`: AdvanceMenus snapshot/restore canonical region
  + delegate only if view array @+0x120 empty (size@+0x130==0).
- `build.sh`: objcopy renames (FUN_1420452d0 in _5_o2, RegisterMenu+
  SetAt in _3_f4, MainMenu factory in _6_f4), ui_dispatch_guard.o
  compile+link, 3 obj_list replacements. (Variant-only output-path
  hunks to $here excluded from integration diff.)
Tail stays no-op because: FUN_1420461d0 derefs
`DAT_1458de410->renderer->BeginScene/EndScene` (renderer null headless —
same invalid chain as the existing entry2 guard) and calls
ShouldRender(5)/DisplayMenu on menus; FUN_1420462d0 calls
ShouldRender(6)/Render. Separately blocked by renderer, not by menu
creation. Its last step FUN_14204d8e0 already has the +96/+0x30 guard.

## Eden preflight results
- iter1 (90s): **FAIL** hang iter2. Registration fixed (all menus incl.
  MainMenu logged, UI constructed at BarterMenu), getter real but
  interned data=0 (pool stubs), menuStack count=0 iter1, garbage
  count=1006834287 at iter2 (AdvanceMenus timer scribble @+0x1a0 in
  Dispatcher view). Dispatcher real loop spun on garbage count.
- iter2 (90s): **FAIL** hang inside AdvanceMenus iter1 (after
  "real active", before return). Post-ProcessMessages probe clean
  (+190/+198/+1a0/+1a8 all 0). Getter data=0x0 confirmed.
- iter3 (90s): **FAIL** hang inside AdvanceMenus iter1 again (now with
  working interning, its +0x120 copy source holds live non-menu data).
  Interning fixed (MainMenu data=0x210dcad390), mirror done, but
  MainMenu not yet created (menuStack count=0; no factory call at M3g PM).
- iter4 (90s): **PASS 13/13, M5x100, M6 clean, exceptions=0**
  (AdvanceMenus delegate-only-if-view-empty + snapshot/restore exercised:
  "[ui] UI::AdvanceMenus real active" -> canonical region restored ->
  "first-call returned"; dispatcher canonical loop ran every Swap;
  real ProcessMessages ran every Swap (99 post-ProcessMessages probes).
  menuStack count=0 throughout (MainMenu not yet created: PMprobe
  cap=0 entries=0x0 — RM inserts were still being dropped by the real
  SetAt internal guard, because objcopy rename bypasses the SetAt wrapper
  for RM-internal calls).
- iter5 (90s): **FAIL** hang in M1 registrations after switching to
  real-Rehash-first in RegisterMenu wrapper: first Rehash OK, growth
  Rehash (8th insert) loops forever (alloc fails -> Kernel retry loop).
  Replaced by manual static 256-bucket init in iter6.
- iter6 (90s): **PASS 13/13, M5x100, M6 clean, exceptions=0** (final variant)
  - Registrations land: PMprobe entries=0x8c0ff8c0 (static buckets, mirrored).
  - Interning works: MainMenu getter data=0x210d8ad390.
  - BUT MainMenu still not created (menuStack count=0, no factory call):
    PMprobe cap=0 — the scatter Kernel (ScatterTable_142046a80 unit) writes
    header fields at ITS offsets (u64 count@+8, capacity@+16 per decomp
    f4blk_142040000_6_o2.cpp:1117), corrupting RM/PM capacity@+4 after
    insert; PM Find therefore computes a wrong bucket. Queue also still
    does not enqueue: queue hdr word@+8=0x80000000 (capacity=0, inline),
    size@+0x210=0 after real AddMessage — BSTSmallArrayHeapAllocator<512>
    capacity word initialized by queue-ctor unit (FUN_14204cb10,
    f4blk_142040000_c_o2) at a different offset than Add/CopyOut units use.
  - These two are the same per-unit-layout disease in the scatter-kernel
    and queue units; fixing them means recompiling those units with
    unified structs (out of dispatch scope). Dispatcher re-enable does
    not depend on them (canonical loop over empty stack is a no-op pass,
    and per-entry guard delegates correctly when entries exist).
  - Logs >50MB: dispatch2_m5.log (158MB eden capture from hang) deleted
    per limits; all boot.logs <100KB.

## Concurrent live changes (not by dispatch_work)
Main session edited live `build.sh` during this work (snapshot b538a0d7 ->
24ac30a2 -> 1a4d44af): added `swap_copypending_guard` (step [2f3/4],
LINK_OBJS entry). My variant predates it; the variant therefore carries a
`FUN_14289cb60Ev` trampoline in ui_dispatch_guard.cpp to link standalone —
**drop that trampoline when integrating onto current live** (live guard
provides the symbol). My build.sh step label [2f3/4] collides with live's;
renumber to [2f4/4] at integration. Live
ui_swap_guard.cpp/f4_ui_loading_guards.cpp/ui_real_bridge.cpp unchanged
(sha256 25760250/f8dcc936/ee60c5a4 verified throughout). Patches below
were regenerated against current live build.sh at delivery; re-verify
context at apply time since main session is still editing it.

## EXACT LIVE DIFF for one-shot application by main session
Apply in order: (0) new file ui_dispatch_guard.cpp, (1) build.sh hunks,
(2) ui_swap_guard.cpp, (3) f4_ui_loading_guards.cpp, (4) ui_real_bridge.cpp.
Full patch files: build-local/dispatch_work/{buildsh_full_vs_live,
ui_swap_guard,f4_ui_loading_guards,ui_real_bridge}.patch
(buildsh patch includes variant-only $here output-path hunks — skip those;
functional hunks are the objcopy renames + compile + LINK_OBJS + obj_list).

### (0) New file
```
cp build-local/dispatch_work/variant_build/ui_dispatch_guard.cpp build-local/boot/link/ui_dispatch_guard.cpp
# sha256 e264dd70ad757f6e6ec283e627b6f642478497357cb85e954e840bbe38c05e1d
# NOTE: remove the f4_copypending_wrap trampoline section before applying
# (live swap_copypending_guard.cpp already provides _ZN13f4m_140d3870013FUN_14289cb60Ev).
```

### (1) build.sh functional hunks
- After renderfunc objcopy: dispatch renames objcopy block (FUN_1420452d0
  in f4blk_142040000_5_o2.o -> f4_real_ui_dispatch_1420452d0; RegisterMenu +
  ScatterSetAt in f4blk_142040000_3_f4.o -> f4_real_ui_registermenu_142043cf0
  / f4_real_scatter_setat_142043cf0; MainMenu factory in
  f4blk_1412a0000_6_f4.o -> f4_real_mainmenu_factory), outputs to
  $here/data_work9/obj/*.dispatchguard.o. Verbatim in patch file.
- Compile ui_dispatch_guard.o (label [2f4/4] to avoid live [2f3/4] clash).
- obj_list repl: add 3 entries (_5_o2, _3_f4, _6_f4 -> dispatchguard copies).
- LINK_OBJS: add "$here/ui_dispatch_guard.o" after ui_renderfunc_guard.o
  (keep live swap_copypending_guard.o entry untouched).

### (2) ui_swap_guard.cpp (patch: ui_swap_guard.patch)
- f4_ui_process_messages asm label -> _ZN13f4m_1420424302UI15ProcessMessagesEv
  (+ DAT_1458d0898 extern move to top; post-ProcessMessages probe block —
  probe may be dropped at integration, keep dispatcher canonical loop).
- FUN_142043a80 no-op -> wrapper: probe canonical stack, ScreenSpace
  guarded by renderer predicate, canonical dispatcher loop
  (DAT_1465774b0 lock via _ZN13f4m_142045c0013FUN_141b10930EPv /
  ...10bf0EPv trampolines, per-entry _ZN13f4m_1420452d0... wrapper,
  count sanity 1024), ScaleformDisplayDebugText. Tail stays no-op.

### (3) f4_ui_loading_guards.cpp (patch: f4_ui_loading_guards.patch)
- AddMessage delegates (plain FUN_14204cb90, f4m_1400fb360 ns,
  140b04c70, 140bc5fb0) -> real _ZN13f4m_14204cb9014UIMessageQueue10AddMessage...
- QMainMenu/QButtonBar/QStreamingInstall getters -> real interned getters.
- f4m_1400fb360 ProcessMessages -> real _ZN13f4m_1420424302UI15ProcessMessagesEv.
- Probes (queue hdr, PMprobe) may be dropped at integration.

### (4) ui_real_bridge.cpp (patch: ui_real_bridge.patch)
- AdvanceMenus wrapper: snapshot canonical UI +0x188..+0x210, delegate
  only if view size@+0x130==0 (else skip+log once), restore after call.

## Verification (final variant)
- Build: flock/systemd-run limits, `bash variant_build/build.sh --link-only`
  rc=0 BUILD OK; NRO sha256 e8aa6b2a8032d86c34e5ce21285c01ba35c1fb94e0753ca3ca88db9124b985bf
- Eden6: PASS 13/13 (see above). Iter4 also PASS with same dispatcher path.
- Symbols (variant ELF): wrappers _ZN13f4m_1420452d0...FUN_1420452d0,
  _ZN13f4m_142043cf02UI12RegisterMenu..., pool _Z13FUN_141b43b50/43190/43230,
  renamed reals f4_real_ui_dispatch_1420452d0 / f4_real_ui_registermenu_142043cf0 /
  f4_real_scatter_setat_142043cf0 / f4_real_mainmenu_factory,
  Entry::Allocate retained. Tail _ZN13f4m_142043af013FUN_142043af0Em still no-op.
- Live untouched by dispatch_work (hashes above; build.sh changes are
  main session's concurrent copypending work, documented).
