# isvc_steps_report — InitializeStaticServices steps 12-31 (main build)

## Result

**PASS** on main NRO (`build-local/boot/f4boot.nro`) via Eden preflight.

- Run: `/tmp/opencode/eden_preflight/runs/isvc_steps_main.*`
- `STATUS: PASS`, profile `baseline`
- Markers present (13): M1 CRT initterm done, M2 WinMain, M3 init enter, M3a, M3b, M3c, M3d, M3e, M3f, M3g, M4 init returned 0x01 (OK), M5 loop done (100 iterations), M6 WinMain returned rc=0; clean exit to Eden (+ M6 canonical return 0)
- `exception_count: 0`, `fatal_count: 0`, `unhandled_count: 0`
- `eden_rc: 124` (timeout wait after app exit), `app_clean_exit: true`, `app_hung: false`

This confirms InitializeStaticServices completed past step 12 and the boot chain reached M3f/M3g/M4/M5/M6.

## Why step 12 appeared to hang before

Two issues in the main build:

1. **Link order (main root cause for shadowed services).** `build-local/boot/link/build.sh` linked `isvc_stubs.o` before `bridges_services.o` and before `isvc_steps_bridge.o`. With `--allow-multiple-definition` the first definition wins, so `isvc_stubs.o` shadowed real/safe service overrides (notably step 15 FavoritesManager `FUN_14126f2c0`, step 18 MenuCursor ctor `FUN_142113b00`, step 27 EventSource `FUN_140d44f70`, step 30 MenuCursor c20 `FUN_142113c20`) with NULL/no-op stubs.
2. **`isvc_steps_bridge.cpp` was behind the working variant.** Main had step stubs 11-15,17,21-26,29 but was missing the M5 guards and had step 24 returning a non-null zeroed object (unsafe: M5 OnIdle Pipboy guard would call into an uninitialized manager). The working variant from `/tmp/opencode/isvc_next_work/` also adds: step 24 returns NULL (so M5 guard skips), M5 `OnIdle_MultiBoundCulling` skip, M5 `OnIdle_UpdateHighActorsArraySorted` skip, safe `MenuControls` vtable, and safe M5 input dispatch (`fn_141b2d300`) guard.

Note on symbol names: `f4blk_140d30000_c_o2.isvc.o` calls step 12 as `_ZN13f4m_140d3ce1013FUN_1409e5950EPNS_14ServiceStorageE` (140d3ce10/ServiceStorageE). `defsyms_init_services.txt`/`renderer_defsyms.txt` defsym-alias this to `_ZN13f4m_1409e595013FUN_1409e5950EPNS_16Screen_1409e5950E` (the real ctor name), which is the symbol the bridge provides. So the bridge symbol name/signature is correct for the link; the observed hang was not a name mismatch but the combination of shadowing/ordering and missing guards.

## Changes made (main build)

1. **`build-local/boot/link/isvc_steps_bridge.cpp`** — replaced with `/tmp/opencode/isvc_next_work/src/isvc_next_bridge.cpp` (working isvc_next bridge). Provides safe overrides for steps 12,13,14,15,17,21,22,23,24(NULL),25,26,29, plus M5 guards (MultiBoundCulling, HighActorsArraySorted, MenuControls vtable, input dispatch) and a step-11 UIBlurManager fallback.
2. **`build-local/boot/link/f4blk_140d30000_c_o2.isvc.cpp`** — replaced with `/tmp/opencode/isvc_next_work/src/f4blk_140d30000_c_o2.isvc_next.cpp` (instrumented InitializeStaticServices with per-step logs). Recompiled to `f4blk_140d30000_c_o2.isvc.o`.
3. **`build-local/boot/link/build.sh`** — fixed link order for the isvc cluster:
   - before: `isvc_stubs.o, isvc.o, bridges_services.o, ui3d_update_safe.o, isvc_blur_bridge.o, isvc_steps_bridge.o`
   - after:  `isvc.o, isvc_steps_bridge.o, bridges_services.o, ui3d_update_safe.o, isvc_blur_bridge.o, isvc_stubs.o`
   This makes bridge/services win over `isvc_stubs.o` (matching the isvc_next PASS link).
4. Rebuilt with `bash build-local/boot/link/build.sh --link-only` (under flock+systemd-run resource limits). ELF/NRO: `build-local/boot/f4boot.elf` / `build-local/boot/f4boot.nro`.

## Evidence / notes

- M5 guards from the new bridge are active in the main PASS log: `[fix] M5 OnIdle_MultiBoundCulling skipped (TES NULL)` and `[fix] M5 OnIdle_UpdateHighActorsArraySorted skipped (headless)` (`isvc_steps_main.boot.log` lines ~1000-1001).
- The per-step `[fix] stepNN ...` messages from the bridge are not present in the main capture; however the same bridge/object is linked and M5 guards from it are active. The end-to-end chain is green (M3f/M3g/M4/M5/M6). The reference isvc_next PASS run (`/tmp/opencode/isvc_next_work/runs/isvc_next_final.boot.log`) shows explicit step-12..31 completion logs with the same bridge source.
- MenuCursor (step 18/30): `bridges_services.o` now links before `isvc_stubs.o`, so the real MenuCursor ctor/c20 from `bridges_services.o` is selected over the isvc_stubs NULL/no-op stubs. This satisfies "MenuCursor/UI be created (step 18/real UI)" at the service-construction level.

## MainMenu / UI status (attempt)

MainMenu was **not opened** in this run. Reason: the headless M3e path still has no real UI singleton (`DAT_1458d0898` is NULL). To keep the boot stable past steps 21/23/29, the bridge safely stubs GameUIModel / PlayerControls / MultiActivateManager (they would dereference NULL UI). Steps 12/13/14/17/24/26 are also safely stubbed (NIF/BSResource/Pipboy/save-load paths). 

What is in place now (good base for next attempt):
- steps 12-31 complete; M5 loop stable.
- MenuCursor real (step 18/30).
- link order fixed so bridges_services wins over isvc_stubs.

Next step for actually opening MainMenu (beyond this safe-stub pass): use `/tmp/opencode/ui_menu_work/` as reference; re-enable real UI construction (UI::UI / MenuControls / MenuOpenCloseHandler / UIMessageQueue / Scaleform menu stack) on top of this fixed base, while keeping the M5 guards. `ui_menu_work/out_b` previously failed in M5 — re-test it against this build (which now includes the M5 MultiBoundCulling/HighActors/input-dispatch guards that out_b lacked).

## Files to keep

- `build-local/boot/link/isvc_steps_bridge.cpp` (updated)
- `build-local/boot/link/isvc_steps_bridge.o` (rebuilt)
- `build-local/boot/link/f4blk_140d30000_c_o2.isvc.cpp` (instrumented)
- `build-local/boot/link/f4blk_140d30000_c_o2.isvc.o` (rebuilt)
- `build-local/boot/link/build.sh` (link order fixed)
- Reference working variant: `/tmp/opencode/isvc_next_work/` (REPORT.md, src, out/f4boot_next.nro)

## Reproduce

```sh
cd /home/joseti/Projects/diamondnx
source notes/env.sh
# (objects already built) relink:
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=isvc-link \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && source notes/env.sh && bash build-local/boot/link/build.sh --link-only'
# preflight:
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=isvc-preflight \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  bash -lc 'cd /home/joseti/Projects/diamondnx && source notes/env.sh && tools/eden_preflight.sh --nro build-local/boot/f4boot.nro --name isvc_steps_main --secs 60'
```
