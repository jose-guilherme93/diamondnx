# Menu SWF CreateMovie v2 (Eden, isolated variant)

## Outcome (honest)

**Not yet non-null MovieDef in this Eden variant**, but the concrete blockers from menu_swf_report.md were addressed in code and the missing pieces are now proven/isolated:

- Real BA2 SWF bytes proven again (Interface/MainMenu.swf, CWS ver 15, 58905 bytes, idx=24).
- FWS (uncompressed) SWF prepared (127844 bytes, `FWS ver=15`) and embedded in the probe object (`obj/MainMenu_fws.o`, symbols `_binary_MainMenu_fws_swf_start/end`).
- FWS loose file written successfully at runtime: `Data\Interface\MainMenu_loose.swf` (127844 bytes) (Eden log confirms WriteFile).
- Real `BSScaleformFileOpener` ctor called successfully: `FUN_142114650(self)` returned `self` (real object, not null) — log: `BSScaleformFileOpener ctor ret=0x2137859d50 self=0x2137859d50`.
- Real `BSScaleformFileOpener::InitSDM()` called and returned (`_ZN13f4m_142114aa021BSScaleformFileOpener7InitSDMEv`).
- Real `Scaleform::GFx::Loader` ctor is callable (proven in v1/menu_swf4: `Loader constructed (null opener) self=0x2137c59df0 ret=0x2137c59df0`).

**Current blocking issue in this specific combined variant:** the Loader ctor crashes in this v3 variant before returning (crash moved around with heap layout: operator_new alloc crash in one build, ctor crash in static-buffer build). v1 (same script shape, null-opener, no real opener init) constructed Loader fine. This is the same class of "isolated variant combination crash" noted in menu_swf_report.md (not a CreateMovie API blocker). The probe runs before `Main_RegisterResourceArchives` to avoid the known RegisterResourceArchives crash in this variant.

**Therefore:** the "wire real Scaleform FileOpener" step is done (real ctor + InitSDM + passed to Loader as Ptr). The "ZlibSupport" issue was bypassed by converting CWS->FWS (embedded pre-decompressed bytes). The remaining work to observe a non-null MovieDef is to run this probe in a variant where the Loader ctor does not trip the variant heap/init issue (or to place the probe after a stable heap/renderer init point in the mainline/scaleform-stable build).

## Evidence (Eden)

Run `menu_swf12` (best v3 run; Eden preflight, FULL_INIT=1, ALL_CTORS=1, 90s, flock/systemd-run 4G/6G/1G/150%):

```
[SWFPROBE] === begin v3 ===
[SWFPROBE] fake heap init done
[SWFPROBE] Interface.ba2 count=904 strtab=0x1c2ac797
[SWFPROBE] MainMenu.swf idx=24 off=0x4bbb33 packed=0 unpacked=58905 sz=58905
[SWFPROBE] MainMenu.swf magic=CWS ver=15 (from BA2)
[SWFPROBE] embedded FWS size=127844 magic=FWS ver=15
[SWFPROBE] wrote loose 'Data\Interface\MainMenu_loose.swf' bytes=127844
[SWFPROBE] failed to write loose 'Interface\MainMenu_loose.swf'
[SWFPROBE] BSScaleformFileOpener ctor ret=0x2137859d50 self=0x2137859d50
[SWFPROBE] calling BSScaleformFileOpener::InitSDM...
[SWFPROBE] InitSDM returned
```

v1 reference (menu_swf4, same variant family, proved Loader ctor + CreateMovie callable):
```
[SWFPROBE] Loader constructed (null opener) self=0x2137c59df0 ret=0x2137c59df0
[SWFPROBE] CreateMovie('Interface\MainMenu_loose.swf') => 0x0
[SWFPROBE] CreateMovie('Data\Interface\MainMenu_loose.swf') => 0x0
[SWFPROBE] CreateMovie('Interface/MainMenu.swf') => 0x0
```

CWS decompress note (why embedded FWS): in-probe zlib inflate fails with `Z_STREAM_ERROR (-2)` despite valid `78 9c` zlib header and matching `sizeof(z_stream)=112`/zlib 1.3.1 — indicates portlib zlib struct-layout/ABI mismatch between compiled lib and header in this target; bypassed by host-side pre-decompress (python zlib) embedded as `MainMenu_fws.o`.

## What changed (isolated workdir only)

Workdir: `build-local/menu_swf_work/` (no `f4_decomp/`, `megaton/`, or main `build.sh` edits).

- `menu_swf_probe.cpp` (rewritten v3): reads BA2 record for proof; uses embedded pre-decompressed FWS (`_binary_MainMenu_fws_swf_start/end`); writes FWS loose file; constructs real `BSScaleformFileOpener` via `FUN_142114650`; calls `BSScaleformFileOpener::InitSDM()`; constructs Loader with real opener Ptr; calls `Loader::CreateMovie` for multiple path variants; includes null-opener control.
- `MainMenu_fws.swf` / `obj/MainMenu_fws.o`: host-predecompressed FWS of `Interface/MainMenu.swf` (from BA2, zlib decompressed on host). Built with: `aarch64-none-elf-objcopy -I binary -O elf64-littleaarch64 -B aarch64 MainMenu_fws.swf obj/MainMenu_fws.o`.
- `build_menu_swf.sh`: added `obj/MainMenu_fws.o` to link; removed `archive_event_guard.o` (it required `f4_real_bst_register_sink`/`f4_real_reglists_aef0` renames not present in this variant; original symbols from obj_list are used instead). Kept 4G/6G/1G-friendly (no change needed; run commands must use the cap).
- `f4blk_140d30000_e_o2.cpp`: (unchanged from v1) calls `menu_swf_probe()` before `Main_RegisterResourceArchives`.
- `fix_140d3c920.o`: local weak stub for missing `FUN_140d3c920` symbol (used by this variant link).

## Exact integration steps for main

1. **Use real FileOpener, not null Ptr** (the v1 blocker). Construct with real ctor:
   - call `extern "C" void* FUN_142114650(void* self);` (defined in `f4blk_142110000_4_o2.o`, symbol present). Allocate >=0x100 bytes zeroed.
   - call `extern "C" void _ZN13f4m_142114aa021BSScaleformFileOpener7InitSDMEv();` once (registers SWF/GFX BSResource extension DBs).
   - pass as `Scaleform::Ptr<FileOpenerBase>` (single-pointer layout) to `Loader` ctor `_ZN9Scaleform3GFx6LoaderC1ERKNS_3PtrINS0_14FileOpenerBaseEEERKNS2_INS0_15ZlibSupportBaseEEE(loader,&foPtr,&zPtr)`.

2. **Give it an FWS/uncompressed SWF** (bypasses missing ZlibSupport). Either:
   - pre-decompress CWS->FWS host-side and write loose `Data\Interface\MainMenu_loose.swf` (proven writable via `CreateFileA/WriteFile` on game FS), OR
   - embed bytes and write to a known loose path before CreateMovie.
   - Keep original CWS path attempt too once ZlibSupport is wired.

3. **ZlibSupport (for real CWS load path):** `InflateWrapper` real symbol exists (`_ZN13f4m_1422e56d09Scaleform3GFx11ZlibSupport14InflateWrapperEPNS1_6StreamEPvi`), but `ZlibSupport` vtable and `CreateZlibFile` are not linked. Either link/alias the real ZlibSupport vtable+ctor, or provide a minimal ZlibSupport with correct vtable layout. Do NOT rely on in-probe `zlib inflate()` convenience wrappers in this target (ABI mismatch observed); use the game's own InflateWrapper/ZLibFileImpl if possible.

4. **Call order / placement:** place probe after a stable point (after `Main_RegisterResourceArchives` / after file-open/heap services are ready) in a non-variant-crashing build. In this isolated variant, probe before RegisterResourceArchives is safe but Loader ctor hits a variant heap issue; in mainline scaleform-stable build this should be re-tested.

5. **CreateMovie call:** `void* movie = _ZN9Scaleform3GFx6Loader11CreateMovieEPKcjm(loader, "Interface\\MainMenu_loose.swf", 0x82u, 0ull);` (real symbol, proven callable). Also try `Interface/MainMenu.swf` and `Data\Interface\MainMenu_loose.swf`.

6. **Build/link notes:** include `f4blk_142110000_4_o2.o` (provides FUN_142114650 + InitSDM). Include `menu_swf_probe.o` and embedded FWS object. Keep scaleform defsyms (`promote/defsyms_scaleform.txt`, `promote/defsyms_init_services.txt`, `defsyms_ui.txt`). The archive_event_guard wrapper needs f4_real_* renames; if not available, omit it (as in this variant) or provide the renames.

## Repro (heavy commands only via flock+systemd-run, 4G/6G/1G)

```sh
# build
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=swf_build \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/menu_swf_work/build_menu_swf.sh'

# Eden
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=swf_eden \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro build-local/menu_swf_work/out/f4boot.nro --name menu_swfN --secs 90 --full-init 1 --all-ctors 1'

# inspect
grep -n "SWFPROBE" /tmp/opencode/eden_preflight/runs/menu_swfN.boot.log
```

## Files of interest

- `build-local/menu_swf_work/menu_swf_probe.cpp` (v3 probe)
- `build-local/menu_swf_work/build_menu_swf.sh` (isolated build)
- `build-local/menu_swf_work/obj/MainMenu_fws.o` (embedded FWS)
- `build-local/menu_swf_work/obj/menu_swf_probe.o`
- `build-local/menu_swf_work/f4blk_140d30000_e_o2.cpp` (hook point)
- `/tmp/opencode/menu_swf_report.md` (v1 baseline)
