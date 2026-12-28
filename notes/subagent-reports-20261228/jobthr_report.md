# Job-thread audit + cooperative/capped variant — report

Date: 2026-12-27 evening. Workdir `/home/joseti/Projects/diamondnx`.
Variant dir: `build-local/jobthr_work/` (COPY only; no edits to `f4_decomp/`,
`megaton/`, or any canonical source — canonical inputs were copied into
`jobthr_work/inputs/` snapshot at 19:09 after parallel-session churn tore a link).
No Switch contact. All builds/Eden runs under
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique>
-p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`.
Eden logs >50MB deleted (nvkframe_eden.log 164M at start; census1 eden_log 101M;
census3/census log/raw >50M). Remaining logs are small (boot.log copies).

## TL;DR
- In the current (canonical/eager11-lineage) build, **only 4 threads are ever
  created** during the whole Eden boot M0-M6, all via
  `BSThread::Initialize -> pal CreateThread -> libnx threadCreate`:
  #1 PathingServer, #2 DynamicNavmesh::BuildThread, #3 IOManager IOThread,
  #4 ModelLoader-related thread. No VMInitThread, no InitGameDataThread,
  no FileStreamer/BSTextureStreamer threads, **no BSJobs worker threads**,
  no Havok/audio/Scaleform threads during M0-M6 (measured, boot.log census).
- Job **lists** are created (`FUN_140cbc250` real body allocates named lists)
  but no worker threads are spawned for them; the stage-wait
  `FUN_141b63210` is the coop stub (counter++, return — never waits) and
  `FUN_141b63170` SetThreadStage is the stage-safe wrapper.
- Variant `build-local/jobthr_work/out/f4boot_jobthr_cap2.nro` gates
  `CreateThread` (`--wrap`): compiled default **CAP 2** (#1,#2 real; #3,#4
  faked with signaled event handles), runtime flag files switch
  REAL/COOP/CAP-n with no rebuild. **Eden preflight PASS** for default CAP2,
  for REAL (census), and for COOP-via-flag (0 real threads).
- HW A/B doc: `build-local/jobthr_work/HW_TEST.md`.

## 1. Audit — threads during M3/IGDT, stubbed vs real

### Creation path (static, all verified in objects/ELF)
- Sole game-side `CreateThread` undefined reference in all of `boot/obj`:
  `f4blk_141b10000_5_o2.o` (`BSThread::Initialize` FUN_141b15a30, start routine
  trampoline FUN_141b15bd0). No game object references `_beginthreadex`,
  libnx `threadCreate`, or `svcCreateThread` (scan hits = 0).
- Sole real spawner: `pal_core.o CreateThread` -> `threadCreate/threadStart`
  (priority 0x2C, core -2/any, no cap, no log). pal `_beginthreadex` is a stub
  returning 0 (unused by game code). pal `ResumeThread/SetThreadPriority`
  are stubs returning 0 (Initialize ignores failure).
- `BSThread::Initialize`: if handle slot (+0x30) already set, returns false;
  else CreateThread(param=this), stores handle, SetThreadPriority(-1),
  sets started byte, ResumeThread. A non-NULL fake handle therefore marks
  the thread "started" — this is what the gate's faked threads rely on.

### Measured census (Eden, REAL-mode gate build, full boot to M6)
Exactly 4 creates, all `flags=4` (CREATE_SUSPENDED, ignored by pal),
`start=FUN_141b15bd0`, `lr=BSThread::Initialize+0x90`:
| # | When (boot.log phase) | Identity (vtable resolved in ELF) |
|---|----------------------|-----------------------------------|
| 1 | IGDT, during `BSPathManager::Initialize` (FUN_1424a48e0) | PathingServer thread (vt DAT_14302e330, f4m_1424a9900; name string "Pathing Server" in caller 1424a6db0) |
| 2 | IGDT, during DynamicNavmesh ctor | `DynamicNavmesh::BuildThread` vtable |
| 3 | TES ctor loaderContext block (`new IOManager()`) | IOManagerThread (vt DAT_142e2e3d8, f4m_141ca5e30 area) |
| 4 | same block (`new ModelLoader()` step) | ModelLoader-related thread; object vptr still NULL at create time (vt=0x0 in log) |

No creates during M1 static init (24636 xc entries), M2, M3a-e, or M3f entry —
create#1 is at boot.log line ~784, deep inside IGDT. So there are **no
static-init thread pools** running in this build.

### Named candidates from static trace — disposition
- **InitGameDataThread** (`FUN_140d53350` Start, in f4blk_140d50000_3_o2):
  NOT created. M3g calls it only `if (!bGameDataLoaded && ready)`; the forced
  inline `Main_InitGameData` (M3f) sets loaded=1 first. Census agrees.
- **VMInitThread**: NOT created. Its start lives in
  `Main_RegisterResourceArchives` (FUN_140d3f290, DAT_14378f310-guarded);
  canonical `register_archives.o` does not start it in this build, and the
  IGDT wait on its event is skipped (null instance) — IGDT proceeds past
  "GD before VMInitThread wait/delete" with no thread. Census agrees (no
  create before #1).
- **IOManagerThread** (f4g_141ca2cf0, `FUN_141b15a30(IOManagerThread*,...)`):
  REAL, create#3. Note M3f already skips `IOManager::LoadQueuedPriority`
  (work9 guard: "no IO worker thread in headless" comment).
- **FileStreamer** (`BSSystemFileStreamer::Streamer::{StreamerThread}`,
  "FileStreamerControl"/"FileStreamerPhysicalRead", caller in
  f4blk_141b40000_a_f4.o via 141b4af70): NOT created during M0-M6.
- **BSTextureStreamer** thread (141cb2740): NOT created during M0-M6.
- **CacheDrive thread** ("BSResource::CacheDrive thread", 141b8b470 in
  f4blk_141b80000_b_o2), **MessageThread** (141b09c80), **UnpackTrishapeThread**
  (1403645d0), **PathingServer** (1424a6db0 -> create#1 REAL): only
  PathingServer actually spawns in M0-M6.
- **BSJobs joblist workers**: NONE. `FUN_140cbc250` (real body in
  f4blk_140cb0000_c_f4.o, linked via obj_list — the historical
  `f4_jobs_coop.o` replacement is NOT in the current link) only allocates
  named JobLists (DuringMainRenderJobList, ActorUpdateJobList, ...,
  DynamicJobList). No JobList/JobThread object references
  `BSThread::Initialize` (141b15a30) in boot/obj; BSJobs::JobThread exists
  (141b52230 ctor, 141b528b0 dtor via 159c0) but is never started here.
- **Stage events**: `FUN_141b62f40` (group alloc) + `FUN_141b63910` (event
  creation) are REAL objects; callers reach 62f40 through callsite thunks.
  HW eager11 log shows `FUN_141b63170: stage event group/events NULL
  (SetEvent skipped)` repeatedly from before IGDT — i.e. at those call
  times the owner/groups are still NULL (alloc happens later or the early
  SetThreadStage calls precede pool init). The stage-safe wrapper
  (f4_jobs_stage_safe.o, first definition wins) is what's linked:
  verified in final ELF @0xc5bfc (null/bounds checks before SetEvent).
- **Job wait / mode stubs** (jobs_coop_stubs.o, linked before obj_list, wins):
  `FUN_141b63210` (real: `WaitForSingleObject(group event, INFINITE)`) ->
  stub: counter++ and return (verified in final ELF @0xb5d20: no wait call).
  `FUN_141b63250/280` (real: TLS `DAT_146a8c9cc` set/get) -> stub: one shared
  global `g_job_mode` (NOT TLS; all threads share mode — latent divergence
  vs. code that reads DAT_146a8c9cc directly, e.g. stage_safe's group index).
- **Havok / audio / Scaleform**: no CreateThread in M0-M6 (census).

### Interpretation for the HW spin
On HW with eager vk_init, the only real threads that can burn a second core
are #1-#4 above (plus Eden-vs-HW scheduling differences for the same four).
The main-thread 100% spin and the ~20% second core therefore implicate
either main-thread frame work (vk draw/pool area, where the hang point
varies) or one of these four workers livelocked on stage/event waits that
never signal (groups NULL early; job waits stubbed so main never blocks).
The gate's cap bisect (HW_TEST.md) distinguishes: CAP2 removes #3/#4,
COOP removes all four, cap=1 keeps only PathingServer.

## 2. Variant (build-local/jobthr_work/)

Base: canonical build lineage (the one that PASSes eden_preflight baseline;
the nvkframe_work/menu_swf base stalls Eden at SWFPROBE Loader2 ctor and was
abandoned — its script kept as `build_jobthr_nvkframebase.sh.bak`).
`build_jobthr.sh` is a copy of canonical `boot/link/build.sh` logic with:
outputs redirected to `jobthr_work/{obj,out,tmp}`, inputs snapshotted to
`jobthr_work/inputs/` (19:09, incl. the 18:48 `swap_copypending_guard.o`
step present in canonical by then), `boot/obj` still read live (read-only),
plus one added object/step:

- `f4_jobthr_guard.cpp` (v4, ~230 lines): `--wrap=CreateThread` and
  `--wrap=f4_boot_log`. `__wrap_CreateThread` does NO io/logging (atomic
  count, verdict from resolved mode, vt/lr capture, ring-buffer push,
  spawn-or-fake). Flag files are resolved once at ~M0 inside
  `__wrap_f4_boot_log` (main thread; by log call #2 sdmc is mounted by
  f4_boot_log itself). Ring events (512-entry, spinlock-claimed slots) are
  flushed by the main thread only, <=4 lines per log call, via
  `__real_f4_boot_log`. Faked threads get a real PAL signaled manual-reset
  event handle (Initialize/Resume/SetPriority/Wait/Close all behave).
- Modes: `job_threads_real` (file) -> REAL; `job_threads_coop` -> COOP(0);
  `job_threads_cap` (file content = integer, default 1 if unparseable) ->
  CAP n; no files -> compiled default. This build's compiled default:
  **CAP 2** (`JOBTHR_MODE_DEFAULT=1 JOBTHR_CAP_DEFAULT=2` baked by
  build_jobthr.sh env defaults... note: script defaults are MODE=0/CAP=2,
  this NRO was built with MODE=1 exported). Rebuild the final artifact with:
  `JOBTHR_MODE_DEFAULT=1 JOBTHR_CAP_DEFAULT=2 bash build-local/jobthr_work/build_jobthr.sh`
  (under the flock/systemd limits). Census REAL rebuild: `JOBTHR_MODE_DEFAULT=0 ...`;
  gate-free control rebuild: `JOBTHR_GATE=0 bash build-local/jobthr_work/build_jobthr.sh`.

### Critical logging finding (Eden-only? bisect-verified)
Calling `f4_boot_log` from inside `__wrap_CreateThread` (i.e. inside
`BSThread::Initialize`) hangs Eden at the TES ExteriorCellLoader/IOManager
step — main thread spins, no exception, log stops after
"[IGDT] TES ctor before ExteriorCellLoader/IOManager/ModelLoader".
Bisection (all canonical-base, 120-150s Eden preflights):
- GATE=0 (my script, no guard): PASS. Canonical boot NRO: PASS.
- Silent wrap (count-only, REAL): PASS. Silent+vt-deref: PASS.
- Log-from-wrap (snprintf lines): FAIL. Const-string log-from-wrap: FAIL.
  No-fopen + log: FAIL. (fopen alone and snprintf alone exonerated.)
- v2 ring + SetEvent flush: FAIL (SetEvent never fires here; also CAP2
  refusal confound). v3 ring + flush-on-any-log: FAIL (flush lines printed,
  then same TES hang).
- v4 (no io/log in wrap; resolve-at-M0; main-thread-only flush): PASS in
  REAL, CAP2, and COOP-flag modes.
Mechanism not fully understood (suspect Eden FS/dynarmic interaction with
extra boot.log writes inside Initialize's ScopedMemoryContext window);
treat as an Eden-harness hazard: **do not log from thread-creation
interposition on Eden**. HW may not reproduce it — the HW gate build uses
the same v4 design either way (deferred main-thread flush).

First attempt (nvkframe base, v1 guard with in-wrap logging) also failed
Eden at SWFPROBE — different stall (menu_swf_probe Loader2 ctor in Eden),
base abandoned.

## 3. Evidence (Eden preflight, baseline profile = M1..M6 markers, no exceptions)

All runs: `tools-local/eden_preflight.sh --name <n> --secs 150 <nro>`
under the flock/systemd limits above. Boot logs saved in
`build-local/jobthr_work/evidence/`; full captures in
`/tmp/opencode/eden_preflight/runs/<name>.{log,boot.log,result.json}`
(small ones kept; >50MB ones deleted per limits).

| Build | Preflight | Result |
|-------|-----------|--------|
| canonical `boot/f4boot.nro` (control) | jobthr_basecheck | PASS (M6 clean) |
| jobthr GATE=0 (canonical-copy, no guard) `out/f4boot_nogate.nro` | jobthr_nogate | **PASS** |
| v4 REAL (`out/f4boot_v4real.nro`, md5 b585f1e7…) | jobthr_v4real | **PASS** + census (4 creates, above) |
| **v4 CAP2 default/final** (`out/f4boot_jobthr_cap2.nro`, md5 e9aaef06…) | jobthr_cap2v4 | **PASS** (#1,#2 REAL; #3,#4 REFUSE) |
| same CAP2 NRO + `job_threads_coop` flag file in sdmc | jobthr_coopflag | **PASS** (all REFUSE, mode=COOP) — flag removed after run |

Final ELF checks: `BSThread::Initialize` calls `__wrap_CreateThread`
(@0x26375f4 bl); `FUN_141b63210` stub @0xb5d20; stage-safe wrapper linked.

## 4. HW test (for main session)
See `build-local/jobthr_work/HW_TEST.md`. Summary: deploy
`out/f4boot_jobthr_cap2.nro`; A/B by presence/content of
`sdmc:/switch/f4data/job_threads_real|job_threads_coop|job_threads_cap`
(no rebuilds). Expected `[jobthr]` lines + frame-advance criteria and the
cap-bisect reading (cap=1 -> Pathing only; cap=3 -> +IOManager) are in that
file. Note COOP/CAP fake the IOManager thread permanently — Eden reached M6
clean in both, but watch HW past first frames for IO starvation effects.

## 5. Files
- `build-local/jobthr_work/f4_jobthr_guard.cpp` (v4 gate), `build_jobthr.sh`
  (canonical-copy build, writes only under jobthr_work/),
  `f4_vk_renderer.cpp` (snapshot copy of canonical renderer),
  `inputs/` (snapshot of canonical LINKDIR/data_work9 inputs, 19:09),
  `HW_TEST.md`, `evidence/*.boot.log` (5 logs),
  `out/f4boot_jobthr_cap2.nro/.elf` (final, CAP2 default),
  `out/f4boot_v4real.nro/.elf` (REAL census build),
  `out/f4boot_nogate.nro` (GATE=0 control build).
- Kept forensics: `f4_jobthr_guard_v1.cpp.bak`,
  `build_jobthr_nvkframebase.sh.bak`, `evidence/census_partial_90s.boot.log`.
- This report: `/tmp/opencode/jobthr_report.md`.
- No edits under `f4_decomp/` or `megaton/`; no canonical source edits
  (snapshot copies only). No Switch contact.
