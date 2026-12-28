# Menu SWF CreateMovie proof (Eden, isolated variant)

## Result (proven / blocker)

**Partial proof + precise blocker (real CreateMovie attempted):**

Eden run `menu_swf4` (FULL_INIT=1, ALL_CTORS=1, isolated, 90s, heavy flock/systemd-run) reached the probe and executed the real Scaleform Loader path:

- `[SWFPROBE] Interface.ba2 count=904 strtab=0x1c2ac797`
- `[SWFPROBE] MainMenu.swf idx=24 off=0x4bbb33 packed=0 unpacked=58905 sz=58905`
- `[SWFPROBE] MainMenu.swf bytes read=58905 magic=CWS ver=15`  (real SWF bytes from `DATA\Fallout4 - Interface.ba2`, same as data_work9 proof)
- `[SWFPROBE] wrote loose 'Data\Interface\MainMenu_loose.swf' bytes=58905`
- `[SWFPROBE] fake heap init done`
- `[SWFPROBE] Loader constructed (null opener) self=0x2137c59df0 ret=0x2137c59df0`  (real `Scaleform::GFx::Loader` ctor)
- `[SWFPROBE] CreateMovie('Interface\MainMenu_loose.swf') => 0x0`
- `[SWFPROBE] CreateMovie('Data\Interface\MainMenu_loose.swf') => 0x0`
- `[SWFPROBE] CreateMovie('Interface/MainMenu.swf') => 0x0`
- `[SWFPROBE] === end ===`

Evidence: `/tmp/opencode/eden_preflight/runs/menu_swf4.boot.log` (copied summary in `build-local/menu_swf_work/evidence/`).

**What is proven:** real BA2 GNRL read yields the real `Interface/MainMenu.swf` (CWS, ver 15, 58905 bytes). The real `Scaleform::GFx::Loader` constructor succeeds. The real `Loader::CreateMovie` wrapper (`_ZN9Scaleform3GFx6Loader11CreateMovieEPKcjm` -> `f4m_142041120` -> `LoaderImpl::CreateMovie` 0x14212bf90) is callable and returns (no crash) but returns null MovieDef.

**Precise blocker:** Loader was constructed with null FileOpener/Zlib Ptrs (`PtrSlot{0}`) and no BSResource/ResourceLib/StateBag file-open binding. `LoaderImpl::CreateMovie` therefore cannot open the requested SWF path and returns null. Also no real `BSScaleformFileOpener` was wired (global C1 symbol exists as weak/thunk only; `f4m_142113c80::BSScaleformFileOpenerC1` symbol not present). To get a non-null MovieDef, CreateMovie must be fed bytes through a FileOpener/ResourceLib path it can resolve:
- preferred: construct/wire a real `BSScaleformFileOpener` (or a minimal FileOpener with vtable for OpenFile returning a MemoryFile/BSResource stream) and pass it to Loader; or install the SWF into a path the existing opener resolves (loose file write was attempted but no opener was attached).
- alternatively use `LoaderImpl::CreateMovie_LoadState` with preloaded bytes (needs LoadStates/ResourceLib setup; symbol is inside LoaderImpl, not globally exported as a simple wrapper).
- BSResource stream path / StateBag/ResourceLib binding remains missing for archive-backed resolution (as expected).

**Separate variant blocker (not caused by probe):** this isolated build crashes later in `Main_RegisterResourceArchives` (`ExceptionRaised pc=0x88903d10` during `Register begin 'Fallout4 - Startup.ba2'`) after our probe finished. That is a combination issue in this scaleform+data_work9 variant, not in the probe. The probe was moved to run before RegisterResourceArchives to avoid it.

## What was changed (isolated workdir only)

Workdir: `build-local/menu_swf_work/` (symlinked as `/tmp/opencode/menu_swf_work/`). No `f4_decomp/`, `megaton/`, or main `build.sh` edits.

- `menu_swf_probe.cpp` (new): reads `Interface/MainMenu.swf` from `DATA\Fallout4 - Interface.ba2` by proven GNRL string-table+record parse/direct ReadFile; logs size/magic; writes loose `Data\Interface\MainMenu_loose.swf`; calls `f4_sf_heap_init()`; constructs real `Scaleform::GFx::Loader` (real ctor) with null FileOpener/Zlib Ptrs; calls real `Loader::CreateMovie` for 3 candidate paths; logs each result.
- `f4blk_140d30000_e_o2.cpp` (copy of data_work9 patched source): calls `menu_swf_probe()` before `Main_RegisterResourceArchives` (and keeps `work9_ba2_probe()` after register return). Original source: `build-local/saved_work/data_work9/patches/src/f4blk_140d30000_e_o2.cpp`.
- `f4g_14212edd0.cpp` (copy, compile-fixed): `ArrayData` missing dependent `ValueType` typedef fixed by adding `typedef typename BaseType::ValueType ValueType;`.
- `f4g_1421320f0.cpp` (copy, compile-fixed): same `ValueType` fix + `Rect::SetRect` used `this->x1/y1/x2/y2` for dependent base `RectData<T>`.
- `build_menu_swf.sh` (new): isolated build based on `build-local/saved_work/scaleform/build_ui_menu.sh`; compiles probe + ui_menu_shim + patched e_o2 + promoted isvc c_o2 + 6_o2_ui; links with scaleform glue/defsyms, data_work9 objs, sdirectory_root_init stub fix.

Compiled objects (ready to promote as references):
- `build-local/menu_swf_work/obj/menu_swf_probe.o`
- `build-local/menu_swf_work/obj/f4blk_140d30000_e_o2.o`
- `build-local/menu_swf_work/obj/f4g_14212edd0.o` (compiled OK; NOT used in final passing link because swapping into obj_list caused early no-boot Eden run - needs integration validation)
- `build-local/menu_swf_work/obj/f4g_1421320f0.o` (compiled OK; same caveat)
- `build-local/menu_swf_work/obj/ui_menu_shim.o`
- `build-local/menu_swf_work/obj/fix_140d3c920.o` (local link stub for defsym target)

## Exact integration steps (for main/next agent)

1. **Use the proven BA2 byte source** (already in `build-local/saved_work/data_work9/patches/src/bsfile_tes.cpp` / `data_work9/obj/bsfile_tes.o`): keep `work9_ba2_probe()` / Archive2::Register path as-is.

2. **Add a FileOpener that serves BA2 SWF bytes** (minimal next step to get non-null MovieDef):
   - Option A (smallest): after reading SWF bytes (as in `menu_swf_probe.cpp`), write loose file to a path the real BSScaleformFileOpener can open *and* pass a real FileOpener to Loader. Need to resolve `BSScaleformFileOpener` ctor symbol (global weak thunk exists as `_ZN21BSScaleformFileOpenerC1Ev`; namespaced `f4m_142113c80::...C1Ev` not defined). Add a defsym/alias or call the global ctor.
   - Option B: implement a tiny custom `Scaleform::GFx::FileOpener` vtable (OpenFile returns a MemoryFile-like object wrapping the BA2 bytes). Requires confirming FileOpener/OpenFile vtable slot and MemoryFile ctor symbol availability.
   - Option C: call `LoaderImpl::CreateMovie_LoadState` with bytes (`ArrayPOD`/MemoryFile path) - needs LoadStates construction from LoaderImpl internals.

3. **Hook location**: call the probe after `Main_RegisterResourceArchives` (as requested) once RegisterResourceArchives crash in this combined variant is fixed; for now probe is safe before it. Hook point in e_o2: after `FUN_140d3f290()` / after `work9_ba2_probe()`.

4. **Build integration**: base on `build-local/saved_work/scaleform/build_ui_menu.sh` pattern (includes scaleform promote objs/defsyms + data_work9 objs). Ensure `LINK_OBJS` includes `sdirectory_root_init.o`, `ui_menu_shim.o`, `scaleform_glue.o`, `isvc_stubs.o`, data_work9 `bsfile_tes.o/bsfile4.o/register_archives.o`. Add `menu_swf_probe.o`. Keep defsyms from `promote/defsyms_scaleform.txt` + `promote/defsyms_init_services.txt` + `defsyms_ui.txt`.

5. **Tag loader compile fixes** (ready, but validate before swapping into main obj_list): apply the two one-line fixes in copies and recompile with normal closure flags:
   - `f4g_14212edd0.cpp`: in `ArrayData<T,...>` add `typedef typename BaseType::ValueType ValueType;`.
   - `f4g_1421320f0.cpp`: same + `this->x1/y1/x2/y2` in `Rect::SetRect`.
   When included in obj_list replacement in this variant, the image linked but Eden produced no boot log (early crash) - investigate symbol/layout conflict before promoting.

6. **Run**: `tools-local/eden_preflight.sh --nro <nro> --name menu_swf --secs 90 --full-init 1 --all-ctors 1` under `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=... -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`.

## Repro commands

```sh
# build
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=swf_build \
  -p MemoryHigh=8G -p MemoryMax=10G -p MemorySwapMax=2G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/menu_swf_work/build_menu_swf.sh'

# run (Eden)
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=swf_eden \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro build-local/menu_swf_work/out/f4boot.nro --name menu_swf4 --secs 90 --full-init 1 --all-ctors 1'
```

## Key evidence lines (menu_swf4)

```
[SWFPROBE] === begin ===
[SWFPROBE] fake heap init done
[SWFPROBE] Interface.ba2 count=904 strtab=0x1c2ac797
[SWFPROBE] MainMenu.swf idx=24 off=0x4bbb33 packed=0 unpacked=58905 sz=58905
[SWFPROBE] MainMenu.swf bytes read=58905 magic=CWS ver=15
[SWFPROBE] wrote loose 'Data\Interface\MainMenu_loose.swf' bytes=58905
[SWFPROBE] Loader constructed (null opener) self=0x2137c59df0 ret=0x2137c59df0
[SWFPROBE] CreateMovie try 'Interface\MainMenu_loose.swf' ...
[SWFPROBE] CreateMovie('Interface\MainMenu_loose.swf') => 0x0
[SWFPROBE] CreateMovie try 'Data\Interface\MainMenu_loose.swf' ...
[SWFPROBE] CreateMovie('Data\Interface\MainMenu_loose.swf') => 0x0
[SWFPROBE] CreateMovie try 'Interface/MainMenu.swf' ...
[SWFPROBE] CreateMovie('Interface/MainMenu.swf') => 0x0
[SWFPROBE] === end ===
```
