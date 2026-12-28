# NVK Hang (Switch HW) — analysis + variant build

Date: 2026-12-27
Workdir: `/home/joseti/Projects/diamondnx`
Variant dir: `build-local/nvk_hang_work/`

## Problem (as reported)
On Switch hardware, `f4vk_init` hangs after `[vk] swapchain 1280x720 images=3` (last log varies: after `imageview ok i=0` / inside `vkCreateFramebuffer i=0` / before RenderPass log). CPU core1 100% spinning, black screen, no crash. Same renderer worked in older `vkclean2` (NSP d297f54d, boots M0-M6 clean) when M3f/InitGameData was skipped. Now forced `Main_InitGameData` (real ESM parse, TES ctor, InitTES) runs BEFORE M5 vk init -> vkCreateRenderPass/Framebuffer hangs.

## Code analysis (current vs saved_work)

Compared:
- current: `build-local/arm64-port/renderer/f4_vk_renderer.cpp` (1537 lines)
- promote snapshot: `build-local/saved_work/renderer_draw/promote/f4_vk_renderer.cpp` (1457 lines)
- `build-local/saved_work/renderer_draw/arm64-port/renderer/` — not present (only `promote/`)
- `/tmp/opencode/f4_vk_renderer_cleanup.cpp` — not present

Key diffs (promote -> current):
- `MESA_SHADER_CACHE_DISABLE` changed `"false"` -> `"true"` (current) with comment "avoid stale cache locks on SD after crashes". This is set **before** `vkCreateInstance` (confirmed in `f4vk_init`), so hypothesis (c) "env not applied before vkCreateInstance" is **not** supported by code — it is applied in time.
- Added verbose logs around `vkCreateDevice`, `vkCreateRenderPass`, `vkCreateImageView` (per-image, prints image ptr), `vkCreateFramebuffer` (per-image), `vkCreateCommandPool/Alloc`, drain start/progress.
- Added `#include <switch/services/nv.h>`.
- Added full Vulkan resource teardown in `f4vk_shutdown`.
- No functional change to swapchain/renderpass/framebuffer creation logic; no change to NVK bind wrap logic.

NVK bind wrap (current, unchanged in logic): `__wrap_nvGpuChannelCreate` calls `nvk_ensure_bind_page()` then real create; `__wrap_nvGpuChannelAppendEntry` injects a 10-word engine-bind GPFIFO entry (`g_nvk_bind.iova`, `GPFIFO_ENTRY_NOT_MAIN`) on the **first AppendEntry per channel**, then marks channel bound. Bind page contains 5 bind cmds (3D/compute/M2MF/2D/copy). This is a plausible hang vector if a channel is created/used during renderpass/framebuffer creation and the injected bind interacts badly with NVK's expected state (hypothesis b), especially under memory/thread pressure.

Init ordering (current): `D3D11CreateDeviceAndSwapChain` (`build-local/arm64-port/pal/d3d11_vk_pal.cpp`) defers vk init: logs `f4vk_init deferred to M5` and does NOT call `f4vk_init()`. Comment: "avoid console owning the default nwindow while NVK creates the VI swapchain... f4vk_init (idempotent) runs at M5 and drains it." The actual M5 call site is in the boot/linked flow (not in arm64-port source grep-able as `M5`), but the problem confirms M5 runs after forced Main_InitGameData/TES load. That means vk init happens after heavy ESM parse/TES ctor/InitTES heap pressure (hypothesis a).

## Hypotheses mapped
- (a) Heap exhaustion / fragmentation after TES load -> vk/NVK hangs: **plausible**. Init is currently deferred to M5 (after IGDT). Variant moves init to D3D11CreateDeviceAndSwapChain (eager) so Vulkan/NVK allocates before heavy IGDT.
- (b) NVK channel bind wrap interacting with many threads / bad timing: **plausible**. Wrap injects bind on first AppendEntry per channel. Built a no-bind-wrap NRO (link without `--wrap=nvGpuChannelCreate/AppendEntry`) to A/B. Also added runtime file toggle `sdmc:/switch/f4data/disable_nvk_bind_wrap` (skips bind-page setup/injection, but only effective if the wrap symbols are linked — true for the default variant; nobind variant has no wraps at all).
- (c) Mesa disk-cache lock on SD: **already mitigated in code** (`MESA_SHADER_CACHE_DISABLE=true` set before `vkCreateInstance`; cache dir also set). Not the primary suspect given code.
- (d) Thread-count limits from job threads: not directly addressed in code here; early init (a) reduces window where many job threads coexist with vk init.

## Variant changes (build-local/nvk_hang_work/)
Files:
- `f4_vk_renderer.cpp` (based on current): adds `vlog_mem()` (svcGetInfo Used/TotalMemorySize) at init enter/after device/after swapchain; logs swapchain image handles; logs semaphores/fence/init-complete; logs bind-wrap create (`nvGpuChannelCreate c/as/rc`) and bind injection (`bind inject ...` / rc); runtime toggle `sdmc:/switch/f4data/disable_nvk_bind_wrap` to skip bind injection.
- `d3d11_vk_pal.cpp` (based on current): **EAGER f4vk_init()** inside `D3D11CreateDeviceAndSwapChain` (before returning device). Controlled by file toggle `sdmc:/switch/f4data/vk_init_defer` — if present, restores old deferred-to-M5 behavior. Logs which path taken + rc.
- `build_nvk_hang.sh`: builds variant objects and links two NROs.

Built artifacts (link rc=0):
- `build-local/nvk_hang_work/out/f4boot.nro` (183M) — **eager vk init + bind wrap enabled** (default). This is the primary A/B for hypothesis (a).
- `build-local/nvk_hang_work/out/f4boot_nobind.nro` (183M) — eager vk init + **NO `--wrap` bind injection** at link level. Tests hypothesis (b).
- corresponding `.elf` files in same dir.

Build command used (heavy, per instructions):
```
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=nvk-hang-build-$$ \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  -- bash build-local/nvk_hang_work/build_nvk_hang.sh
```

Sanity: both NROs link clean (rc=0). Strings confirmed in ELF: `f4vk_init EAGER (nvk_hang variant)`, `NVK bind wrap enabled (default)`, `bind inject ...`, `after_swapchain`, `vk_init_defer` toggle. No f4_decomp/ or megaton/ edits.

## Exact test steps (for main session on Switch HW)

Prep (on SD):
1. Back up current `sdmc:/switch/f4boot.nro` (or the deployed name).
2. Copy `build-local/nvk_hang_work/out/f4boot.nro` to the Switch as the test NRO (same path/name you normally launch).
3. Ensure `sdmc:/switch/f4data/` exists. Remove `sdmc:/switch/f4data/vk_init_defer` (so eager init is active). Remove `sdmc:/switch/f4data/disable_nvk_bind_wrap` (keep bind wrap on for first test).
4. (Optional clean signal) remove stale `sdmc:/switch/f4data/mesa-cache/` contents if desired; code already sets `MESA_SHADER_CACHE_DISABLE=true`.

Test A (hypothesis a — eager init, bind wrap ON):
1. Launch the NRO from hbmenu.
2. Capture serial/log (`f4_boot_log` output). Look for:
   - `[pal-d3d11] f4vk_init EAGER (nvk_hang variant)` — confirms eager path ran at D3D11CreateDeviceAndSwapChain.
   - `[vk] f4vk_init enter` + `[vk] mem enter used=... total=...` — confirms vk init started and shows heap pressure.
   - `[vk] NVK bind wrap enabled (default)`
   - Progress markers: `before vkCreateDevice`/`device r=...`/`after_device` mem, swapchain logs (`before vkGetSwapchainImagesKHR(count)`, `swapchain image count`, per-image handles, `after_swapchain` mem), `before vkCreateRenderPass`/`renderpass r=...`, then per-image `before vkCreateImageView i=... img=...` / `imageview ok i=...` / `before vkCreateFramebuffer i=...` / `framebuffer ok i=...`, then `before vkCreateCommandPool`/`command pool ok`/`cmdbuf ok`/`semaphores ok`/`fence ok; init complete`.
3. If it hangs, note the LAST line (identifies which NVK call hung) and whether any `bind inject:` lines appeared just before it (bind-wrap interaction). Also note if `f4vk_init EAGER` appeared before or after any IGDT/TES/InitGameData markers (confirms ordering).

Test B (hypothesis b — eager init, NO bind wrap):
1. Deploy `build-local/nvk_hang_work/out/f4boot_nobind.nro` as the test NRO.
2. Same capture. There should be NO `[vk] bind inject` lines and no bind-wrap create logs from our wrapper (symbols not wrapped). Compare hang point vs Test A.

Test C (control — restore old deferral):
1. Put `sdmc:/switch/f4data/vk_init_defer` on SD (empty file is fine).
2. Launch `f4boot.nro` (the eager-capable one). Expect `[pal-d3d11] f4vk_init deferred to M5 (vk_init_defer file)` and the old hang signature if ordering was the cause.

Test D (runtime bind disable, only if useful): place `sdmc:/switch/f4data/disable_nvk_bind_wrap` (with the wrapped `f4boot.nro`) to skip injection but keep wrap symbols — distinguishes "wrap overhead" vs "bind injection".

## What to report back
- Which NRO (eager / nobind / defer-control) was used.
- Last ~30 `[vk]`/`[pal-d3d11]` log lines around the hang.
- Whether `f4vk_init EAGER` appeared before IGDT/TES markers.
- Whether `bind inject` appeared and the last one before hang.
- mem used/total at enter/after_device/after_swapchain.

## Notes / caveats
- The "console owning nwindow" is the original reason for deferral. Eager init happens at D3D11CreateDeviceAndSwapChain time; if console still owns nwindow then, VI/swapchain could behave badly — but the reported hang is *after* swapchain/images were already created in the failing case, so nwindow ownership is not the symptom. Still worth watching.
- I did not run on Switch HW (per instructions). No Eden preflight script was run (no single preflight script found under build-local/preflight; `build-local/saved_work/preflight` is a directory) — build/link sanity only.
- Did not edit `f4_decomp/` or `megaton/`.
- No >50M logs produced in this session; /tmp/opencode used for report.
