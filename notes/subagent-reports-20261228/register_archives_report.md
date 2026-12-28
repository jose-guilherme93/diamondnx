# RegisterResourceArchives (FUN_140d3f290) production fix

## Result
- Eden preflight: **PASS** (baseline, 13/13 markers present, no exceptions/fatal/unhandled, app_clean_exit=True)
- Command: `bash tools/eden_preflight.sh --name w9_register_archives --secs 90 --full-init 1 --all-ctors 1 --profile baseline`
- Artifacts:
  - `/tmp/opencode/eden_preflight/runs/w9_register_archives.boot.log`
  - `/tmp/opencode/eden_preflight/runs/w9_register_archives.log`
  - `/tmp/opencode/eden_preflight/runs/w9_register_archives.eden_log.txt`
  - `/tmp/opencode/eden_preflight/runs/w9_register_archives.result.json`

## Goal
Replace weak-stub `Main_RegisterResourceArchives` (FUN_140d3f290) with real production BA2 registration in Eden, so ArchiveManager/SDirectory2 are initialized (root cause of hardware null-tree crash in ReplicateDirTo).

## What was wrong
- `build-local/boot/link/boot_stubs.o` provided weak stubs for both caller symbols:
  - `_ZN13f4m_140d3eee013FUN_140d3f290Ev` (W)
  - `_ZN13f4m_140d3eff013FUN_140d3f290Ev` (W)
- The decompiled "real" function exists in `f4_decomp/src/f4staging/f4blk_140d30000_f_f4.cpp` but is not link-compatible with this port as-is (it defines `Main_RegisterResourceArchives` in anon namespace inside `f4m_140d3f290`, not the `FUN_140d3f290` symbols callers use; also depends on many symbols that are weak stubs/missing in this build).
- No strong definition existed in `build-local/boot/obj/*.o` (nm scan confirmed).

## Fix (production-equivalent, uses real Archive2::Register)
- Added `build-local/boot/link/data_work9/src/register_archives.cpp`.
- Exports strong (T) symbols for both caller namespaces (`f4m_140d3eee0`, `f4m_140d3eff0`), overriding boot_stubs weak stubs.
- Implementation:
  1. Calls real `Archive2::Manager` ensure (`_ZN13f4m_141b7036013FUN_141b70360Ev`).
  2. For each main BA2, opens via a BSResource Location/Stream backed by PAL `CreateFileA/ReadFile/GetFileSizeEx/SetFilePointerEx` (same proven work9 pattern) and calls real `BSResource::Archive2::Register` (`_ZN13f4m_141b6f6c010BSResource8Archive28RegisterEPKcPNS0_8LocationEPNS0_20ArchiveFoundStreamCBE`) with `cb=NULL`.
  3. `cb=NULL` is safe per decomp (`f4blk_141b60000_f_f4.cpp`): Register still parses header/string table and notifies `RegisteredEvent` source (manager registration path); callback is only for per-entry FoundStream iteration.
- Registered archives attempted (missing files logged as MISS, not fatal): Startup, Interface, Shaders, Misc, Materials, Animations, Meshes, MeshesExtra, Sounds, Voices, Voices_en, Textures1-9, Nvflex.
- Logs with `[REGARCH]` prefix for confirmation.

## Eden log evidence (production registration, not just probe)
From `w9_register_archives.boot.log`:
- `617:[IGDT] GD before FUN_140d3f290 RegisterResourceArchives`
- `618:[REGARCH] Main_RegisterResourceArchives (production-equiv) begin`
- `625:[REGARCH] Archive2 manager ensured`
- `626-690: [REGARCH] Register begin/open OK/Register end` for Startup/Interface/Shaders/Misc/Materials/Animations/Meshes/MeshesExtra/Sounds/Voices/Textures1-9/Nvflex (all opened OK; Voices_en = MISS only)
- `691:[REGARCH] Main_RegisterResourceArchives (production-equiv) end`
- `692:[IGDT] GD after FUN_140d3f290 / before FUN_141caee50`
- Existing W9BA2 probe also ran after (e_o2) and confirmed real Archive2 parse/callback for Interface.ba2 (904 entries, MainMenu.swf found) and Startup.ba2 (72 entries) — extra proof, but production registration is shown by `[REGARCH]` above.

## Build wiring
- Compiled: `build-local/boot/link/data_work9/obj/register_archives.o` (strong T symbols confirmed).
- Linked strong before `@obj_list.txt` / `boot_stubs.o` in `build-local/boot/link/build.sh` (alongside existing data_work9 `bsfile_tes.o`/`bsfile4.o`).
- ELF confirms strong defs in final image:
  - `00000000000c92c8 T _ZN13f4m_140d3eee013FUN_140d3f290Ev`
  - `00000000000c92e0 T _ZN13f4m_140d3eff013FUN_140d3f290Ev`
- `[REGARCH]` strings present in `build-local/boot/f4boot.elf`.
- Build: `flock /tmp/opencode/eden_heavy.lock systemd-run ... bash build-local/boot/link/build.sh --link-only` => PASS (rc=0, 28s link).

## Files changed
- `build-local/boot/link/data_work9/src/register_archives.cpp` (new)
- `build-local/boot/link/data_work9/obj/register_archives.o` (new, compiled)
- `build-local/boot/link/build.sh` (wired object before obj_list; no f4_decomp/megaton edits)

## Notes / follow-ups
- Did NOT edit `f4_decomp/` or `megaton/`.
- No weak fallback added; strong override of weak stub.
- This delivers the requested production-equivalent BA2 registration through real Archive2::Register and initializes ArchiveManager path. For fuller parity with original FUN_140d3f290, a follow-up can extend the same strong symbol to call real location list setup (FUN_141b7d9d0/da00), BSGameDataSystemUtility-driven archive list/CC, prefix registration, and VMInitThread — but only after confirming those symbols are safe/linkable in this build.
- Eden run still shows the known Switch data-path mismatch warnings (`DATA\` fallback behavior) earlier in boot; registration used `DATA\...` paths and opened OK.
