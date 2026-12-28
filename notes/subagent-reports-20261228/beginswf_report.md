# beginswf_work report (Eden-first, no Switch contact)

Date: 2026-12-28
Workdir (copy only): `build-local/beginswf_work/` (variant built from a COPY of live `build-local/boot/link/` at `build-local/beginswf_work/linkcopy/`; **no live `build-local/boot/link/` sources touched, no `f4_decomp/`, no `megaton/`**).

## Goal
Wire the genuine StateBag/LoadStates objects, the real log callback holder, real parse-control, and CWS decompression via the already-linked renamed inflate (`swf3_libz_inflate_dup`), so the original loading entry (`FUN_1422024c0`, BeginSWFLoading) executes its normal sequence including its Initialize call on the PDB-layout ProcessInfo (+0x50). Keep the current shortcut only as fallback selected by an SD flag file. Prove Eden PASS 13/13 on the variant.

## What changed (only `swf3/f4blk_142200000_2_o2.cpp`)

1. **Normal/original BeginSWFLoading sequence restored (default path).** `FUN_1422024c0` now follows the decomp/original sequence:
   - reads `pLog = context->data18`, `pParseControl = context->data20`, `pZlibSupport = context->data40` from the genuine `LoadStates` (`pLoadStates`, context) — no hand-made fake LogState/ParseControl;
   - calls `Initialize(ProcessInfo@+0x50, passthrough, pLog, pZlibSupport, pParseControl, true)` with the real loader-provided file `passthrough`;
   - runs the PDB-layout tail (`component@+0x40`, `sourceValue@+0x362`, `unk2d0@+0x2e0`) via `FUN_1421f6b10`.
   This uses the genuine StateBag/LoadStates-provided objects (log callback holder / parse-control / zlib) instead of stand-ins.

2. **CWS decompression wired to the already-linked renamed inflate (`swf3_libz_inflate_dup`).** `libz` inflate.o was linked with `inflate` renamed to `swf3_libz_inflate_dup` (to avoid the norm TU weak no-op inflate). The normal Scaleform reader path calls `inflate()`; added a strong wrapper in 2_o2:
   `extern "C" int inflate(z_stream* strm, int flush) { return swf3_libz_inflate_dup(strm, flush); }`
   (`inflateInit_` was already overridden in `swf3_stubs.cpp` to `inflateInit2_`; `inflateEnd`/`inflateReset` remain the real strong symbols from the renamed libz object.) So normal-path CWS decompression resolves to the real renamed inflate.

3. **Old shortcut kept only as SD-flag fallback.** The previous manual CWS->FWS + fake-file/log/parse bypass is retained as `swf3_begin_bypass_fallback()` and is selected ONLY when `sdmc:/switch/f4data/f4swf3_begin_bypass` exists. Default (no flag) = normal sequence. Log lines distinguish the paths (`NORMAL seq` vs `FALLBACK bypass`).

## build.sh
**No build.sh change required.** The renamed inflate object (`swf3/obj/libz_inflate_renamed.o`, `inflate->swf3_libz_inflate_dup`) is already compiled/linked and `inflateInit_` is already overridden in `swf3_stubs.cpp`; the strong `inflate` forwarder is compiled inside 2_o2. The exec_loadprocess (PDB ctor + real Execute) integration was already present in live build.sh. (Diff below is empty for build.sh.)

## Exact diff against current live `link/swf3/` and `build.sh`
- `build-local/beginswf_work/patch/2_o2.diff` — unified diff vs `build-local/boot/link/swf3/f4blk_142200000_2_o2.cpp` (the only source change).
- build.sh: no diff (no change).

## Build (variant, copy of live link)
Command (heavy, locked): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=beginswf_build2_* -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/beginswf_work/linkcopy/build.sh --link-only'`
Result: `link rc=0`, `BUILD OK (rc=0)`. Artifact: `build-local/beginswf_work/linkcopy/f4boot.nro` (183M, ELF BuildID df0b1359def682f3db98e8309e43b4039dce99cd).

## Eden proof (PASS 13/13)
Run: `beginswf_work_a` (default, NO bypass flag, probe runs as in live integ32).
Command: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=beginswf_eden_* -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash -lc 'cd /home/joseti/Projects/diamondnx && bash tools-local/eden_preflight.sh --nro build-local/beginswf_work/linkcopy/f4boot.nro --name beginswf_work_a --secs 45 --outdir /tmp/opencode/eden_preflight/runs'`

Preflight result: **STATUS: PASS**, `eden_rc: 124  timeout=True  app_clean_exit=True  app_hung=False`, `missing_markers: none (13 present)`, last_marker `M6 canonical return 0 (single fsdev mount)`, exceptions/fatal/unhandled: none.
Logs: `/tmp/opencode/eden_preflight/runs/beginswf_work_a.{boot.log,log,eden_log.txt,result.json}` (all small, <200K).

Key evidence (boot.log):
- `971:[SWF3] BeginSWF3 NORMAL seq: ctx=0x21379399f0 pLog=0x0 pParse=0x21378fcf80 pZlib=0x21378fcf80 passthrough=0x213793a420`  ← **normal sequence used; genuine LoadStates context objects (pParse/pZlib real non-null pointers), real passthrough file; NO fakeFile/fakeLog/fakeParse stand-ins, NO bypass**
- `972:[SWF3] BeginSWF3 NORMAL calling tail FUN_1421f6b10`
- `973:[SWF3] BeginSWF3 NORMAL tail returned`
- `999:[EXEC_WORK] LoadProcess::Execute ENTER (real 1422038a0)`  ← real handler ran
- `1000:[EXEC_WORK] LoadProcess::Execute EXIT`
- `1002:[SWF3] bindstate bypass: set BSF_LastFrameLoaded on BindTaskData=0x213794a340`
- `1005:[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x213794a2e0`  ← non-null
- `1006:[SWF3] SUCCESS non-null MovieDef on try 0, stopping`

Notes: pLog is null from the genuine LoadStates (StateBag provided no LogState) but it is passed through genuinely (not replaced by a hand-made fake) and Initialize succeeds. No "fallback bypass" / "fakeFile" / "inflate ... (bypass)" lines appear.

## Hardware test steps (when Switch is reachable)
1. Install the tested NRO/NSP built from this source (or rebuild from live after applying `patch/2_o2.diff`): copy `build-local/beginswf_work/linkcopy/f4boot.nro` as the boot NRO (and rebuild NSP as usual) to SD.
2. Ensure NO fallback flag file exists: `sdmc:/switch/f4data/f4swf3_begin_bypass` must be ABSENT (default = normal sequence). (Do NOT set `f4swf3_probe` unless you want the probe; probe gating is per live e_o2.)
3. Boot on hardware, capture `sdmc:/switch/f4boot/boot.log`.
4. Confirm in boot.log: `BeginSWF3 NORMAL seq: ...` (shows genuine ctx/pLog/pParse/pZlib/passthrough), `BeginSWF3 NORMAL calling tail ... NORMAL tail returned`, `[EXEC_WORK] LoadProcess::Execute ENTER (real 1422038a0)` / `EXIT`, `CreateMovie('Interface/MainMenu.swf') => <non-null>` and `SUCCESS non-null MovieDef`. Confirm NO `FALLBACK bypass` / `fakeFile` / `fakeLog` lines.
5. If normal path regresses on HW (Initialize false / crash), create empty flag file `sdmc:/switch/f4data/f4swf3_begin_bypass` to select the old shortcut fallback and retest to isolate; report both logs. Remove flag after.
6. Keep existing guards/flags as before (e.g. `vk_init_eager`+`job_threads_coop` as note 27 states; do NOT set `f4boot_loop_n` high).

## Caveats / honesty
- Only 2_o2.cpp changed; no build.sh change. The "genuine" log/parse/zlib are whatever the real LoadStates/StateBag supplies (pLog observed null here, pParse/pZlib non-null) — passed through unchanged, not faked.
- The bypass is retained only behind `f4swf3_begin_bypass` flag (fallback), per request.
- Eden PASS 13/13 proven on this variant build; hardware not touched (Switch unreachable per instructions).
