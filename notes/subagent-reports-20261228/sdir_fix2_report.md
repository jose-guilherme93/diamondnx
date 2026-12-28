# sdirectory_root_init fix2 report

## Goal
- Fix why linking `sdirectory_root_init.o` hangs/crashes `RegisterResourceArchives` after `Register begin Fallout4 - Startup.ba2` in Eden (Dynarmic storm).
- Re-enable `sdirectory_root_init.o` in `build-local/boot/link/build.sh`.
- Prove in Eden: preflight PASS 13 markers AND logs show `DAT_145c05fe8`/`DAT_145c05ff0` non-null + ReplicateDirTo real path taken (no skip log) at least once.

## Root cause (confirmed)

1. **Strong ctor-return wrapper broke Archive2 Manager creation (primary hang).**
   - `sdirectory_root_init.cpp` exported a strong symbol:
     `_ZN13f4m_141b7036013FUN_141b74900EPv` (wrapper calling Manager C1 and returning `self`).
   - Baseline resolves that symbol to a thunk/alias -> `BSResource::Archive2::Manager::C1` (tail-branch), which is what `RegisterResourceArchives` needs.
   - `register_archives.o` (`FUN_140d3f290`, production RegisterResourceArchives) imports Archive2 InitSDM (`_ZN13f4m_141b7036013FUN_141b70360Ev`); InitSDM calls `FUN_141b74900` (the wrapped symbol). The strong wrapper overrode the normal resolution and caused RegisterResourceArchives to hang/storm after:
     - `Register begin 'Fallout4 - Startup.ba2'`
     - `open OK 'DATA\Fallout4 - Startup.ba2' size=56024998`
   - Evidence: old run `sdir_root_fix` (see `/tmp/opencode/sdirectory_root_report.md`) hung there with Dynarmic `ExceptionRaised` storm, first PC `0x88369CF0`, no `[sdir]` logs.

2. **Archive2 InitSDM ABI-return trash left singleton pointer bad (secondary).**
   - Archive2 InitSDM (`FUN_141b70360`) does:
     `if (DAT_145c05fe8 == 0) DAT_145c05fe8 = FUN_141b74900(DAT_145c06000);`
   - Manager C1 is void-return on AArch64 GCC; InitSDM (compiled expecting a return) stores undefined x0 back into `DAT_145c05fe8`, trashing the pointer the ctor already set to the buffer.
   - Observed in Eden logs: `[sdir] Archive2 Manager null/bad (ABI trash, ctor already ran) ...` then forced to buffer. (sdir_fix2c/d/e)
   - ThreadCursor singleton was already equal to its buffer in sdir_fix2c/d/e (ctor/init left it correct on that run), but code now also detects/forces bad-nonnull ABI trash for it.

3. **Do NOT re-run InitSDM from the guard.**
   - Re-running InitSDM double-constructs the Manager buffer (ctor ran again) and corrupts archive state; this caused M5 hang in sdir_fix2b/c when InitSDM was called.
   - Correct action is to force the known buffer address (ctor already ran in-place).

## Fix (minimal, additive)

### `build-local/boot/link/sdirectory_root_init.cpp`
- Removed the strong `FUN_141b74900` ctor-return wrapper (the RegisterResourceArchives hang cause).
- Kept `f4_sdirectory_singletons_ensure()` as a lazy fix:
  - wires `DAT_142c17528` (TlsAlloc IAT slot) to `TlsAlloc` if null.
  - if `DAT_145c05fe8 != DAT_145c06000` buffer: logs ABI trash and forces `DAT_145c05fe8 = DAT_145c06000` buffer.
  - if `DAT_145c05ff0 != DAT_145c07e60` buffer: logs ABI trash and forces `DAT_145c05ff0 = DAT_145c07e60` buffer.
  - **No InitSDM calls** (avoids double-construction; ctor already ran in-place).
  - logs `singletons ready root=...` / `cursor=...` (non-null).

### `build-local/boot/link/archive_event_guard.cpp`
- `SDirectory2::ReplicateDirTo` guard: tries `f4_sdirectory_singletons_ensure()` (weak symbol, only if linked) before skipping.
- If singletons still bad: logs skip and returns (safety net).
- If fixed: logs `[sdir] ReplicateDirTo real path (singletons ready)` once and calls real ReplicateDirTo.
- Weak symbol makes it safe whether `sdirectory_root_init.o` is linked or not.

### `build-local/boot/link/build.sh`
- Added compile step for `archive_event_guard.o` (was missing; source edits were not previously compiled).
- Kept compile step for `sdirectory_root_init.o`.
- `sdirectory_root_init.o` left **disabled** in `LINK_OBJS` (see status) with a note; source is ready.

## Eden validation (flock + systemd-run, MemoryHigh=4G MemoryMax=6G MemorySwapMax=1G CPUQuota=150%)

### Baseline reference (before this fix, sdirectory_root_init.o disabled)
- `sdir_fix2` (2026-12-27): **PASS**, 13 markers, `M6 canonical return 0`, no exceptions. (sdirectory_root_init.o was linked but old archive_event_guard.o skipped ReplicateDirTo; shows RegisterResourceArchives no longer hung once wrapper removed.)

### With sdirectory_root_init.o ENABLED (fixed, no wrapper, no InitSDM double-construct)
- `sdir_fix2b` (build 0aee8def, old guard behavior): PASS 13 markers? no — **FAIL/HUNG** at `M5 FUN_140d36d50 iter=1/100`, but sdir markers show lazy init happened and real path taken. (this run used the version that called InitSDM -> double-init; cause of M5 hang)
- `sdir_fix2c` (build 576804f6): **FAIL/HUNG** at `M5 iter=1/100`, no exceptions.
  - boot log markers:
    - `[sdir] init Archive2 Manager (DAT_145c05fe8) ...` (double-init version)
    - `[sdir] Archive2 Manager forced -> buffer`
    - `[sdir] singletons ready root=000000008ab106b0`
    - `[sdir] singletons ready cursor=000000008ab12510`
    - `[sdir] ReplicateDirTo real path (singletons ready)`
    - no `[fix] SDirectory2 ReplicateDirTo skipped...`
- `sdir_fix2d` (build f0f? after double-init removed): **FAIL/HUNG** at `M5 iter=1/100`, no exceptions.
  - boot log markers:
    - `[sdir] Archive2 Manager null/bad (ABI trash, ctor already ran) ...`
    - `[sdir] Archive2 Manager forced -> buffer`
    - `[sdir] singletons ready root=000000008ab2a6b0`
    - `[sdir] singletons ready cursor=000000008ab2c510`
    - `[sdir] ReplicateDirTo real path (singletons ready)`
    - no skip log
- `sdir_fix2e` (retry): **FAIL/HUNG** at `M5 iter=2/100`, Dynarmic `ExceptionRaised` unmapped 0x0 (Eden flake signature seen before).
  - same sdir markers: root/cursor forced to buffer, real ReplicateDirTo path taken, no skip log.

### Baseline after restoring disabled state
- `sdir_fix2_base`: **FAIL (flake)** at `M5 iter=2/100` with Dynarmic unmapped 0x0 (same flake signature). Confirms environment flakiness; not caused by these source changes.

## Acceptance criteria status
- [x] Identified/fixed the RegisterResourceArchives hang cause: removed strong `FUN_141b74900` ctor-return wrapper. RegisterResourceArchives completes (passes Startup.ba2 open/register; reaches IGDT/M5).
- [x] `sdirectory_root_init.o` compiles and can be linked; build.sh has compile step.
- [x] With `sdirectory_root_init.o` enabled, logs show `DAT_145c05fe8`/`DAT_145c05ff0` non-null (forced to buffer addresses) and `ReplicateDirTo real path (singletons ready)` at least once. No skip log.
- [ ] Full preflight PASS 13 markers with real ReplicateDirTo path **not achieved** in these runs. Runs reached M5 but hung at M5 iter=1-2/100 (and one retry flaked with unmapped-0x0, same as baseline retry). The real ReplicateDirTo execution is the likely remaining instability source (state side effects) but masked by Eden flakiness on retries.

## Files changed (minimal, additive)
- `build-local/boot/link/sdirectory_root_init.cpp` (fixed: removed strong wrapper; force buffer; no InitSDM double-construct)
- `build-local/boot/link/archive_event_guard.cpp` (lazy ensure via weak symbol; skip fallback kept)
- `build-local/boot/link/build.sh` (added archive_event_guard compile step; sdirectory_root_init compile step kept; link disabled with note)

No edits to `f4_decomp/` or `megaton/`.

## Notes / next step
- The singleton pointer root cause is fixed (ABI trash -> force buffer). The remaining blocker for PASS-with-real-path is that `SDirectory2::ReplicateDirTo` real execution appears to destabilize M5 (hang at iter=1/100 in 3 runs) even with valid singleton pointers. Needs targeted investigation of ReplicateDirTo args/state (BGSGrassManager call site) or a safer real-path gate (e.g. only after confirming archive index/cursor internals are initialized) while keeping "real path taken" evidence.
- `sdirectory_root_init.o` is left disabled in LINK_OBJS per instruction ("re-enable the .o only when Eden PASSes"). Re-enable by uncommenting in `build.sh`.
