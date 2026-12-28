# data_work9 integration into main boot build

## Result
- Main build: `bash build-local/boot/link/build.sh --link-only` PASS (rc=0).
- Eden preflight: `tools-local/eden_preflight.sh --full-init 1 --all-ctors 1 --secs 180`
  - STATUS: **PASS**
  - run: `f4boot_20261227-111728_185856`
  - eden_rc=124 timeout=True app_clean_exit=True app_hung=False
  - last_marker: `M6 canonical return 0 (single fsdev mount)`
  - missing_markers: none (13 present)
  - exceptions/fatal/unhandled: none
  - artifacts:
    - `/tmp/opencode/eden_preflight/runs/f4boot_20261227-111728_185856.boot.log`
    - `/tmp/opencode/eden_preflight/runs/f4boot_20261227-111728_185856.log`
    - `/tmp/opencode/eden_preflight/runs/f4boot_20261227-111728_185856.result.json`

## Real ESM/BA2 evidence (boot log)
- M3f forced + Main_InitGameData ran:
  - `[IGDT] M3f condition false -> forcing Main_InitGameData (work8 test)`
  - `[IGDT] Main_InitGameData ENTER` / `EXIT`
  - `[M3f] after 140d3eff0`
  - `[IGDT] M3f SKIP FUN_141ca3a10 LoadQueuedPriority (hang guard work9)` (step-12 hang guard kept)
- Real OpenTES/BSFile + TES4 parse (Fallout4.esm + all 7 DLC ESMs):
  - `OpenTES path='DATA//Fallout4.esm' ... BSFile Open ret=1 good=1 size=330745373`
  - `TES4 HEADER ... magic=TES4 (0x34534554) ... formVersion=131 fileSize=330745373`
  - `HEDR version=1.000 recordCount=1741622 nextFormID=0xff24a3eb`
  - top-level GRUP/record walk logged (GMST/KYWD/LCRT/AACT/TRNS/CMPO/TXST/GLOB ...)
  - same real parse for DLCCoast/DLCNukaWorld/DLCRobot/DLCworkshop02/DLCworkshop03/DLCworkshop01.
- Real Archive2/BA2 probe (inside Main_InitGameData, after FUN_140d3f290):
  - `Archive2::Register('Fallout4 - Interface.ba2')` -> BTDX header ver=1 type=GNRL count=904 strtab=0x1c2ac797
  - found `Interface/MainMenu.swf` (index=24 dataOffset=0x4bbb33 unpacked=58905), first bytes `CWS` (hexmagic=435753)
  - `Archive2::Register('Fallout4 - Startup.ba2')` -> count=72
  - BA2 read magic `BTDX` (0x42544458)

## Exact files changed

### Modified
- `build-local/boot/link/build.sh`
  - after obj_list generation, replaces patched objects with `build-local/boot/link/data_work9/obj/*` (keeps `build-local/boot/obj` originals intact).
  - adds `data_work9/obj/bsfile_tes.o` and `data_work9/obj/bsfile4.o` to LINK_OBJS before `@obj_list.txt` (strong overrides weak stubs).
  - fails build if replacement step errors.

### Added (copied from `build-local/saved_work/data_work9/patches/`)
- `build-local/boot/link/data_work9/src/bsfile_tes.cpp` (real BSFile/TESFile class+vtable, OpenTES header parser, Archive2 probe, strong AutoScrapBuffer)
- `build-local/boot/link/data_work9/src/f4blk_141b50000_4_f4.cpp` (real BSFile ctor)
- `build-local/boot/link/data_work9/src/f4blk_140d30000_6_o2.cpp` (M3f force + skip LoadQueuedPriority hang + M5 frame skip after iter1)
- `build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp` (InitTES guards)
- `build-local/boot/link/data_work9/src/f4blk_140d30000_e_o2.cpp` (Main_InitGameData logging + BA2 probe call)
- `build-local/boot/link/data_work9/src/f4blk_140d30000_a_f4.cpp` (OnIdle_UpdateVegetationCollisions NULL Player guard)
- `build-local/boot/link/data_work9/src/f4blk_140120000_d_f4.cpp` (skip weak LoadTESInfo helper)
- `build-local/boot/link/data_work9/src/f4blk_140120000_e_f5.cpp` (OpenTES routes DATA\ through BSFile, real parse)
- `build-local/boot/link/data_work9/src/f4blk_140110000_5_f4.cpp` (BuildFileList logs)
- `build-local/boot/link/data_work9/src/f4blk_140110000_6_o2.cpp` (FAI FILETIME/WIN32_FIND_DATAA layout fix)
- `build-local/boot/link/data_work9/src/f4g_1400f4700.cpp` (TES ctor guards)
- `build-local/boot/link/data_work9/src/f4g_14018faf0.cpp` (grass guard)
- `build-local/boot/link/data_work9/src/igdt_shim.cpp` (IGDT starter/worker hook source; merged object used)
- `build-local/boot/link/data_work9/obj/*.o` prebuilt patched objects used by build:
  - `bsfile_tes.o`, `bsfile4.o`
  - `f4blk_140d30000_6_o2.o`, `f4blk_140d30000_7_o2.o`, `f4blk_140d30000_e_o2.o`, `f4blk_140d30000_a_f4.o`
  - `f4blk_140120000_d_f4.o`, `f4blk_140120000_e_f5.o`
  - `f4blk_140110000_5_f4.o`, `f4blk_140110000_6_o2.o`
  - `f4g_1400f4700.o`, `f4g_14018faf0.o`
  - `f4blk_140d50000_3_o2.merged.o` (+ `f4blk_140d50000_3_o2.patched.o`, `igdt_shim.o` kept)

## Notes / constraints honored
- No edits to `f4_decomp/` or `megaton/`.
- No changes to `build-local/boot/obj` originals; replacements applied via obj_list.
- Heavy build/preflight run under `flock /tmp/opencode/eden_heavy.lock` + `systemd-run --user --scope --quiet --collect --unit=...` with `MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`.
- Step-12 hang path kept safe by skipping `FUN_141ca3a10` (LoadQueuedPriority) after forced Main_InitGameData; M3f data init still runs.
- Main `FUN_140d3f290` (Main_RegisterResourceArchives) remains weak stub in main; BA2 registration evidence is via the real Archive2::Register probe (as in work9). Wiring full production archive registration is a follow-up.
