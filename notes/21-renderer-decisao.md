# 21 — Decisão do renderer da Fase B: Vulkan/NVK (não deko3d/DKSH)

Data: 2026-12-24. Alvo de tradução de shaders e backend do PAL D3D11 (Fase B/C) do port
de Fallout 4 1.10.163 x64 → Switch 1. Leitura exclusiva em `megaton/` e `f4_decomp/`;
sem builds longos, sem USB/MTP/console, sem dados do jogo versionados.

## Recomendação única

**Vulkan 1.3 via Mesa NVK loaderless (`libvulkan.a`) + `libvkd3d-shader` 1.19
(DXBC TPF → SPIR-V).** `deko3d` fica no launcher/menu e no PoC/texdemo (GLSL fixo →
`uam` → DKSH), **não** no caminho dos shaders do jogo: não existe compilador DKSH que
aceite SPIR-V ou DXBC, enquanto DXBC→SPIR-V→Vulkan já está compilado p/ AArch64 e
provado no Switch pelo Megaton.

## 1. Fato: formato de shader do deko3d e viabilidade DXBC→deko3d

- `tools-local/devkitpro/tools/bin/uam --help`: `-o/--out` "deko3d shader module file
  (.dksh)", `-r` Maxwell bytecode, `-t` TGSI, `-s/--stage vert|tess_ctrl|tess_eval|geom|frag|comp`.
  `strings uam`: Mesa GLSL (`_mesa_glsl_lexer_*`, `MESA_SHADER_*`) e `DKSH`; **zero**
  ocorrências de `spirv`, `SPIR-V`, `dxbc`, `HLSL`, `glslang`. Entrada GLSL → saída DKSH.
- `tools-local/devkitpro/examples/switch/graphics/deko3d/deko_examples/Makefile:190-212`: regras `uam -s <stage> -o $@ $<` a partir de `%.glsl`. DKSH real (`build-local/switch/texdemo/romfs/shaders/tex_vsh.dksh`, bytes 0..7): `44 4b 53 48 18 00 00 00` = magic `DKSH`, header `0x18`, arquivo 512 B. `tools-local/devkitpro/libnx/include/deko3d.h:293-305` (`DkShaderMaker`), `:1260,1335-1337` não expõem entrada SPIR-V/DXBC.
- Sem `/tmp/opencode/deko3d-src`, sem `spirv-to-dksh`, sem `spirv-cross` (`which` vazio; há só `glslangValidator/glslc/spirv-as/spirv-opt/spirv-val`). Toolchain local e `localhost/fo3-switch-dev` só têm `uam`. **Caminho direto DXBC→DKSH não existe**; o indireto DXBC→SPIR-V→GLSL(`spirv-cross`)→`uam`→DKSH exigiria portar dois compiladores ao Switch e compilar centenas de shaders SM5 na A57, sem garantia de aceitação TGSI/Maxwell.
- deko3d já provou: `notes/06-switch-poc.md` (menu+célula em HW, `cullMode=DkFace_None`), `notes/15-texdemo.md` (`texdemo.nro` BC1/BC3/BC4/BC5/BC7 de BA2 real, sha256 `740d33f1…539166`), estágios `DkStage_Vertex..Comp` em `deko3d.h:307-318`. Serve p/ UI.

## 2. Fato: NVK/Vulkan no Switch homebrew (link e inicialização do Megaton)

- `megaton/port/switch/fo3/Makefile:87`: `LIBS := $(VKD3D)/.libs/libvkd3d-shader.a -lvulkan ...`;
  `:82` `-specs=$(DEVKITPRO)/libnx/switch.specs` + `--wrap=nvGpuChannelCreate`
  /`--wrap=nvGpuChannelAppendEntry`; `:4`, `tools/switch/build_vkd3d.sh:7`: "Mesa NVK's
  loaderless `libvulkan.a`".
- Artefato real: `localhost/fo3-switch-dev` (overlay
  `~/.local/share/containers/storage/overlay/257c62e6…/diff/opt/devkitpro/portlibs/switch/lib/libvulkan.a`),
  **89.537.390 B**, ar estático, **2495** `T vk*`, strings `_mesa_*`,
  `T vkCreateViSurfaceNN`, headers `include/vulkan/{vulkan.h,vulkan_vi.h}`.
  **Ausente** de `tools-local/devkitpro/portlibs/switch/lib` (veio de `devkitpro/devkita64`, `notes/03-switch-toolchain.md`).
- `megaton/port/recomp/renderer_vk.cpp:3253` `VK_API_VERSION_1_3`; `:3261` `vkCreateInstance`; `:3286` `apiVersion >= 1.3`; `:3314-3315,3333` `dynamicRendering`; `:3340` `VK_KHR_SWAPCHAIN_EXTENSION_NAME` + `VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME` (+ `VK_EXT_DEVICE_FAULT` opcional); `:3365-3380` `VkPipelineCache` no SD. Sem loader/ICD externo.
- Surface: `megaton/port/recomp/host_window_switch.cpp:55-62` `VkViSurfaceCreateInfoNN{VK_STRUCTURE_TYPE_VI_SURFACE_CREATE_INFO_NN}`, `ci.window = nwindowGetDefault()`, `vkGetInstanceProcAddr(...,"vkCreateViSurfaceNN")`; `:1217` exts `{VK_KHR_SURFACE_EXTENSION_NAME, VK_NN_VI_SURFACE_EXTENSION_NAME}`.
- Compilação AArch64 local: `build-local/vkd3d-spike/megaton-probe/renderer_vk.o` (ELF64 ARM aarch64, 218.640 B, 170 indefinidos `vk*`/`vkd3d*`) e `build-local/vkd3d-spike/src/vkd3d-1.19/.libs/libvkd3d-shader.a` (14,5 MB). `libvkd3d.a` (6,5 MB) é **D3D12**, sem D3D11 (`notes/14-d3d11-plano.md:115-120`).
- Runtime HW: `notes/11-megaton-referencia.md:65-67` (low 26–50 fps, `present` ~19 ms, draw ~5 µs) e `megaton/docs/PORT_STATE.md:171,289-304` (3285 MB = 2176 guest + 992 host, cache Fossilize/Mesa, `--wrap` bind page NVK; Eden: 1º frame com 8 draws/3 pipelines/960 shaders e >13.000 frames em headless).

## 3. Tradução DXBC: correção factual

Megaton usa **D3D9 SM3**: `renderer_vk.cpp:968,1124` `VKD3D_SHADER_SOURCE_D3D_BYTECODE`
(`d3dbc_parse`, `libs/vkd3d-shader/vkd3d_shader_main.c:876`), `vkd3d_shader_scan`
(`:962-993`), `vkd3d_shader_build_varying_map` (`:1086`), `vkd3d_shader_compile` (`:1130`)
→ `SPIRV_BINARY`, env `VULKAN_1_0` (`:1077`). **FO4 D3D11 (FXC) é DXBC TPF (SM4/SM5)**:
usar `VKD3D_SHADER_SOURCE_DXBC_TPF` → `tpf_parse` → `shader_sm4_init`
(`tpf.c:2884-2914`, opcodes `VKD3D_SM5_*` HS/DS/CS/UAV em `:3957-4014,4417`).
`aarch64-none-elf-nm` confirma `T tpf_parse`, `T d3dbc_parse`, `T vkd3d_shader_compile`,
`T vkd3d_shader_scan` em `libvkd3d-shader.a`. Patch `tools/vkd3d_patches/0001-d3dbc-translation-fixes.patch` cobre só `d3dbc`, não TPF. `libvkd3d-shader` 1.19 compila p/ `aarch64-none-elf` com `-D__SWITCH__` + `VKD3D_MUTEX_INITIALIZER {0}` e **sem LTO** (`notes/14-d3d11-plano.md:79-103`).

## 4. Comparação

| Critério | deko3d / DKSH | Vulkan 1.3 / NVK |
|---|---|---|
| Entrada de shader | GLSL → `uam` → Maxwell SASS | DXBC TPF → vkd3d-shader → SPIR-V |
| DXBC do FO4 | **sem caminho** (SPIR-V→GLSL→uam, ferramentas ausentes) | **direto** (`tpf_parse` → SPIR-V) |
| Provado em Switch | PoC + texdemo BCn | Megaton v0.6-alpha, 26–50 fps FO3 |
| Toolchain local | `uam`, `libdeko3d.a` | `libvulkan.a` no container + `libvkd3d-shader.a` |
| Estado/API | command lists + state objects | dyn rendering + push descriptors (1:1 com D3D11) |
| Custo pipeline | baixo (GLSL offline) | alto na A57 → cache no SD obrigatório |
| Uso | menu/launcher/UI | jogo (PAL D3D11 real) |

## 5. Primeiro slice da Fase B (ordem de implementação)

Base: `build-local/arm64-port/pal/d3d11_pal.{h,cpp}` (vtables `PAL_VT_*` validadas,
`notes/16-pal-d3d11.md`) e `notes/14-d3d11-plano.md` §1 (≈600 sítios D3D11).

1. **Censo + captura DXBC (host):** objetos com estado; log nome/args e blob em
   `PalChild7::Create*Shader` (slots 12,15-18) e `CreateInputLayout` (11).
   `pal/d3d11_pal.cpp`, `pal/d3d11_state.h`.
2. **Tradutor** `pal/shader_dxbc.{h,cpp}`: `vkd3d_shader_scan` + `vkd3d_shader_compile`
   (`VKD3D_SHADER_SOURCE_DXBC_TPF`), cache SHA-256, `ID3D11ShaderReflection` mínimo
   (CBV name/offset/size); link `libvkd3d-shader.a` sem LTO.
3. **Ring** `pal/d3d11_ring.{h,cpp}` (modelo `pal_d3d9.h`, 64 MB): CREATE/UPLOAD
   BUFFER/TEXTURE, CREATE_SHADER, SET_SHADER/CB/RT, DRAW_INDEXED, PRESENT; substitui
   o buffer estático de 1 MiB de `Map`.
4. **Renderer** `renderer/renderer_vk_f4.cpp` (estrutura de `renderer_vk.cpp`, GPL-3.0):
   `rvk_init` (VK 1.3, dynamicRendering, push descriptor, `vkCreateViSurfaceNN`),
   upload BCn (`notes/15-texdemo.md`), 1 draw indexado + 1 CBV + pipeline cache no SD;
   depois RT/depth, blend/depth/raster, UAV/compute/queries/tesselação.
5. **Build** `renderer/build.sh`: `-lvulkan` de `podman run --rm localhost/fo3-switch-dev`,
   `-specs=.../switch.specs -lnx`, sem LTO.

**Validar no host:** extrair 1 DXBC SM5 de BA2 p/ `build-local/` (não versionar),
`vkd3d_shader_compile`→SPIR-V + `spirv-val`, medir tempo/tamanho; `aarch64-none-elf-g++ -c`
dos 4 módulos + teste do ring no host. **Validar no Switch (owner/usuário):** NRO que
desenha o mesmo `PipBoy01_Black.dds` (BC1) do `texdemo` via DXBC→SPIR-V→NVK (A/B contra
`texdemo.nro`), log de frame/pipeline.

**Riscos:** (1) `tpf_parse`/SM5 em vkd3d 1.19 inédito no Megaton (só `d3dbc` SM3), pode
exigir patches; (2) `libvulkan.a` (89,5 MB) só no container; (3) 992 MB host heap p/ NVK
+ cache Mesa até 1 GB no SD; (4) pipeline compile caro na A57; (5) D3D11 (compute 57
dispatch, tesselação, queries, deferred context) ≫ D3D9; (6) GPL-3.0 ao reusar Megaton.

## Referências
`notes/{06-switch-poc,11-megaton-referencia,14-d3d11-plano,15-texdemo,16-pal-d3d11}.md`,
`megaton/port/recomp/{renderer_vk.cpp,renderer_vk.h,pal_d3d9.cpp,host_window_switch.cpp}`,
`megaton/port/switch/fo3/Makefile`, `megaton/tools/switch/build_vkd3d.sh`,
`megaton/docs/PORT_STATE.md`, `build-local/vkd3d-spike/{src/vkd3d-1.19,probe/,megaton-probe/}`.
