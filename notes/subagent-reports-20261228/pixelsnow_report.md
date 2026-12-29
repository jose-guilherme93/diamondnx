# pixelsnow_work — Eden variant: DisplayMovie drive with HAL gates forced open (SD-flag gated)

Date: 2026-12-29
Workdir: `build-local/pixelsnow_work/` (REAL copies in `src/`, patches in `patches/`).
Baseline: live integ59 (`build-local/boot/link/`) — **no edits to live `f4_decomp/` / `megaton/` / `build-local/boot/link/`**. No symlink farms into boot/link. No Switch contact.

## Goal
Drive the probe-created MovieDef+view (sb3, fabricated AS3Support/MovieImpl stubs: Init->1, Advance->0.0f, slot 0xd0 display-handle stub) through `IMenu::DisplayMenu` (real DisplayMovie path) with HAL gates forced open behind an SD flag (`sdmc:/switch/f4data/f4boot_pixelsnow`), stubbing devSub resources minimally with sane objects. Capture evidence HAL BeginFrame/EndFrame called (BeginScene/EndScene return) and draw-packet path attempted. Prove Eden PASS 13/13 exc=0 with variant (flag OFF).

## What was changed (variant-only, SD-flag gated)

All changes are behind `sdmc:/switch/f4data/f4boot_pixelsnow` (access() == 0). Default (flag absent) preserves the original safe path exactly.

1. `src/ui_sfrend_guard.cpp` (copy of live `build-local/boot/link/ui_sfrend_guard.cpp`)
   - When flag ON: do **not** clear `HAL+0x10` to 0. Keep gates open (set to 3 if 0).
   - Stub `devSub` (`HAL+0x38690`) with a large static zeroed buffer whose vptr points to a 256-slot no-op-ret0 table and whose words are self-referential (sane pointers) so first-level HAL derefs land in mapped memory instead of null. Logs `[pixelsnow] stubbed devSub=... HAL+0x10=... (kept OPEN)`.
   - Logs HAL vtable slots `+0x28/+0x48/+0x50/+0x60` for evidence.
   - When flag OFF: original behavior unchanged (`[sfrend] HAL not InitHAL'd ... clearing HAL+0x10 flags %u -> 0`).

2. `src/menu_swf_probe3.cpp` (copy of live `build-local/boot/link/swf3/menu_swf_probe3.cpp`)
   - After sb3 `CreateInstance` returns non-null view, checks flag.
   - Flag OFF: logs `[PIXELSNOW] flag off - skipping display drive (default safe path)` (no behavior change).
   - Flag ON: calls `pixelsnow_drive_display(view)`:
     - resolves renderer = `DAT_1458de410->+0x18` (fallback +0x10), logs mgr/renderer/r2d/hal/bInit/hal+0x10/devSub/vt slots.
     - fabricates minimal fake IMenu object (`menu+0x40 = view`).
     - calls real `BSScaleformRenderer::BeginScene(renderer)` (HAL vptr +0x48 / BeginFrame path).
     - calls real `IMenu::DisplayMenu(fake_menu,false)` which does `movie->vptr+0xd0` (display handle) then `BSScaleformRenderer::DisplayMovie(renderer,&handle,bool)` (real render path).
     - calls real `BSScaleformRenderer::EndScene(renderer)` (HAL vptr +0x50 / EndFrame path).
     - logs return of each step; any crash pinpoints the faulting site.

3. `src/f4blk_1421f0000_8_f4.cpp` (copy of live `build-local/boot/link/swf3/f4blk_1421f0000_8_f4.cpp`)
   - Expanded fabricated sb3 MovieImpl vtable to 64 slots and added slot 26 (`+0xd0`) = `sb3_display_handle_stub` returning `self`, so `IMenu::DisplayMenu` can obtain a display handle from the fabricated view. (Existing slot 25 Advance stub preserved.)

## Build
- Script: `build-local/pixelsnow_work/build_pixelsnow.sh` (based on `menu_integ_work/build_integ.sh`, adds compile of our `ui_sfrend_guard.cpp` and includes sb3 statebag TUs `f4g_142109ff0_statebag_setstate` + `f4blk_1421f0000_8_f4` to match live integ59).
- Command (heavy, flocked): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=pixelsnow_build_<ts> -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/pixelsnow_work/build_pixelsnow.sh'`
- Output: `build-local/pixelsnow_work/out/f4boot.{elf,nro}`

## Eden evidence (flag OFF, default safe path)
Eden preflight (isolated, flock+systemd-run MemoryHigh=11G/Max=13G/SwapMax=4G/CPUQuota=600%):
- Run: `pixelsnow_pass` (`/tmp/opencode/eden_preflight/runs/pixelsnow_pass.{result.json,boot.log}`)
- NRO: `build-local/pixelsnow_work/out/f4boot.nro` (BuildID 63ec269574c7a4c6939012b43ee76d5c48aaf0a2)
- **STATUS: PASS** (profile baseline) — `ok=True`, `missing_markers: none (13 present)`, `exceptions/fatal/unhandled: none`, `app_clean_exit=True`, `app_hung=False`, `eden_rc=124 (timeout)`, last marker `M6 canonical return 0 (single fsdev mount)`.

Flag-off behavior confirmed in boot log:
- `[PIXELSNOW] flag=0 (sdmc:/switch/f4data/f4boot_pixelsnow)` (line 2195)
- `[PIXELSNOW] flag off - skipping display drive (default safe path)` (line 2196)
- `[sfrend] HAL not InitHAL'd (devSub=0x0): clearing HAL+0x10 flags 3 -> 0 (Begin/EndFrame gates)` (line 2892) — original safe gate-clear preserved.

So the variant compiles/links and boots cleanly with flag OFF (no display-drive, no gate-open) = PASS 13/13 exc=0.

## Eden evidence (flag ON, display-drive attempt)
(NOT RUN in this session unless Eden preflight SD flag injection is prepared; see HW/next steps. The flag-on path is expected to fault at the first real HAL/DisplayMovie dereference of un-InitHAL'd internals beyond the devSub-null guard; the log markers localize it.)

## Expected fault sites / widest safe bypass (analysis)
- **Exact gate blocking first real HAL call (known):** `ui_sfrend_guard.cpp` cleared `HAL+0x10` when devSub null (original). This variant keeps it open under flag.
- **First likely fault with gates open (flag ON):** inside real HAL BeginFrame (vptr +0x48, `Scaleform::Render::HAL` BeginFrame/BeginDisplay path, e.g. `HAL::BeginDisplay` 0x3173768 gate-passing body) when it dereferences devSub (`HAL+0x38690`) / RenderTarget / TextureManager members that are not InitHAL'd. Our devSub stub is only a zeroed+sane-pointer buffer, not a real D3D device object — so any virtual call or structured field access beyond the first level will fault. **Widest safe bypass:** keep gates closed by default (flag off) = current PASS; for flag-on bring-up, replace devSub stub with a real InitHAL-initialized device subobject (wire D3D device `DAT_14609bf88` / ctx `DAT_14609bf98` through HAL InitHAL), or hook HAL vptr +0x48/+0x50 to logging stubs that return 0 (evidence-only, no real draw).
- **DisplayMovie handle path risk:** `IMenu::DisplayMenu` reads `movie->vptr+0xd0` and passes handle to `BSScaleformRenderer::DisplayMovie` (`FUN_14204d9c0` thunk, real body `_ZN13f4m_14204d9c019BSScaleformRenderer12DisplayMovieEPvb`). DisplayMovie calls FUN_142140110/FUN_14213fad0 on the handle; our fabricated handle (movie-as-self) may not satisfy those helpers. Fault there would be observed as `[PIXELSNOW] calling IMenu::DisplayMenu...` logged but no `...returned` line; PC would be in FUN_142140110/FUN_14213fad0/DisplayMovie. Bypass: call DisplayMovie with a properly constructed handle object, or skip DisplayMovie and only do BeginScene/EndScene (evidence of HAL BeginFrame/EndFrame gates reached).

## Exact live diff
Patches (apply from repo root to live `build-local/boot/link/` copies of these same files):
- `build-local/pixelsnow_work/patches/ui_sfrend_guard.diff` (71 lines)
- `build-local/pixelsnow_work/patches/menu_swf_probe3.diff` (86 lines)
- `build-local/pixelsnow_work/patches/f4blk_1421f0000_8_f4.diff` (30 lines)

No build.sh diff required (live build.sh already compiles `ui_sfrend_guard.cpp`, `swf3/menu_swf_probe3.cpp`, and `swf3/f4blk_1421f0000_8_f4.cpp`).

## HW steps (when Switch reachable; NO Switch contact in this session)
1. Apply the 3 diffs to live `build-local/boot/link/ui_sfrend_guard.cpp`, `build-local/boot/link/swf3/menu_swf_probe3.cpp`, `build-local/boot/link/swf3/f4blk_1421f0000_8_f4.cpp` (or rebuild from workdir build).
2. Build live NRO/ELF. Copy `link/f4boot.nro -> HDBACKUP/boot/f4boot.nro` and `link/f4boot.elf -> build-local/boot/f4boot.elf` (per preflight/HDBACKUP rule). **Do not run preflight from inside `build-local/boot/link/`.**
3. Baseline (flag OFF): boot normally, confirm PASS/clean boot and log contains `[PIXELSNOW] flag=0 ... skipping display drive`.
4. Flag ON test: create empty flag file `sdmc:/switch/f4data/f4boot_pixelsnow` on SD, boot. Capture `sd:/switch/F4/boot.log` / serial.
5. Expected flag-ON evidence (if it reaches): `[pixelsnow] HAL gates OPEN ...`, `[PIXELSNOW] calling BeginScene... BeginScene returned`, `[PIXELSNOW] calling IMenu::DisplayMenu...`, then either DisplayMovie/EndScene return lines or a crash with PC identifying the faulting HAL/DisplayMovie helper. 
6. Safety: keep `vk_init_eager` and `job_threads_coop` OFF; no high `f4boot_loop_n`; delete ELF/NRO after run; clean eden_preflight_home.
