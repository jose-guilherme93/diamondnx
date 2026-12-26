# PAL DXBC->SPIR-V wiring report

## Scope
- Real PAL slice: `build-local/arm64-port/pal/d3d11_vk_pal.cpp` (+ its self-contained header `d3d11_vk_pal.h`), compiled to `pal_d3d11_real.o`.
- Translator: `build-local/arm64-port/pal/shader_dxbc.cpp` / `shader_dxbc.h` (DXBC TPF SM4/SM5 -> SPIR-V via libvkd3d-shader 1.19, SHA-256 cache, ring emission). Not functionally changed; copied to work dir for compile validation.

Work was done on copies in `/tmp/opencode/pal_work/` only. No files under `build-local/boot/`, `f4_decomp/`, or `megaton/` were modified; original `build-local/arm64-port/pal/*.o` were not overwritten.

## Changes

### `d3d11_vk_pal.h` (copy)
- `#include "d3d11_state.h"` to expose `pal_dxbc_record_capture` / `pal_dxbc_set_auto_translate` / ring types.
- Forward-declared `void* pal_vk_create_shader(unsigned stage, const void* code, size_t len);`.
- Added shader-create body macros (`PAL_BODY_CREATE_VS/GS/PS/HS/DS/CS`) that log, then call `pal_vk_create_shader(<stage>, code, len)` and return it as the shader object (S_OK). Stage mapping matches `d3d11_state.h` / DXBC SHEX token: `PS=0, VS=1, GS=2, HS=3, DS=4, CS=5`.
- Rewired the device X-macro entries to use the new bodies (vtable slots unchanged):
  - slot 12 `CreateVertexShader` -> `CREATE_VS` (stage 1)
  - slot 13 `CreateGeometryShader` -> `CREATE_GS` (stage 2)
  - slot 14 `CreateGeometryShaderWithStreamOutput` -> `CREATE_GS` (stage 2)
  - slot 15 `CreatePixelShader` -> `CREATE_PS` (stage 0)
  - slot 16 `CreateHullShader` -> `CREATE_HS` (stage 3)
  - slot 17 `CreateDomainShader` -> `CREATE_DS` (stage 4)
  - slot 18 `CreateComputeShader` -> `CREATE_CS` (stage 5)

### `d3d11_vk_pal.cpp` (copy)
- Added `PalShaderObj : PalChild7 { uint32_t shader_id; unsigned stage; }` (same 7-slot vtable/ABI as PalChild7; adds id/stage fields only) and a small static pool `g_vk_shaders[4096]`.
- Added `pal_vk_create_shader(stage, code, len)`: enables auto-translate (`pal_dxbc_set_auto_translate(1)`), calls `pal_dxbc_record_capture(stage, code, len, &id)` which censuses the DXBC blob (SHA-256), translates DXBC TPF -> SPIR-V via `pal_dxbc_translate`/vkd3d-shader (cached), and emits `PAL_OP_CREATE_SHADER` into the PAL ring (`id, stage, spirv_words, sha256[8]` + SPIR-V payload) for the Vulkan-side consumer; then returns a distinct `PalShaderObj` carrying the shader id (fallback to singleton `fake_child7()` only if the 4096-entry pool is exhausted).
- `D3D11CreateDeviceAndSwapChain` now also enables auto-translate up front (`pal_dxbc_set_auto_translate(1)`) so translation is active for the device lifetime.

Net effect: DXBC bytecode passed to any PAL Create*Shader is translated to a SPIR-V module (vkd3d-shader) and handed to Vulkan via the existing PAL ring `PAL_OP_CREATE_SHADER` packet; the create call returns a real (distinct) shader handle object.

## Validation
Compiled (ARM64, devkitA64 `aarch64-none-elf-g++`, sourced `notes/env.sh`) under systemd-run resource limits (`MemoryHigh=3G MemoryMax=5G MemorySwapMax=1G CPUQuota=200%`):

```
aarch64-none-elf-g++ -std=c++17 -O2 -g -Wall -Wextra -Wno-unused-parameter \
  -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIC -ffunction-sections -fdata-sections \
  -I /tmp/opencode/pal_work -I build-local/vkd3d-spike/src/vkd3d-1.19/include \
  -c /tmp/opencode/pal_work/d3d11_vk_pal.cpp -o /tmp/opencode/pal_work/d3d11_vk_pal.o
# (same flags) -c /tmp/opencode/pal_work/shader_dxbc.cpp -o /tmp/opencode/pal_work/shader_dxbc.o
```

Result: both compiled cleanly (`d3d11_vk_pal.o` 963K, `shader_dxbc.o` 83K). `nm` confirms the vk PAL object defines the 7 Create*Shader methods and `pal_vk_create_shader`, and references `pal_dxbc_record_capture` / `pal_dxbc_set_auto_translate` (resolved at link time by `shader_dxbc.o`).

No host shader_dxbc test harness was present in the workspace (`/tmp/opencode/dxbc_host_test*` / sample DXBC blobs absent); the translator itself was not modified and its prior host validation is recorded in `DXBC_REPORT.md` (8/8 real Fallout4 DXBC samples translated, SPIR-V validated by `spirv-val`).

## What remains / integration notes
- **Linking:** the boot/real PAL link must include `shader_dxbc.o` + `d3d11_ring.o` + `build-local/vkd3d-spike/src/vkd3d-1.19/.libs/libvkd3d-shader.a -lm` (per DXBC_REPORT) to satisfy the new undefined refs from `pal_d3d11_real.o`. Not changed here (no boot/link edits).
- **Ring consumer:** `PAL_OP_CREATE_SHADER` packets (SPIR-V + sha256) are emitted; the Vulkan renderer side must consume them and create `VkShaderModule`s/bindings (outside this PAL slice).
- **Shader binding:** `VS/PS/GS/HS/DS/CSSetShader` are still no-op stubs and do not emit `PAL_OP_SET_SHADER`; the distinct `PalShaderObj` now carries `shader_id` so binding can be wired later by mapping the object -> id.
- **CreateInputLayout** remains a stub (no DXBC input-signature -> Vulkan vertex-input mapping yet); note the VS bytecode passed to it could be reflected via `pal_dxbc_reflect`.
- **No vkd3d_shader_interface_info / varying-map:** bindings/push-constants use vkd3d defaults; renderer must match or the translator API must be extended.
- **Threading:** same assumption as existing PAL/ring (serialized on game thread); no locks added.
- **Resource limits:** shader pool is fixed at 4096 objects (generous vs observed census); exhaustion falls back to the singleton child7.
