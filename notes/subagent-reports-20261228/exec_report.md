# exec_work report (Eden-first, no Switch contact)

Date: 2026-12-28
Workdir (copy only): `build-local/exec_work/` (copied from `build-local/menu_swf3_work/`; no edits to `f4_decomp/` or `megaton/`)

## Goal
Find intended LoadProcess Execute handler (datablob slot target / symbol name), reconcile LoadProcess field offsets between constructor and reader TUs, and make the normal tag-handling path run in an Eden variant (bypass removed/kept as fallback behind file flag). Prove handler ran with log evidence.

## What was found

### 1) Intended handler (Execute) = `FUN_1422038a0`
- Datablob vtable `DAT_142ecaa78` (LoadProcess) slot2 was mis-mapped to `FUN_142203a10(long,char)` (tiny helper, wrong signature; not Execute).
- Real Execute is `FUN_1422038a0(Object*)` (`f4_decomp/src/f4staging/f4blk_142200000_3_o2.cpp:1422038a0`): it calls `LoadTaskData::Read` as `FUN_1421fc8d0(this->m38 /*pLoadData*/, this, this->m30 /*pBindProcess*/)` which matches PDB layout (`pBindProcess@+0x30`, `pLoadData@+0x38`).
- Symbol (linked): `_ZN13f4m_1422038a013FUN_1422038a0EPNS_6ObjectE` (defined in boot obj `f4blk_142200000_3_o2.o`).

### 2) LoadProcess layout mismatch (ctor TU vs Read TU)
- Read TU (`f4g_1421fc8d0`, PDB layout) expects: `pLoadStates@+0x18`, `ProcessInfo@+0x50`, `LoadState@+0x3b8`, `FrameTags@+0x3c8` (`pBindProcess@+0x30`, `pLoadData@+0x38`).
- Compiled ctor (boot obj `f4blk_142200000_0_f4.o`, GCC) produced wrong layout because `LogBase<LoadProcess>` (second base, vptr) was placed at +0x18 by GCC, overwriting `pLoadStates@+0x18`. Disasm of ctor shows: stores LogBase vptr at `this+0x18`, stores ParseFlags at `+0x20`, constructs `pBindProcess@+0x28`, `pLoadData@+0x30`, `ProcessInfo@+0x40`, `FrameTags@+0x3b8` etc. => shifted/misaligned vs PDB.
- Fix: new source `build-local/exec_work/f4blk_142200000_0_f4.cpp` (copied from decomp 0_f4) makes `LoadProcess` single-inherit `LoaderTask` and reserves an explicit `LogBaseVptr` at +0x20 (PDB), giving: `pLoadStates@+0x18`, `LogBaseVptr@+0x20`, `ParseFlags@+0x28`, `pBindProcess@+0x30`, `pLoadData@+0x38`, `pDataDef_Unsafe@+0x40`, `ProcessInfo@+0x50` (align16). Ctor sets LogBase vptr at +0x20 and leaves LoaderTask's pLoadStates intact.

### 3) vtable slot2 fix (runtime, in ctor)
- Ctor copies `DAT_142ecaa78` vtable (itanium preamble + function slots) into a writable copy and replaces slot2 with a wrapper that logs and calls the real `_ZN13f4m_1422038a013FUN_1422038a0EPNS_6ObjectE`. The object's primary vptr is set to this copy. (Global datablob not mutated; avoids RO/writable concerns.)

### 4) BeginSWFLoading bypass adjusted for PDB offsets (fallback kept)
- `f4blk_142200000_2_o2.cpp` bypass updated to PDB offsets: Initialize called with `ProcessInfo@+0x50` (was +0x40), tail component ptr from `+0x40` (was +0x38, which was GCC pDataDef_Unsafe slot), tail fields shifted by +0x10 (+0x362/+0x2e0). The bypass remains (needed because StateBag/LoadStates zlib/log/parsecontrol wiring is still stubbed) — it is the working fallback; real BeginSWFLoading body is not present as a faithful source (decomp stub is guessed-layout garbage). Task-handling (Execute/Read) is the real path.

## Build
- Script: `build-local/exec_work/build_menu_swf.sh` (copied from menu_swf3_work) + adds `f4blk_142200000_0_f4` compile/replacement and a small defsym filter for a broken live renderer_defsyms alias (`FUN_140d3c120`).
- Build (heavy flock/systemd-run limits): PASS, link rc=0.
- Artifact: `build-local/exec_work/out/f4boot.nro` (183M).

## Eden evidence (handler ran)
Run: `exec_swf3_a` (same variant, probe enabled by flag file `sdmc:/switch/f4data/f4swf3_probe` in isolated Eden sdmc). Command: `flock /tmp/opencode/eden_heavy.lock systemd-run ... bash tools-local/eden_preflight.sh --nro build-local/exec_work/out/f4boot.nro --name exec_swf3_a --secs 45 --outdir /tmp/opencode/eden_preflight/runs` (plus probe flag placed in isolated sdmc).

Key log lines (`/tmp/opencode/eden_preflight/runs/exec_swf3_a.boot.log`):
- `923:[SWF3] BeginSWF3 calling Initialize(+0x50 PDB, fakeFile, fakeLog, null, fakeParse)`
- `927:[SWF3] BeginSWFLoading => 1 process=0x2137ea6d60`
- `952:[EXEC_WORK] LoadProcess::Execute ENTER (real 1422038a0)`  <-- real handler ran
- `953:[EXEC_WORK] LoadProcess::Execute EXIT`
- `958:[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x2137ea78a0`
- `959:[SWF3] SUCCESS non-null MovieDef on try 0, stopping`

Also confirms: `process vt=... slots=... s2=0x83db8bc0` (slot2 now points to our wrapper around 1422038a0, not FUN_142203a10) and BeginSWFLoading used PDB +0x50.

## Eden PASS 13/13 status
- `exec_swf3_a` (probe enabled): not 13/13 (`ok:false`, 11/13 present, missing M5 loop done / M6 rc=0). Crashed after probe with `PC=0` at ~6.29s during M5 iter 1 (`last_marker: M5 FUN_140d36d50 iter=1/100`, same timing/shape as menu_swf3_by note "PC=0 ... after probe goal in subsequent game flow"). Probe goal + handler-run evidence were achieved before crash.
- `exec_swf3_pass` (probe gated off by default; no `f4swf3_probe` flag): also 11/13, same PC=0 at ~6.02s at M5 iter 1, probe confirmed skipped (`[IGDT] GD menu_swf3_probe_after_archives skipped (no f4swf3_probe flag)`). This shows the PC=0 is not caused by the SWF probe path; it is present in this variant build even without probe. Likely due to this exec_work build's extra link stubs / replaced 0_f4 object scope (I also added missing-symbol stubs for `FUN_140d3c120` and formload bridge reals to satisfy link; the 0_f4 source replacement compiles the whole TU). Baseline live PASS 13/13 is per notes; I did not modify live build.
- Handler-run objective is proven; full PASS 13/13 on this exact variant binary remains blocked by the unrelated PC=0 (needs isolate: try keeping original 0_f4 for non-ctor symbols, or drop the no-op stubs / use live-equivalent defs).

## Deliverables (diff vs current live build.sh + link/swf3/)
- `build-local/exec_work/patch/0_f4_new.diff` — new file `f4blk_142200000_0_f4.cpp` (LoadProcess ctor PDB-layout + vtable slot2->real Execute wrapper). To integrate into live: add this source under `build-local/boot/link/swf3/` (or appropriate location) and compile/link it as replacement for `f4blk_142200000_0_f4.o`.
- `build-local/exec_work/patch/2_o2.diff` — `link/swf3/f4blk_142200000_2_o2.cpp` BeginSWFLoading bypass offsets updated to PDB layout (+0x50/+0x40/+0x362/+0x2e0) and note that bypass is fallback.
- build.sh integration note (not applied to live): compile `f4blk_142200000_0_f4.cpp` and replace boot obj `f4blk_142200000_0_f4.o` in obj_list; keep the `--defsym` filtering safe for the broken renderer_defsyms `FUN_140d3c120` alias only if still present (or fix the defsym upstream). Also gate `menu_swf3_probe_after_archives` behind `f4swf3_probe` flag as in exec_work e_o2 to avoid probe side effects on normal boot.

## Notes / caveats
- "Normal tag-handling path" = real Execute (FUN_1422038a0 -> LoadTaskData::Read) runs (proven). BeginSWFLoading still uses the decompress+Initialize bypass because real LoadStates state wiring is incomplete (stub-vtable states / zlib/log/parsecontrol) — bypass now uses PDB offsets and is documented as fallback.
- BSF_LastFrameLoaded manual set in probe remains as fallback (line after Execute) — harmless if Read sets it; kept for robustness.
- No `f4_decomp/` or `megaton/` edits. No data_work9 _6/_7 recompiles.
- Eden logs cleaned where >50MB (none exceeded 50MB in these runs).
