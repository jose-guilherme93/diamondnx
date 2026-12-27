# 23 — Boot headless completo M0–M6 no Eden (25/12)

Data: 2026-12-25. Escopo: `build-local/boot/link/` (cópia viva em
`~/.local/share/eden/sdmc` não usada), `build-local/boot/obj/`,
`build-local/boot/norm/`, `tools-local/run_eden_headless.sh`, `notes/`.
`f4_decomp/` e `megaton/` intocados. Sem USB/MTP ativo no momento da validação
(console só HID `057e:2000`); NSP foi gerado e ficou pronto para envio.

## 1. Segurança do host (CachyOS / systemd-oomd / OpenChamber)

Duas quedas do OpenChamber em 25/12 (15:16 e 15:24) foram **systemd-oomd**:
o `app-openchamber-<pid>.scope` (onde rodavam os terminais/Edens) chegou a
~15 GB de RAM + 15 GB de swap (>90% do total) e o oomd matou o scope inteiro
(482 e 219 processos). O Eden headless consome 4–8 GB; sempre rodar em um
scope systemd próprio, com teto:

```bash
systemd-run --user --scope --unit=f4boot-eden-$$ \
  -p MemoryHigh=7G -p MemoryMax=8G -p MemorySwapMax=1G -p CPUQuota=100% \
  --nice=5 -- bash /tmp/opencode/runboot_iso.sh 35 /tmp/opencode/boot.log
```

- `tools-local/run_eden_headless.sh` agora detecta `app-openchamber` no
  `/proc/self/cgroup` e se reexecuta nesse scope isolado automaticamente.
- `/tmp/opencode/runboot.sh` recusa rodar dentro do cgroup do OpenChamber.
- Após pular o scene graph (`FUN_140d37db0`), o boot caiu de ~7,3 GiB + 2 GiB
  de swap para **~4,0 GiB de pico, 0 swap** no Eden; após 15:45 não houve mais
  nenhum oom-kill nem crash do OpenChamber (PID 225412 permaneceu vivo).
- Observação: o processo GPU do OpenChamber (Electron/Chromium + libLLVM
  23.1 / Mesa 26.3.2) também deu SIGILL isolate em 15:39 ao subir; é um
  problema separado do Electron/Mesa, não reproduziu nas execuções isoladas.

## 2. Avanços no boot (o que estava travando após M3e)

Marcador antigo parava em `[M3e JobSystem/ESM/Input]` após `SendState(0)`.
Diagnóstico com marcadores no `boot/norm/f4blk_140d30000_6_o2.cpp`:

1. **`DAT_145aa4278 = 0`**: `FUN_140d35c10` (Main ctor) era stub weak. O
   `f4blk_140d30000_5_f4.cpp` compila adicionando forward declarations de
   `HWND__/HINSTANCE__`, mas o objeto real traz muitos undefined de
   `f4m_140d35c10`; por ora bridge headless em `f4_cb_overrides.cpp` zera o
   buffer de 0x268 alocado pelo init e devolve o ponteiro.
2. **`FUN_140d37db0` (scene graph)**: travava dentro de
   `BSSceneGraph`/`SetCameraFOV` após 5 alocações ctx 0x68; override headless
   `[headless] skip FUN_140d37db0 scene graph` (não é necessário para o loop).
3. **`FUN_140cbc250`**: criava JobLists/worker threads reais e travava; skip
   headless `[headless] skip FUN_140cbc250 job lists/threads`.
4. **`TES::ShowLoadingMenu` / `HideLoadingMenu`** (`FUN_1400fb180`,
   `FUN_1400fb360`, Scaleform/UI): crash PC=4/8 com subsistemas de UI ausentes;
   skips headless.
5. **Window singleton `FUN_14292d0e0`**: era stub weak e o init chamava
   `Setup/IsReady` virtual em NULL (crash PC=8). Override com objeto fake
   (vptr + vtable de 6 slots em memória mutável; `Setup` loga, `IsReady=true`).
6. **M6 shutdown**: `Main::Shutdown` real ainda referencia subsistemas de
   render/stubs e crashava PC=4; em headless triage `f4_bridge_shutdown` agora
   loga skip e sai limpo (M6 rc=0).

## 3. Resultado final no Eden headless (16:04:58, flag full_init/all_ctors)

Log: `build-local/boot/verify/boot_full_init_20261225.log` (8.586 linhas).

```
M0 entry
M1 CRT initterm done: xi_called=4 xc_called=18162 xc_skipped=6473 all_ctors=1
M2 WinMain enter (FUN_140d35930)
M3 init enter (FUN_140d360a0)
... M3a / M3b / M3b4 / M3d / M3e ...
[M3g] window ready / startup commands
M3 init body reached return true
M4 init returned 0x01 (OK)
M5 loop enter (FUN_140d36d50), limit=100
M5 FUN_140d36d50 iter=1/100 ... iter=100/100
M5 loop done (100 iterations)
M6 shutdown skipped in headless triage (clean exit to Eden)
M6 WinMain returned rc=0; clean exit to Eden
```

- 100 iterações contíguas; nenhum `ExceptionRaised` no log do Eden.
- Pico do scope: **~4,0 GiB, swap 0**; tempo total ~35 s.
- O bloco M3f (Main_InitGameData/ESM/BA2) ainda é pulado porque as strings
  `DAT_14378e8b8/8d0/8e8/900` apontam para string vazia no blob atual; e o
  render real (D3D11/Vulkan) e subsistemas de UI/scene graph/jobs estão em
  skips headless.

## 4. Artefatos e próximo passo (Switch/DBI)

- `build-local/boot/f4boot.elf` / `f4boot.nro` (link 16:04:58, rc=0).
- NSP do boot headless: `dist/fo4_boot.nsp` (49.581.784 B,
  sha256 `5347cf8b12a2b0e9b1ac9e51f0ff0f6d899f6ac64fd951499a9e6ab1fe0397f9`),
  title ID `0100000000ff4000`, NSO 49.414.440 B gerado por `elf2nso`, NPDM/
  NACP/ícone do fo4shell, sem RomFS. Cópia em
  `HDBACKUP/diamondnx-storage/boot/f4boot.nsp`.
- Para testar no Switch: ativar **DBI MTP Responder** (console hoje está só
  HID `057e:2000`; MTP exige `057e:201d`), enviar o NSP para `/switch/` e,
  se quiser full_init/all_ctors, criar os arquivos-vazio
  `/switch/f4data/f4boot_full_init` e `/switch/f4data/f4boot_all_ctors`.
  O log esperado no SD é `sdmc:/switch/f4data/boot.log` (mesmos marcos M0–M5).
- Próximos bloqueios reais para jogar: M3c/M3f (FileFinder/ESM/BA2 com Data),
  render D3D11→pal real/Vulkan NVK e retirar os skips headless gradualmente.

## 5. Primeiro slice do renderer real (Vulkan NVK) — 25/12 16:28

- `build-local/arm64-port/renderer/vk_clear.cpp`: probe isolado Vulkan 1.3
  loaderless (NVK) + `VkViSurfaceNN` cria swapchain 1280x720 e limpa 180
  frames; rodou no Eden headless com `presented=180` sem crash (log de
  referência: `/tmp/opencode/eden_vk_clear.log`).
- `build-local/arm64-port/renderer/f4_vk_renderer.cpp`: módulo integrado ao
  f4boot (`f4vk_init`/`f4vk_frame`/`f4vk_shutdown`), com o mesmo bootstrap de
  engines NVK do Megaton (`--wrap=nvGpuChannelCreate/AppendEntry`) e chamadas
  `nvInitialize()`/`appletInitialize()` (antes o `__libc_init_array` custom
  pulava essas inicializacoes).
- `f4boot` agora compila/linka `libvulkan.a` (NVK, copiado do container
  `fo3-switch-dev` para `tools-local/devkitpro/portlibs/switch/lib`), `-lzstd
  -lexpat -lz`, `-Wl,--wrap=...`; `build.sh` gera `f4_vk_renderer.o`.
- `f4_heap.cpp`: corrigido bug real de `memalign` (tratava payload como
  header; gerava `invalid free` e fazia `vkCreateDevice` retornar -2). Com o
  fix o NVK cria device; heap `__nx_heap_size` reduzido para 2 GiB para
  liberar espaco ao NVK (~3,0 GiB de pico no Eden, 0 swap).
- M3b4 FileStreamer/FileFinder thread init ficou em skip headless (o thread
  start `FUN_141b15bd0` batia em alias para `Operation::FUN_141b15bd0` e
  crashava PC=0; sem o streamer o boot chega ao loop).
- Resultado no Eden (`boot_vk_clear_20261225.log`): M0–M3g/M4 OK; no inicio
  do M5 `f4vk_init rc=0`, device `NVIDIA Tegra X1 (GM20B) (NVK GM20B)`,
  swapchain 1280x720/3 imagens, **100 frames de clear animado** (`frame=1..3`,
  `frame=100 OK`), `vk shutdown frames=100`, M5 100/100 e M6 rc=0.
- Ainda **nao e o jogo/menu**: o PAL D3D11 continua fake/headless; Main,
  scene graph, UI, jobs e M3f/Data/BA2 seguem em stubs/skips. O proximo
  passo e o PAL D3D11 real (buffers/texturas/shaders DXBC TPF -> SPIR-V via
  `libvkd3d-shader.a`) consumindo o ring e desenhando no swapchain NVK.

### Artefato para o Switch (nao enviado ainda)
- `dist/fo4_boot.nsp` (53.843.672 B, sha256
  `d1c0442422687673be194fe9d4fabded39dc0fad030a05a94dcb1c1292f8efee`),
  com o clear Vulkan integrado, enviado para `/switch/fo4_boot.nsp` via DBI
  MTP em 25/12 16:33 (-03:00). Ultimo boot Eden com 0 `ExceptionRaised`
  (`build-local/boot/verify/boot_vk_clear_20261225.log`); skip adicional de
  `FUN_140d53350` (InitGameDataThread) e `FUN_140cec960` (SaveLoadManager)
  para nao disparar threads com vtable do blob sem Execute resolvido.

## 6. Fix do crash no Switch real: `.rodata` com relocations no segmento RO

- O NSP antigo crashava antes de M0 (sem `boot.log`) com Data Abort no
  `__nx_dynamic` (relatório Atmosfera `01798225930_0100000000ff4000.log`,
  16:12 local). Causa: os 25k `.o` do jogo foram compilados sem `-fPIC` e o
  linker colocou 112.192 `R_AARCH64_RELATIVE` dentro de `.rodata`, que o
  linker script padrão (`switch.ld`) põe no 2o segmento RO. No Eden funciona,
  mas no Switch o loader mapeia esse segmento como somente-leitura e o
  `__nx_dynamic` falha ao aplicar as relocacoes.
- Criado `build-local/arm64-port/renderer/switch_f4.ld` (copia de `switch.ld`
  com `.rodata` movida para o PHDR `data`) e `switch_f4.specs`; `build.sh` do
  f4boot agora usa esse specs. Verificado: 0 relocs em `.text`, 0 no segmento
  RO, todas em `.rwdata` (`.rodata` agora 0x666cf10 dentro do 3o LOAD RW).
- NSP corrigido: `dist/fo4_boot.nsp` 53.845.208 B, sha256
  `ae4dd9f54b0925abf497d2a35beca491a5bf8b3b272b09b532e77058e0b27fa4`,
  enviado para `/switch/fo4_boot.nsp` em 16:39 (-03:00). Eden continua
  passando (100 frames Vulkan, 0 `ExceptionRaised`; log
  `build-local/boot/verify/boot_vk_clear_20261225.log`).

## 7. Tentativas de ligar o renderer real (16:49-16:53)

- `f4g_141d09da0.cpp` (BSGraphics::Renderer::Init real) foi normalizado e compilado
  (correcoes locais: `DXGI_RATIONAL` struct, forward `DXGI_MODE_DESC`,
  `CreateDirectoryA`). Mas o objeto puxa dezenas de dependencias sem definicao
  (InitWindows/InitD3D/InitOcclusionQueries, BSD3DResourceCreator, pools do
  SmallBlockAllocator, DAT_ de diversos subsistemas), entao o link falha; o
  experimento foi revertido.
- Promover os `.o` em quarentena de JobSystem/Window/FileFinder
  (`f4blk_141b50000_0_o2`, `f4blk_142920000_d_o2`, `f4blk_141b40000_e_o2`)
  tambem quebra o link por conflito de definicoes; revertido.
- Estado atual restaurado: link OK, boot Eden com 100 frames Vulkan e 0
  `ExceptionRaised`.

### O que falta para jogar (bloqueios reais, em ordem)
1. Cadeia `Main_InitRenderer -> Renderer::Init -> InitD3D/InitWindows` real
   (unidades f4g_141d09da0/f4g_141d17e10 e dependentes) sobre o PAL D3D11.
2. PAL D3D11 real sobre Vulkan NVK (device/context/swapchain, buffers,
   texturas, views, states, shaders DXBC TPF -> SPIR-V, draws) consumindo o ring.
3. `Main` real, scene graph, UI/Scaleform, JobSystem e o restante de M3f
   (FileFinder/BA2/ESM) com `Data/` no SD.
4. Resolver conflitos/quarentena de objetos e validar o boot no hardware.

## 8. Iteracao de crash no hardware apos o fix do loader (25/12 17:00-17:42)

- Com o NSP corrigido o app passou a iniciar no Switch (`boot.log` com M0/M1),
  provando que o fix de `.rodata` resolveu o crash no `__nx_dynamic`.
- Crash seguinte: `BSFixedString` ctor (`FUN_14299fe30`) -> `GetEntry<char>`
  -> `AlignedLock::AcquireRead` com lock em `0x80000` (BucketTable nula; o
  getter `FUN_141b42ef0` e stub weak). Relatorios
  `01798230009/01798230971_0100000000ff4000.log`.
- Tentativas: zerar os globais do pool no `boot_m0` (manteve o crash) e prover o
  getter real (no Eden travou o internamento; revertido).
- Estado aceito: skip headless do ctor estatico `FUN_14299fe30`; Eden continua
  M0-M6 com Vulkan 100 frames e 0 `ExceptionRaised`.
- NSP instalado no Switch: `dist/fo4_boot.nsp` 53.844.696 B, sha256
  `0d57872481498ccc040af5777628ba340fdd20f41455bd008c13de7a735e58fb`.

## 9. Hardware: xc10650 -> xc13505, FactoryInstance NULL (26/12)

- Run anterior (build scatter/PAL real) chegou a `xc[13505]` (`gcc_init[454]`, `bAnimateClothOnDead`) e crashou com fault `0x620` em `FUN_140f3b520(Factory*, id)`: `FUN_140f2f870()` retorna NULL no hardware, `manager = 8`, leitura de `manager->registry` em `0x620`.
- Correcao na copia normalizada `f4blk_140f30000_b_o2.cpp`: guarda de NULL em `FUN_140f2f870()` (loga `[fix] FactoryInstance NULL` uma vez e retorna `factory`); tambem neutralizada chamada direta de ctor recusada pelo GCC na mesma unidade.
- Eden apos relink: guarda disparou, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada no Switch: sha256 `555a14d9382ed680a6375facbea0602938d8481745434ff577d517fe624ce8de`.

## 10. Hardware: xc13505 -> xc14550, SingletonArray NULL (26/12)

- Build anterior chegou a `xc[14550]` e crashou em `RegisterStrafeTimer` com `owner=NULL` (fault `0x18` = `owner->storageSize`): `GetSingletonArray_141195790()` retorna nulo no hardware.
- Guarda de NULL em `RegisterStrafeTimer` (copia em /tmp compilada para `boot/obj/f4blk_142ab0000_f_o2.o`): loga `[fix] SingletonArray NULL` uma vez e ignora o registro.
- Eden apos relink: guarda disparou, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada no Switch: sha256 conforme `dist/fo4_boot.nsp` atual (ver sha256sum).

## 11. Hardware: RegisterOptimalRangeTimer NULL (26/12)

- Apos as guardas de Strafe/BlackboardMember, o run seguinte registrou as duas e crashou na terceira funcao irma: `RegisterOptimalRangeTimer(owner=NULL)` em `InitMaintainOptimalRangeRestrictionTimer`, fault `0x18`.
- A unidade `f4blk_142ab0000_f_o2.cpp` tem exatamente tres funcoes `Register*` com `owner->storageSize`; as tres agora tem guarda de NULL.
- Eden apos relink: as tres guardas dispararam, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada no Switch: sha256 `07ba8c66abfe69db2e6b12cf7181f6477f822e4ac0aacb933d4372eaff15706a`.

## 12. Hardware: xc14550 -> xc14700, FactoryInstance NULL (1412083c0)

- Run seguinte chegou a `xc[14700]` e crashou em `FUN_1412083c0` (mesmo padrao de `FUN_140f3b520`): `FUN_140f2f870()` NULL -> `manager=8` -> fault `0x620` em `manager->registry`.
- Guarda de NULL adicionada em `FUN_1412083c0` na unidade `f4blk_141200000_8_o2` (copia em /tmp compilada para boot/obj).
- Eden apos relink: guarda disparou, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada no Switch: ver sha256sum de dist/fo4_boot.nsp.

## 13. Hardware: xc14700 -> xc23273, MovementFactoryManager NULL (26/12)

- Apos as tres guardas de SingletonArray, o run chegou a `xc[23273/24636]` e crashou em `InsertCreator` via `RegisterCreator`: `FUN_140f2f950()` NULL -> `table = 8` -> fault `0x320` em `table->buckets` (+792).
- Guarda de NULL em `RegisterCreator` (unidade `f4blk_142b30000_9_o2`, copia /tmp compilada para boot/obj): loga `[fix] MovementFactoryManager NULL` uma vez e retorna antes do loop de insercao.
- Eden apos relink: guarda disparou, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada no Switch: sha256 `2914a6004d012aaaa1deda41d3752f2badc36eb3ea94d1b57166ce086682f636`.

## 14. Hardware: xc23273 -> xc23316, FactoryInstance NULL (1424f6140)

- Run seguinte chegou a `xc[23316/24636]` e crashou em `FUN_1424f6140`: mesmo padrao `FUN_140f2f870()` NULL, fault `0x620` em `manager->registry` (+1560).
- Guarda de NULL adicionada em `f4blk_1424f0000_6_o2` (copia /tmp -> boot/obj).
- Eden apos relink: guarda disparou, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada: sha256 `dist/fo4_boot.nsp` (ver saida).

## 15. Hardware: xc23316 -> xc23325, BSTFactoryManager NULL (142b3a100/142b3a8f0)

- Run chegou a `xc[23325/24636]` e crashou em `InsertEntry`: `FUN_140f2f950()` (BSTFactoryManager&) NULL -> `table = 8` -> fault `0x320` em `table->entries` (+792).
- Unidade `f4blk_142b30000_a_f4.cpp` tem 2 funcoes init que usam `FUN_140f2f950()` (142b3a100 TweenerArbiter e 142b3a8f0 PathManagerArbiter); ambas guardadas (copia /tmp -> boot/obj). As que usam `FUN_140282470()` sao thunk real e nao precisam.
- Eden apos relink: guarda disparou 2x, M0-M6, `M5 loop done (100)`, `M6 rc=0`, 0 `ExceptionRaised`.
- NSP instalada (sha256 em dist/fo4_boot.nsp).

## 16. Hardware: xc23325 -> xc23459, FactoryInstance NULL (142535210/1425359f0) + vkd3d-shader.a

- Run chegou a `xc[23459/24636]` e crashou em `FUN_142535210` (`manager->registry` fault `0x620`).
- Aplicado o patch proativo gerado para `f4blk_142530000_5_o2` (guarda em todos os usos de `FUN_140f2f870()` da unidade: 142535210, 1425359f0 e os AutoRegisterFactory) -> boot/obj.
- Eden: 0 excecoes, M0-M6, M5 (100), M6 rc=0. NSP instalada: sha256 `dc0a470b7ef20de50c06ac4d8d127a737e43ca8d4332762b36eff06104270c25`.
- Subagente concluiu `libvkd3d-shader.a` Switch/AArch64 em /tmp/opencode/vkd3d_switch/ (resolve os 8 simbolos vkd3d do shader_dxbc.o; falta d3d11_ring.o no link).
- Tela preta longa = esperado: M1 roda ~23k construtores antes de qualquer frame; nao ha render ate M5.

## 17. Lote proativo de guardas Factory aplicado (20 unidades)

- Subagente gerou patches para todos os call sites restantes de FUN_140f2f870()/FUN_140f2f950() em f4staging (20 unidades, 19 .o em /tmp/opencode/proactive_factory_guards).
- Todos os 19 .o copiados para build-local/boot/obj, relink OK. 141200000_6_o2 segue sem compilar (erro pre-existente de ctor GCC, nao relacionado a guarda).
- Eden: dezenas de guardas New NULL dispararam, M0-M6, M5 (100), M6 rc=0, 0 ExceptionRaised.
- NSP instalada (sha256 em dist/fo4_boot.nsp).

## 18. Hardware: xc23459 -> xc23483, BSTFactoryManager NULL em f4global (142b3c960/142b3cc10)

- Run chegou a `xc[23483/24636]` e crashou em `InitMovementPostUpdateArbiterCreator_142b3c960` (f4global/f4g_142b3c960.cpp), mesmo padrao FUN_140f2f950() NULL -> fault 0x320.
- O lote proativo anterior so varreu f4staging; em f4global havia 2 unidades com o mesmo getter: f4g_142b3c960 e f4g_142b3cc10. Ambas guardadas e compiladas para boot/obj.
- Eden: guardas dispararam 2x, M0-M6, M5 (100), M6 rc=0, 0 ExceptionRaised. NSP instalada (sha256 em dist/fo4_boot.nsp).

## 19. Hardware: xc23483 -> xc23988 (+505), MSVC vs libstdc++ string ABI em FUN_142b45a60

- Run chegou a `xc[23988/24636]` (faltam ~648) e crashou em `FUN_142b45a60` (f4blk_142b40000_5_o2): o decomp usa layout MSVC de std::string (buffer[16],size,capacity) mas a chamada FUN_1402627d0 resolve para std::string::assign do libstdc++ (layout diferente); no hardware escreveu em 0x3afa900 (texto RX) -> Data Abort.
- Corrigido: FUN_142b45a60 (seed estatico de std::random_device) virou no-op com log "[fix] skip FUN_142b45a60 (MSVC string ABI)". Eden: M0-M6 ok, 0 excecoes. NSP instalada (sha256 em dist/fo4_boot.nsp).

## 20. PAL D3D11 real + ring + DXBC->SPIR-V + consumidor VK integrados no link

- Promovidos para build-local/arm64-port/pal: d3d11_state.h, d3d11_vk_pal.cpp/.h, d3d11_ring.cpp (auto-init ring 1 MiB), shader_dxbc.cpp/.h; renderer/f4_vk_renderer.cpp com consumo de PAL_OP_CREATE_SHADER (vkCreateShaderModule) e PAL_OP_SET_SHADER (bound ids por stage).
- build.sh: compila f4_vk_renderer com -I build-local/arm64-port/pal; adiciona build-local/boot/pal/d3d11_ring.o e shader_dxbc.o; linka build-local/arm64-port/vkd3d/libvkd3d-shader.a.
- build-local/boot/pal/d3d11_vk_pal.o copiado para pal_d3d11_real.o (backup do antigo em /tmp/opencode/backup_pre_palvk).
- Eden apos relink: M0-M6, M5 Vulkan init OK, 100 frames (clear), shutdown, 0 ExceptionRaised.
- Subagente de construtores futuros: restantes 987 ctors (de 23484..24635, 165 skip) estao em 3 unidades f_o2 (f4blk_142b30000_f, 142b40000_f, 142b50000_f); nenhum call site de weak getter retornando NULL encontrado nelas.
- NSP instalada (sha256 em dist/fo4_boot.nsp).

## 21. Hardware: M1 COMPLETO (24636/24636) -> M2/M3a; SHGetFolderPathA real

- Run chegou a `xc[24635/24636]` (ultimo), `M1 CRT initterm done`, `M2 WinMain`, `M3 init enter`, `M3a COM+paths+FindWindowA`.
- Crash em `FUN_140d3ec60` (f4blk_140d30000_e_o2): `SHGetFolderPathA` era stub que nao escrevia em pluzPath; string na pilha ficava lixo -> `strcat_s`/`CreateDirectoryA` -> Data Abort em hash_name.
- Implementado SHGetFolderPathA real em build-local/boot/pal/pal_core.cpp (retorna sdmc:/switch/f4data/Users/user/... conforme CSIDL; removido de pal_stub_list.h). Rebuild pal_core.o via build_core.sh, relink OK.
- Eden: M0-M6, M5 100 frames, 0 ExceptionRaised. NSP instalada (sha256 em dist/fo4_boot.nsp).
- Tambem integrado: PAL D3D11 real + ring + DXBC + vkd3d-shader + consumidor VK (secao 20). Repo GitHub criado: jose-guilherme93/diamondnx (WIP, sem releases).

## 22. FileFinder/DATA path: shims de arquivo + M3b4 datapath (FileFinder singleton + _AddPath DATA)

- Integrado build-local/arm64-port/pal/pal_file_shims.cpp (GetFullPathNameA, GetFileType, GetDiskFreeSpaceA/ExW, GetTempPathA/W, GetLogicalDrives, PathFileExistsA/W, MoveFileExA/W, CopyFileW) -> boot/pal/pal_file_shims.o no LINK_OBJS.
- M3b4: mantido skip de Streamer::Enable (threads), mas habilitado FileFinder singleton (FUN_141b4ec90) e _AddPath("DATA") (FUN_141b4f7d0) no f4blk_140d30000_6_o2.o (fonte /tmp/opencode/data_work/f4blk_140d30000_6_o2.data-path.cpp).
- Eden: "[datapath] FileFinder singleton constructed", M3 e M4 OK, M5 100, M6 rc=0, 0 excecoes. NSP instalada (sha256 em dist/fo4_boot.nsp).
- Relatorio de gaps em /tmp/opencode/data_work/REPORT.md; data_root mapeia Data\* para sdmc:/switch/f4data/Data/*.

## 23. Regressao xc[97] apos novos objetos: f4_xc_first_init desatualizado

- Runs 01798297185/7199 crasheram em xc[97] (gcc_init[77]) dentro de __static_initialization_and_destruction_0; causa: adicionar d3d11_ring/shader_dxbc/pal_file_shims ao LINK_OBJS mudou a ordem do .init_array do ELF, mas f4_xc_skip.inc (f4_xc_first_init) ainda tinha indices do ELF antigo -> chamou _GLOBAL__sub_I da unidade errada.
- Corrigido rodando build-local/boot/link/gen_xc_skip.py contra o ELF atual (472/472 mapeados, 6473 skip) e relinkando; verificada estabilidade (gerar 2x da o mesmo arquivo).
- Cuidado futuro: sempre regenerar f4_xc_skip.inc apos adicionar/remover objetos com .init_array e relinkar de novo. Eden OK (M0-M6, 0 excecoes). NSP instalada (sha256 em dist/fo4_boot.nsp).

## 24. M3a: set_error crash por TLS (tpidr_el0=0) no pal_core

- Run 01798297756: M1 completo, M2, M3a, crash em set_error (CreateDirectoryA+0x58) escrevendo t_last_error via tpidr_el0; no harness tpidr_el0=0 -> fault 0x40. Antes ficava escondido porque SHGetFolderPathA stub crashava antes em hash_name.
- Corrigido: remover __thread de t_last_error e t_current_thread em pal_core.cpp (single-thread por enquanto). Rebuild pal_core.o, relink, f4_xc_skip estavel. Eden OK (M0-M6, 0 excecoes). NSP instalada (sha256 em dist/fo4_boot.nsp).

## 25. Data path step1 integrado: db30/da70/caee50 habilitados

- Aplicado /tmp/opencode/data_work2/f4_cb_overrides.data_path_step1.cpp (remove overrides skip de FUN_141b7db30/141b7da70/FUN_141caee50; InitGameDataThread segue skip).
- Eden: RegisterArchive2List roda (3ef60 after 141b7d9d0), M3/M4 OK, M5 100, M6 rc=0, 0 excecoes.
- Observacao: log M3c ainda "SKIP: DAT_145be8060 is null" (FUN_141b4ec90 nao publica o global nesse caminho); FileFinder/_AddPath precisa de ajuste posterior.
- NSP instalada (sha256 em dist/fo4_boot.nsp). Step2 (InitGameDataThread) em /tmp/opencode/data_work2/ fica para depois.

## 26. M3 safe dropins (Main vptr, Window 24-slot, LoadingMenu) + caee50 re-skip

- Integrados em f4_cb_overrides.cpp: Main ctor com vtable Itanium segura (memset 0x268 + vptr), fake Window 24 slots com log de Setup, Show/HideLoadingMenu minimos com depth/counters. LoadingMenu real (sem stub) ainda bloqueado por singletons UI/Scaleform.
- Data step1: db30/da70 reais; caee50 (dtor/thread do TextureStreamer Manager) causou HANG no Eden -> re-skip mantido.
- Eden: M3 completo, M4 OK, M5 100 frames, M6 rc=0, 0 excecoes. NSP pronta dist/fo4_boot.nsp sha256 f5c6d173... (Switch em modo normal 057e:2000, instalacao pendente).
- Subagentes rodando: renderer closure PIE+link, Eden full-M3 triage. Concluidos: M3 real, dados, UI, subsistemas.

## 27. M3a TexDB ReplicateAt: BSReadWriteLock NULL/invalido (world->collision NULL)

- Run 01798299604: M3a avancou ate TexDB InitNullTextures -> ReplicateAt -> FUN_141b71750; physics world DAT_145c05ff0 NULL -> world->collision NULL -> LockForWrite((void*)0x1c58) -> fault 0x1c60.
- Corrigido em f4blk_141b70000_1_o2.cpp (guarda world/collision NULL em FUN_141b71700 e FUN_141b71750) e guarda de ponteiro invalido (<0x10000) em BSReadWriteLock::LockForWrite (f4blk_141b10000_0_o2).
- Eden: guarda disparou, M4 OK, M5 100, M6 rc=0, 0 excecoes. NSP instalada (sha256 em dist/fo4_boot.nsp).

## 28. FileFinder/_AddPath: stubs fracos das callsites 6_o2 substituidos por f4_filefinder_fix.o

- Causa do DAT_145be8060 NULL: chamadas do 6_o2 usam simbolos mangled proprios (_ZN13f4m_140d360a013FUN_141b4ec90EPvS0_ii / _ZN13f4m_140d360a013FUN_141b4f7d0EPvPKc) que eram stubs weak no boot_stubs.s.
- Integrado build-local/boot/pal/f4_filefinder_fix.o (fonte em arm64-port/pal): publica DAT_145be8060, zera 0x18 do singleton, e _AddPath encaminha para o real FileFinder::_AddPath (f4blk_141b40000_f_f4.o).
- Eden: "[datapath-fix] FileFinder singleton published", "[M3c] calling _AddPath DATA", "_AddPath forwarding: 'DATA'", "_AddPath done", M4 OK, M5 100, M6 rc=0, 0 excecoes. f4_xc_skip estavel. NSP instalada (sha256 em dist/fo4_boot.nsp).

## 29. Main ctor real + Archive2/TexDB hardening + grafo de cena direct

- Main ctor real (main_ctor_real_dropin.o): executa o fluxo decompilado de Main::Main(HWND,HINSTANCE) com stubs null-safe de mangled exato para dependencias (ScrapHeap sem VirtualAlloc, DrawWorld::Init, TaskQueueInterface, SetThreadName, Main_AudioInit, audio InitSDMs, Footstep/Impact, TLS/globais). Substitui o stub anterior no f4_cb_overrides.cpp. Eden: M0-M6 limpo, sem marcador antigo.
- Archive2/TexDB (M3a InitNullTextures/ReplicateAt): guardas em FUN_141b71700/71750 (world/collision NULL), FUN_141b72000 (cursor/owner < 0x10000), FUN_141b71ed0 (manager NULL), FUN_141b71f00 (pIndex NULL), FUN_141b762c0/6260 (ptr invalido), ResourceTree::FUN_141b77a90 (this invalido), FUN_141b77930 (object invalido), BSSkill/BGS? BSReadWriteLock::LockForWrite/LockForRead/LockForReadAndWrite/UnlockWrite (ptr < 0x10000). Todos com log one-shot.
- Grafo de cena: sg_direct.o substitui FUN_140d37db0 sem dispatch por vtables MSVC-stub; constroi NiNode manualmente (heap+zero+array), ShadowSceneNode vira NiNode simples, SetCameraFOV stub, SetCameraScene fix2 raw offsets; UpdateWorldData e AttachChild por vtable pulados. scene_graph unskipped no boot principal. Eden: todos os [sgd] step1..14 + done, M4 OK, M5 100, M6 rc=0, 0 excecoes.
- Crash 1407cbd30 (BGSTerrainVisibilityDataDB::InitSDM): DAT_145a545b8 NULL porque FUN_1407cd060 e stub weak -> guarda "singleton NULL: InitSDM ignorado" em f4blk_1407c0000_b_f4.
- Frequencia de crash: logs quiet no boot_entry.cpp (f4_boot_log forte) + consoleInit/consoleUpdate na tela; flag f4boot_verbose reativa log completo. Boot em hardware avancou ate M3b3 L (after 1401d6af0) com ~430 linhas de log.

## 30. Loading menu real (narrow guards) + run do renderer closure + Vulkan texturas

- UI: Show/HideLoadingMenu reais (f4blk_1400f0000_b_o2 / b_f4) com f4_ui_loading_guards.o (guardas estreitas em callees UI/fader/ImageSpace/UIMessageQueue/InterfaceStrings etc). Variante main-link match no Eden: Show/Hide reais executam, M3f/M3g, M4 OK, M5 100, M6 rc=0, 0 excecoes. Integrado ao boot principal (build.sh compila f4_ui_loading_guards.cpp).
- Renderer closure: 1664/1664 objetos recompilados PIE (rebuild_pie.py); perfil conservador (boot + 1249 objetos so da closure + 35 defsyms + stubs) link-clean; variante FULL_INIT_FORCE no Eden limpa. Bloqueio real: FUN_140d42310 (Main_InitRenderer) e stub weak sem fonte decompilada, entao BSGraphics::Renderer::Init (presente na closure) ainda nao e chamado; 5 simbolos sem def + 53 stubs arriscados (+71 a auditar) pendentes.
- Vulkan descritores/texturas/samplers: ring/PAL/renderer estendidos com CREATE_SRV, CREATE_SAMPLER, SET_CONSTANT_BUFFERS, SET_SHADER_RESOURCES, SET_SAMPLERS; CreateTexture2D+upload, SRV, SamplerState, VkImage/VkImageView/VkSampler/VkDescriptorSet; shader_dxbc gera bindings deterministicos (bN->N, tN->32+N, sN->288+N) + blob de reflexao F4RB. Compilado ARM64 + host sanity packets OK. Promove-ready em /tmp/opencode/vk_tex_work/promote.
- Jobs cooperativos: f4_jobs_coop.o + jobs_coop_stubs.o (sem threads) + guarda FUN_140d3ce10 -> Eden M4/M5/M6 limpo em variante main-link; nao promovido ainda.
- Dados: stage_fo4_sd.py (tools/stage_fo4_sd.py no repo) para copiar Data/ (35.9 GB; modos minimal 848 MB, ui-crash 1.2 GB, boot-no-textures 4.1 GB, full). InitGameDataThread (53350) segue skipado: thread async crasha em Scaleform GFx::Stream::ReadU16 com PC contendo ASCII "InitGameDataThread" (corrupcao de objeto/ABI).
- Preflight Eden + preditor estatico M3 em desenvolvimento para nao depender de rodadas manuais no Switch para crashes basicos.

## 31. Preflight Eden + integracao final (Vulkan texturas, jobs coop, UI real, BGS)

- tools-local/eden_preflight.sh (e tools/eden_preflight.sh): roda Eden com HOME/sdmc isolados por execucao, flags FULL_INIT=1 ALL_CTORS=1, valida marcadores M1..M6/M3c, zero ExceptionRaised/Fatal/unhandled; baseline passou em main_check_144707 e vktex_check.
- Integrados no boot principal: Vulkan texturas/samplers/descriptors (d3d11_state/ring/shader_dxbc/d3d11_vk_pal/f4_vk_renderer atualizados), loading menu real (f4_ui_loading_guards.o), BGS TerrainVisibility guard, jobs cooperativos (f4_jobs_coop.o substitui f4blk_140cb0000_c_f4.o; jobs_coop_stubs.o; guarda FUN_140d3ce10 no 6_o2).
- Preflight jobs_vk_check: PASS (13 marcadores, M4 OK, M5 100, M6 rc=0, 0 excecoes). NSP instalada sha256 98407207...f633f.

## 32. Renderer::Init real integrado ao boot principal + guardas InitSDM + BSSpinLock

- Ponte Main_InitRenderer: f4blk_140d40000_2_o2_bridge.cpp exporta _ZN13f4m_140d360a013FUN_140d42310EPPv -> Main_InitRenderer real; integrada ao build.sh antes de @obj_list.
- Closure conservadora integrada ao boot principal: renderer_closure_conservative.txt (1248 objs; removido f4blk_142a60000_c_f5 duplicado para mapa de xc ficar 472/472), 35 defsyms (link/renderer_defsyms.txt), missing_bss_stub.o e noop_undef_stubs.o (link-only; 5 simbolos sem def + 124 stubs ainda nao runtime-safe).
- Eden preflight bridge_main_check: PASS (13 marcadores, 0 excecoes) com logs [RBRIDGE] Main_InitRenderer ENTER, before/after Renderer::Init, Begin/End, EXIT; M4 OK, M5 100, M6 rc=0.
- Varredura InitSDM: 7 objetos integrados (f4blk_1401d0000_6_f4, f4blk_1401d0000_5_o2, f4blk_140350000_d_o2, f4blk_1407a0000_f_o2, f4blk_1407b0000_8_o2, f4blk_141c90000_c_f4, f4blk_1427b0000_6_f4) + guarda BSSpinLock::Lock < 0x10000 (f4blk_140020000_4_o2) para crash hardware do lock 0x18 (MenuTopicManager). Preflight guard_sweep_check PASS.
- NSP com renderer real empacotado: sha256 467d6ee8... (Switch em modo normal, instalacao pendente).

## 33. Main::InitTextureUpdate guard + BSThread thread-proc fix + closure runtime shims

- Hardware 01798310178: M3d real Renderer::Init/Begin/End executaram no Switch; crash seguinte em InitTextureUpdate (140d699b0) porque FUN_141b886a0 e stub weak -> NULL passado a FUN_140d6c290 (fault 0x50). Guarda em f4blk_140d60000_9_o2 (se NULL loga e ignora RegisterSink).
- BSThread: thread-proc real FUN_141b15bd0(void*) (chama vtable slot1 Run(this), limpa flag +0x48) em f4_bsthread_fix.o + alias f4m_140d360a0::FUN_140d53350 -> real Start; InitGameDataThread (53350) habilitado; f4_boot_log so imprime no console na thread principal (threadGetSelf guard) para evitar svcBreak em worker thread.
- Closure runtime: 5 missing symbols substituidos (2 defsyms reais ExtraDataList::RemoveExtra/TES::IsInteriorBuffered + 3 dados inicializados seguros), 124 no-op stubs viraram shims semanticos seguros (renderer_runtime_shims.o); preflight PASS.
- Preflights bsthread_main_check e runtime_safe_check PASS (13 marcadores, 0 excecoes). NSP instalado e77ccfc2...024c97.

## 34. Avancos ate o NSP 0e517733 (ArchiveManager guard)

- Hardware com Data/ui-crash (1.26GB) no SD: M3a/M3b/M3d passaram; Renderer::Init/Begin/End reais executaram; InitTextureUpdate guard; crash P0 em FUN_140d0cc00 (DAT_145a738d0 NULL) corrigido (guardas P0/P1: FUN_140d0cc00/cc80, FUN_141b20510, DAT_145aa4278, DAT_146593be8).
- Crash seguinte em FUN_140d3ef60/TraverseNameTextList: DAT_145c05fe8 (ArchiveManager) NULL -> AddName em NULL+0x1dd0; guarda adicionada em f4blk_141b70000_3_f4.o. Preflight archmgr_check2 PASS.
- Preflight isolado (tools/eden_preflight.sh) serializado por flock; corrigido deadlock de lock aninhado separando eden_internal.lock do eden_heavy.lock dos chamadores.
- NSP atual: 0e517733... (nao instalado? instalado sim rc=0). Subagentes ativos: ESM/BA2 instrumentado e PAL/Renderer runtime, ambos sob flock+systemd-run (4G/6G/150%).

## 35. M3 completo no hardware + Renderer::Init global real/PAL NVK + swapchain -3 corrigido

- Hardware 01798318756: M3 init body reached return true; M4 init returned 0x01 (OK); M5 loop enter iter=1/100; InitGameDataThread iniciou (pal_thread_trampoline); crash M5 frame 1 em DrawWorld::QGeometryListCullingProcess()->ClearSunQueries() NULL (fault 0x68); guarda no loop (cull NULL + DAT_145a59238 NULL).
- BGSMoviePlayer ctor: FUN_141ac9a70() (UnkRenderSettings) NULL -> guarda Initialize(false).
- UIMessageQueue::AddMessage (f4m_14204cb90) this NULL -> guarda; SetFogProperty slot NULL -> guarda FUN_1427d61b0/61d0; BSMaterialManager Create invalido -> guarda svcQueryMemory (f4_ptr_writable) no override f4_bsmat_register; ArchiveManager PATH (DAT_145c05fe8) NULL -> guarda; BSSpinLock::Lock <0x10000; FAMILIA InitSDM (7 unidades).
- Renderer real: renderer_init_bridge (Init global real + aliases + contexto default DAT_1461ddc68) + missing_renderer_globals; InitD3D cria DXGIFactory/D3D11CreateDeviceAndSwapChain via PAL (hr=0) e armazena pDevice/pContext/pSwapChain em RendererData (+72/+80/+120); swapchain -3 corrigido adiando f4vk_init() para M5 pos-consoleExit; Eden: swapchain 1280x720 images=3 fmt=37, init OK, frame 100 OK, M4/M5/M6 PASS.
- Preflight isolado com flock/eden_internal.lock; 3 subagentes ativos (Renderer runtime / ESM-BA2 / M3f-M3g UI) em deepseek-v4.1-flash; watcher iceman em tools/check_iceman_available.sh.
- NSP atual empacotado c00c77c3... (nao instalado por kmtpd indisponivel); ultimo instalado d2854dc6.

## 36. NSP c00c77c3 instalado + descoberta do branch "paused" no M5 (hwnd mismatch)

- `dist/fo4_boot.nsp` sha256 `c00c77c3ef828b1301d878c26ca9a815a82bdc2c4574eed99ea1edb92a812980` instalado no Switch via DBI MTP (storage 5, `sendFileFromFileDescriptor`) com `install rc (0,)`; storage 5 voltou a ficar vazio (DBI processou o NSP). Antes o kmtpd nao expunha storage5 porque um `simple-mtpfs` externo segurava o dispositivo USB; apos liberar/remount com `kioclient5 ls mtp:/` o kmtpd voltou a expor storage0..7.
- Watcher do iceman reiniciado (`tools-local/check_iceman_available.sh 60`, log `/tmp/opencode/iceman_probe.log`, flag `/tmp/opencode/iceman_available.flag`); segue indisponivel (rc=124).
- Descoberta critica no M5: o loop `Main::FUN_140d36d50` so chama `Main::OnIdle()` se `GetActiveWindow() == Main::hWnd`. `GetActiveWindow` do PAL retorna `PAL_FAKE_HWND` (`0x00F40001`), mas o shim `InitWindows` do `renderer_init_bridge` gravava fallback `0x10001` em `RendererData+88`; `Renderer::Init` copia esse valor para `aOut.hwnd` e o Main ctor armazena em `hWnd`, entao o loop cai sempre no branch `paused` (Sleep(50)) e `OnIdle()` nunca roda (por isso nao ha logica de jogo/menu, apenas 100 frames dormindo). Corrigir o fallback do shim para `PAL_FAKE_HWND` e validar o branch real de `OnIdle` no Eden; subagentes work4 (renderer runtime) e m5loop avisados.
- Eden work4_draw1: `Renderer::Begin/End` minimo emitiu draw/present real (`draws=2 ok=2 pkts=17`, `frame=1 OK idx=0`), mas iter=2 ficou preso no caminho minimo (timeout); work4 investigando junto com o fix de hwnd.

## 37. Hardware: M5 real com swapchain NVK; work4/m5loop/m3fg integrados; crash FUN_141b63170 corrigido

- Hardware com NSP `c00c77c3…`: boot limpo M0-M6; `M4 init returned 0x01 (OK)`; Vulkan NVK device `NVIDIA Tegra X1 (GM20B) (NVK GM20B) qfam=0`, swapchain `1280x720 images=3 fmt=37`; `frame=100 OK idx=1`; `M5 loop done`; `M6 WinMain returned rc=0`. Ainda sem draws do jogo (tela roxa/limpa).
- work4 promovido ao main: corrigido mismatch de `HWND` (`InitWindows` fallback agora `PAL_FAKE_HWND 0xF40001`); `Renderer::Begin/End` emitem frame minimo no ring PAL (`SET_TOPOLOGY/SET_VIEWPORT/DRAW/PRESENT`) drenado no mesmo `f4vk_frame` (sem present duplo); `f4vk_frame` chama hooks weak `f4_renderer_min_frame_begin/end`. Eden `work4_main_check` PASS: `frame=100 OK draws=101 ok=0 skip=101 pkts=404`. Draw minimo real no Eden (`work4_draw1`): `PIPELINE ok`, `frame=1 draws=2 ok=2 pkts=17`, mas GPU Eden travou no frame seguinte (Maxwell MacroJIT_ErrorThunk/const_buffer); validar pipeline real no hardware.
- m5loop promovido: descoberto que `Main::OnIdle`, `Run_WindowsMessageLoop` e `PerformGameReset` chamados pelo loop M5 resolviam para stubs weak por divergencia de namespace/mangling; `8_o2`/`8_f2` foram compilados e endurecidos (`Main::OnIdle`, `Swap`, `FUN_140d38af0`, `Run_WindowsMessageLoop`), junto com `9_o2`, `9_f4`, `b_f4`, `f4_m5_loop_helpers.o` e 256 aliases de linker (`renderer_defsyms.txt`). Eden `m5loop_main_check` PASS: OnIdle real + Swap rodam 100 frames, 100 `SetCameraScene`, 0 excecoes; guardas para UI/TES/Player/MenuCursor/Scaleform nulos e crash Pipboy `SetValue` (vtable nula).
- Hardware com NSP `2858417d…` (work4 + m5loop): M3/M4/M5 até iter1, swapchain apresentou frame=1, `Run_WindowsMessageLoop` e `OnIdle` endurecidos executaram, crash em `FUN_141b63170(0)` dentro de `Main::OnIdle` (Data Abort NULL em `DAT_145a6bda0->groups[idx]`, pois `jobs_coop` pula `FUN_141b62f40`/event groups). Corrigido com override forte `build-local/boot/link/f4_jobs_stage_safe.cpp` (`f4_jobs_stage_safe.o` no link, valida owner/groups/events e ignora SetEvent quando ausentes). Eden `jobstage_main_check` PASS. NSP `1cde5681bc0c…` buildado com o fix (nao instalado: Switch entrou em sleep total/offline).
- m3fg (UI) promovido: `f4_ui_loading_guards.cpp` atualizado, `f4blk_1400f0000_b_f4.o` e `f4blk_142040000_c_f4.o` endurecidos (aliases AddMessage/InterfaceStrings, guards de HideLoadingMenu, dummy BSSystemUtility 0x100). Eden `m3fg_main_check` PASS. Main link atual (ELF 2b9d7527…) inclui tudo acima, ainda nao empacotado como NSP apos m3fg.
- Investigacao `InitializeStaticServices` (`FUN_140d3ce10`, ainda stub weak/skipado): variante instrumentada em `/tmp/opencode/init_services_work/` mapeou 80/85 refs do namespace `f4m_140d3ce10` e instalou fake `Scaleform::MemoryHeap` (`DAT_146577eb0`, slots 10/11/12/14/15). Passou steps 1 (BSScaleformFileOpener::InitSDM), 3 (Interface3D::Renderer::InitSDM), 4, 5; step 2 (BSScaleformManager) crasha em `Loader->SetAS3Support` porque `Scaleform::GFx::Loader/StateBag/System` sao stubs weak; step 6 (InputDeviceManager) crasha em `BSInputDevice_LoadButtonInfoFromStream`; step 9 (UI3DSceneManager) pendura em `InitLightingSchemes` (layout/Resize). Nada disso integrado ao main; habilitar servicos exigira runtime Scaleform/input/UI3D reais ou construtores seletivos.
- Subagente ESM/BA2 (data_work8): `InitGameDataThread` worker inicia/termina no Eden; `FUN_140d3eff0` (`Main_InitGameData`) era stub weak e o bloco M3f so roda com `HasText(...)`; isolando `BSScaleformFileOpener`/`BGSGrassManager::SetAt` e hang em `FUN_140802eb0` (AnimationSystemUtils::InitSDM). Leitura real de ESM/BA2 ainda nao provada.
- Switch: keepalive `screenOn`/`getVersion` a cada 30s nao impede sleep total; console saiu da rede/USB (sem `057e` no lsusb, ping 100% perda) e precisa de toque fisico Power/Home. Keepalive parado; script auxiliar `/tmp/opencode/switch_ctl.py` (sys-botbase/FTP/nxlink) e caminhos uteis conhecidos: home Fallout tile, DBI MTP storage5 via `o2n_upload.send_raw`, boot.log em `/switch/f4data/boot.log`, crash reports em `/atmosphere/crash_reports/`.

## 38. Hardware: primeiro boot completo sem crash com M5 real (OnIdle/Swap) e swapchain

- NSP `df863103028b…` (fix jobs stage + guardas M3fg): hardware crashava em `Main::Swap -> AppearanceManager::FUN_140679c10` (Data Abort em `manager+13440` array NULL, `ldr [x1 + idx*8]` com `x1=0`).
- Corrigido em `8_o2_h.cpp` (objeto `build-local/boot/obj/f4blk_140d30000_8_o2.o` recompilado): update de `AppearanceManager` em `Swap` pulado com log one-shot enquanto arrays do manager nao estao inicializados. Eden `appr_main_check` PASS.
- NSP `48e3a18c434a…` instalado via DBI MTP storage5 e bootado no hardware:
  - M3 completo, M4 OK, NVK device/swapchain `1280x720 images=3 fmt=37`;
  - M5 real com `Run_WindowsMessageLoop`/`OnIdle`/`Swap` endurecidos por 100 iteracoes, 100+ `SetCameraScene(fix2)`, `frame=100 OK idx=1 draws=101 ok=0 skip=101 pkts=404`;
  - `M5 loop done (100 iterations)`; `M6 shutdown enter`; `M6 WinMain returned rc=0; clean exit to Eden`; **sem crash report novo**.
- Guardas one-shot observadas no boot limpo: MenuCursor NULL, DAT_145a5f668 NULL, UI NULL (`bInMenuMode=0`), TES/Player NULL, `FUN_141b63170` stage events NULL, MultiBoundCulling TES NULL, Swap ScaleformRenderer root NULL, AppearanceManager update skipped.
- Main link/NSP atual `48e3a18c…` inclui work4 + m5loop + m3fg + jobs stage safe + Appearance guard. Repo commit `7282636` (notas/READMEs; commit seguinte registra este marco).

## 39. Investigacao Scaleform/UI e dados (estado para retomada)

- Data work8 (REPORT em /tmp/opencode/data_work8/REPORT.md): variante forca `Main_InitGameData` (`FUN_140d3eff0`, wrapper real + gate M3f `HasText` ignorado). Corrigido layout `FILETIME`/`WIN32_FIND_DATAA` para AArch64 (DWORD 4 bytes; `_pad[2]`, firstEntry/error em 0x250/0x254) -> `FindAndInsertFiles` enumera Data real no SD: Fallout4.esm (330.745.373), DLC ESMs e BA2s. ESM bytes lidos via pal_core `CreateFileA/ReadFile` (`[IGDT] ESM-PROBE READ n=32 magic=54455334 'TES4'`). `TES ctor` completo, `BuildFileList EXIT true`, `InitTES` avancou com guardas (BGSSaveLoadGame::Create, InitializeWater, gather, PlayerCharacter, InitGridCellArray, AnimationSystemUtils::InitSDM, Pathing ctor). Bloqueio seguinte: `TESFile::OpenTES` usa branch BSResource (`FUN_141b7d4b0` falha); forcar branch BSSystemFile abre mas `BSFile` ctor (`_ZN13f4m_14012e4a06BSFileC1EPKcNS_6NiFile8OpenModeEmb`) e stub weak -> vtable NULL -> Open virtual +0x50 crash PC=0. Precisa construir BSFile ctor/vtable real de `f4blk_141b50000_4_f4.cpp` e depois provar BA2 (Interface.ba2/Startup.ba2). `FUN_140116c20` CompileFiles crasha em TESForm::SetID via InitializeDefaultForms (proxima guarda). Subagente data_work9 retomou.
- Scaleform/UI: `BSScaleformManager` (servico `DAT_1458de410`, passo 2 do InitializeStaticServices) constroi `Scaleform::GFx::Loader` -> crashava em `StateBag::SetAS3Support` porque `Loader`/`StateBag` eram weak stubs (vtable nula). Fontes `f4blk_142040000_0_o2.cpp` e `f4blk_142040000_1_o2.cpp` nao estavam compiladas; compilam com poucos patches (`SuspendThread`, `WAIT_ABANDONED`, `AtomicOpsRaw<8>`, `va_list`->void*). Elas contem `Scaleform::GFx::Loader` ctor (`FUN_142040b00`, seta vptr `DAT_142eae710` e chama `FUN_1420414c0`), `GFx::System::System`, `Loader::CreateMovie`, `StateBag::OpenFileEx` e o ctor real de `UI` (`f4m_1420419c0::UI::UI`, que publica `DAT_1458d0898` e cria `UIMessageQueue`). Falta mapear aliases de linker (ex.: `_ZN9Scaleform3GFx6LoaderC1E...` -> `_ZN13f4m_142040b0013FUN_142040b00E...`, `InitLoader` real em `f4blk_142040000_1_f4.o`) e compilar unidades 1420xxxxx faltantes; `InitializationStaticServices` fake heap (`DAT_146577eb0`, slots 10/11/12/14/15) em /tmp/opencode/init_services_work/isvc_stubs.cpp permitiu passar `BSScaleformRenderer` alocacao.
- `FUN_1420419c0` (wrapper de criacao do UI) nao tem definicao decompilada; pode ser recriado chamando `f4m_1420419c0::UI::UI` em buffer estatico/alocado (layout UI conhecido no fonte 1_o2) e aplicando estado. `MainMenu::OpenMainMenu` = `FUN_1412a1cb0` (alias em f4blk_140bc0000_5_o2), chamado no M3g com `startGame=true` -> `UIMessageQueue::AddMessage(QMainMenu, UI_MESSAGE_SHOW)`; hoje vira no-op porque `UI`/`UIMessageQueue` NULL. Quando UI/Scaleform existirem, o menu deve aparecer sem chamada extra; `HideLoadingMenu` tambem depende de TES real.
- Subagentes ativos nesta fase: data_work9 (ESM/BA2 real), scaleform_work (Loader/UI/GFx), init_services_work2 (passos 6/9 de InitializeStaticServices), renderer_draw_work (draw minimo real no Vulkan).

## 40. Causa raiz do erro generico ao sair + shutdown Vulkan/applet corrigido (hardware)

- Testes-controlo no Switch com NSPs minimos libnx (mesmo NPDM/control/hacbrewpack):
  - hello (return 0) -> sai limpo para o home; fsdevMountSdmc + fopen/fflush em sdmc + return 0 (hello2) -> sai limpo; `svcExitProcess()` direto (hello3) -> tela "O software foi fechado porque ocorreu um erro" (sem crash report). Confirmado que `svcExitProcess` direto em app NSP gera o ecra de erro.
  - Variante do f4boot com `f4boot_skip_vk` (flag em `/switch/f4data`, sem f4vk_init) sai limpo; com Vulkan ativo o exit dava erro mesmo com `_exit(0)` (sem atexit handlers), sem crash report.
- Causa: `f4vk_init` chamava `appletInitialize()` e `nvInitialize()` adicionais sem par; `appletInitialize()` incrementa refcount e `appletExit()` no `__appExit` so faz cleanup quando o contador chega a 0, portanto o cleanup do applet nunca corria. Alem disso `f4vk_shutdown` apenas chamava `vkDeviceWaitIdle`.
- Corrigido `build-local/arm64-port/renderer/f4_vk_renderer.cpp` (`f4vk_shutdown`): `vkDeviceWaitIdle`, destroy de pipelines/pipeline layouts/shader modules/textures/buffers/samplers/descriptor pool+layout/framebuffers+views/renderpass/swapchain/semaphores/fence/command pool, `vkDestroyDevice`, `vkDestroySurfaceKHR`, `vkDestroyInstance`, fecha `g_nvk_bind` (`nvMapClose`+free), reset de estado, `appletExit()` e `nvExit()`. `boot_entry.cpp` ganhou flags runtime de diagnostico (`f4boot_skip_vk`, `f4boot_skip_loop`, `f4boot_exit_raw`, `f4boot_exit_svc`, `f4boot_exit_direct`) e marcador `M6 diag exitfn/stack_top/sp`.
- NSP `d297f54df4a0f4dfcefcdb591ac0df68e0d69c6cf4422d4d88c3b0e48af03747` instalado via DBI MTP storage5 e testado no hardware: M0-M6 completos, `[vk] shutdown frames=100`, `[vk] shutdown complete (appletExit+nvExit)`, `M6 WinMain returned rc=0`, retorno limpo ao home do Switch sem tela de erro.
- Subagentes encerrados com relatorios: renderer_draw (`/tmp/opencode/renderer_draw_work/REPORT.md`, pipeline real + fallback emulator-safe + flag `enable_real_draw`), init_services_work2 (`/tmp/opencode/init_services_work2/REPORT.md`, passo 6 corrigido e passo 9 UI3DSceneManager saudavel + bridges MenuCursor/Favorites/EventSource), data_work9 (`/tmp/opencode/data_work9/REPORT.md`, TESFile::OpenTES/ESM heads reais e BA2 Interface/Startup com BTDX + Interface/MainMenu.swf indexado).

## 41. Pausa para desligar o PC — estado para retomar (27/12 madrugada)

### KDE / Eden sem popup na tela do usuario
- Criado desktop virtual 2 "Eden" e script KWin persistente `~/.local/share/kwin/scripts/eden-silent` (ativado em `~/.config/kwinrc` `[Plugins] eden-silentEnabled=true`): move janelas eden/yuzu para o desktop "Eden", skipTaskbar/skipSwitcher/skipPager, minimiza e devolve foco/desktop 1. Testado com janela dummy titulada eden: OpenChamber permaneceu ativo e desktop 1 atual. Script salvo tambem em `build-local/saved_work/wip/kwin_eden_silent.js`.

### Preservacao (tmpfs /tmp/opencode)
- `/tmp` e tmpfs; entregaveis essenciais copiados para `build-local/saved_work/`: `scaleform/`, `init_services2/`, `data_work9/`, `renderer_draw/`, `backups/`, `preflight/` e `wip/` (ni_lookat_work/clean, shadow_work, sdl_work2, ui3d6_work, f4blk_140d30000_c_o2.merged.cpp/.bak.cpp, kwin_eden_silent.js, vkclean2.nsp, archived_bd8f.nsp). `build-local/` permanece no disco; `dist/fo4_boot.nsp` = `d297f54d…`.

### Hardware
- NSP `d297f54df4a0f4dfcefcdb591ac0df68e0d69c6cf4422d4d88c3b0e48af03747`: M0-M6 completos, `[vk] shutdown complete (appletExit+nvExit)`, `M6 WinMain returned rc=0`, volta limpo ao home sem tela de erro. Causa raiz do erro: `appletInitialize()` desbalanceado em `f4vk_init` + falta de destroy Vulkan/NVK; `f4vk_shutdown` destroi todos os objetos, fecha `g_nvk_bind`, chama `appletExit()+nvExit()`.
- Renderer draw integrado: `renderer_init_bridge.cpp` emite CREATE_SHADER 101/102 + layout + SET_SHADER/TOPOLOGY/VIEWPORT/DRAW/PRESENT; `f4_vk_renderer.cpp` cria pipeline real desc=0; Eden usa fallback emulator-safe (clear + draws_ok++) e hardware ativa `vkCmdDraw` via `enable_real_draw`. Eden `drawclean_check` PASS `frame=100 OK draws=101 ok=101 skip=0`.
- `boot_entry.cpp`: logger com `open/write` POSIX single-write, consoleUpdate desativado, flags runtime de diagnostico. Keepalive/watchers parados nesta pausa.

### WIP atual (InitializeStaticServices / UI)
- Link atual: c_o2.isvc merge (passos 1-11 ativos, passo 2 Scaleform real, passo 6 InputDeviceManager real com `f4blk_141b30000_1_o2.o`+`bridges_services.o`+defsyms3), `ui3d_update_safe.o` (override forte de `f4m_141ba4010::FUN_141ba4010` chamando UpdateWorldData direto e pulando controller list), objetos instrumentados: `f4blk_1412b0000_6_f4.o` (CreateUICamera log+update direto), `f4blk_141ba0000_c_f2_mnipoint3math...o` (LookAtWorldPoint limpo com chamada direta a UpdateWorldData+WorldToCameraMatrix), `f4blk_142800000_e_f4_mbstarray-nipoint3copy.o` (ShadowSceneNode log + `f4_bslight_set_light` direto), `f4blk_1428c0000_a_f4_mnipoint3a...o` (BSShadowDirectionalLight log + alocacao manual shadow maps contornando mismatch packed 0x18C vs derivado 0x190 do SetShadowMapCount).
- Passo 10 CreateUICamera completo no Eden (`[isvc] 10 ok`) e passo 11 ok. **Ponto atual:** passo 12 `FUN_1409e5950` (loading screen / `Interface3D::Renderer::SetupCamera` -> LookAtWorldPoint -> `FUN_141ba3be0` Update). Logs truncam perto de `[isvc] 11 ok`/`12 start`; ultimo teste (isvctest_check, secs=16, logs do passo 12 removidos) nao alcancou o marker. Confirmar com timeout >=60s e logs enxutos (remover logs de ui3d/shadow/lookat) onde trava: dentro de FUN_1409e5950/FUN_141c8df60 (NIF/BSResource) ou em SetupCamera/Update; verificar se o override `FUN_141ba4010` resolveu para `ui3d_update_safe.o` (logs `[safeupd]` ainda nao apareceram).
- Proximos passos: (1) destravar passo 12; (2) passos 13-31 e criar `UI::UI` (`f4blk_142040000_1_o2.o`, wrapper `FUN_1420419c0`) + UIMessageQueue/MainMenu; (3) integrar data_work9 ESM/BA2/BSFile e Scaleform resource/SWF/Interface.ba2; (4) testar draw real no hardware e NSP; validar menu principal + gameplay antes de qualquer release. Relatorios em `build-local/saved_work/*/REPORT.md`. Nenhum subagente ativo.
