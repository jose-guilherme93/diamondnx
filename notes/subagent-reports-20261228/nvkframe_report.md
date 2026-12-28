# NVK frame hang (eager init) - analysis + variant

## Scope
- Read-only analysis of live renderer: `build-local/arm64-port/renderer/f4_vk_renderer.cpp` (`f4vk_init`, `f4vk_frame`, immediate-submit helpers).
- HW evidence (from user): with `vk_init_eager` (init before IGDT, after early consoleExit), boot reaches M5 loop iter1, drain completes 2 draws, fence wait returns, acquire `r=0 idx=0`, then hangs before `frame exec draws` log. Older `vkclean2` (no IGDT) presented 100 frames fine with same frame path.
- Log checked: `/tmp/opencode/hw_boot_eager9.log` tail (`grep "[vk] frame"`) shows only previous clean-run frame completions and "drain done/fence ok/acquire" markers from the failing run (no "begin cmdbuf / begin renderpass / exec draws" after acquire).

## Likely cause (ranked)
1. **Command-pool reset hazard after same-pool immediate submits (most likely).**
   - `f4vk_immediate_submit_begin/end` allocated one-shot command buffers from `g_vk.pool` (the same pool as the persistent frame cmdbuf), submitted, `vkQueueWaitIdle`, then `vkFreeCommandBuffers`.
   - During IGDT/TES texture uploads (`f4vk_upload_texture` -> immediate submit) this happens repeatedly while draining the PAL ring. That matches "no IGDT => fine, with IGDT => hang".
   - `f4vk_frame` then did `vkResetCommandPool(s.dev, s.pool, 0)`. Pool reset invalidates/resets all command buffers allocated from that pool (including the persistent frame `s.cmdbuf`) and recycles pool resources. On NVK/Horizon this is a plausible hang/fault point when the pool was just used for transient alloc/free immediate submits; it also makes the frame cmdbuf lifecycle unnecessarily coupled to upload churn.
   - The observed hang window is after acquire and before "exec draws" log; candidates in that window are `vkResetCommandPool`, `vkBeginCommandBuffer`, `f4vk_update_descriptors`, `vkCmdBeginRenderPass`. Pool reset is the first suspect.

2. **Descriptor update on bound-but-invalid/stale state (secondary).**
   - `f4vk_update_descriptors()` writes descriptors for any bound CB/SRV/sampler IDs. After IGDT creates/binds resources, an invalid view/buffer or unexpected descriptor state could wedge NVK. Less directly indicated than the pool-reset clue, but easy to bisect.

3. **Renderpass/framebuffer issue (less likely).**
   - FB/swapchain were fine in prior 100-frame clean runs and acquire succeeded (`idx=0`), so FB selection is unlikely the new trigger.

## Variant
- Location: `build-local/nvkframe_work/` (copied from `nvk_hang_work` base; renderer replaced with live `build-local/arm64-port/renderer/f4_vk_renderer.cpp` then patched).
- Built artifacts:
  - `build-local/nvkframe_work/out/f4boot.nro`
  - `build-local/nvkframe_work/out/f4boot_nobind.nro`
- Changes in `build-local/nvkframe_work/f4_vk_renderer.cpp` only:
  1. Added dedicated `VkCommandPool imm_pool` (TRANSIENT) for immediate submits; `f4vk_immediate_submit_begin/end` allocate/free from `imm_pool` (fallback to `pool` if null).
  2. Replaced `vkResetCommandPool(s.pool)` in frame path with `vkResetCommandBuffer(s.cmdbuf, 0)` (frame cmdbuf only). Added log `frame cmdbuf reset r=...`.
  3. Added descriptor-update bisect flag: if `sdmc:/switch/f4data/skip_desc_update` exists, skip `f4vk_update_descriptors()` (logs `frame descriptors skipped any=%d skip=%d`).
  4. Destroy `imm_pool` on shutdown.

## Build / preflight
- Build command (used, under limits): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=nvkframe_build_$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/nvkframe_work/build_nvkframe.sh'`
- Result: **BUILD OK** (renderer compiled, link ok, `f4boot.nro`/`f4boot_nobind.nro` produced).
- Eden preflight: **PASS (non-regression smoke)**. Ran `tools-local/run_eden_headless.sh build-local/nvkframe_work/out/f4boot.nro 90 /tmp/opencode/nvkframe_eden.log` under the same flock/limits; run reached IGDT/Main_InitGameData/SWFPROBE (`[SWFPROBE] calling Loader2 ctor...`) before the 90s harness timeout (expected for full boot). No early crash/regression from the renderer changes. Log: `/tmp/opencode/nvkframe_eden.log`.

## Exact HW test steps (for main session)
1. Copy variant to Switch:
   - `build-local/nvkframe_work/out/f4boot.nro` -> `sdmc:/switch/f4boot/f4boot.nro` (or the test path you use)
   - (optional A/B) also keep `f4boot_nobind.nro` available as `f4boot_nobind.nro`.
2. Ensure eager init is enabled as before (`vk_init_eager` path used by this nvk_hang build) and normal flags for the failing case are set (IGDT enabled). Do NOT set `skip_desc_update` yet.
3. Run on HW, capture serial/log to `/tmp/opencode/hw_boot_nvkframe1.log`.
4. Check markers in order:
   - `[vk] frame drain done, waiting fence`
   - `[vk] frame fence status=... wait2s=... frame=0`
   - `[vk] frame fence ok, acquiring`
   - `[vk] frame fence reset done`
   - `[vk] frame cmdbuf reset r=0`   (new)
   - `[vk] frame acquire r=0 idx=...`
   - `[vk] frame begin cmdbuf r=0`
   - `[vk] frame descriptors skipped any=... skip=0` or `frame updating descriptors` / `frame descriptors done`
   - `[vk] frame begin renderpass fb=...`
   - `[vk] frame renderpass begun`
   - `[vk] frame exec draws=...`
5. If it still hangs, bisect with flag files (one at a time):
   - add `sdmc:/switch/f4data/skip_desc_update` to rule in/out descriptor update.
   - (if needed) compare with `f4boot_nobind.nro` to rule out bind-wrap interaction.
6. Expected PASS signal: reaches `frame exec draws` and then `[vk] frame=1 OK ...` (and continues), unlike eager9 which stopped at acquire.

## Files changed (variant only)
- `build-local/nvkframe_work/f4_vk_renderer.cpp`
- `build-local/nvkframe_work/build_nvkframe.sh` (copy of nvk_hang build script)
- `build-local/nvkframe_work/d3d11_vk_pal.cpp` (copied base)
