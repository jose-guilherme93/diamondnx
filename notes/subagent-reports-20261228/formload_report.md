# Staged ESM form loading — variant proof (Eden PASS 13/13, base actually loaded)

Date: 2026-12-27 (night) · Work: `build-local/formload_work/` (COPY only) · **No Switch contact** · `f4_decomp/`/`megaton/` untouched.
Variant NRO: `build-local/formload_work/out/f4boot.nro` md5 `62a4b392f26a5629297d1d7d1b147d7d` (ELF `4d720248…`), built by `formload_work/build_variant.sh` (generated from live `build.sh` by `make_variant_build.py`; outputs only under `formload_work/{obj,out}`).

## Verdict

- **Eden preflight PASS 13/13** on the staged variant (`formload_staged_final`, exceptions=0, clean exit), with **base `Fallout4.esm` loaded at InitTES** and **6 DLC ESMs deferred to after frame 1** — log evidence below.
- Control: live NRO (`5b4a4ba5…`) same harness also PASS 13/13 with **zero** formload lines — so the variant changes only the formload behavior, nothing else regressed.
- Toggle: flag `sdmc:/switch/f4data/f4formload_defer_all` present → legacy deferred mode (old behavior). Absent (default in variant) → staged ON.

## Important correction to the task premise (verified)

`FUN_140132020` (0x140132020) is **not** a form loader. In norm sources (`f4blk_140130000_2_o2.cpp`, namespace `f4m_140132020`) it is `TESFile::SetChecked(bool)`: sets bit 2 (value 4) of `m_Flags` at TESFile+0x334. In the **live linked ELF the C symbol `FUN_140132020` is a weak ret-0 stub** (`mov w0,#0; ret` at 0x42328b0) — calling it in the old scan would have been a no-op even if restored. The real header/record-count parse is the strong `FUN_140130e60` in `bsfile_tes.cpp` (`_ZN13f4m_14012e4a013FUN_140130e60EPNS_7TESFileEb`), already run once per ESM by `BuildFileList` during TES ctor. The variant therefore implements staging as: **SetChecked (strong, real) + TES4/HEDR parse with record counts** for base at InitTES, queue for DLCs, parse after frame 1. This is what "base forms actually loaded (FUN_140132020 called for Fallout4.esm, record counts)" can honestly mean in this codebase; full record instantiation (`CompileFiles` FUN_140116c20) remains skipped behind its existing HW guard, untouched here.

Also verified: at InitTES time the plugin-entry list (`DAT_14378e3b0..400`) is **empty** (`entries_seen=0`) and the TESDataHandler file list at manager+0xfb0 is **empty** (`GetFile` miss; BuildFileList's post-scan validation loop evidently removed the entries in this headless build). So the staged fallback re-runs the proven `TESDataHandler::FindAndInsertFiles(manager,"DATA\\")` (dedup-safe via `GetListFile`) to repopulate, then stages from the list. On HW, if the list is still populated, the dedup makes the repopulate a no-op scan.

## What the variant changes (3 source files + build)

1. `src/formload_bridge.cpp` (new): strong `FUN_140132020` (SetChecked semantics + log), `f4_formload_load_now` (SetChecked + `FUN_140130e60` parse + `PARSED … recordCount=…` + heap counter `sbrk(0)`/`f4_heap_stats()`), deferred queue (32, dedup by item), `f4_formload_process_deferred` (idempotent), handler-list walk + repopulate stage, mode flag check (cached, logged once).
2. `src/f4blk_140d30000_7_o2.cpp` (InitTES copy): plugin scan staged — base → `load_now` at InitTES; DLC → `defer`; legacy mode → found=true only (if `f4formload_defer_all`); if base not loaded by scan/fallback/direct `GetFile`, repopulate+stage-from-list. Per-plugin logs + summary (`found/base_done/entries_seen/deferred_pending/manager`).
3. `src/f4blk_140d30000_6_o2.cpp` (M5 loop copy): after iter1 `f4vk_frame(1)` (i.e. after first presented frame) call `f4_formload_process_deferred("[formload][M5-iter1-after-frame1]")`; iter2 fallback call (idempotent).
4. `build_variant.sh`: live `build.sh` transform — outputs to `formload_work/{obj,out}`, compiles the 3 TUs above, `formload_bridge.o` early in LINK_OBJS (strong symbol wins over weak stub; verified in ELF: `T FUN_140132020` with real `orr w1,w0,#4` body at +0x334, not ret-0).

## Log evidence (final run, `formload_staged_final.boot.log`)

```
1052 [formload] mode=STAGED (default staged ON; flag f4formload_defer_all absent)
1053 [formload] InitTES plugin scan staged=1 (base now, DLC after frame1)
1054 [formload][InitTES-direct] Fallout4.esm GetFile miss (item=NULL); handler-list scan next
1055 [formload][InitTES-list] REPOPULATE FindAndInsertFiles(manager=…, dir='DATA\') begin
1187 [formload][InitTES-list] DIAG node[0] … 'DLCworkshop01.esm' … flags=0x0
1188 [formload] DEFER plugin='DLCworkshop01.esm' … pending=1
…    (6 DLCs deferred: workshop01/03/02, Robot, NukaWorld, Coast)
1199 [formload][InitTES-list] DIAG node[6] … 'Fallout4.esm' fileSize=330745373
1200 [formload][InitTES-list] LOAD plugin='Fallout4.esm' … flags_before=0x0
1201 [formload] FUN_140132020 SetChecked … name='Fallout4.esm' flag=1 flags=0x0->0x4
1222 [formload][InitTES-list] PARSED plugin='Fallout4.esm' recordCount=1741622 version=1.000 nextFormID=0xff24a3eb fileSize=330745373 flags=0x4 checked_bit=1
1223 [formload] heap after [formload][InitTES-list] sbrk0=0x210ce00000
1226 [formload] InitTES plugin scan done found=1 base_done=1 entries_seen=0 deferred_pending=6
1362 [vk] frame=1 OK idx=0 draws=2 ok=2 skip=0 pkts=17
1363 [formload][M5-iter1-after-frame1] PROCESS-DEFERRED begin pending=6
1364-1372 … DLCworkshop01 … FUN_140132020 … flags 0x0->0x4 … PARSED recordCount=1528
…    (workshop03 12749, workshop02 1759, Robot 50532, NukaWorld 282868, Coast 320320 — each SetChecked+PARSED+heap)
1424 [formload][M5-iter1-after-frame1] PROCESS-DEFERRED done ok=6/6
→ M5 loop done (100) → M6 rc=0   (preflight PASS 13/13, exceptions=0)
```

Ordering proof: base PARSED (line 1222) < `frame=1 OK` (1362) < deferred begin (1363). Heap counter: `sbrk0` tip logged after every load (unchanged `0x210ce00000` across parses in Eden — parses allocate no lasting heap; `f4_heap_stats()` also called, its `[f4h]` line is suppressed by `f4_boot_log` quiet prefixes unless `f4boot_verbose` is set).

Negative runs captured during development (same harness): v1/v2 PASS 13/13 but `found=0`/empty list (no load) — fixed by repopulate stage; v3 PASS with full evidence (only cosmetic `base_done=0` log, fixed in final).

## Exact integration (for parent session; NOT applied here)

Patch file: **`build-local/formload_work/integration.patch`** (455 lines, 4 files). Verified: applies cleanly on a copied tree (`patch -p1 --dry-run` + apply → byte-identical to variant sources). Note: in-repo `patch`/`git apply` refuse paths beyond the `build-local/boot` symlink (`build-local/boot/link` → `/home/joseti/HDBACKUP/diamondnx-storage/boot/link`); apply inside the resolved real dir or copy the hunks manually. Contents:

1. `data_work9/src/f4blk_140d30000_7_o2.cpp` — staged scan (hunk in `inites_staged.patch`).
2. `data_work9/src/f4blk_140d30000_6_o2.cpp` — M5 iter1 deferred hook (`m5_staged.patch`).
3. NEW `boot/link/formload_bridge.cpp` — copy of `formload_work/src/formload_bridge.cpp`.
4. `boot/link/build.sh` — 2 hunks (`buildsh_integration.patch`, generated against live build.sh **as of 23:11 today**): compile step `[2h/4] formload_bridge.o` before `[3/4] ld`, and `"$here/formload_bridge.o"` in LINK_OBJS right after `f4_heap.o`.

⚠ Live `build.sh` was modified by the parent session at 23:11 (md5 `db424227…` at our 22:17 snapshot → `d2916608…` now); hunks above were regenerated on the current version — re-check anchors (`[3/4] ld`, `"$here/f4_heap.o"` in LINK_OBJS) at apply time.

⚠ Live workflow uses **prebuilt** `data_work9/obj/*.o` — after applying src hunks 1–2, recompile those two objects (exact commands, from repo root):

```bash
source notes/env.sh   # puts aarch64-none-elf-g++ on PATH; CXX defaults in build.sh
CXX=aarch64-none-elf-g++
$CXX -I build-local/arm64-port/norm/inc -std=c++17 -fpermissive -fext-numeric-literals -w \
  -march=armv8-a+crc+crypto -mtune=cortex-a57 -I build-local/arm64-port/shims \
  -include build-local/arm64-port/shims/intrin.h \
  -c build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp \
  -o build-local/boot/link/data_work9/obj/f4blk_140d30000_7_o2.o
$CXX -I build-local/arm64-port/norm/inc -std=c++17 -fpermissive -fext-numeric-literals -w \
  -march=armv8-a+crc+crypto -mtune=cortex-a57 -I build-local/arm64-port/shims \
  -include build-local/arm64-port/shims/intrin.h \
  -c build-local/boot/link/data_work9/src/f4blk_140d30000_6_o2.cpp \
  -o build-local/boot/link/data_work9/obj/f4blk_140d30000_6_o2.o
bash build-local/boot/link/build.sh        # normal live build (compiles formload_bridge.o)
```

Then re-run Eden preflight on the integrated live NRO (expect PASS 13/13 + same `[formload]` lines) before any HW cycle.

## HW test steps (when Switch is free; requires the integration above + clean NSP)

Preconditions (per notes/25): NSP exefs = `main`+`main.npdm` only (no `main.nro`); SD flags `vk_init_eager` + `job_threads_coop` present (existing HW boot prerequisites). Keep loop default 100 — do **not** set `f4boot_loop_n` high (100k locked the Switch previously).

- **Test A (staged, default):** ensure `sdmc:/switch/f4data/f4formload_defer_all` is **absent**. Install NSP (DBI storage5), launch Fallout tile (confirm Vault Boy/FF4000 tile by screenshot first). Read `boot.log` (DBI MTP `storage0/switch/f4data/boot.log`). Expect, in order: `[formload] mode=STAGED` → InitTES `[formload] … PARSED plugin='Fallout4.esm' recordCount=1741622 … checked_bit=1` **before** M5 → `[vk] frame=1 OK` → `[formload][M5-iter1-after-frame1] PROCESS-DEFERRED begin pending=6` → 6× `PARSED` DLC lines → `PROCESS-DEFERRED done ok=6/6` → `M5 loop done (100)` → clean HOME return (~20s). If HW still heap/lock-sensitive at InitTES, this is where it will show (hang after mode line / during REPOPULATE) — go to Test B.
- **Test B (legacy rollback, no rebuild):** create empty `sdmc:/switch/f4data/f4formload_defer_all`, relaunch. Expect `[formload] mode=DEFER_ALL(legacy)` and **no** LOAD/PARSED/DEFER lines; boot identical to current HW-clean behavior. Delete the flag to re-enable staged.
- Optional verbose heap counters: also create `f4boot_verbose` → `[f4h] stats allocs …` lines appear after each load (noisy; remove after).

Risks specific to HW: (a) repopulate re-opens all 7 ESMs at InitTES (3rd header pass overall) — Eden cost trivial, HW I/O from SD should be similar order; (b) `FUN_140130e60` rewind leaves each TESFile stream at offset 0 (same state BuildFileList leaves); (c) deferred DLC parse runs on main thread right after frame 1 present — if HW frame 1 hangs in NVK, deferred step simply never runs (safe degradation); (d) strong C `FUN_140132020` now affects all C-symbol callers (original SetChecked semantics; mangled variants untouched).

## Scope / limits compliance

- Eden-only runs + local builds; **zero Switch contact** (no MCP/FTP/NSP). `f4_decomp/` + `megaton/` untouched (verified: no files modified there after 22:00).
- All heavy commands under `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%` (builds: `formload-build*`; preflights: `formload-eden*`, preflight adds its own inner scope).
- Eden logs: all artifacts <200KB; **none >50MB, nothing needed deletion** (verified with `find -size +50M` = 0). Isolated homes auto-removed by harness (no `--keep-home`).
- Live tree untouched by this work: `build.sh`/`f4boot.nro`/`obj_list.txt`/`data_work9/…7_o2.cpp` md5-verified unchanged across our builds, except `build.sh` modified by the **parent session itself at 23:11** (after our last build; not by us — our variant only reads it). Integration patch regenerated on the new version.
- Artifacts: variant `build-local/formload_work/{src/,build_variant.sh,make_variant_build.py,integration.patch,out/f4boot.{nro,elf}}`; runs `/tmp/opencode/formload_runs/formload_staged_final.*` (+ control `formload_control_live.*`, dev runs `staged1/2/3`); build logs `/tmp/opencode/formload_build_stdout*.log`, live-hash snapshot `/tmp/opencode/formload_live_before.md5`.
