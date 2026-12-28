# streamlayout_work (integ40 follow-up) — poison + PDB layout hardening

Workdir: `build-local/streamlayout_work/` (copies only). Live `build-local/boot/link/swf3/*` was accidentally overwritten once during farm setup (cp followed a symlink) and was immediately restored to original; no live source changes remain.

## What was done

1. **POISON mode (default ON in this variant)** in `swf3_stubs.cpp` + `menu_swf_probe3.cpp`:
   - `swf3_heap_alloc_wrap` fills new allocations with `0xAA` when poison is on (instead of `calloc` zero).
   - `menu_swf_probe3.cpp` enables poison before the `CreateMovie` try loop (disabled by `sdmc:/switch/f4data/f4swf3_nopoison`; poison reset to 0 after tries).
   - Purpose: reproduce HW-class dirty-heap/uninitialized-field crashes on Eden.

2. **Exec TU layout + defensive PDB init** in `exec_loadprocess_0_f4.cpp`:
   - Fixed guessed `SWFProcessInfo` layout to PDB: `Stream` size `0x270` (was `0x280`), `Header` at `+0x270` (size `0x80`), `FileAttributes` at `+0x2F0`, pad to `0x300`. (Matches PDB: Stream@+0, Header@+0x270, FileAttributes@+0x2f0; LoadProcess ProcessInfo@+0x50.)
   - After the real `SWFProcessInfo/Stream` ctor runs, defensively initialize PDB Stream fields (do NOT clobber vptr/pLog/pParseControl/pInput/FileName/pHeap set by ctor):
     `Pos@+76=0, DataSize@+80=0, FilePos@+84=0, TagStackEntryCount@+72=0, TagStack[0/1]@+64/+68=0, ResyncFile@+88=0, CurrentByte@+40=0, UnusedBits@+41=0, pBuffer@+96=BuiltinBuffer(+108), BufferSize@+104=0x200`.
   - Rationale: integ38-40 HW crashes showed pBuffer/pInput/other Stream fields garbage on reused HW heap. The real Stream ctor (`1422f9d80 -> 1422fa220`) already writes the PDB offsets, but the defensive init hardens against any ctor/path mismatch and makes the poison case safe.

3. **Norm Stream TUs inspected (no change needed):**
   - `f4blk_1422f0000_a_f5.cpp` (PopulateBuffer `1422fa590`) — layout matches PDB (begin/Pos@0x4C, end/DataSize@0x50, offset/FilePos@0x54, buffer/pBuffer@0x60, capacity/BufferSize@0x68, inlineBuffer@0x6C, source/pInput@0x20).
   - `f4blk_1422f0000_a_o2.cpp` (Stream::Initialize `1422fa220`) — writes PDB offsets (Pos/DataSize/FilePos/TagStack/ParseFlags/CurrentByte/UnusedBits/pInput/pLog/pParseControl).
   - `f4blk_1422f0000_9_o2.cpp` (Stream ctor `1422f9d80`) — sets vptr, pInput=0, StringDH, pBuffer@+0x60=BuiltinBuffer, BufferSize@+0x68=0x200, then calls 1422fa220. PDB-correct.
   - `f4global/f4g_14212dca0.cpp` (SWFProcessInfo::Initialize) — PDB-correct partial Stream layout.

## Eden results (variant NRO built in workdir farm)

Built: `build-local/streamlayout_work/boot/link/f4boot.nro` (BUILD OK, link rc=0).

### Poisoned (default, `heap_poison=1`) — PASS 13/13
- Run: `streamlayout_poison` (`/tmp/opencode/eden_preflight/runs/streamlayout_poison.boot.log`)
- Preflight: `STATUS: PASS`, `missing_markers: none (13 present)`, `app_clean_exit=True`, `exceptions/fatal/unhandled: none`.
- Key lines:
  - `[SWF3] heap_poison=1 (default ON; f4swf3_nopoison disables)`
  - `[SWF3] BeginSWF3 NORMAL seq: ctx=0x2137d399f0 pLog=0x8c950690 pParse=0x2137cfcf80 pZlib=0x2137cfcf80 passthrough=0x2137d3a420`
  - `[SWF3] BeginSWF3 NORMAL pInput preset to passthrough File`
  - `[SWF3] BeginSWF3 NORMAL calling tail FUN_1421f6b10`
  - `[SWF3] BeginSWF3 NORMAL tail returned`
  - `[EXEC_WORK] LoadProcess::Execute ENTER (real 1422038a0)`
  - `[EXEC_WORK] LoadProcess::Execute EXIT`
  - `[SWF3] CreateMovie('Interface/MainMenu.swf') => 0x2137d4a2e0`
  - `[SWF3] SUCCESS non-null MovieDef on try 0, stopping`

**Poison finding:** poisoned Eden did **NOT** crash at PopulateBuffer/memset. Reason: the real Stream ctor (1422f9d80 -> 1422fa220) initializes all PDB fields (pInput/Pos/DataSize/FilePos/Buffer/Capacity/TagStack/ResyncFile/CurrentByte/UnusedBits) so 0xAA poison is overwritten before reads. The HW integ40 PopulateBuffer/memset-to-garbage crash is therefore not reproduced by allocator poison alone on this path; it is consistent with a dirty-heap object where ctor/init did not cover a field or where a layout-mismatched access occurred. The defensive exec-ctor init now covers the full PDB-critical Stream field set explicitly.

### Unpoisoned (`f4swf3_nopoison`) — PASS 13/13
- Run: `streamlayout_nopoison` (`/tmp/opencode/eden_preflight/runs/streamlayout_nopoison.boot.log`)
- Preflight: `STATUS: PASS`, `missing_markers: none (13 present)`, clean exit, no exceptions.
- Key lines: `heap_poison=0`, `BeginSWF3 NORMAL tail returned`, `[EXEC_WORK] LoadProcess::Execute EXIT`, `CreateMovie(...) => 0x213794a2e0`, `SUCCESS non-null MovieDef`.

## Exact live diff (to apply manually, NOT applied)

Diffs (workdir copies vs live):
- `build-local/streamlayout_work/live.diff.exec` (exec_loadprocess_0_f4.cpp)
- `build-local/streamlayout_work/live.diff.probe` (menu_swf_probe3.cpp)
- `build-local/streamlayout_work/live.diff.stubs` (swf3_stubs.cpp)

Apply by copying these 3 files into `build-local/boot/link/swf3/` (and keep the existing 2_o2 pInput preset). Rebuild with normal `bash build-local/boot/link/build.sh` (then copy `link/f4boot.nro` -> HDBACKUP/boot and `link/f4boot.elf` -> `boot/` per process note).

## HW steps (when Switch reachable)

1. Install the rebuilt NRO/NSP (same flags: `vk_init_eager` + `job_threads_coop`, NO `f4boot_loop_n` high). Do NOT use SWF bypass flag (`f4swf3_begin_bypass`) — we want NORMAL BeginSWFLoading.
2. Baseline (poison off, closest to integ40): place `sdmc:/switch/f4data/f4swf3_nopoison` (empty file) so heap_poison=0. Boot once, pull `sdmc:/switch/f4data/boot.log`.
3. Poison-on HW check (optional, risky but diagnostic): remove `f4swf3_nopoison` so heap_poison=1. If it crashes, capture log + last SWF3/EXEC_WORK line; compare to integ40 site.
4. What to look for in `boot.log`:
   - `[SWF3] heap_poison=0/1 ...`
   - `[SWF3] BeginSWF3 NORMAL seq ...` / `pInput preset ...` / `NORMAL tail returned`
   - `[EXEC_WORK] LoadProcess::Execute ENTER/EXIT`
   - `[SWF3] CreateMovie(...) => <non-null>` / `SUCCESS non-null MovieDef ...`
   - Absence of `Data Abort` / PopulateBuffer memset crash.
5. If HW still crashes in PopulateBuffer/Stream Read after this: next suspects are (a) Stream/SWFProcessInfo layout disagreement in a *different* TU on the real CreateMovie path (not the ctor-covered fields) — specifically BufferedStream vs Stream field naming in 1422f9df0-style ctor (DataSize/FilePos initialized to BufferSize in that variant) vs 1422fa220; (b) the LoadProcess is allocated/constructed by a non-patched heap path on HW; (c) Initialize's SWFProcessInfo field offsets (FileStartPos/FileEndPos/NextActionBlock/Header) vs PDB. Capture the faulting PC/addr and map to symbol.

## Resource note
Heavy build/eden commands were run under `flock /tmp/opencode/eden_heavy.lock` with `systemd-run` (used 4G/6G/1G/150% per session start; user later raised to 11G/13G/4G/600% for next heavy commands).
