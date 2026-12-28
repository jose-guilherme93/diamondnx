# vkpipe_work — Vulkan pipeline creation path audit (static, Eden-first)

**Scope (copies only):** `build-local/vkpipe_work/*.orig` (verbatim copies of live sources). No live `build-local/arm64-port/` / `boot/link/` renderer files edited. No `f4_decomp/` / `megaton/` touched.
**Live sources audited:** `build-local/arm64-port/renderer/f4_vk_renderer.cpp` (1633 lines), `build-local/arm64-port/pal/d3d11_vk_pal.cpp` (665), `build-local/arm64-port/pal/shader_dxbc.cpp` (559), `pal/d3d11_vk_pal.h`, `pal/d3d11_state.h`, `pal/shader_dxbc.h`. `renderer/vk_clear.cpp` scanned (no pipeline-creation calls).
**Stated symptom (task / in-code evidence):** real pipeline creation is SKIPPED in fallback because `vkCreateGraphicsPipelines` hangs intermittently on HW NVK after IGDT; Eden fallback draws work via counting. See `f4_vk_renderer.cpp:1389-1401` and `:165/:318-323` (`real_draw` gate, default off, opt-in by `sdmc:/switch/f4data/enable_real_draw`).
**Notes cross-check:** `grep -rn "vkCreateGraphicsPipelines" notes/` => **no matches** (the string is not recorded in notes). `notes/subagent-reports-20261228/nvkframe_report.md` documents a *different* HW hang (frame hangs after `vkAcquireNextImageKHR` / before `frame exec draws` with IGDT texture uploads) — distinct from the pipeline-creation hang named in code. `notes/27-continuacao-20261228b.md` records Eden PASS 13/13 for the live build but no pipeline-hang note.

## 1) Enumerated Vulkan create/destroy calls (pipeline-relevant path)

| # | Call | Location (f4_vk_renderer.cpp) | Role / inputs | Notes |
|---|------|-------------------------------|---------------|-------|
| 1 | `vkCreateShaderModule` | :1180 (drain, case `PAL_OP_CREATE_SHADER`) | `VkShaderModuleCreateInfo{codeSize=spirv_words*4, pCode=payload+11*4}`. SPIR-V magic checked (`0x07230203`). No flags, no pNext. Module cached in `g_f4vk_shaders[id]` (max 4096). | Only VS/PS/GS/HS/DS/CS stages accepted (0-5). Duplicate id skipped. `uses_descriptors` scanned by `f4vk_spirv_uses_descriptors` (OpDecorate Binding/DescriptorSet). Reflection blob (F4RB) appended by PAL after SPIR-V is **ignored** by renderer (reads only `spirv_words*4`). |
| 2 | `vkCreateDescriptorSetLayout` | :881 (`f4vk_ensure_descriptor_resources`, lazy, once) | 64 bindings, set 0: CBV b0-b15 @ binding 0..15 `VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER`, SRV t0-t31 @ 32..63 `VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE`, Sampler s0-s15 @ 288..303 `VK_DESCRIPTOR_TYPE_SAMPLER`. All `VK_SHADER_STAGE_VERTEX_BIT|VK_SHADER_STAGE_FRAGMENT_BIT`, descriptorCount=1, no immutable samplers. No flags/pNext. | Matches deterministic vkd3d binding scheme (`pal/d3d11_state.h`: CBV_BASE=0, SRV_BASE=32, SAMPLER_BASE=288, MAX=320). Fixed superset layout (not per-shader reflection). |
| 3 | `vkCreateDescriptorPool` | :890 | sizes: UNIFORM_BUFFER x64, SAMPLED_IMAGE x128, SAMPLER x64; `maxSets=16`. No flags (no FREE_DESCRIPTOR_SET). | Single pool, global. |
| 4 | `vkAllocateDescriptorSets` | :894 | 1 set from pool with `g_f4vk_desc_layout`. Stored in `g_f4vk_desc_set`. | One global set reused for all draws. |
| 5 | `vkCreatePipelineLayout` | :1041 (`f4vk_get_or_create_pipeline`) | If `uses_desc` (VS or PS uses descriptors): `setLayoutCount=1, pSetLayouts=&g_f4vk_desc_layout` (after ensuring resources). Else `setLayoutCount=0`. **No push constant ranges.** No flags/pNext. | One layout per pipeline slot (cached in `F4VkPipelineRec`). |
| 6 | `vkCreateGraphicsPipelines` | :1062 | `device=g_vk.dev, pipelineCache=VK_NULL_HANDLE, createInfoCount=1`. Single `VkGraphicsPipelineCreateInfo` (see §2). Result checked; on failure layout destroyed and slot not used. | **This is the hang site (per code comment / task).** Called inside render pass (from `f4vk_execute_draws`, between Begin/EndRenderPass) — legal, but blocks CPU thread. |

**Non-pipeline vkCreate* in renderer (for completeness):** Instance(:218), Device(:304), Swapchain(:350,:371), RenderPass(:413), ImageView(:426,:794), Framebuffer(:436), CommandPool(:444,:451), Semaphore(:462,:463), Fence(:466), Buffer(:605,:806), Image(:782), Sampler(:865). Destruction at :1569-1621. `vk_clear.cpp` has its own init creates (no pipelines).

**PAL / shader_dxbc side:** no `vkCreate*` calls. PAL emits ring packets (`PAL_OP_CREATE_SHADER` carries SPIR-V + F4RB reflection). `shader_dxbc.cpp` compiles DXBC TPF -> SPIR-V via `vkd3d_shader_compile` targeting `VKD3D_SHADER_TARGET_SPIRV_BINARY`, `VKD3D_SHADER_SPIRV_ENVIRONMENT_VULKAN_1_0` (:360-367), with deterministic binding map (`build_deterministic_bindings`).

## 2) Graphics pipeline inputs (exact, from code)

Built in `f4vk_get_or_create_pipeline` (:940-1085).

- **Shader stages (2):** VS = `g_f4vk_shaders[key.vs].module` stage `VERTEX_BIT`, PS = `...FRAGMENT_BIT`. Entry point `"main"` for both. No specialization constants (`pSpecializationInfo` null). No pNext.
- **Vertex input:** `VkVertexInputBindingDescription binds[4]`, `VkVertexInputAttributeDescription attrs[16]` built from `F4VkInputLayoutRec` (key.layout -> `g_f4vk_layouts`). Per element: `location = element_index (i)` (simplified), `binding = e.input_slot`, `format = f4vk_dxgi_to_vk_format(e.format)`, `offset = e.aligned_byte_offset (0xFFFFFFFF -> 0)`. Binding stride taken from **current global** `g_f4vk_vb[e.input_slot].stride` at pipeline-creation time; inputRate = INSTANCE if `input_slot_class==1` else VERTEX. Fallback: no layout => 0 bindings/attrs (SV_VertexID case).
- **Input assembly:** `topology = f4vk_topology(key.topology)` (POINT/LINE/LIST/STRIP/TRIANGLE_LIST/STRIP; default TRIANGLE_LIST). `primitiveRestartEnable = VK_FALSE` (always).
- **Viewport/scissor:** `VkPipelineViewportStateCreateInfo` viewportCount=1 scissorCount=1, pointers null (dynamic).
- **Rasterization:** `polygonMode=FILL`, `cullMode=VK_CULL_MODE_NONE`, `frontFace=VK_FRONT_FACE_CLOCKWISE`, `lineWidth=1.0f`, `depthClampEnable=FALSE`, `rasterizerDiscardEnable=FALSE`, `depthBiasEnable=FALSE`.
- **Multisample:** `rasterizationSamples=VK_SAMPLE_COUNT_1_BIT`, no sample shading.
- **Depth/stencil:** **none** (`pDepthStencilState = nullptr`). No depth test/write, no stencil.
- **Color blend:** 1 attachment: `blendEnable=VK_FALSE`, `colorWriteMask=0xF` (RGBA). No blend factors/ops set. `logicOpEnable=FALSE`.
- **Dynamic state:** exactly 2 — `VK_DYNAMIC_STATE_VIEWPORT`, `VK_DYNAMIC_STATE_SCISSOR`.
- **Layout:** per-pipeline `slot->layout` (see #5). **No push constants.**
- **Render pass:** `g_vk.rp` (single color attachment, format `VK_FORMAT_R8G8B8A8_SRGB` (swapchain fmt), samples 1, `LOAD_OP_CLEAR`, `STORE_OP_STORE`, initial/final `UNDEFINED`/`PRESENT_SRC_KHR`), `subpass=0`.
- **Pipeline cache:** `VK_NULL_HANDLE`. **No pipeline cache.**
- **Flags/basePipeline:** zero.

## 3) Descriptor / resource binding (actual runtime)

- `f4vk_ensure_descriptor_resources()` creates fixed layout/pool/1 set once.
- `f4vk_update_descriptors()` (called before render pass, :1500-1520, only when any bound & not `skip_desc_update` file): writes up to 48 descriptors (stack arrays: 48 writes, 16 buffer infos, 32 image infos) covering stages 0(PS) and 1(VS), slots 0..15 for CB/SRV/sampler. Last-write-wins per (binding) across PS then VS.
- CBV -> `VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER`, buffer = `g_f4vk_buffers[id].buf`, offset 0, range `VK_WHOLE_SIZE`.
- SRV -> `VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE`, imageView from SRV record, layout `SHADER_READ_ONLY_OPTIMAL`.
- Sampler -> `VK_DESCRIPTOR_TYPE_SAMPLER`.
- Descriptor update is skipped inside render pass (correct) and guarded by `skip_desc_update` file; also skipped when nothing bound.

## 4) Shader/SPIR-V production (PAL side)

- `d3d11_vk_pal.cpp` captures DXBC on Create*Shader and (auto-translate) calls `pal_dxbc_translate`/`pal_dxbc_record_capture` in `shader_dxbc.cpp`.
- vkd3d compile: source `VKD3D_SHADER_SOURCE_DXBC_TPF` -> target `VKD3D_SHADER_TARGET_SPIRV_BINARY`, env `VKD3D_SHADER_SPIRV_ENVIRONMENT_VULKAN_1_0` (Vulkan 1.0 — Maxwell-safe choice). No special compile options shown.
- Deterministic binding map: CBV bN->binding N, SRV tN->binding 32+N, sampler sN->binding 288+N, set 0, visibility ALL (matches renderer fixed layout ranges).
- Ring packet carries SPIR-V + F4RB reflection blob (magic `0x42523446`, v1) after SPIR-V; renderer ignores the blob (safe).

## 5) Flagged issues (risk-ranked for NVK / Maxwell / Vulkan 1.0-ish)

Severity key: **H** likely correctness/spec issue (can cause UB/device loss on strict driver), **M** correctness/perf risk, **L** note.

1. **[H][CONFIRMED BUG] Buffer created without `VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT` but bound as UNIFORM_BUFFER.**
   - `f4vk_create_or_update_buffer` (:597-618) sets usage = `VERTEX_BUFFER_BIT | INDEX_BUFFER_BIT | TRANSFER_DST_BIT` only. CBVs are written as `VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER` (:903-911) and those same buffer objects (CREATE_BUFFER/UPLOAD_BUFFER path) are bound as CBs. Vulkan spec requires the buffer have `VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT` when used in a uniform buffer descriptor. NVK may tolerate, but this is undefined/invalid and can produce validation errors, corruption, or driver-dependent faults. **Fix in copy:** add `VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT`. (Patch: `build-local/vkpipe_work/f4_vk_renderer.cpp.fixed`.)

2. **[H][HANG-RISK] `vkCreateGraphicsPipelines` on NVK shader compiler (likely root class for reported HW hang).**
   - The call is synchronous, no pipeline cache (`VK_NULL_HANDLE`), inside the render pass, on the CPU thread. On NVK (Maxwell, Vulkan 1.0-ish) shader compilation (NIR->TGSI/Maxwell codegen) can be slow or hang on specific SPIR-V patterns produced by vkd3d from DXBC SM4/5. The hang is reported as "intermittent on HW NVK after IGDT" — consistent with: (a) a specific shader arriving only after IGDT content loads, (b) compiler entering a bad path on that shader, (c) memory/heap pressure after IGDT increasing compile time into apparent hang. No pipeline cache means every new (vs,ps,layout,topo) compiles from scratch. No timeout/watchdog around creation.
   - **Not reproducible by static proof alone.** Eden may not reproduce (different driver). See §6 bisect plan.

3. **[M] Vertex input state baked into pipeline but pipeline key omits vertex stride/format/layout-details.**
   - Key is `{vs,ps,layout,topology}` only (:520-534). Vertex input (bindings/attributes/stride) is derived at creation time from the *current global* `g_f4vk_vb[].stride` and the input layout elements (:970-1002). If the same (vs,ps,layout,topo) is drawn later with different VB stride/slot binding, the cached pipeline retains stale stride/format — wrong rendering or validation on strict drivers. Also attribute `location = i` (element index) assumes vkd3d SPIR-V input locations equal element order; vkd3d location assignment depends on signature mapping and may not equal element index.

4. **[M] `primitiveRestartEnable = VK_FALSE` even for strip topologies.**
   - D3D11 strip primitive restart uses fixed cut indices (0xFFFF/0xFFFFFFFF) for indexed strips. With restart disabled, strip cuts become degenerate/incorrect geometry. Not a hang, but a correctness bug for strip draws. **Fix in copy:** enable restart for LINESTRIP/TRIANGLESTRIP. (Patch in `.fixed`.)

5. **[M] Descriptor update budget can silently drop bindings.**
   - `f4vk_update_descriptors` caps at 48 writes / 16 buffer infos / 32 image infos total across PS+VS and 16 slots each (:900-948). Max possible writes = 2 stages * (16 cb + 16 srv + 16 sampler) = 96, but arrays cap at 48/16/32; overflow is silently skipped. Can leave required descriptors unbound -> undefined reads / wrong rendering (possible device fault on some drivers).

6. **[M] `vkUpdateDescriptorSets` on one global descriptor set while it may be in-flight.**
   - Single global `g_f4vk_desc_set` updated before each frame's render pass (:1500-1520). The code waits for `s.fence` and resets it before recording, and uses one cmdbuf — so previous frame should be done. This is *probably* safe given fence wait, but fragile (any future multi-frame-in-flight breaks it).

7. **[M] No pipeline cache / no creation serialization / no timeout.**
   - `pipelineCache=VK_NULL_HANDLE` => full recompilation per unique key. On NVK this amplifies cost and any compiler-path hang. No disk cache, no VkPipelineCache object.

8. **[L] Pipeline creation happens inside an active render pass.**
   - Legal for `vkCreateGraphicsPipelines` (not a command-buffer cmd), but means driver may do synchronous compile while a render pass is open; combined with NVK this increases exposure window. (Not a spec violation.)

9. **[L] `vkCmdDraw*` called with `instanceCount` possibly 0 / vertexCount 0 not guarded except by pipeline existence; `inst_count` defaults to 1 in draw cmd but passed through as-is.**
   - Minor; zero-count draws are legal but pointless.

10. **[L] Descriptor layout over-broad stage flags.**
    - All 64 bindings declared for `VERTEX_BIT|FRAGMENT_BIT` regardless of actual stage usage. Not invalid; slightly over-constrains but within Maxwell limits.

11. **[L] Format mapping gaps / defaults.**
    - `f4vk_dxgi_to_vk_format` (vertex) maps only a small subset (28,2,6,16,41,10,42) and defaults unknowns to `R32G32B32A32_SFLOAT` — wrong format can misread vertex data. Texture format map is broader but also defaults to `R8G8B8A8_UNORM`. Not a hang.

12. **[L] Shader module SPIR-V `codeSize`/words trust.**
    - Uses `spirv_words*4` from packet; validates magic and size bounds, but does not validate SPIR-V header-declared bound/instruction stream consistency. Malformed SPIR-V (that passes magic) could stress the driver compiler.

13. **[L] Single render pass / no depth / no MSAA / no dynamic rendering.**
    - No `VK_KHR_dynamic_rendering`, no extended dynamic state, no renderpass2. This is good for NVK Maxwell/Vulkan 1.0.

14. **[L] Push constants: none.** (Not used; no size issue.)

15. **[L] No `VK_EXT_extended_dynamic_state*` / no mesh shaders / no special features.** Minimal pipeline — low feature risk.

## 6) NVK / Maxwell / Vulkan 1.0-ish risk assessment

- **Dynamic rendering / extended dynamic state / renderpass2:** NOT used. Good.
- **Pipeline cache:** NOT used. Missed mitigation for compile hangs/cost.
- **Descriptor indexing / bindless / update-after-bind:** NOT used. Good.
- **Specialization constants:** NOT used. Good.
- **Geometry/tessellation/compute pipelines:** not created (only VS+FS graphics). GS/HS/DS/CS shader modules are accepted/stored but never used in a pipeline. Good (limits exposure).
- **Multisampling:** 1-bit only. Good.
- **Depth:** none. Good.
- **Anisotropy:** sampler sets maxAnisotropy default 0.0 but does not enable `anisotropyEnable` (defaults FALSE) — safe.
- **Image layouts / barriers:** immediate-submit texture upload transitions UNDEFINED->TRANSFER_DST->SHADER_READ_ONLY_OPTIMAL; queueWaitIdle used. Conservative.
- **Vulkan env:** vkd3d targets SPIR-V for Vulkan 1.0 (`VKD3D_SHADER_SPIRV_ENVIRONMENT_VULKAN_1_0`) — correct for Maxwell.

## 7) Concrete bug found / fix (copy)

- **Fixed in copy:** `build-local/vkpipe_work/f4_vk_renderer.cpp.fixed` (diff vs `.orig`): (1) add `VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT` to buffer creation; (2) enable `primitiveRestartEnable` for strip topologies. Diff: `build-local/vkpipe_work/f4_vk_renderer.cpp.fixed.diff`.
- **Not applied to live sources** (per instruction).

## 8) Eden / HW validation status

- **Eden PASS 13/13 with real_draw enabled (pipeline creation on, draws counted): NOT EXECUTED in this session.** Reason: Eden runner binary/command is not present in this environment's PATH and I did not find an invocable script; per instructions I did not guess. Also building the full f4boot link from a copy requires the devkitA64 toolchain + full link recipe; `aarch64-none-elf-g++` not found on PATH here (`DEVKITPRO` unset). The static patch is trivial (one flag + one bool) and should be behavior-neutral for the fallback path (real_draw off) and strictly more correct for real_draw on.
- **HW hang:** cannot be reproduced here (Eden-first/static, no Switch contact). The reported hang is consistent with NVK shader compilation on a specific post-IGDT shader.

## 9) Ranked suspect list (for HW `vkCreateGraphicsPipelines` hang, most -> least likely)

1. **NVK/Maxwell shader-compiler hang or pathological compile time on a specific vkd3d-generated SPIR-V (post-IGDT shader).** Most plausible: synchronous compile, no pipeline cache, complex DXBC->SPIR-V. Intermittency fits compiler path / memory pressure / specific shader combo.
2. **Malformed/edge-case SPIR-V accepted by `vkCreateShaderModule` but choking pipeline compiler.** Module creation only validates some things; full legalization happens at pipeline compile.
3. **Vertex input / driver-state interaction at pipeline creation** (stride=0 baked from missing VB binding at creation time; location=i mismatch). Less likely to *hang* (more likely error), but driver UB is possible.
4. **Resource pressure after IGDT (GPU/CPU memory) making compile stall OOM-like inside driver.** Intermittent + "after IGDT" fits.
5. **Descriptor layout / pipeline layout mismatch with SPIR-V expectations.** Unusual because we use deterministic vkd3d binding map matching the fixed layout, and `uses_desc` gates layout; but a shader using descriptors outside declared ranges (or mismatched stage flags) could trip driver.
6. **Render-pass active during creation + driver locking bug.** Low.

## 10) Bisect / isolation plan (HW, feature flags to toggle one aspect at a time)

Goal: isolate which pipeline aspect triggers the NVK hang. All toggles should be `sdmc:/switch/f4data/` flag files (read-once) so no rebuild per toggle where possible; otherwise small copy variants.

1. **Baseline confirm:** `enable_real_draw` ON, no other flags => hang reproduced? log last `[vk] before vkCreateGraphicsPipelines ...` line (already present) to identify exact vs/ps/il/topo.
2. **Per-shader skiplist:** add flag/file `vk_skip_vs_<id>` / `vk_skip_ps_<id>` (or a single `vk_skip_pipeline_key_<vs>_<ps>_<il>_<topo>`) to skip creation for the offending key; confirm hang moves/disappears -> identifies culprit shader pair.
3. **Disable descriptors:** force `uses_desc=false` and use empty pipeline layout (setLayoutCount=0) regardless of shader scan; also skip `f4vk_update_descriptors` / descriptor binds. If hang clears -> descriptor-related compiler path.
4. **Simplify vertex input:** force `vi.vertexAttributeDescriptionCount=0; vi.vertexBindingDescriptionCount=0` (SV_VertexID-style). If clears -> vertex input state triggers compiler issue.
5. **Force TRIANGLE_LIST + no restart:** override topology to TRIANGLE_LIST for all pipelines. If clears -> strip/topology path.
6. **No dynamic viewport/scissor:** bake fixed viewport/scissor (remove dynamic states). (Low likelihood; NVK supports.)
7. **Skip fragment stage (VS-only / rasterizer discard):** create pipeline with `rasterizationDiscardEnable=VK_TRUE` and no FS stage to test if FS shader compile is the trigger. (Needs pipeline layout compat.)
8. **Pipeline cache:** add a VkPipelineCache (in-memory, then on-disk under sdmc) to avoid recompiling same key; also confirms hang is compile-time.
9. **Compile threading / serialize:** ensure only one vkCreateGraphicsPipelines at a time (already single-threaded) and add a log+flush before/after; add a "one pipeline per frame" budget to avoid long compile burst.
10. **SPIR-V dump:** dump the exact SPIR-V words for the hanging shader id to SD (`/switch/f4data/spv_<id>.spv`) for offline `spirv-val` + `nvk` compiler repro.
11. **vkd3d env toggle (build variant):** compile shaders targeting Vulkan 1.1 SPIR-V env? (likely worse on Maxwell) — not recommended; instead try `VKD3D_SHADER_SPIRV_ENVIRONMENT_VULKAN_1_0` variations / disable optimizations if exposed.
12. **Disable real_draw but keep pipeline creation:** split "create pipeline" from "vkCmdDraw" (currently real_draw gates both creation and draw) to confirm hang is creation-only vs draw. (Code: `if (!g_vk.real_draw)` returns before creation loop — so creation is already gated with draw; split them.)

Recommended order: (1) capture exact key -> (10) dump SPIR-V -> (2) skip offending key -> (3)/(4)/(5) isolate aspect -> (8) pipeline cache mitigation.

## 11) Files delivered

- `build-local/vkpipe_work/f4_vk_renderer.cpp.orig` (verbatim copy)
- `build-local/vkpipe_work/f4_vk_renderer.cpp.fixed` (copy + 2 small fixes)
- `build-local/vkpipe_work/f4_vk_renderer.cpp.fixed.diff` (diff)
- `build-local/vkpipe_work/d3d11_vk_pal.cpp.orig`, `d3d11_vk_pal.h.orig`, `d3d11_state.h.orig`, `shader_dxbc.cpp.orig`, `shader_dxbc.h.orig`, `vk_clear.cpp.orig` (verbatim copies)
- `build-local/vkpipe_work/REPORT.md` (this report)
- `/tmp/opencode/vkpipe_report.md` (copy)
