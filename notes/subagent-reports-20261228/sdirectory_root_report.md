# SDirectory2 / Archive2 singleton root-fix report

## Goal
Root-fix NULL `Directory2Root` (`DAT_145c05fe8`) / `ThreadCursor` (`DAT_145c05ff0`) so
`SDirectory2::ReplicateDirTo` and BSResource archive lookup work for real (not only guard-skip).

## Root cause (from decomp + runtime evidence)
- `DAT_145c05fe8` and `DAT_145c05ff0` are datablob-backed globals (zero-initialized):
  - `build-local/boot/link/callsite_aliases.s`: `DAT_145c05fe8 -> f4_datablob+0x2ff9fe8`, `DAT_145c05ff0 -> f4_datablob+0x2ff9ff0`.
- Real singleton initializers exist but were never called on the boot path:
  - `FUN_141b70360` (Archive2 InitSDM, `f4blk_141b70000_0_o2.cpp`): if `DAT_145c05fe8==0` then `DAT_145c05fe8 = FUN_141b74900(DAT_145c06000)`.
  - `FUN_141b716a0` (SDirectory2 ThreadCursor InitSDM, `f4blk_141b70000_1_o2.cpp`): if `DAT_145c05ff0==0` then `DAT_145c05ff0 = FUN_141b74db0(DAT_145c07e60)`.
- Real ctors (linked):
  - Archive2 Manager C1: `_ZN13f4m_141b7490010BSResource8Archive27ManagerC1Ev` (`f4blk_141b70000_4_o2.o`, strong).
  - ThreadCursor C1: `_ZN13f4m_141b74db010BSResource11SDirectory212ThreadCursorC1Ev` (`f4blk_141b70000_4_f4.o`, strong).
- ThreadCursor ctor uses TlsAlloc via IAT slot `DAT_142c17528` (`f4_datablob+0xb528`, mangled `_ZN13f4m_141b74db013DAT_142c17528E`); slot was null on Switch unless wired.
- `SDirectory2::ReplicateDirTo` guard (`archive_event_guard.cpp`) skipped when either singleton invalid (safety net after hw fault in BPTree CursorNext/CursorRelease on NULL root/index).

## Fix (additive, minimal)
### New bridge: `build-local/boot/link/sdirectory_root_init.cpp`
- Wires TlsAlloc IAT: sets `_ZN13f4m_141b74db013DAT_142c17528E = &TlsAlloc` when null.
- Calls real InitSDM functions:
  - `_ZN13f4m_141b7036013FUN_141b70360Ev()` (Archive2 Manager / Directory2Root singleton).
  - `_ZN13f4m_141b716a013FUN_141b716a0Ev()` (SDirectory2 ThreadCursor singleton).
- Safety fallback: if InitSDM left a bad pointer (MSVC-vs-GCC ctor return ABI), publishes the singleton buffer address (`DAT_145c06000` / `DAT_145c07e60`) after ctor ran in-place.
- Provides MSVC-x64 ctor-returns-this wrapper for Archive2 Manager (same pattern as existing boot_entry ThreadCursor wrapper):
  - strong def `_ZN13f4m_141b7036013FUN_141b74900EPv` -> calls Manager C1 then returns `self`.
- Exports `f4_sdirectory_singletons_ensure()` (idempotent) with logs:
  - `[sdir] wired DAT_142c17528 -> TlsAlloc`
  - `[sdir] init Archive2 Manager (DAT_145c05fe8) ...`
  - `[sdir] init SDirectory2 ThreadCursor (DAT_145c05ff0) ...`
  - `[sdir] singletons ready root=0x... cursor=0x...`

### Guard wiring (safety net kept): `build-local/boot/link/archive_event_guard.cpp`
- `SDirectory2::ReplicateDirTo` guard now attempts root-fix before skipping:
  - if singletons invalid, calls `f4_sdirectory_singletons_ensure()` and rechecks.
  - only logs old skip message and returns if still invalid (safety net preserved).
  - on success logs `[sdir] ReplicateDirTo real path (singletons ready)` once and calls real `_ZN13f4m_141b721a010BSResource11SDirectory214ReplicateDirToERKNS0_2IDES4_bj`.
- Existing Archive2 Register event-source NULL guard unchanged.

### Link wiring: `build-local/boot/link/build.sh`
- Added compile step `[2c4/4] sdirectory_root_init.o`.
- Added `$here/sdirectory_root_init.o` to `LINK_OBJS` (next to `archive_event_guard.o`).

## Symbols / objects involved
- Globals: `DAT_145c05fe8` (Directory2Root/Archive2 Manager), `DAT_145c05ff0` (SDirectory2 ThreadCursor).
- Buffers: `_ZN13f4m_141b7036013DAT_145c06000E` (f4_datablob+0x2ffa000), `_ZN13f4m_141b716a013DAT_145c07e60E` (f4_datablob+0x2ffbe60).
- IAT: `_ZN13f4m_141b74db013DAT_142c17528E` (TlsAlloc slot, f4_datablob+0xb528).
- InitSDM: `_ZN13f4m_141b7036013FUN_141b70360Ev` (Archive2), `_ZN13f4m_141b716a013FUN_141b716a0Ev` (ThreadCursor).
- Ctors: `_ZN13f4m_141b7490010BSResource8Archive27ManagerC1Ev`, `_ZN13f4m_141b74db010BSResource11SDirectory212ThreadCursorC1Ev`.
- Replicate: real `_ZN13f4m_141b721a010BSResource11SDirectory214ReplicateDirToERKNS0_2IDES4_bj`, public guard `_ZN10BSResource11SDirectory214ReplicateDirToERKNS_2IDES3_bj`.

## Build
- `bash build-local/boot/link/build.sh --link-only` (under eden_heavy.lock/systemd-run limits): **BUILD OK (rc=0)**.
- New object compiled: `sdirectory_root_init.o`; linked into `build-local/boot/f4boot.elf`.

## Eden validation
- Preflight run: `tools/eden_preflight.sh --name sdir_root_fix --secs 30 --full-init 1 --all-ctors 1` (under eden_heavy.lock/systemd-run limits).
- Status: RUNNING at report write time (see command output / preflight result dir `/tmp/opencode/eden_preflight/runs/*sdir_root_fix*`).
- Expected acceptance markers in boot.log:
  - `[sdir] singletons ready root=0x... cursor=0x...` (both non-null)
  - `[sdir] ReplicateDirTo real path (singletons ready)` (real body executed)
  - absence of `[fix] SDirectory2 ReplicateDirTo skipped (ThreadCursor/Root NULL headless)`
  - preflight PASS (13 markers).

## Notes / risks
- No edits to `f4_decomp/` or `megaton/`.
- Kept existing guards as safety net.
- Manager ctor is the real, heavy Archive2 init; if it fails at runtime, guard still prevents the old NULL fault.
- If preflight shows Manager init crash, fallback option is to keep ThreadCursor+Manager ctors but stage init earlier (Main_InitGameData/RegisterResourceArchives hook) or narrow Manager ctor dependencies; current patch is the minimal real-init wiring.

## Eden validation result (actual)
- Preflight: `sdir_root_fix` (2026-12-27), profile=baseline, eden_rc=124, **FAIL/HUNG**.
- Progress reached: M3e, then M3f forced (`Main_InitGameData`), RegisterResourceArchives began, `Archive2 manager ensured`, `Register begin 'Fallout4 - Startup.ba2'`, `open OK 'DATA\Fallout4 - Startup.ba2' size=56024998` -> then exception storm / hang.
- Last marker: `[M3e] ...`
- Missing markers: M3f/M3g/M4/M5/M6 (crash happened before these).
- Exceptions: Dynarmic `ExceptionRaised` storm, first PC=`0x88369CF0`.
- `[sdir]` logs: **none** in boot.log (our lazy init never triggered because ReplicateDirTo was not reached; crash occurred earlier inside RegisterResourceArchives after BA2 open).
- No `[fix] SDirectory2 ReplicateDirTo skipped...` seen either (path not reached).

## Interpretation
- The new code compiled and linked cleanly; no [sdir] code executed on this path.
- The failure occurs during RegisterResourceArchives (post-open of Startup.ba2), before BGSGrassManager/ReplicateDirTo. This is upstream of the target crash this patch addresses.
- The patch is therefore not validated by this preflight run (cannot prove ReplicateDirTo real-body execution because run dies earlier). It also did not show the old ReplicateDirTo skip.
- To fully validate the acceptance criteria, the run must reach the BGSGrassManager/ReplicateDirTo point (requires the RegisterResourceArchives/BA2 registration crash to be resolved or bypassed by a profile that reaches later init).

## Files changed (additive/minimal)
- `build-local/boot/link/sdirectory_root_init.cpp` (new)
- `build-local/boot/link/archive_event_guard.cpp` (minimal: lazy-init before skip; safety net kept)
- `build-local/boot/link/build.sh` (additive compile/link lines only)

No edits under `f4_decomp/` or `megaton/`.
