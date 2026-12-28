# nvkframe2 - port of nvkframe variant onto CURRENT live renderer

## Verdict
- **BUILD OK + Eden preflight PASS (13/13 markers, M5x100, M6 rc=0)** for the variant NRO.
- Eager-flag Eden attempt: flag propagation works through the harness; frame path passed
  (`frame=1 OK`) but the harness run itself did not complete M5x100/M6 in 60s (see below).
  HW test by main session still required - Eden is not proof of the NVK/Horizon hang being fixed.

## Scope / what was ported (ONLY)
Base for the port: current live `build-local/arm64-port/renderer/f4_vk_renderer.cpp`
(md5 `acaae02a6921837c23f3bf38a1aeb912` before and after this work - untouched).
Source variant reviewed: `/tmp/opencode/nvkframe_report.md` + `build-local/nvkframe_work/f4_vk_renderer.cpp`.

Ported into the COPY `build-local/nvkframe2_work/f4_vk_renderer.cpp`:
1. Dedicated `VkCommandPool imm_pool` with `VK_COMMAND_POOL_CREATE_TRANSIENT_BIT`
   (`[vk] imm command pool ok` log), created right after the frame `pool`.
2. `f4vk_immediate_submit_begin/end` allocate/free from `imm_pool`
   (fallback to `pool` if `imm_pool` is null).
3. `imm_pool` destroyed on shutdown (before `pool`), handle nulled.
4. Descriptor-update bisect toggle: if `sdmc:/switch/f4data/skip_desc_update`
   exists, `f4vk_update_descriptors()` is skipped; logs
   `[vk] frame descriptors skipped any=%d skip=%d`.

Intentionally NOT ported from the old variant: the old variant also changed the
frame cmdbuf reset to `vkResetCommandBuffer(s.cmdbuf, 0)` + a different log line.
The live renderer already has `vkResetCommandBuffer(s.cmdbuf,
VK_COMMAND_BUFFER_RESET_RELEASE_RESOURCES_BIT)` with log
`[vk] frame cmdbuf reset r=%d (pool reset hangs on HW after IGDT)` - kept as-is.
Variant-vs-old-variant diff is exactly that one hunk (verified).

## Variant location (live tree untouched by this work)
- `build-local/nvkframe2_work/f4_vk_renderer.cpp` (md5 `1ad80595b8f39d8c979a322fda6b9f54`)
- `build-local/nvkframe2_work/build_nvkframe2.sh` (md5 `aaf633fd6f55d364efa4968441dfd53c`)
- `build-local/nvkframe2_work/out/f4boot.nro` (183M, md5 `043d6a33c89ee8e6dc9a49b4ef06ba35`),
  `out/f4boot.elf`, `out/build.log`, `obj/` (fresh compiles), `tmp/`.

Build script shape: based on `build-local/boot/link/build.sh` (same compile steps,
flags, LINK_OBJS order, defsyms, LDFLAGS incl. `--undefined` AdvanceMenus + wrap flags,
same obj_list/data_work9 replacement python), with these isolation differences:
- All outputs redirected to `nvkframe2_work/obj` + `nvkframe2_work/out`
  (elf/nro/nacp/obj_list/build.log). Nothing is written to `build-local/boot/`,
  `build-local/boot/link/`, or the live renderer.
- Step [2e/4] compiles the VARIANT renderer copy (only source difference vs live link).
- Fresh compiles go to `$OBJ`; prebuilt link-dir objects (main_ctor_real_dropin.o,
  sg_direct.o, bridges/isvc/scaleform glue, data_work9 bsfile/register_archives,
  renderer_missing_data_safe.o, renderer_runtime_shims.o, boot_stubs.o,
  renderer_closure_conservative.txt, renderer_defsyms.txt, ui_real_bridge.defsym)
  are read-only inputs from `build-local/boot/link/`.
- Step [1/4] data-blob regen (`gen_data_asm.py --assemble`, writes into the live
  `build-local/boot/data_recon/`) is SKIPPED; the prebuilt
  `build-local/boot/link/f4_datablob_aliased.o` already in LINK_OBJS is reused.

Build command (under limits):
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=nvkframe2-build-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/nvkframe2_work/build_nvkframe2.sh'`
Result: **BUILD OK (rc=0)**, link elapsed 30s, `objects in build-local/boot/obj: 24881`.
NRO strings verified: `[vk] imm command pool ok`, `sdmc:/switch/f4data/skip_desc_update`,
`[vk] frame descriptors skipped any=%d skip=%d`.

Concurrency note: live `build-local/boot/link/build.sh`, `boot_entry.o`,
`f4boot.elf` and `link.log` changed at 18:04-18:07 local during this session
(after my 18:03 snapshot) - that is concurrent main-session live-build activity,
not this variant script (all variant writes are under `nvkframe2_work/`, 18:03-18:04;
live renderer md5 unchanged). The Eden runs below used the explicit variant NRO path
with an isolated SD, so they are not affected.

No Switch contact. `f4_decomp/` / `megaton/` untouched.

## Eden preflight (normal ordering) - PASS
Command (under same flock/limits):
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=nvkframe2-pf1-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% bash tools-local/eden_preflight.sh --name nvkframe2_preflight --nro build-local/nvkframe2_work/out/f4boot.nro --secs 60 --profile baseline`

Result: **STATUS: PASS (PF_RC=0)**
- 13/13 markers present: M1 CRT initterm done, M2 WinMain, M3 init enter,
  M3a, M3b, M3c, M3d, M3e, M3f, M3g, M4 init returned 0x01 (OK),
  M5 loop done (100), M6 WinMain returned rc=0. Missing: none. Exceptions: none.
- `eden_rc=124 timeout=True app_clean_exit=True app_hung=False`
  (124 = harness timeout kill after the app had already reached M6 clean exit).
- Bootlog evidence (`/tmp/opencode/eden_preflight/runs/nvkframe2_preflight.boot.log`):
  - `[vk] imm command pool ok`
  - `[vk] frame cmdbuf reset r=0 (pool reset hangs on HW after IGDT)`
  - `[vk] frame acquire r=0 idx=0`
  - `[vk] frame descriptors skipped any=0 skip=0`
  - `[vk] frame exec draws=2` ... `[vk] frame=1 OK idx=0 draws=2 ok=2 skip=0 pkts=17`
  - `M5 loop done (100 iterations)`, `M6 WinMain returned rc=0; clean exit to Eden`
- Artifacts: `runs/nvkframe2_preflight.result.json` (ok=true), `.boot.log`, `.log`, `.eden_log.txt`, `.meta.json`.

## Eden preflight with vk_init_eager flag - ATTEMPTED, harness FAIL (frame path OK)
Mechanism: the harness has no eager option, but `make_isolated_home()` symlinks every
real-SD `f4data` entry except `boot.log*`/`f4boot_full_init`/`f4boot_all_ctors` into the
isolated SD. So, while holding `eden_heavy.lock` for the whole run, an empty
`vk_init_eager` was created in the PC Eden SD
(`~/.local/share/eden/sdmc/switch/f4data/vk_init_eager` - NOT the Switch SD),
the preflight ran, and the file was removed afterwards (verified absent; it did not
exist before). This is the only way the harness allows placing that flag; no harness
file was edited.

Command shape: same flock/systemd limits wrapping
`bash tools-local/eden_preflight.sh --name nvkframe2_eager --nro build-local/nvkframe2_work/out/f4boot.nro --secs 60`
with the flag file created before and removed after (trap cleanup).

Result: **FAIL (PF_EAGER_RC=1)** - 11/13 markers (missing `M5 loop done (100)`,
`M6 WinMain returned rc=0`), `app_hung=True`, `eden_rc=124`, exceptions none.
Key bootlog facts (`runs/nvkframe2_eager.boot.log`):
- Eager ordering DID engage: `M3 consoleExit early (vk_init_eager present)`,
  `[pal-d3d11] d3d11::f4vk_init EAGER done` (M3d stage, before IGDT/M5).
- The known Eden eager swapchain `r=-3` did NOT occur this run:
  `[vk] swapchain 1280x720 images=3 fmt=37`, `[vk] init OK`,
  `[vk] imm command pool ok`. No `f4vk_reset_failed` recovery was needed/logged
  (init never entered the failed state; boot_entry's weak `f4vk_reset_failed`
  M5-retry hook was not triggered).
- The HW hang window did NOT reproduce in Eden: after acquire,
  `frame begin cmdbuf r=0` -> `frame descriptors skipped any=0 skip=0` ->
  `frame begin renderpass` -> `frame exec draws=2` -> `[vk] frame=1 OK ...`.
- The run then stalled in M5 iter1 `OnIdle` after
  `[fix] M5 Swap: AppearanceManager update skipped ...` (last bootlog line),
  never reaching iter2/M5-done/M6 within 60s. In the non-eager run the next lines
  are the remaining Swap skips + SetCameraScene/AdvanceMenus, then iters 2..100.
  So eager-in-Eden still diverges downstream of the frame path; this says nothing
  conclusive about HW ordering (Eden NVK vs Horizon NVK differ here).

## Log cleanup
Checked after both runs: no `nvkframe2*` Eden/preflight log exceeds 50MB
(boot.log 77K/56K, capture 118K/97K, eden_log copies 21K each), so nothing had to
be deleted. Isolated homes are removed by the harness (no `--keep-home`).

## HW test steps (main session, when Switch is free)
1. Integrate the diff below into the live renderer (or copy the variant NRO), build
   with the normal live build, deploy as usual with `vk_init_eager` present and
   IGDT enabled. Do NOT set `skip_desc_update` first.
2. Capture serial/boot log; expect in order:
   `[vk] imm command pool ok` (new), `frame drain done, waiting fence`,
   `frame fence status=... wait2s=... frame=0`, `frame fence ok, acquiring`,
   `frame fence reset done`, `frame cmdbuf reset r=0 ...`,
   `frame acquire r=0 idx=...`, `frame begin cmdbuf r=0`,
   `frame descriptors skipped any=... skip=0` (or updating/done),
   `frame begin renderpass fb=...`, `frame renderpass begun`, `frame exec draws=...`,
   then `[vk] frame=1 OK ...`.
3. PASS signal: reaches `frame exec draws` and `frame=1 OK` (the eager9 HW log
   stopped right after acquire). If still hanging, bisect with
   `sdmc:/switch/f4data/skip_desc_update` present (same markers, expect `skip=1`).

## Exact integration diff (live renderer -> variant renderer)
Apply to `build-local/arm64-port/renderer/f4_vk_renderer.cpp`. This is the ONLY
change needed for integration (build script above is variant-only proof tooling;
the live build needs no change beyond the renderer source).

```diff
--- a/build-local/arm64-port/renderer/f4_vk_renderer.cpp
+++ b/build-local/nvkframe2_work/f4_vk_renderer.cpp (apply to live renderer path above)
@@ -142,6 +142,7 @@
     VkSwapchainKHR swap = VK_NULL_HANDLE;
     VkRenderPass rp = VK_NULL_HANDLE;
     VkCommandPool pool = VK_NULL_HANDLE;
+    VkCommandPool imm_pool = VK_NULL_HANDLE; // separate pool for immediate submits (texture uploads)
     VkCommandBuffer cmdbuf = VK_NULL_HANDLE;
     VkSemaphore semAvail = VK_NULL_HANDLE;
     VkSemaphore semDone = VK_NULL_HANDLE;
@@ -436,6 +437,13 @@
     vlog("[vk] before vkCreateCommandPool");
     if (vkCreateCommandPool(s.dev, &cpci, nullptr, &s.pool) != VK_SUCCESS) { s.failed = true; return -1; }
     vlog("[vk] command pool ok");
+    // Separate pool for immediate submits (texture uploads during IGDT/TES).
+    // Keeps frame cmdbuf's pool free of alloc/free churn and avoids pool-reset hazards.
+    VkCommandPoolCreateInfo icpci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
+    icpci.queueFamilyIndex = s.qfam;
+    icpci.flags = VK_COMMAND_POOL_CREATE_TRANSIENT_BIT;
+    if (vkCreateCommandPool(s.dev, &icpci, nullptr, &s.imm_pool) != VK_SUCCESS) { s.failed = true; return -1; }
+    vlog("[vk] imm command pool ok");
     VkCommandBufferAllocateInfo cbai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
     cbai.commandPool = s.pool;
     cbai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
@@ -708,20 +716,22 @@
 }
 
 static void f4vk_immediate_submit_begin(VkCommandBuffer* outCmd) {
+    VkCommandPool pool = g_vk.imm_pool ? g_vk.imm_pool : g_vk.pool;
     VkCommandBufferAllocateInfo ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
-    ai.commandPool = g_vk.pool; ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY; ai.commandBufferCount = 1;
+    ai.commandPool = pool; ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY; ai.commandBufferCount = 1;
     vkAllocateCommandBuffers(g_vk.dev, &ai, outCmd);
     VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
     bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
     vkBeginCommandBuffer(*outCmd, &bi);
 }
 static void f4vk_immediate_submit_end(VkCommandBuffer cmd) {
+    VkCommandPool pool = g_vk.imm_pool ? g_vk.imm_pool : g_vk.pool;
     vkEndCommandBuffer(cmd);
     VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
     si.commandBufferCount = 1; si.pCommandBuffers = &cmd;
     vkQueueSubmit(g_vk.queue, 1, &si, VK_NULL_HANDLE);
     vkQueueWaitIdle(g_vk.queue);
-    vkFreeCommandBuffers(g_vk.dev, g_vk.pool, 1, &cmd);
+    vkFreeCommandBuffers(g_vk.dev, pool, 1, &cmd);
 }
 
 static void f4vk_transition_image(VkCommandBuffer cmd, VkImage img, VkImageLayout oldL, VkImageLayout newL) {
@@ -1442,13 +1452,17 @@
     if (s.frames < 3) vlog("[vk] frame begin cmdbuf r=%d", (int)bbr);
     // Update descriptors before render pass (vkUpdateDescriptorSets is illegal inside RP).
     {
+        bool skip_desc = false;
+        FILE* sdf = fopen("sdmc:/switch/f4data/skip_desc_update", "rb");
+        if (sdf) { skip_desc = true; fclose(sdf); }
         bool any_bound = false;
         for (uint32_t st = 0; st < 2 && !any_bound; ++st) {
             for (uint32_t i = 0; i < 16; ++i) {
                 if (g_f4vk_bound_cb[st][i] || g_f4vk_bound_srv[st][i] || g_f4vk_bound_samp[st][i]) { any_bound = true; break; }
             }
         }
-        if (any_bound) { if (s.frames < 3) vlog("[vk] frame updating descriptors"); f4vk_update_descriptors(); if (s.frames < 3) vlog("[vk] frame descriptors done"); }
+        if (any_bound && !skip_desc) { if (s.frames < 3) vlog("[vk] frame updating descriptors"); f4vk_update_descriptors(); if (s.frames < 3) vlog("[vk] frame descriptors done"); }
+        else if (s.frames < 3) { vlog("[vk] frame descriptors skipped any=%d skip=%d", (int)any_bound, (int)skip_desc); }
     }
     VkClearValue cv{};
     float t = (float)(frame % 180) / 180.0f;
@@ -1553,9 +1567,10 @@
         if (s.semAvail) vkDestroySemaphore(s.dev, s.semAvail, nullptr);
         if (s.semDone) vkDestroySemaphore(s.dev, s.semDone, nullptr);
         if (s.fence) vkDestroyFence(s.dev, s.fence, nullptr);
+        if (s.imm_pool) vkDestroyCommandPool(s.dev, s.imm_pool, nullptr);
         if (s.pool) vkDestroyCommandPool(s.dev, s.pool, nullptr);
         s.rp = VK_NULL_HANDLE; s.swap = VK_NULL_HANDLE; s.semAvail = VK_NULL_HANDLE;
-        s.semDone = VK_NULL_HANDLE; s.fence = VK_NULL_HANDLE; s.pool = VK_NULL_HANDLE; s.cmdbuf = VK_NULL_HANDLE;
+        s.semDone = VK_NULL_HANDLE; s.fence = VK_NULL_HANDLE; s.imm_pool = VK_NULL_HANDLE; s.pool = VK_NULL_HANDLE; s.cmdbuf = VK_NULL_HANDLE;
         vkDestroyDevice(s.dev, nullptr);
         s.dev = VK_NULL_HANDLE;
         s.queue = VK_NULL_HANDLE;
```
