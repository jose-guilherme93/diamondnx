# cellload_work — MainMenu selection (NEW GAME / CONTINUE) → first 3D frame

Date: 2026-12-28. Eden-first/static, no Switch contact. No code changes (see §6).
Work dir: `build-local/cellload_work/` (evidence in `evidence/`, dump scripts `objdump_key*.sh`, `batch4.sh`).
Evidence: `aarch64-none-elf-nm -S build-local/boot/f4boot.elf` (1,452,129 syms, sha256 `7c2c13ec…0270`, Dec-28 13:40 build) → `evidence/nm_all.txt`; objdump batches 1–3 → `evidence/objdump_key*.txt`; vtable relocs + defining-object nm → `evidence/batch4.txt`. Heavy runs: flock + systemd-run (batch1: 4G/150% per task text; batches 2–4: updated 11G/13G/4G/600%).
⚠ Errata: `build-local/boot/f4boot.elf` was rebuilt by a parallel session at 14:27 (new sha256 `29acd9fc…6a6f7`) *after* the 14:13 nm dump. All ELF addresses below refer to the dump-time build (`7c2c13ec…`); re-derive addresses from `evidence/nm_all.txt` mapping by symbol name before citing against the new build. Status/object conclusions are from that same dump-time link.

Status key: **REAL** = full body linked · **GUARDED** = real body behind a live skip-guard / wrapper checks · **TRAMP** = 4-byte `b` trampoline (callsite alias) to real body · **STUB** = return-0 xc_skip stub · **MISSING** = no body in ELF.

## 0. Headline

The chain is broken at **five independent points before any cell load can start**, in dependency order:
(1) no Scaleform Movie **view** exists (`CreateInstance` is a `ret` stub) so MainMenu.swf never runs and no click can ever be generated;
(2) `Main::GetCanLoad()` is a return-0 stub, so even a queued SWF selection is never consumed;
(3) `TESDataHandler::CompileFiles` never runs in live (InitTES form14 guard) so no forms/cells exist in memory;
(4) `PlayerCharacter` is never constructed (InitTES log-only guard; ctor hangs in Eden inside `TESObjectREFRC2`);
(5) `Main::DoBeforeNewOrLoad()` real body is not linked (all callsites bind to return-0 stubs).
Everything downstream (save-load engine, cell loaders, DrawWorld) is mostly **REAL but unreachable**.

## 1. Menu appears: OpenMainMenu → MainMenu object → Movie view

| Step | Symbol (ELF addr, size) | Defining object in link | Status | HW-risk notes |
|---|---|---|---|---|
| `MainMenu::OpenMainMenu(bool)` | `_ZN13f4m_140d3b8008MainMenu12OpenMainMenuEb` @0x417c0b4, 4B → `b` 0xdb7a4 | trampoline obj | TRAMP | — |
| └ `FUN_1412a1cb0(bool)` (queue MainMenu show msg) | `FUN_1412a1cb0` @0xdb7a4, 0x74 | f4blk_1412a0000_1_o2 TU (live: `link/swf3/…openmainbridge_src.o`, wrapper `f4_real_openmainmenu_1412a1cb0` @0x1cd7d0c, 0x74) | REAL | Body only posts UI-queue message (`FUN_14204b970`/`FUN_14204cb90`); actual movie load is downstream. |
| `MainMenu::MainMenu(UIMessage&)` C1/C2 | `_ZN13f4m_14129ff308MainMenuC1ERKNS_9UIMessageE` @0x1cd2cb4, 0x8c4 | `boot/obj/f4blk_141290000_f_f4.o` | REAL | Sets vptrs from datablob @0x779e458/+0x10/+0x228 (see §5.6). Base `StartMenuBaseC2` @0x120e298 (0x430) calls `ControlMap::PushInputContext` on singleton — integrated guard (`controlmap_guard.o`, integ31) covers HW crash #1. |
| `StartMenuBase::InitializeMovie` `FUN_140bbd520` | `_ZN13f4m_140bbd5208MainMenu13FUN_140bbd520Ev` @0x121237c, 0xabc | `boot/obj/f4blk_140bb0000_*` (140bbd520 TU) | REAL | First call is LoadMovie trampoline (see next row). Deep singleton derefs (mainmenu_c1_work risks 2–5 still apply). |
| `BSScaleformManager::LoadMovie` (guard wrapper) | `_ZN18BSScaleformManager9LoadMovieE…` @0xc856c, 0xac → `f4_real_BSScaleformManager_LoadMovie` @0x4051244, 0x3a0 | `link/renderer_init_bridge.o` (guard) / global TU (real) | GUARDED-REAL | Guard checks `f4_ptr_readable(menu/movie)` then calls real. HW: guard uses svcQueryMemory-style readability — Eden-tolerant ≠ HW-safe (note27 integ35 lesson). |
| └ `Loader::CreateMovie` → `LoaderImpl::CreateMovie` | @0xc96f4 (0x34) → @0x2cfd07c (0x84) → `_ZN13f4m_14212bf90…LoaderImpl11CreateMovieEPKcjm` @0x2ea85f0, 0x1c8 → `CreateMovie_LoadState` @0xd3660 | Scaleform TUs | REAL | Proven in Eden probe: non-null MovieDef (menu_swf3). HW integ34–40 crashed inside genuine BeginSWFLoading/LoadProcess stream layout — still open (streamlayout_work). |
| **`MovieDef::CreateInstance`** (MovieDef vtable+0xc8 vcall in f4_real_LoadMovie @0x4051390 `blr x20`) | `f4_fn_1421f8190`/`f4_fn_1421f8270` @0x41143d8, 4B = `ret` (`f4_fn_unresolved`) | stubs/datablob | **STUB** | **BLOCKER 1.** `ret` leaves x0 untouched ⇒ returned `Movie*` := MovieDef* (type confusion), stored into menu movie slot @0x40513b0 without null check. Subsequent `IMenu::DoAdvanceMovie` @0x466cf08 is itself a size-0xc **STUB** (`mov w0,#0;fmov d0,xzr;ret`), and `SetMenuCodeObject`/`InitMovieViewport`/vtable+0x110 calls operate on the bogus pointer. On Eden this is latent (probe never calls LoadMovie-real); on HW expect crash or garbage. Movie view also needs `StateBagImpl::GetStateAddRef` real + `Movie::Advance` (no symbol in ELF — MISSING) + GFx HAL Begin/Draw/End (not wired). |

## 2. SWF click → native callback (only reachable if §1 view existed)

Registration (decomp `f4blk_140bb0000_c_o2.cpp:23`, `StartMenuBase::FUN_140bbc050` @0x1211954, 0x430, `boot/obj/f4blk_140bb0000_c_o2.o`, REAL) maps SWF names → userData indices via `FUN_142110390(this,name,idx)` trampolines:
`onContinuePress=0, onNewPress=1, ContinueGame=2, StartNewGame=3, RegisterSaveLoadPanel=4, PopulateSaveList=6, PopulateLoadList=8, FinishSaveGame=9, ShowContinueSecondPanel=10, FinishLoadGame=11, requestLoadGame=13, onQuitPress=15, …`

Runtime dispatch (decomp `f4blk_1412a0000_1_f4.cpp:180`):
`FUN_1412a1020(MainMenu*,CallParams*)` @0x1cd63d8, 0xeac — `boot/obj/f4blk_1412a0000_1_f4.o`, **REAL**. First delegates to `StartMenuBase::Call` (`FUN_140bbc5d0` trampoline @0x41a4dec → real `_ZN13f4m_140bbc5d013StartMenuBase4CallE…` @0x12103dc, 0xbd0, settings/save-list cases), then `switch(userData)`:

| SWF entry | idx | Native action (ELF) | Status |
|---|---|---|---|
| `onNewPress` (NEW GAME click) | 1 | `FUN_1412a1fe0` = `NotifyMenuOfNewGame` @0x1cd7320, 0x158 (f4blk_1412a0000_1_f4 TU) → `menuObj.Invoke("ConfirmNewGame",…)` back into SWF (decomp :625) | REAL (but Invoke needs Movie view — dead via §1) |
| `StartNewGame` (SWF confirm) | 3 | `FUN_1412be490(…)`; `DAT_145adbe0e=1`; `ShowLoading(true)` @0x1cd7284, 0x9c (REAL); `FUN_140d0cdc0()`; **`bQueueStartNewGame` (this+0x275/+629) = true** | REAL queue-set |
| `onContinuePress` (CONTINUE click) | 0 | if !b27b: `FUN_1412bc200(DAT_1459da208, FUN_1412a22e0, 0)` → SWF `ConfirmContinue` (FUN_1412a22e0 body in f4blk_1412a0000_2_o2.o) | REAL (needs view) |
| `ContinueGame` (SWF confirm) | 2 | **`bQueueContinueGame` (this+0x276/+630) = true**; `ShowLoading(true)` | REAL queue-set |
| `FinishLoadGame` | 11 | `selectedIndex = arg0` (this+0x270 is `iQueuedLoadIndex`; setter for the load-panel path is inside StartMenuBase::Call case 13/`requestLoadGame`, not in MainMenu handler) | REAL |

Queue consumption per frame: `UI::AdvanceMenus` (OnIdle, see §4) → IMenu vcall → `MainMenu::AdvanceMovie` @0x1cd5d58, 0x380 (`boot/obj/f4blk_1412a0000_0_o2.o`, REAL):
`StartMenuBase::AdvanceMovie` (tramp @0x41a4d98) → bink/music/`LoginFunctions::Update` → **`bl GetCanLoad @0x1cd5fac` → stub returns 0 → `b.eq` skips queue** → else: `iQueuedLoadIndex(+624)>=0` → virtual `DoLoadGame` (blr vtable+0xa8) / `bQueueStartNewGame` → `bl` tramp @0x41a4dd4 / `bQueueContinueGame` → `bl` tramp @0x41a4ddc.

> **BLOCKER 2:** `Main::GetCanLoad()` — only copy in ELF is weak stub `_ZN13f4m_1412a0e204Main10GetCanLoadEv` @0x447c4c8, 0x18 = `mov w0,#0; fmov d0,xzr; ret` (×2). AdvanceMovie's TU (`f4blk_1412a0000_0_o2.o`) has it **UND**; linker bound the xc_skip thunks copy. Real body MISSING (no other symbol). Even with a working menu view, queued new/continue/load would never fire. HW-risk of a naive `return 1` patch: StartNewGame body derefs player/form tables (see §3) before forms exist.

## 3. Native actions: StartNewGame / Continue / Load

Trampoline resolution (batch1 objdump): StartNewGame tramp @0x41a4dd4 → real body `FUN_1412a23e0` @0x1cd9600, 0x120; Continue tramp @0x41a4ddc → `FUN_1412a2330` @0x1cd954c, 0xb4 (both `boot/obj/f4blk_1412a0000_2_o2.o`, REAL).

### 3a. NEW GAME — `FUN_1412a23e0` (decomp f4blk_1412a0000_2_o2.cpp:136)
1. `FUN_140d3c220(screen)` = `Main::DoBeforeNewOrLoad` → binds to **STUB** @0x447ca50 (0x18, return-0 pattern) — BLOCKER 5.
2. `DAT_145aa425c = 1` (in-game/world-wanted flag; gates OnIdle world updates + Swap world branch).
3. `sscanf_s(DAT_143808a00, "%d", &formId)` — setting-string parse. HW-risk: DAT_143808a00 storage must be a valid C string; Eden page0 tolerance hides a null here.
4. `form = FUN_140152c90(formId)` (`TESForm::GetFormByNumericID` @0x2d1e5c, 0x8c, REAL); require `form && form->type(+0x1a)==0x50`.
5. `FUN_1405d70c0(form,&flag,true)` → `TESQuest::EnsureQuestStarted` @0x938564, 0x178 (REAL) — **new-game cell entry is quest-driven**: starting quest startup positions the player.
6. `player->flagged(bit6 @+0xe02) = FUN_140117d00(TESDataHandler(DAT_1458cf080),0)` — `FUN_140117d00` @0x2851a0, 0xc0 REAL. **HW-risk: DAT_145aa4388 (player) is null in live (BLOCKER 4) ⇒ `ldr [x1,#3586]` faults on HW; Eden may tolerate the low address.**
7. `FUN_140cf1b10(DAT_145a735c8)` (SaveManager) @0x13e0aa0, 0xec REAL; `FUN_140ae1f10()` = `SendHUDMessage::ShowHUD` @0x10ba580, 0x6c REAL; `screen->state(+560/eMainMenuExitCondition)=1`.
8. `DAT_145adbfa4 (MainMenu::bNewGameSelected)=1`, `DAT_145a5d210=1` (consumed by `TES::HideLoadingMenu` bFullReset path, f4blk_1400f0000_b_f4.cpp:271).

Menu then hides: `MainMenu::ProcessMessage` @0x1cd49a4, 0x98c (`boot/obj/f4blk_1412a0000_0_f4.o`, REAL) case kHide: exitCondition==1 unpauses master sound category; exitCondition==0-gate for `DoBeforeNewOrLoad`+`ShowHUD` is **skipped** when exitCondition==1 (already done in step 1/7 above) — but both bind to stubs anyway.

### 3b. CONTINUE — `FUN_1412a2330` (decomp :80)
1. `bChoseContinue(+628)=1`; `r = UISaveLoadManager::ContinueLastSavedGame(DAT_1459da208)` (tramp @0x41a4f08 → real @0x1d05130, 0x198, `boot/obj/f4blk_1412b0000_c_o2.o`, REAL): needs `BGSSaveLoadManager(DAT_145a735c8)->uiNumSaves>0`, builds list, picks last entry, corrupt/needs-sync → OK-message, else `QueueLoadGame(entry)`.
2. `QueueLoadGame` tramp @0x41a5cd0 → body `FUN_1412bd0b0` @0x1d05eac, 0xb0 (REAL): reads entry fields (+60/+64 floats, id via `FUN_140cdaa30`), stores pending globals, sets `BGSSaveLoadManager+64 |= 0x40`, `manager+72 = entry` (pending save file). **Note: does NOT set `iQueuedLoadIndex`** — the AdvanceMovie queued-load branch is the *load-panel* path, CONTINUE goes through the manager pending-file flag (consumed by save-load update in OnIdle: `FUN_140cf14c0(DAT_145a735c8)` at OnIdle :611).
3. On success: `exitCondition=2`, `FUN_140d0cdc0()`, `DoBeforeNewOrLoad` → **STUB** @0x447c9cc (0x3c), `DAT_145aa425c=1`. On failure: queue message + `FUN_1412bc190(manager)`.

### 3c. LOAD (explicit, load panel)
AdvanceMovie virtual: `ldr x2,[vptr+0xa8]; blr x2` with (this, iQueuedLoadIndex). **⚠ vtable slot contents are datablob-relocated and land mid-function** (batch4 relocs: vptr 0x779e458, slot+0xa8 @0x779e500 → 0x1cd81b4 = `InitMainList+0xf0` per nm; slots 1/3/4 similarly = callback/ProcessMessage/AdvanceMovie **+0xf0**). Whether these are compiler adjustor thunks with stripped labels or generator bias is unresolved — treat virtual dispatch as **unreliable**. The named trampolines `StartMenuBase::DoLoadGame(int)` (@0x41a4d94, @0x4171048) branch to `BGSSaveLoadManager::DoLoadGame(const char*,int,uint,bool,bool)` @0x13d9d94 (`boot/obj/f4blk_140ce0000_d_f4.o`, 0x83c, REAL) — a **signature-mismatched mis-alias** (saveIndex in w1 would become deviceID, menu-this becomes filename ptr): do not call via trampoline.
Real load engine: `BGSSaveLoadManager::DoLoadGame` → `FUN_140cde9f0` tramp @0x417a108 → `BGSSaveLoadGame::LoadGame(BGSSaveLoadFile*,bool,BSScrapArray&)` @0x3d80f4c, 0xf54 (global TU, REAL): LoadPluginList → StartLoadGame → FormIDMap/History/GlobalData load → per-form LoadHeader/CheckInitialData → `RevertCurrentChanges` → `InitForms` (`FUN_140cdc280` ns, @0x13c3018, 0x504 REAL) → finish-load cell attach (below).

## 4. Form/cell loading + player spawn + first frame

### 4a. TESDataHandler completion (prerequisite for everything)
| Step | Symbol | Object | Status |
|---|---|---|---|
| `Main::InitTES(NiNode*)` | @0x143f288, 0xca0 | live TU `link/data_work9/src/f4blk_140d30000_7_o2.cpp` → `data_work9/obj/…7_o2.o` | GUARDED (recompiled) |
| └ PlayerCharacter factory call | `FUN_140d3e620` tramp @0x411a6e0 → real @0x1448b50, 0x210 | factory TU (140d3e620 ns) | **GUARDED OUT** — source :318 log-only "ctor hangs in Eden, skipped". Ctor real `PlayerCharacterC2` @0x1629a2c, 0x1248 (`boot/obj/f4blk_140e90000_7_f4.o`) hangs in Eden inside `ActorC2→TESObjectREFRC2` (playerchar_work + actorc2_work, bisect-proven; skip-alone unsafe). |
| └ `TESDataHandler::CompileFiles(bool)` | tramp `FUN_140116c20` @0x4116940 → real @0x281c28, 0x650 | `boot/obj/f4blk_140110000_6_f4_mbstarray.o` | REAL body, **GUARDED OUT** — InitTES source :332 `if (!handler \|\| !tes \|\| !form14) skip`. form14 = `GetFormByNumericID(0x14)` is null pre-CompileFiles (default forms are created *by* CompileFiles) ⇒ guard-out is permanent in live. |
| └ └ `GenerateDefaultObjects` → `InitializeDefaultForms` | tramp @0x412c048 → @0x277480, 0x37ac | 14010f010 TU | REAL body; unguarded Eden-proven crash: BGSExplosion primary vtable is **8-byte weak zero stub** @0xbe121c8 (`_ZTVN13f4m_1402ed14012BGSExplosionE`, size 8 in current ELF) ⇒ `SetFormID` vcall slot+0x200 = 0 ⇒ PC=0 at form 0x1f5 (compilefiles_work; strong-vtable fix exists only in `compilefiles_work/`, NOT integrated). Next: TESObjectACTI (0x1B) same disease. |
| └ └ `InitAllForms` | tramp @0x412c044 → `FUN_14011b070` @0x289758, 0xb80 | `boot/obj/f4blk_140110000_b_o2.o` | REAL body; form14-null deref at +0xa00 (`ldr x0,[x0]` no check, vcall+0x550) — 1-insn guard prepared in compilefiles_work, not integrated. Also `ProcessRegisteredObjects` tramp inside. |

Completion state today: file list queued (formload2 bridge, pending=7 plugins per note27) but **CompileFiles never runs ⇒ form tables empty ⇒ GetFormByNumericID(startQuest/cell) returns null ⇒ StartNewGame step 4/5 no-ops** (form null/type≠0x50 → only flags set).

### 4b. Cell/worldspace loading (REAL, unreachable)
- `TESWorldSpace::LoadCell(int,int)` real @0x3caf6e0, 0x474 (global TU; ns trampolines @0x412b570 etc.): GetCellFromKey → FindCellInFile → `TESObjectCELL` new/C1 → `TESDataHandler::LoadForm` → `LoadTempDataFromFile` → AssignPersistentRefs → PromoteLargeRefs. Exterior path: `ExteriorCellLoader::QueueCellLoad` @0x5fe728, 0x524 → `LoadCellData` @0x600dcc, 0x29c → `AttachLoadedCell` @0x6014e8 (all REAL, f4blk_14039* TUs).
- `TES::LoadCell(TESObjectCELL*)` @0x27d5c8, 0x358 (140113b30 TU, REAL): cell extra-data/attach sequence (13 trampolined subcalls).
- Interior: `TES::LoadInterior` via Main_InitStartCell path (below). `TESDataHandler::NewCell` reals @0x27c91c/@0x27b168.
- Dev-only start cell: `Main_InitStartCell` (`FUN_140d3f5c0`, PC 0x140d3f5c0) — weak **STUB** @0x43c9794 (0xc) in ELF; caller is WinMain init (f4blk_140d30000_6_o2.cpp:648, only when sStartingCell/sStartingWorld INI text present). Retail NEW GAME does **not** use it (quest-driven, §3a). Its callees include `world->LoadCell(ix,iy)` (:214) / `TES::LoadInterior` (:227) / `InitGridCells+AttachAllLand3D` (:240).

### 4c. Player spawn / positioning
NEW GAME: quest startup (§3a step 5) → player teleport into start cell (quest stage) — requires player object (BLOCKER 4) + quest form (BLOCKER 3).
CONTINUE/LOAD: `BGSSaveLoadGame::LoadGame` restores player ref/cell from save (§3c engine, REAL) — requires save file on SD save path (`CreateDirectoryA(psavesDirectory)`, ".fos" append) + forms (BLOCKER 3) + player singleton exists to receive state (BLOCKER 4).
`PlayerCharacter::RequestPositionPlayer` (trampolined; real bodies in 140e9* TUs) is the generic teleport used by quest/console paths — not directly in menu chain.

### 4d. First real 3D frame (main loop)
Loop: `FUN_140d36d50` @0x143eea8, 0x2c8 (REAL; live boot harness variant calls `f4vk_frame` @0xbcb80 per iter) → `Main::OnIdle` (decomp f4blk_140d30000_8_o2.cpp:551, PC 0x140d38e60):
- `FUN_140d38700(this)` = `Main::Swap` :746 → @0x14405d4, 0x854 (`boot/obj/f4blk_140d30000_8_o2.o`, live-patched TU with `m5_ptr_ok` guards, REAL/GUARDED).
  - **World branch** iff `DAT_145aa425c && player && player->vtable+0x460(player)!=0` (Get3D-present check): `DrawWorld_PreRender(0)` @0x1447850, 0x934 (140d3d590 TU; sets camera/sun/water/sky roots from TES+player, decomp f4blk_140d30000_d_f5.cpp:532) → `DrawWorld_And_UI(false)` @0x144725c, 0x388 (`boot/obj/f4blk_140d30000_c_f4.o`): `DrawWorld::Begin` tramp→real @0x381fe2c, 0x4bc → `Render_PreUI` tramp→real @0x3825e74, 0x34c (`boot/obj/f4blk_142850000_7_o2_mnipoint3.o`) → `NotifyDoneRendering` → UI BeginRender → `FUN_142857700/142857710` → `ScreenSpace_RenderMenus`+`EndRender`. Geometry submission proper is inside Begin/MainAccum (`DrawWorld::MainAccum` @0x3820d00 REAL) driven by loaded cell scenegraph + camera from PreRender.
  - **Menu branch** (else): `FUN_141b63170(3/4/5)` stages, `FUN_1420437b0(UI)` @0xca73c, 0x2d8 (REAL; process+render menus), `MoviePlayer::Update` @0x32ea510, `FUN_142043a80/af0`.
- `FUN_142043530(UI)` = `UI::AdvanceMenus` :760 (only if `!busy`): wrapper @0xc9b68, 0x584 (GUARDED, `f4_advbody_ptr_sane` checks) → `f4_real_ui_advancemenus_142043530` @0x2d008d8, 0x2d4 (REAL body: iterates menuStack, vtable AdvanceMovie per menu — this is where MainMenu::AdvanceMovie §2 runs each frame; depends on §1 view + §5.6 vtable). Render side: `FUN_142045cc0` wrapper @0xcc6d0 → `f4_real_ui_renderfunc_142045cc0` @0x2d033ac (GUARDED; known HW null-PC history in advance_work — partially-constructed menu functor).

## 5. Dependency-ordered checklist (what must work after the menu *object* exists)

1. **Movie view creation** — port/link `MovieDefImpl::CreateInstance` (+AS support via StateBag, `Movie::Advance`, minimal GFx HAL) replacing `ret` stub @0x41143d8; make `IMenu::DoAdvanceMovie` real. Verify: `LoadMovie` returns non-null Movie*, `DoAdvanceMovie(0)` advances ≥1 frame in Eden (HW: SWF pixels).
2. **SWF→native dispatch** — `FUN_1412a1020` + `StartMenuBase::Call` already REAL; needs (1) to ever fire. Verify in Eden by synthetic ExternalInterface call injecting userData=3.
3. **`Main::GetCanLoad` real body** — replace stub @0x447c4c8 with body gated on CompileFiles-complete state (form14/quest-form resolvable). Verify: AdvanceMovie consumes queue flags exactly once.
4. **CompileFiles completion** — integrate compilefiles_work fixes in order: strong BGSExplosion vtable (+ generic ZTV stubs or SetID nullsafe in defining object), TESObjectACTI SetID, InitAllForms form14 guard; remove form14 precondition from InitTES guard (keep handler/tes). Verify Eden: `FUN_140116c20 (real, returned)` + form14≠null + cell forms resolvable. HW stepwise per note27 bisect rule.
5. **PlayerCharacter ctor** — narrow the TESObjectREFRC2-internal hang (actorc2_work next step), then unguard `FUN_140d3e620` in InitTES. Verify Eden: factory ENTER/EXIT, `DAT_145aa4388≠0`, Swap world-branch predicate evaluable.
6. **`Main::DoBeforeNewOrLoad` real body** — link f4blk_140d30000_c_o2 TU body (PC 0x140d3c220) replacing stub copies @0x447c2f4/0x447ca50/0x447c9cc; audit its callees (PreloadForms→TESDataHandler, CastPermanentMagic→player). Verify on menu-hide path.
7. **Virtual dispatch audit** — regenerate/verify datablob MainMenu vtable @0x779e458 slots (AdvanceMovie, DoLoadGame+0xa8, Call+0x08): entries currently land at target+0xf0 (batch4 relocs). Verify AdvanceMovie-from-UI and DoLoadGame-from-AdvanceMovie dispatch to function *starts* in Eden.
8. **NEW GAME quest start** — with 3+4+5+6: `EnsureQuestStarted` on form type 0x50 succeeds, player teleported, `DAT_145aa425c=1`, menu hides. Verify Eden: quest started log + player parentCell set.
9. **CONTINUE/LOAD engine** — with a real `.fos` on SD: `QueueLoadGame` pending flag → `BGSSaveLoadManager::DoLoadGame` → `BGSSaveLoadGame::LoadGame` completes → `HideLoadingMenu`. (No save exists in current Eden fixture — CONTINUE will legitimately no-op with uiNumSaves=0.)
10. **First 3D submission** — Swap world branch taken, PreRender roots non-null (worldspace/sky/water), `DrawWorld::Begin→MainAccum` submits cell geometry (draws>UI-only baseline), `f4vk_frame` presents. Verify Eden frame counters draws/pkts jump vs menu-only frame (draws=2/pkts=17 baseline).

### First 5 concrete blockers (ranked)
1. **CreateInstance/Advance stub** (§1): no view, no SWF execution, type-confused Movie* — everything SWF-side is dead code until fixed. *(evidence: @0x41143d8 `ret`; blr @0c4051390 vtable+0xc8)*
2. **GetCanLoad stub-false** (§2): queue never consumed. *(evidence: @0x447c4c8 `mov w0,#0;ret`, bl @0x1cd5fac)*
3. **CompileFiles guarded out + weak default-form vtables** (§4a): no forms exist; naive unguard crashes PC=0 at BGSExplosion SetID. *(evidence: InitTES src :332; BGSExplosion vtable size-8 @0xbe121c8)*
4. **PlayerCharacter never built** (§4a): null player derefed by StartNewGame/DoBeforeNewOrLoad/Swap. *(evidence: InitTES src :318; actorc2_work TESObjectREFRC2 hang)*
5. **DoBeforeNewOrLoad missing** (§3a): preloads/difficulty/event never run on new/continue/hide. *(evidence: stub copies @0x447c2f4/0x447ca50/0x447c9cc; real symbol absent from ELF)*

Runner-up: datablob vtable mid-function entries (§3c/§5.7) and `StartMenuBase::DoLoadGame` trampoline mis-alias — both bite only after 1–5.

## 6. Code-change decision

No guard implemented: the only trivial candidate (strong `GetCanLoad` returning form14-state) is **not Eden-provable** — AdvanceMovie is unreachable until §5.1 (view) exists, so an Eden run cannot distinguish correct from harmful. Recommended patch when 1–4 land: strong def of `_ZN13f4m_1412a0e204Main10GetCanLoadEv` returning `DAT_1458cf080 && TESForm::GetFormByNumericID(0x14)!=nullptr` (mirrors InitTES gate), linked before thunks obj. Do not ship a `return 1` variant: StartNewGame derefs player+0xe02 and calls quest-start on possibly-null forms.

## 7. HW-risk summary
- Eden page0/low-address tolerance masks null derefs (player+0xe02, DAT_143808a00 sscanf_s, bogus Movie*) that fault on HW (note27 integ35–40 pattern). Every "REAL" above that derefs a singleton (DAT_1458cf080 TESDataHandler, DAT_145aa4288 TES, DAT_145aa4388 player, DAT_1459da208/DAT_145a735c8 save managers, DAT_145a73360 BGSSaveLoadGame) needs HW stepwise validation.
- Weak 8-byte ZTV stubs are systemic (6367 in boot_stubs.s): any ctor→virtual-call on default forms/cells/menus can PC=0 on HW even if Eden survives via expanded/relocated copies.
- Trampoline mis-aliases exist (DoLoadGame signature mismatch): never trust a trampoline whose target signature ≠ caller expectation without objdump confirmation (done above for this chain).
