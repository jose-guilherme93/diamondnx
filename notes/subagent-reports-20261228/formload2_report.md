# formload2_work report (Eden-first, no Switch contact)

Date: 2026-12-28
Work dir: `build-local/formload2_work/` (COPY only). No `f4_decomp/` or `megaton/` edits. No `_6/_7` data_work9 recompiles.

## Goal
Explain why live bridge-only staged formload recorded 7 plugins in Eden but only `Fallout4.esm` (pending=1) on HW, and extend the bridge (objcopy-renames on prebuilt objects only) so all 7 ESMs are recorded and parsed after frame 1 in Eden variant. Prove Eden PASS 13/13 with pending=7 evidence.

## Live state inspected (read-only)
- `build-local/boot/link/formload_bridge.cpp`: wraps `FUN_140130e60` (TES4/HEDR parse, `f4m_14012e4a0`) via objcopy rename in `bsfile_tes.o` (`bsfile_tes.formloadwrap.o`); defers `.esm` names seen by the parse wrapper; strong `FUN_140132020` (C symbol, SetChecked semantics) also defers; `f4_formload_process_deferred()` reparses queued items after frame 1.
- `build-local/boot/link/build.sh`: already compiles/links formload bridge and installs bsfile_tes wrap; no FAI/BuildFileList hooks.
- `build-local/arm64-port/renderer/f4_vk_renderer.cpp:1552`: calls `f4_formload_process_deferred("[formload][after-frame1]")` on first frame.

## Code-path trace (why only base ESM can hit wrapper on HW)

Parse entry point (the only one wrapped): `TESFile::OpenTES` (`f4blk_140120000_e_f5.cpp`) calls `FUN_140130e60(this,getform)`. The TESFile ctor (`f4blk_140120000_d_f4.cpp`) calls `OpenTES(...)` then closes. So **every TESFile constructed through the normal ctor goes through FUN_140130e60** and is visible to the wrapper.

Where TESFiles are constructed / registered:
1. `TESDataHandler::FindAndInsertFiles` (`f4blk_140110000_6_o2.cpp`, prebuilt `f4blk_140110000_6_o2.o`): scans a directory (`BSSystemDir`), accepts entries with attributes matching `FILE_ATTRIBUTE_ARCHIVE|NORMAL|SPARSE_FILE` (0x2A0) and extension `.es[mpl]`, skips size==0 or already in list (`GetListFile`), then `new TESFile(dir,name,...)` (ctor -> OpenTES -> FUN_140130e60) + `CloseTES(false)` + `InsertFile`. **This is the discovery path.**
2. `TESDataHandler::BuildFileList` (`f4blk_140110000_5_f4.o`, prebuilt): calls `FindAndInsertFiles(pPath)` (DATA\), then iterates `BSGameDataSystemUtility::QInstance().DLCPackages` (for each: if found in list CloseTES+SetChecked(true) [no OpenTES]; if NOT found constructs `new TESFile` -> OpenTES -> wrapper, then SetChecked+AddTail), then scans mods dir via `FindAndInsertFiles`, validates files exist, then calls `SortAndLoadPluginsFromPluginsFile(true)`, closes all, notifies.
3. `TESDataHandler::SortAndLoadPluginsFromPluginsFile` (`f4blk_140110000_7_o2.o`, prebuilt, decomp `f4_decomp/src/f4staging/f4blk_140110000_7_o2.cpp`): **sort-only when called with `true`**. It does NOT call OpenTES/FUN_140130e60. It calls `FUN_140132020` (SetChecked) only in `!abSortOnly` branches; with `abSortOnly==true` (BuildFileList passes true) it never SetChecks, only sorts/builds load order. Therefore it cannot be the missing parse path.
4. `Main::InitTES` plugin scan (`f4blk_140d30000_7_o2.cpp`): only looks up names in handler list and sets `found=true` (form loading deferred) — no parse.

Why HW saw only Fallout4.esm (pending=1): the wrapper only records `.esm` files whose TESFile header is parsed via FUN_140130e60. That means only Fallout4.esm was constructed/opened. Given (1)-(3), the only plausible causes are:
- **DLC ESM files not present / not discovered in the scanned DATA dir on HW** (FindAndInsertFiles never created their TESFiles). Fallout4.esm was present and passed the attribute+extension+size checks; DLCs either absent from that directory, or not matching the scan (name/path/attribute filter). The DLCPackages fallback also did not create them (not populated, or pointed to missing paths).
- Not caused by SortAndLoadPlugins (sort-only, no parse/SetChecked in this mode).
- Not caused by the wrapper missing a C++ SetChecked method: BuildFileList's DLC "found in list" case calls C++ `TESFile::SetChecked` (no OpenTES) but that case only applies to files already created by FindAndInsertFiles (already parsed).

So the HW symptom is consistent with "only Fallout4.esm exists/passes discovery on the HW DATA scan path", not with a missed parse hook. The new wrappers make this diagnosable on HW (see logs to collect).

## Extension (bridge-only, objcopy renames, no _6/_7 recompile)

Changed `formload_bridge.cpp` (variant copy):
- Added `f4_formload_queue_handler_esms()` (queue-only scan of handler file list at `manager+0xfb0`, dedup; does NOT load-now) + cached `g_handler`.
- `process_deferred()` now does a last-chance queue-scan before processing (if handler known), then reparses all pending.
- Added objcopy-rename wrappers (prebuilt objects, no recompile):
  - `FindAndInsertFiles` (`_ZN13f4m_14011602014TESDataHandler18FindAndInsertFilesEPKc`, in `f4blk_140110000_6_o2.o`) -> wrapper calls real then queue-scans handler list. Catches DLCs discovered by directory scan (main DATA and mods dir).
  - `BuildFileList` (`_ZN13f4m_14011599014TESDataHandler13BuildFileListEPKc`, in `f4blk_140110000_5_f4.o`) -> wrapper calls real then queue-scans. Catches DLCs present after full BuildFileList (including DLCPackages path).

Build wiring (variant `build_variant.sh`, generated from live build.sh): objcopy renames for 5_f4/6_o2 producing `*.formloadwrap.o`, repl map points to them, compiles our `src/formload_bridge.cpp`. No recompilation of `f4blk_140d30000_6_o2` or `f4blk_140d30000_7_o2`.

## Eden proof (PASS 13/13, pending=7, all parsed after frame 1)

Command (heavy lock/limits):
`flock -w 600 /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=formload2-pf-* -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash tools-local/eden_preflight.sh --name formload2 --secs 90 --full-init 1 --all-ctors 1 --profile baseline build-local/formload2_work/out/f4boot.nro`

Result: **PASS 13/13** (`formload2.result.json`), `eden_rc=124 timeout=True app_clean_exit=True exceptions/fatal/unhandled: none`, last marker `M6 canonical return 0 (single fsdev mount)`.

Log evidence (`/tmp/opencode/eden_preflight/runs/formload2.boot.log`):
- `1082 [formload][BFL-wrap] ENTER handler=0x8ad9e210 dir=DATA\`
- `1086 [formload][FAI-wrap] ENTER handler=0x8ad9e210 dir=DATA\` (real FAI runs inside BFL)
- parse-wrapper defers during FAI ctor/OpenTES: `Fallout4.esm` pending=1, then DLCCoast/DLCNukaWorld/DLCRobot/DLCworkshop02/03/01 => **pending=7** (lines 1109-1215)
- `FAI-wrap-scan` after main DATA scan: `seen=7 esm_queued_or_present=7 pending=7` (nodes list all 7 with sizes/flags)
- mods-dir FAI-wrap scan confirms same 7 (pending=7)
- `BFL-wrap EXIT ... ret=1; queue-scan` confirms pending=7
- after frame 1: `[formload][after-frame1] PROCESS-DEFERRED begin pending=7 handler=0x8ad9e210`
- reparsed all 7: Fallout4.esm recordCount=1741622, DLCCoast 320320, DLCNukaWorld 282868, DLCRobot 50532, DLCworkshop02 1759, DLCworkshop03 12749, DLCworkshop01 1528
- `1577 [formload][after-frame1] PROCESS-DEFERRED done ok=7/7`

Notes: the after-frame1 pre-scan saw `seen=0` because the handler file list was empty at that point (BuildFileList closes/sorts later) — harmless because the FAI/BFL wraps already queued during BuildFileList when the list was populated. The wrapper also double-defers harmlessly (dedup + "DROPPED (queue already processed)" after done).

## Exact live diff
- `build-local/formload2_work/live_bridge.diff` — formload_bridge.cpp (adds queue-scan helper, g_handler, pre-scan in process_deferred, FAI/BuildFileList objcopy wrappers).
- `build-local/formload2_work/live_buildsh.diff` — build.sh (adds objcopy renames for 5_f4/6_o2 and points repl to renamed `.formloadwrap.o`).

Apply (manual, since build-local/boot/link is a symlink outside repo in this setup): copy `src/formload_bridge.cpp` over `build-local/boot/link/formload_bridge.cpp` and apply the two hunks from `live_buildsh.diff` to `build-local/boot/link/build.sh`. Then rebuild.

## HW steps (NO Switch contact performed)
1. Rebuild live with the diff applied: `source notes/env.sh && flock -w 600 /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=build-$(date +%s) -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash build-local/boot/link/build.sh --link-only`.
2. Eden gate: `flock -w 600 /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=pf-$(date +%s) -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash tools-local/eden_preflight.sh --name formload2live --secs 90 --full-init 1 --all-ctors 1 --profile baseline build-local/boot/f4boot.nro` (expect PASS 13/13, pending=7, ok=7/7).
3. Package NSP (exefs = `main`+`main.npdm` only; no `main.nro`). Install via DBI (storage5). Keep `vk_init_eager` and `job_threads_coop` flags as before.
4. On HW read `/switch/f4data/boot.log` and confirm:
   - `[formload][FAI-wrap-scan] ... seen=N esm_queued_or_present=N pending=N` (shows which ESMs FAI actually found on HW)
   - `[formload][BFL-wrap-scan] ... pending=N`
   - `[formload][after-frame1] PROCESS-DEFERRED begin pending=N ... ok=N/N`
   If N==1 still: FAI-wrap-scan log will show only Fallout4.esm was present in scanned dirs -> DLC ESM files are missing/misplaced on HW DATA path (not a hook issue). If N==7 but parse fails: a parse-time crash/guard issue (separate).
5. Rollback: revert bridge/build.sh to previous live; staged toggle still exists (`sdmc:/switch/f4data/f4formload_defer_all`).

## Artifacts
- Variant NRO: `build-local/formload2_work/out/f4boot.nro` (PASS 13/13)
- Bridge source: `build-local/formload2_work/src/formload_bridge.cpp`
- Build: `build-local/formload2_work/build_variant.sh`
- Diffs: `build-local/formload2_work/live_bridge.diff`, `build-local/formload2_work/live_buildsh.diff`
- Eden logs: `/tmp/opencode/eden_preflight/runs/formload2.{boot.log,log,eden_log.txt,result.json}` (all <200KB)
