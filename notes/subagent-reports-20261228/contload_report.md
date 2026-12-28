# contload_work — Continue / LoadGame chain (empty-save + synthetic-save)

Date: 2026-12-28. Eden-first/static, NO Switch contact. No live edits.
Work dir: `build-local/contload_work/` (evidence in `evidence/`; variant in `link/` = REAL
copies of current live `build-local/boot/link` (rsync -aL, excludes listed in §7), patched
by `patch_build_contload.py`; guard TU `contload_guard.cpp`).
ELF basis: `build-local/boot/f4boot.elf` sha256 `8f2c7423…a6fc26` (dump-time build).
⚠ Errata: live was rebuilt by a parallel session during this task (sha `3bf493be…` at
final check). Re-verified chain symbols there: identical sizes/status, addresses shifted
(e.g. ContinueLastSavedGame 0x1d08850/0x198, QueueLoadGame body 0x1d095cc/0xb0,
FUN_1412a2330 0x1cdcc6c/0xb4, DoLoadGame 0x13dd4b4/0x83c, LoadGame 0x3d8328c/0xf54,
DeleteSaveGameList 0x13e0d6c/0x44, GetCanLoad W-stub). §1 addresses are dump-time;
re-derive by symbol name against current live before citing.
nm dump: `evidence/nm_all_current.txt`
(1,461,155 syms); objdump: `evidence/objdump_chain.txt`, `evidence/objdump_chain2.txt`.
Heavy cmds via `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet
--unit=<unique> -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600%`.
Status key: REAL = full T body with size · TRAMP = 4B `b` to real · GUARDED = real behind
wrapper/guard · STUB = weak `mov w0,#0;fmov d0,xzr;ret` · SKIPPED = real body linked but
boot never calls its creator.

## 0. Headline (empty-save Continue)

With an empty saves directory the intended retail flow is already graceful in the real
bodies — `ContinueLastSavedGame` returns `false` when `iSaveGameCount(+0x24)==0`, and the
`FUN_1412a2330` failure path leaves the menu up. It is unreachable/unsafe in the current
link for five independent reasons (§3), of which the first is mechanical: the only
`BGSSaveLoadManager` singleton is never created (`Create`/FUN_140cec960 skipped in headless
boot), so every `*DAT_145a735c8` deref in the chain is a null deref that Eden page-0
tolerance masks and HW will fault. Four narrow null guards (G1–G4, §4) make the empty-save
path provably graceful in Eden; the remaining blockers (GetCanLoad stub, Create thread,
PlayerCharacter, InitForms/global-data ranges) are not guardable without changing semantics.

## 1. Chain map (current ELF, symbol-by-symbol)

| # | Step | Symbol (current addr/size) | Defining object | Status |
|---|---|---|---|---|
| 0a | SWF `ContinueGame` confirm sets `bQueueContinueGame(this+630)=true`, `ShowLoading(true)` | `FUN_1412a1020` dispatch @0x1cd9c28, 0xeac | `f4blk_1412a0000_1_f4.o` | REAL (needs Movie view; CreateInstance now REAL @0xdfb90/0xe0220 in swf3 port, DoAdvanceMovie still STUB — cellload_work §1 largely unchanged) |
| 0b | Per-frame consume: `bl GetCanLoad; if 0 skip` then `iQueuedLoadIndex/blr vtable+0xa8`, `bQueueStartNewGame`, `bQueueContinueGame -> bl MainMenu::ContinueLastSavedGame tramp @0x41a8400` | `MainMenu::AdvanceMovie` @0x1cd95a8, 0x380 | `f4blk_1412a0000_0_o2.o` | REAL body; **GetCanLoad STUB** (below) |
| 0c | `Main::GetCanLoad()` | `_ZN13f4m_1412a0e204Main10GetCanLoadEv` W @0x44802c8 `mov w0,#0;ret` | xc_skip weak thunks | **STUB** — queued continue/new/load never consumed via AdvanceMovie |
| 1 | Menu handler `MainMenu::ContinueLastSavedGame` = `FUN_1412a2330(this)`: `this+628=1; r=FUN_1412bcb90(*DAT_1459da208); if r {exitCond(+560)=2; FUN_140d0cdc0; FUN_140d3c220->STUB; *DAT_145aa425c=1} else {FUN_14204c150; FUN_14204b970; FUN_14204f7c0->STUB; FUN_1412bc190->ResetSaveList}` | @0x1cdcd9c, 0xb4; tramp @0x41a8400 `b 0x1cdcd9c` | `f4blk_1412a0000_2_o2.o` | REAL (failure-path callees: FUN_14204c150 @0x2d107c4 REAL, FUN_14204b970 @0x2d0f580 REAL, FUN_14204f7c0 W @0x4480808 STUB-harmless, ResetSaveList REAL) |
| 2 | `UISaveLoadManager::ContinueLastSavedGame()`: `mgr=*DAT_145a735c8; if mgr[+36]==0 return false; if !mgr[+32] BuildSaveGameList(mgr,mgr[+216]); e=mgrdata8[mgrsize24-1]; if !e\|\|corrupt/needsSync CreateOKMessage else QueueLoadGame(e),true` | @0x1d08980, 0x198; tramp @0x41a852c | `f4blk_1412b0000_c_o2.o` | REAL, **unguarded null mgr** at `ldr w0,[x0,#36]` |
| 2a | `BGSSaveLoadManager::BuildSaveGameList(u64)`: clear-if-built, `CreateDirectoryA(saves)`, `FindFirstFileA(*.fos)`, per-file `SavefileMetadata::FillDataFromFileName` + filter -> `AddSaveGame` (increments `[mgr,#36]` after `InsertSorted`, objdump @0x13e4a64) | real @0x13ded84, 0x6e8; tramp @0x41a92f8 | `f4blk_140ce0000_e_f4_mbsfixedstring.o` | REAL; empty dir -> count stays 0, built=true |
| 2b | `BGSSaveLoadFileEntry::IsCorrupt` tramp @0x41a9300 -> `FUN_140cdad50` @0x13c4d48; `GetNeedsSync` tramp @0x422cc18 -> `FUN_140cdaa90` @0x13c49b4 | tramps | callsite trampolines / `f4blk_140cda*` | REAL targets (entry lazy flags +100/+101/+102 set by LoadData) |
| 2c | `MessageMenuManager::CreateOKMessage` (null/corrupt entry branches) | real @0x1cf044c, 0x68 -> `FUN_1412ad190` | `f4blk_1412ada0000_1_o2.o` | REAL; `this=*DAT_1458d0ae8` (isvc step19 assigns in Eden boot) — null only if isvc steps skipped |
| 3 | `UISaveLoadManager::QueueLoadGame(entry)` body `FUN_1412bd0b0(this,entry)`: if !entry ret; `FUN_140cdad80(entry)` (LoadData lazy parse); floats `[e,#60/#64]`; `id=FUN_140cdaa30(e)` (`[e,#56]`, -1 -> LoadData); globals `DAT_145adbe00/04/08`; `mgr=*DAT; [mgr,#64]\|=0x40; [mgr,#72]=entry` | @0x1d096fc, 0xb0; tramp @0x41a92f4 | `f4blk_1412b0000_d_o2.o` | REAL, **unguarded null mgr** at `[x0,#64]` |
| 4 | Pending consume (OnIdle): `FUN_140cf14c0(*DAT_145a735c8)` = `UpdateQueuedTasks`: gates `uiQueuedTasks!=0`, `!DAT_1458d08b3`, `!SysUtil.activeOperation(+592)`, `FUN_14292c1c0(sysUtil)` (blr vtable+0x98, REAL @0x397072c 0x30); bit 0x40 && `[this,#72]` -> `Entry::LoadGame` tramp @0x417d964 -> `FUN_140cda990` @0x13c484c, 0x5c: `DoLoadGame(mgr, [e,#0]name, [e,#96]device, 0, 1, 0)` via tramp @0x417ca3c; then `[this,#72]=0`, clear tasks | UpdateQueuedTasks @0x13e31b8, 0x348 | `f4blk_140cf0000_1_f4_mbsfixedstring.o` | REAL, **unguarded null this** at first `ldr [x0,#64]`; OnIdle reaches it via defsym alias `_ZN13f4m_140d38e6013FUN_140cf14c0EPv` (renderer_defsyms.txt:219) |
| 5 | `BGSSaveLoadManager::DoLoadGame(name,dev,stats,checkMods,ignoreMissing)`: `pfile=[this,#304]`; build `savesDir+name(+.fos)`, `CreateDirectoryA`, `FUN_140cda5d0` CreateFileA -> if null skip to `result=false` (graceful missing file); `FUN_140cda490(pfile)` check; `FUN_140cf2c00(this,pfile,true)`; `FUN_140cde9f0` tramp @0x417d72c -> `BGSSaveLoadGame::LoadGame` | @0x13dd5e4, 0x83c | `f4blk_140ce0000_d_f4.o` | REAL; entry path passes checkMods=0/ignoreMissing=1 so mod-check branch skipped; `apFileName==NULL && pSaveLoadFile==NULL` leaves stack name uninitialized (objdump @0x13dd658) |
| 6 | `BGSSaveLoadGame::LoadGame(file,ignoreMissing,missingFiles)`: `TES->SetMenuLoadThreadPrefs`, minorVer+version string, `LoadPluginList` (tramp @0x4221b50 -> @0x13ca2e8 REAL: u8 count, strings, missing->false), `StartLoadGame` (tramp @0x422261c -> `FUN_140cf2060` @0x13e4d50), `IOManager->Pause`, FormIDMap/WorldspaceMap/History loads, `LoadGlobalData(table1)`, per-form `LoadHeader/CheckInitialData/Revert`, `RevertCurrentChanges`, table2, per-form `LoadDataFromFile/LoadInitialData/LoadGame`, `InitGlobalDataRange(0,0xc)/(0x64,0x76)`, `InitForms(true)` (tramp @0x4221b70 -> @0x13c6868, 0x504 REAL), ranges, table3, `MultiCellVis->Update` | @0x3d8479c, 0xf54 | `f4g_140cde9f0.o` (global TU) | REAL; derefs TES/handler/IOManager/ShadowScene/TaskQueue/MultiCellVis singletons with no null checks |
| 7 | Failure-path cleanup: `UISaveLoadManager::ResetSaveList`: `DeleteSaveGameList(*DAT)` then zero this+72/+80/+89 | @0x1d07ffc, 0x4c | `f4blk_1412b0000_c_o2.o` | REAL; callee below unguarded |
| 7a | `BGSSaveLoadManager::DeleteSaveGameList` `FUN_140cef340`: `FUN_140cf4f10(arg+8,1); [arg+0x20]=0; [arg+0x24]=0` | @0x13e0e9c, 0x44; tramp @0x41a9274 | `f4blk_140ce0000_f_o2.o` | REAL, **unguarded null arg** writes null+0x20/+0x24 |
| — | `Main::DoBeforeNewOrLoad` (success path only) | W copies @0x44800f4/@0x466f934 `mov w0,#0;ret`; handler calls @0x44807cc W | xc_skip | **STUB** (harmless no-op here; preloads never run — cellload blocker 5) |
| — | `BGSSaveLoadManager::Create` (FUN_140cec960): alloc manager, ctor (thread init `SaveLoadTasksThread.Initialize`), `bHasSaveData` sysutil probe | body REAL in `f4blk_140ce0000_c_f4.o` (FUN_140cec960 ns) | — | **SKIPPED**: boot src `f4blk_140d30000_6_o2.cpp:743` "[headless] skip 140cec960 BGSSaveLoadManager threads" — `*DAT_145a735c8` stays NULL for the whole boot |
| — | Singletons the chain needs | `DAT_1459da208` UISaveLoadManager: isvc step26 safe-zeroed storage (non-null); `DAT_1458d0ae8` MessageMenuManager: isvc step19; `*DAT_145a73360` BGSSaveLoadGame instance (DoLoadGame arg): creator FUN_140cdbc60 tramp @0x4221b60 — assignment site unverified in headless boot (`[IGDT] GD DAT_145a73360 NULL` log exists in _e_o2 src :880) | — | mixed |

## 2. Empty-save startup state (why Eden PASS today hides blockers)

- Eden boot passes because nothing in the headless flow calls Continue (no SWF click;
  AdvanceMovie's GetCanLoad stub returns 0 so queue flags are never consumed).
- Empirically in the variant Eden run (§5): at swf3-probe time `*DAT_145a735c8 == 0` and
  `*DAT_1459da208 == 0` (probe runs before the isvc step26 assignment in boot order; by
  menu time step26 has assigned the UISaveLoadManager storage). The G3 UpdateQueuedTasks
  log appeared exactly once (the probe's direct null call), so the linked OnIdle either
  guards the call or does not reach it in this boot — G3 is probe-proven, not naturally
  exercised. The handler probe with `ui==0` also returned cleanly in Eden because
  `ResetSaveList`'s tail writes `[0+72/+80/+89]` into Eden's writable page 0 — on HW that
  sub-case faults if `*DAT_1459da208` is still null at menu time (verify the existing
  `[isvc] 26 ok` boot line on HW; G4 guards only the manager arg, not this-tail).
- On HW all reads/writes at NULL+0x20..+0x48 fault immediately.

## 3. First 5 blockers — Continue with NO save present (empty saves dir)

Ranked by dependency order on the direct handler path
(`FUN_1412a2330 -> ContinueLastSavedGame -> failure -> ResetSaveList`), which is also the
path AdvanceMovie would take once GetCanLoad is real:

1. **BGSSaveLoadManager never created** (`*DAT_145a735c8 == NULL`, Create skipped).
   `ContinueLastSavedGame` faults at `ldr w0,[x0,#36]` before the empty-count gate can
   return false. Evidence: boot src :743 skip; objdump @0x1d08998 `ldr x0,[DAT]; ldr w0,[x0,#36]`.
   Guard: G1 (return false before real body). Full fix = unskip Create (thread init) — out of scope.
2. **DeleteSaveGameList(NULL) on the failure path.** Even with G1 returning false,
   `FUN_1412a2330` failure tail calls `ResetSaveList -> FUN_140cef340(NULL)` which writes
   `NULL+0x20/+0x24` (and clears a bogus array at NULL+8). Evidence: decomp
   f4blk_140ce0000_f_o2.cpp:68; objdump ResetSaveList @0x1d08010. Guard: G4.
3. **GetCanLoad stub-false blocks the SWF path entirely.** `bQueueContinueGame` set by the
   SWF confirm is never consumed (`bl 0x44802c8` @0x1cd97fc returns 0), so a user Continue
   click does nothing and the flag stays stuck. Not a crash; no guard applied (a `return 1`
   patch would also unleash StartNewGame/load-panel paths whose prerequisites — player,
   forms — are not ready; cellload_work §6 reasoning still holds). HW fix belongs with the
   Movie-view/GetCanLoad real-body work, gated on CompileFiles-complete state.
4. **UpdateQueuedTasks(NULL) every OnIdle frame.** Pending-flag consumer derefs `this`
   before its `uiQueuedTasks==0` early-out. Irrelevant to the no-save Continue itself
   (no pending bit ever set), but it is the same null-manager fault class on the same
   frame loop the menu runs in. Guard: G3 (capped log).
5. **QueueLoadGame(NULL-mgr) latent.** Only reachable after Continue succeeds (needs a
   valid entry), so not a no-save blocker; guarded anyway (G2) because its `[mgr,#64]`
   deref is the next fault in line the moment a save exists. The built-list stale-count
   sub-case (`count>0 && built && (!data||iSize==0)` indexing `data[iSize-1]`) is covered
   by G1's built-only check; the `!built` case is left to the real `BuildSaveGameList`
   (which resets count when clearing a previously-built list and increments count per
   `AddSaveGame` — objdump @0x13e4a68 — so count/iSize divergence requires list corruption
   outside this chain).

Runner-up (not blockers for empty-save): `CreateOKMessage` on `*DAT_1458d0ae8` (isvc step19
assigns it in Eden; verify on HW step), `FUN_14204c150/b970` lazy UI string init in the
failure tail (both REAL and exercised by OnIdle in PASS boot), `DoBeforeNewOrLoad` STUB
(success path only).

## 4. Guards implemented (variant + live-ready diff)

All four are wrapper-definition + defobj-rename (cf2_guards pattern), no live-source edits.
Guard TU: `contload_guard.cpp` (copy to `link/contload_guard.cpp` for live).
Logs capped; UpdateQueuedTasks cap = 3 (per-frame caller).

- **G1** `UISaveLoadManager::ContinueLastSavedGame` (`_ZN13f4m_1412bcb9017UISaveLoadManager21ContinueLastSavedGameEv`):
  mgr NULL -> log + `return false`; built && count>0 && (!data||iSize==0) -> log + false; else real.
- **G2** QueueLoadGame body `FUN_1412bd0b0`: entry NULL -> silent return (matches real);
  mgr NULL -> log + return; else real.
- **G3** `BGSSaveLoadManager::UpdateQueuedTasks`: this NULL -> log (cap 3) + return; else real.
- **G4** `DeleteSaveGameList` `FUN_140cef340`: arg NULL -> log + return 0; else real.
  Implemented via `-Wl,--wrap=_ZN13f4m_140cef34013FUN_140cef340Em` +
  `__wrap__ZN13f4m_140cef34013FUN_140cef340Em` in the guard TU (cf2 FUN_140e99470 pattern):
  a plain mangled-name definition loses `--allow-multiple-definition` first-wins to a
  second TU copy of the body (variant build3 ELF had the loser at @0x4116ed0 calling the
  stub ClearArray; G4 log absent in Eden run1). With `--wrap`, run2 logs G4 both for the
  direct probe call and via handler->ResetSaveList. Delegation target remains the renamed
  `_f_o2` copy (`f4_real_deletesavelist_140cef340`).

Exact live diff: §6 (build.sh hunks + new file). Variant-only: swf3 probe direct calls
(`patch_probe.py`, §5) — do NOT apply to live.

## 5. Eden evidence (variant)

Build: `bash build-local/contload_work/link/build.sh --link-only` under flock+systemd
(unit contload_build4) -> `link rc=0`, `BUILD OK`, `link/f4boot.elf|nro` produced
(build1 failed on probe `extern "C"`-in-function syntax, build2 on a datablob `.o` missed
by the rsync copy while live was relinking — both fixed, logs in `build_variant*.log`).
Guard symbols in variant ELF (`evidence/nm_variant_guards.txt`): renamed reals
`f4_real_continue_1412bcb90` @0x1d08a70 (0x198), `f4_real_queueload_1412bd0b0` @0x1d097ec
(0xb0), `f4_real_updatequeued_140cf14c0` @0x13e32a8 (0x348),
`f4_real_deletesavelist_140cef340` @0x13e0f8c (0x44); guard entries at the mangled names.

Eden run2 (`contload_probe2`, 60s, isolated sdmc): **STATUS PASS**, ok=true, 13/13 markers
(M1–M6), `exception_count=0`, `app_clean_exit=true` (`evidence/eden_probe2_result.json`;
all run logs <50MB, none deleted). Probe lines (`evidence/eden_contload_lines.txt`), boot.log L2180-2193:
```
[CONTLOAD] probe entry mgr=0x0 ui=0x0
[CONTLOAD] ContinueLastSavedGame: BGSSaveLoadManager null (Create skipped), no-save graceful (mgr=0x0 arg=0x0) -> graceful no-op
[CONTLOAD] ContinueLastSavedGame(ui) -> 0
[CONTLOAD] QueueLoadGame: BGSSaveLoadManager null, pending load dropped (mgr=0x0 arg=0x8d73d900) -> graceful no-op
[CONTLOAD] QueueLoadGame(ui,fake_entry) returned (null-mgr guard)
[CONTLOAD] UpdateQueuedTasks: this null (OnIdle, manager Create skipped) (mgr=0x0 arg=0x0) -> graceful no-op
[CONTLOAD] UpdateQueuedTasks(null) returned
[CONTLOAD] DeleteSaveGameList: arg null (ResetSaveList on no-save Continue failure path) (mgr=0x0 arg=0x0) -> graceful no-op
[CONTLOAD] DeleteSaveGameList(null) -> 0
[CONTLOAD] calling FUN_1412a2330 handler (no-save failure path) ...
[CONTLOAD] ContinueLastSavedGame: BGSSaveLoadManager null (Create skipped), no-save graceful (mgr=0x0 arg=0x0) -> graceful no-op
[CONTLOAD] DeleteSaveGameList: arg null (ResetSaveList on no-save Continue failure path) (mgr=0x0 arg=0x0) -> graceful no-op
[CONTLOAD] FUN_1412a2330 returned, fake_menu+628=1 +560=0
[CONTLOAD] probe done
```
`fake_menu+560` (exitCond) stays 0 = handler took the failure path and returned to menu,
exactly the desired empty-save behavior. Run1 (pre-wrap G4) also PASSed with G1–G3 logs;
G4 absent there (duplicate-definition loss, see §4) — superseded by run2.

## 6. Synthetic minimal save — constructible?

Byte layout (§7 generator `make_min_save.py`): minorVer u8, version string, plugin buffer
(count 0 -> `LoadPluginList` success with zero missing), 100-byte `SaveGameFormInfo` with
all table offsets -> zero pad @0x400 and all counts 0, zero pad for FormIDMap/History loads.
Two framings are unverified (`LoadGameStringFromFile`, `BGSLoadGameBuffer::Load` size
prefix), and end-to-end load is blocked before file parsing by blockers 1 (no manager —
`BuildSaveGameList` scan, `QueueLoadGame`, `DoLoadGame(this)` all need it), the
`LoadData` header parse (`FUN_140cdad80` opens the file through the sysutil file object and
fills entry fields; a fabricated name-only entry is not sufficient), and after a
hypothetical successful parse by `InitGlobalDataRange` handler singletons,
`DAT_145a73360` (BGSSaveLoadGame instance) assignment, and PlayerCharacter never built
(InitTES still log-skips FUN_140d3e620) so no cell attach/first frame can follow.
Verdict: **not Eden-constructible today**; generator stands as layout evidence.
First HW/Eden experiments when prerequisites land are listed in §8.

## 7. Exact live diff (NOT applied to live in this task)

New file `build-local/boot/link/contload_guard.cpp` = `contload_work/contload_guard.cpp` verbatim.
`build-local/boot/link/build.sh` hunks (identical to `patch_build_contload.py`):
1. after cf2_guards compile line: compile contload_guard.o + 4 objcopy renames
   (Continue `_c_o2.o`->`f4_real_continue_1412bcb90`, Queue `_d_o2.o`->`f4_real_queueload_1412bd0b0`,
   UpdateQueuedTasks `_1_f4_mbsfixedstring.o`->`f4_real_updatequeued_140cf14c0`,
   DeleteSaveGameList `_f_o2.o`->`f4_real_deletesavelist_140cef340`).
2. repl dict += 4 contload overrides (same file names as in patch script).
3. LINK_OBJS += `"$here/contload_guard.o"` after cf2_guards.o.
4. LDFLAGS += `-Wl,--wrap=_ZN13f4m_140cef34013FUN_140cef340Em` after the
   `--wrap=FUN_140e99470` line (G4, see §4).
Rollback: remove those lines + contload_guard.cpp; restore original obj_list entries.
Patch script verified against a fresh copy of current live build.sh (applies cleanly,
11 contload lines).

## 8. HW steps (when Switch reachable; no contact made here)

1. Integrate §7 into live, rebuild live (`bash build-local/boot/link/build.sh`), Eden PASS on
   the exact live NRO first (same markers as §5).
2. Copy `link/f4boot.nro` -> HDBACKUP/boot/, `link/f4boot.elf` -> boot/ (note27 gotcha).
   Keep `vk_init_eager`/`job_threads_coop` OFF on SD; do not raise `f4boot_loop_n`.
3. Boot with EMPTY saves dir. Expect in `sd:/switch/F4/boot.log`:
   `[CONTLOAD] ContinueLastSavedGame: BGSSaveLoadManager null … -> graceful no-op` (if the
   handler path is ever driven), `[CONTLOAD] DeleteSaveGameList: arg null …` on the failure
   tail, at most 3x UpdateQueuedTasks lines; menu return, no fault.
4. Only then step toward real saves: unskip Create (thread), place a REAL `.fos` (retail
   save) rather than the synthetic file, verify BuildSaveGameList count>0 log points, then
   LoadGame range-by-range. Do not ship a GetCanLoad `return 1` with this diff.

## 9. Files / reproduce

- `contload_guard.cpp` (live-ready guard TU, synced copy in `link/contload_guard.cpp`)
- `patch_build_contload.py` (build.sh hunks 1–4), `patch_probe.py` (variant-only swf3 probe)
- `make_min_save.py` + `evidence/Save0.fos` (synthetic layout evidence, §6)
- `nm_current.sh`, `objdump_chain.sh`, `objdump_chain2.sh`, `evidence/nm_all_current.txt`,
  `evidence/nm_chain_grep.txt`, `evidence/objdump_chain*.txt`, `evidence/nm_variant_guards.txt`,
  `evidence/eden_contload_lines.txt`, `evidence/eden_probe2_result.json`
- `build_variant{1..4}.log`, `eden_probe{1,2}.log`, variant outputs `link/f4boot.elf|nro`
- Reproduce build+Eden:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=contload_buildX -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% bash -lc 'bash build-local/contload_work/link/build.sh --link-only'`
  then same wrapper around `bash tools-local/eden_preflight.sh --nro build-local/contload_work/link/f4boot.nro --name contload_probeN --secs 60`
