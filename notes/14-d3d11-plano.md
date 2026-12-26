# 14 — D3D11 no Switch: vkd3d-proper vs PAL D3D11 próprio + renderer Vulkan/deko3d

Data: 2026-12-23. Escopo: decidir o caminho de renderer do Fallout 4 (f4_decomp, x64
1.10.163) no Switch 1, usando o Megaton v0.6-alpha (`megaton/port/recomp/`) como
referência. Nada em `f4_decomp/` ou `megaton/` foi modificado; o spike vive em
`build-local/vkd3d-spike/` (área de build, não versionada).

## 1. Uso de D3D11 no `f4_decomp` (estático, `src/` + `include/`)

Universo: 140 arquivos mencionam D3D11; 45 incluem `<d3d11.h>`; 118 mencionam `ID3D11`.
A decomp não usa o SDK real: os arquivos declaram structs `ID3D11*` próprios com
métodos virtuais em ordem do SDK (ex.: `f4blk_141d00000_a_o2.cpp:31`), então as chamadas
são `obj->Metodo(...)` diretos sobre vtable. Contagens são piso (decomp parcial).

| API / símbolo | `grep -rIo` bruto | chamadas `->X(` | observação |
|---|---:|---:|---|
| `D3D11CreateDevice` | 2 | 0 | são `D3D11CreateDeviceAndSwapChain` (decl + 1 chamada em `f4blk_141d10000_7_f2.cpp:312`) |
| `CreateTexture2D` | 32 | 17 | demais são decls virtuais |
| `CreateBuffer` | 69 | 33 | inclui vertex/index/constant buffers |
| `CreateShader` | 67 | 0 (exato) | bruto contaminado por `CreateShaderResourceView` (19 chamadas) e `Create*Shader*`; criações reais: VS 2, PS 3, CS 1, HS 1, DS 1 = 8 |
| `CreatePipelineState` | 0 | 0 | conceito D3D12; D3D11 não tem |
| `CreateSamplerState` | 7 | 2 | |
| `DrawIndexed` | 36 | 9 | + `DrawIndexedInstanced` 1 |
| `Draw` | 4526 | 13 | bruto inútil (substring); `->Draw(` = 13 |
| `SetShader` | 126 | 1 (`->SetShader(`) | bruto inclui `*SetShaderResources`/`SetShaderProperty`; reais: `VSSetShader` 7 + `PSSetShader` 7 + `SetShader` 1 = 15 |
| `SetPipelineState` | 0 | 0 | conceito D3D12 |
| `Map` | 49454 | 58 | bruto inútil; 58 é o número utilizável |
| `Unmap` | 1704 | 89 | |
| `CopyResource` | 22 | 8 | + `CopySubresourceRegion` 8 |
| `UpdateSubresource` | 3 | 0 | as 3 ocorrências são só declarações virtuais; código usa `Map`/`Unmap` |
| `ID3D11Device` | 486 | 213 distintos | bruto 486 inclui `ID3D11DeviceContext` |
| `ID3D11DeviceContext` | 250 | 248 distintos | |

Tipos mais usados (ocorrências): `ID3D11Buffer` 533, `ID3D11ShaderResourceView` 259,
`ID3D11DeviceContext` 248, `ID3D11Device` 213, `ID3D11Texture2D` 193,
`ID3D11Resource` 153, `ID3D11DepthStencilView` 101, `ID3D11UnorderedAccessView` 89,
`ID3D11RenderTargetView` 53, `ID3D11Query` 52, `ID3D11InputLayout` 50,
`ID3D11PixelShader` 39, `ID3D11SamplerState` 31, `ID3D11VertexShader` 29,
`ID3D11ShaderReflection` 12, `ID3D11Texture3D` 12, `ID3D11Texture1D` 11,
`ID3D11DomainShader` 6, `ID3D11HullShader` 5, `ID3D11GeometryShader` 3.

Outras chamadas relevantes (`->X(`): `GetData` 237, `Begin` 201, `End` 149,
`GetBuffer` 141, `Dispatch` 57, `VSSetConstantBuffers` 38, `PSSetConstantBuffers` 31,
`CreateShaderResourceView` 19, `IASetVertexBuffers` 16, `CreateDepthStencilState` 16,
`IASetIndexBuffer` 14, `Flush` 10, `PSSetShaderResources` 8, `OMSetRenderTargets` 6,
`CreateUnorderedAccessView` 6, `RSSetState` 5, `CreateRenderTargetView` 5,
`CreateDepthStencilView` 5, `CreateTexture3D` 4, `ClearRenderTargetView` 4,
`IASetPrimitiveTopology` 3, `CreateInputLayout` 3, `CreateTexture1D` 2,
`ClearDepthStencilView` 2, `CreateBlendState` 2, `CreateRasterizerState` 1,
`CreateDeferredContext` 1, `ResolveSubresource` 1, `Present` 2, `ResizeBuffers` 1,
`CreateSwapChain` 1. Mais de 600 sítios de chamada D3D11 diretos neste subconjunto.

Recursos DXGI/D3D11 exercitados: swapchain (`IDXGISwapChain` 28), feature levels
10.0/11.0/9.3, RTV/DSV/UAV, shader reflection (12), compute (`Dispatch` 57),
tesselação (HS/DS 1 cada), queries/occlusion (`Begin`/`End`/`GetData`), deferred context,
texturas 1D/3D. É uma superfície bem maior que o D3D9 do Fallout 3.

## 2. Spike vkd3d 1.19 para aarch64-none-elf (`build-local/vkd3d-spike/`)

Alvo: cross-compilar `vkd3d-proper` (tarball WineHQ vkd3d-1.19, o mesmo que o Megaton
usa para shaders) com devkitA64 + Vulkan-Headers locais (`dl/Vulkan-Headers-vulkan-sdk-1.4.309.0`,
`dl/spirvh`), sem tocar em megaton/f4_decomp.

Comando de configure (registrado em `src/vkd3d-1.19/config.log`):

```
./configure --host=aarch64-none-elf CC=aarch64-none-elf-gcc \
  CPPFLAGS="-I.../build-local/vkd3d-spike/dl/Vulkan-Headers-vulkan-sdk-1.4.309.0/include \
            -I.../build-local/vkd3d-spike/dl/spirvh \
            -I.../tools-local/devkitpro/portlibs/switch/include" \
  CFLAGS="-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIC \
          -ftls-model=local-exec -O2 -g -ffunction-sections -fdata-sections -D__SWITCH__" \
  --disable-tests --disable-doxygen-doc --without-ncurses --without-xcb \
  --disable-shared --enable-static
```

Resultado: **configure OK** (`configure-proper.log`), sem dxcompiler/SPIRV-Tools/xcb.

1ª compilação (`make-proper.log`): falha no newlib:
```
./include/private/vkd3d_common.h:579:33: error: invalid initializer
  #define VKD3D_MUTEX_INITIALIZER PTHREAD_MUTEX_INITIALIZER
libs/vkd3d/device.c:2776: ... static struct vkd3d_mutex cache_list_mutex = VKD3D_MUTEX_INITIALIZER;
```
Causa: `PTHREAD_MUTEX_INITIALIZER` do newlib é compound literal, não inicializador
constante em escopo de arquivo. Patch local (só no build dir):
```c
#elif defined(__SWITCH__)
#define VKD3D_MUTEX_INITIALIZER {0}
```
2ª (`make-proper-patched.log`): as libs compilam, mas o link dos programas falha com
LTO (`-flto=auto` + plugin LTO ausente no ld do devkitA64):
`undefined reference to vkd3d_shader_parse_dxbc / vkd3d_shader_compile ...`,
`make[1]: *** [Makefile:1834: vkd3d-dxbc] Error 1` (`MAKE_EXIT=2`).

3ª sem LTO (`make-proper-nolto.log`): **`MAKE_EXIT=0`**. Artefatos aarch64 gerados em
`src/vkd3d-1.19/.libs/`: `libvkd3d.a` (6,5 MB), `libvkd3d-shader.a` (14,5 MB),
`libvkd3d-utils.a`, `libvkd3d-common.a`.

Provas de link (AArch64 ELF estáticos, `probe/`): `probe.elf` contém
`vkd3d_create_instance`; `shader_probe.elf` contém `vkd3d_shader_compile`
(`aarch64-none-elf-nm`). Primeiro link falhou por ordem de arquivos + falta de `_fini`
(newlib); resolvido com `crt_stub.c` (`void _fini(void) {}`) e grupo de arquivos.

Verificação rápida de reprodução (23:00): compilar um arquivo real da lib com o header
patchado —
```
aarch64-none-elf-gcc -c libs/vkd3d/device.c -march=armv8-a+crc+crypto -mtune=cortex-a57 \
  -mtp=soft -fPIC -ftls-model=local-exec -O2 -g -ffunction-sections -fdata-sections \
  -D__SWITCH__ -Iinclude -Iinclude/private -I.../Vulkan-Headers.../include -I.../spirvh \
  -I.../portlibs/switch/include
```
→ exit 0, `.o` AArch64 com 94.551 B de texto (2,8 s).

**Mas**: `libvkd3d` 1.19 é a API **D3D12 sobre Vulkan** (`vkd3d_create_device` →
`ID3D12Device`). Não existe `ID3D11Device`/`D3D11CreateDevice` nos headers nem em
`libs/` (grep vazio), e o binário não tem entrypoints D3D11. O que serve direto ao
port é `libvkd3d-shader` (DXBC/DXIL → SPIR-V), exatamente como o Megaton faz. "vkd3d
como D3D11 pronto" não é uma opção real; D3D11-sobre-Vulkan fora do Windows exigiria
D3D11On12 (Windows-only) ou o d3d11 do Wine (PE + wined3d, não cabe num NRO).

## 3. Cinco pontos-chave do Megaton v0.6-alpha (`pal_d3d9.cpp` + `renderer_vk.cpp`)

1. **COM por tabela de nomes** (`pal_com.h/.cpp`): objeto = `[vtable][host ptr][refs]`;
   `com_class("IDirect3DDevice9", { {"CreateTexture", fn}, ... })`; método não
   implementado loga a 1ª chamada e devolve `E_NOTIMPL`; `AddRef/Release/QueryInterface`
   têm padrão. No nosso caso o código já é C++ compilado: basta entregar objetos com
   vtable própria na ordem do SDK D3D11 (e para métodos ainda não usados, stub que loga).
2. **Command ring desacoplado** (`pal_d3d9.h`): `D3dRing` em memória compartilhada com
   pacotes `[op][bytes][payload]`, `OP_CREATE_TEXTURE/UPLOAD/DRAW/PRESENT...` (~33 ops),
   `write/read` atômicos, wrap e descarte se cheio; a thread do jogo só grava o ring, a
   thread do renderer consome. `set*` redundantes são deduplicados (`sent_*`) e cada
   draw traduzido custa ~5 µs (medido por eles).
3. **Renderer Vulkan enxuto** (`renderer_vk.cpp`, 3,5k linhas): um `exec(op,w,data)` com
   switch; Vulkan 1.3 com dynamic rendering/push descriptors (NVK sem loader, `libvulkan.a`);
   arena por frame para constantes/streaming; `defer_tex/defer_pipeline/free_dead` por
   frame; imagens em GENERAL com barreiras em volta de render/copy (correto primeiro);
   swizzle de formatos D3D que Vulkan não tem (L8/A8L8/X8R8G8B8 etc.); viewport com Y
   invertido e meio pixel para o clip space D3D.
4. **Tradução de shader no `Create*Shader` via vkd3d-shader 1.19 estático**: tokens
   D3D → SPIR-V uma vez por shader; variantes geradas sob demanda (alpha test no PS;
   link VS/PS por semântica no SM3); para D3D11 seria DXBC SM5 → SPIR-V via
   `vkd3d_shader_compile` (suporta assinaturas SM5, UAV/typed buffers, estágios
   HS/DS/GS/CS) + cache de módulos/pipelines.
5. **Pipeline/estado keyed + cache LRU e memória sob pressão**: `PipeKey` (shaders,
   layout de vértice, formatos de anexos, blend/color write, formato de depth),
   `pipeline()` com fast-path do último pipeline, cache limitado (4096) com evicção LRU
   e varredura por pressão de heap; `pipeline_cache` salvo no cartão; cópias CPU de
   textura são liberáveis (`evict_textures`) quando o heap guest aperta; arena de
   staging de 16 MB/frame. Também: shaders GLSL/SPIR-V compilados com `-flto` evitado,
   FXAA/overlay/menu desenhados por cima do framebuffer.

Extras aproveitáveis: o `pal_d3d9.cpp` compila no devkitA64 exceto pelo include gerado
ausente `out/recomp/d3d9_caps.inc` (`megaton-probe/compile_pal.log`), e o
`renderer_vk.cpp` compilou para AArch64 (`megaton-probe/renderer_vk.o`).

## 4. Recomendação

**PAL D3D11 próprio + renderer próprio (Vulkan NVK primeiro; deko3d só onde já provado),
usando `libvkd3d-shader` 1.19 para DXBC→SPIR-V.** Não tentar integrar vkd3d-proper como
runtime D3D11 (não existe D3D11 nele; o que existe é D3D12/Vulkan, pesado e com modelo
de estado diferente).

Desenho sugerido:
- **Fase A (PAL D3D11 + ring)**: compilar o `f4_decomp` no AArch64 contra um header
  D3D11 próprio (subconjunto observado: Device/Context, buffers, texturas 1D/2D/3D,
  SRV/RTV/DSV/UAV, samplers, input layout, blend/depth/raster state, shaders,
  queries, deferred context, swapchain DXGI). Objetos C++ com vtables na ordem do SDK;
  métodos ainda não implementados logam e retornam `E_NOTIMPL`/zero. Cada método vira
  pacote no ring (para os que mudam imagem) ou estado local no PAL (como o Megaton faz
  para render state/sampler). Contabilizar o uso real em runtime (o estático é piso).
- **Fase B (tradução de shaders)**: `CreateVertexShader/PixelShader/...Shader` chamam
  `vkd3d_shader_compile` (DXBC→SPIR-V) + parse de assinatura para input layout;
  `ID3D11ShaderReflection` mínimo para constant buffers (nominal/offset/tamanho).
- **Fase C (renderer)**: começar pelo backend Vulkan no modelo do `renderer_vk.cpp`
  (dynamic rendering, descritores push, arena por frame, cache de pipeline), porque ele
  já cobre exatamente o modelo de estado que precisamos e roda sobre NVK no Switch;
  deko3d fica para o menu/PoC. Módulos mínimos na ordem de necessidade: texturas+upload,
  draw indexado/não indexado, constant buffers, RT/depth, blend/depth/raster, depois
  compute/UAV/queries/multiplas RTs/tesselação.

Riscos principais: (a) superfície D3D11 do FO4 é grande — compute 57 dispatches,
tesselação, queries de oclusão, deferred context, reflection; orçamento de tempo muito
maior que o D3D9 do Megaton; (b) criar pipeline Vulkan no A57/NVK é caro — cache em
disco obrigatório; (c) memória de texturas (4 GB, cidade aberta) exige eviction/streaming
como o Megaton; (d) shaders reais do FO4 (SM5) precisam ser testados no vkd3d-shader
(inclusive combinações de samplers/UAV); (e) contagens estáticas são só do subconjunto
decompilado atual — o censo real deve vir de log de runtime; (f) licença GPL-3.0 ao
reusar código do Megaton (já decidido pelo dono).

### 3 primeiros experimentos
1. **Censo de runtime do D3D11**: PAL "logging-only" para `D3D11CreateDeviceAndSwapChain`
   + Device/Context que registra cada chamada (nome, args resumidos) e devolve objetos
   fake com contadores; rodar a inicialização do renderer do FO4 (ou o primeiro frame)
   no host ARM64/PC para ordenar a implementação pelos métodos mais chamados.
2. **DXBC real → SPIR-V**: extrair/obter um shader compilado do FO4 (BA2) ou gerar um
   SM5 de teste, compilar com o `libvkd3d-shader.a` cross-compilado e desenhar um quad
   texturizado com textura real do FO4 (liga com `tex-real`) no deko3d/Vulkan do PoC;
   medir tempo de compilação na A57 e tamanho do SPIR-V.
3. **Proto do PAL+ring mínimo**: `CreateTexture2D/Map/Unmap/CreateBuffer/DrawIndexed/
   Present` do PAL D3D11 gerando pacotes num `D3dRing` próprio e consumidos por um
   renderer mínimo (Vulkan NVK ou o rvk do Megaton adaptado), reproduzindo o frame do
   PoC deko3d (menu + célula) por esse caminho.

## Referências
- `megaton/port/recomp/pal_d3d9.cpp`, `pal_d3d9.h`, `pal_com.h/.cpp`,
  `renderer_vk.cpp`, `renderer_vk.h`, `tools/switch/build_vkd3d.sh`, `notes/11-megaton-referencia.md`.
- Spike: `build-local/vkd3d-spike/{configure-proper.log,make-proper*.log,probe/,megaton-probe/}`
  e fontes em `build-local/vkd3d-spike/src/vkd3d-1.19/`.
- `notes/06-switch-poc.md` (PoC deko3d validado), `notes/07-censo-assets.md`.
