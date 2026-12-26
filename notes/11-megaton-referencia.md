# 11 — Megaton (Fallout 3 no Switch 1): referência de método

Clone de referência: `megaton/` (github.com/jose-guilherme93/megaton, commit `main` raso, 1,9 MB).
Licença: **GPL-3.0** (atenção: copiar código do Megaton obriga o nosso port a ser
distribuído sob GPL-3.0; `f4_decomp` é CC0 e é compatível com GPL, mas a escolha é do dono).
`docs/PORT_STATE.md` é a "memória de campo" deles, com números medidos no hardware.

## Como o Megaton funciona (resumo verificado no código)

1. **Recompilação estática do .exe x86 → C++ → AArch64** (`tools/recomp.py` +
   `tools/lift_stubs.py`). Não é port do código do decomp: cada função do
   `Fallout3.exe 1.7.0.3` é traduzida para C++ que manipula um estado x86
   (`FnvCpu`: registradores, flags, x87, pilha hospedeira), mantendo os
   endereços originais. O decomp (`f3_decomp`, clone irmão) entra só como
   metadado: inícios de função (`build/units.json`), nomes e imports
   (`tools/relink.py`, `gen_import_table.py`, `lift_stubs.py`).
   Saída: `out/recomp/recomp_NN.cpp` (64 shards) — nunca versionada.
2. **Runtime/pilha de portabilidade** (`port/recomp/`): `fnv_recomp_rt.cpp`,
   `fnv_recomp.h` (estado da CPU guest), `guest_heap.cpp`, `host_posix.cpp`.
   A janela guest de 32 bits (2176 MB) e o heap host (992 MB) saem de um
   único `svcSetHeapSize` (~3,2 GB); o exe é mapeado nos endereços originais.
3. **PAL — camada de plataforma** (`pal_*.cpp`): substitui o Windows por
   funções host registradas por nome de import: kernel/memória/threads
   (`pal_kernel.cpp`), user32/gdi32/shell/ole/comctl (`pal_user.cpp`),
   DirectInput (`pal_input.cpp`), DirectSound (`pal_dsound.cpp`),
   COM (`pal_com.cpp`), Bink (`pal_bink.cpp`), D3DX (`pal_d3dx.cpp`),
   DirectShow (`pal_dshow.cpp`).
4. **Gráficos: D3D9 → Vulkan**. `pal_d3d9.cpp` converte chamadas D3D9 num
   "command ring"; `renderer_vk.cpp` (3135 linhas) reproduz tudo em Vulkan
   usando **Mesa NVK sem loader** (`libvulkan.a` do `portlibs/switch`) e
   **vkd3d-shader 1.19** cross-compilado para traduzir HLSL → SPIR-V
   (`tools/switch/build_vkd3d.sh`, patches em `tools/vkd3d_patches/`).
5. **Camada de console** (`host_window_switch.cpp`, `megaton_ui.cpp`,
   `megaton_updater.cpp`): janela, áudio, controle, clocks (clkrst
   PCV), INI de opções (`graphics=low/medium/high/ultra`, `fps_limit`,
   FXAA, telemetria), launcher in-game (L+R+D-Pad Cima), auto-update do
   NSP pelo GitHub + instalação NCM.
6. **Embalagem NSP** (`tools/switch/make_nsp.sh` + `build_hacbrewpack.sh`):
   `hacBrewPack` (rlaphoenix/hacBrewPack, buildado no repo) com as
   `prod.keys` do usuário (título `0100000000ff3000`), `--nologo --noromfs`;
   NSP = `exefs/main` (o `.nso`) + `main.npdm` + `control/control.nacp` +
   ícone. O NSP NÃO contém dados do jogo: `tools/switch/stage_sd.sh` copia
   `Fallout3.exe` + INIs + `Data/` para `sdmc:/switch/megaton/`.
7. **Build**: container `ghcr.io/danfromtico/switch-dev:latest` (devkitA64 +
   libnx + Mesa NVK sem loader + libvulkan.a) via `podman`, driver
   `tools/switch/build.sh`. Makefile (`port/switch/fo3/Makefile`):
   `-O3 -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE`,
   `-fno-strict-aliasing -fwrapv`, `WINDOW_MB=2176 HOST_MB=992`,
   `TSO=0` por padrão; link com `-lvulkan -lvkd3d-shader` etc.

## Atualização — v0.6-alpha (tag de 2026-12-23, checkout atual do clone)

O `main` (e `develop`) do GitHub estava atrasado: as mudanças mais novas estão na **tag
`v0.6-alpha`** (commit `cb4a397`, 23/12 13:07). Pontos que mudaram em relação ao que
estava no `main` antigo:

- **Launcher abre com 2 s segurando `Minus`** (antes era L+R+D-Pad Cima).
  Fechar continua sendo no menu (B ou RESUME GAME), então segurar nunca fecha.
- **Sem controle de clocks no app** (`clkrst` removido; `crash_log=off` por padrão):
  o `sys-clk`/sistema decide. README recomenda **CPU 1581 MHz** em `graphics=low`
  e o **overclock máximo de CPU** para `medium`/`ultra`; clocks de fábrica já rodam
  com travamentos mínimos.
- **Padrão atual:** `graphics=low`, LOD MINIMAL, **`fps_limit=0`** (sem limite; a
  tela ritma os frames). O limite foi corrigido para ser **teto, nunca piso**.
- Tabela medida (clocks de fábrica, sem limite): low 26–50 fps (mediana ~27 em casa
  movimentada, 47–50 mundo aberto), medium 18–60 (mediana ~31), high 15–42,
  ultra ~15–30. `present` espera ~19 ms/frame pela GPU; traduzir draw ~5 µs (~4 ms/frame).
- Renderer: rebind de buffers/descriptors só quando mudam; comandos D3D9 redundantes
  removidos (SetTexture, texture-stage, stream-frequency); menu bloqueia a lista.
- Vindo de v0.3–v0.5 (também fora do main antigo): eliminação de flags mortas opcional
  (`tools/flag_liveness.py`), pinagem de núcleos/threads com workers no core 2,
  saves assíncronos (cópia própria do buffer), staging arena de 16 MB/frame, teclado
  de software, giroscópio, remapeamento de botões, cache de pipelines com evicção,
  telemetria `perf.jsonl`, updater que relança o app sem reiniciar o console,
  `develop` removeu alvos Switch 2 herdados.

## Lições medidas no hardware deles (`docs/PORT_STATE.md`)

- Orçamento do processo no Switch 1: **3285 MB** medido (`svcGetInfo`);
  usado 2176 (janela) + 992 (host) = 3168 MB; ~105 MB para nvmap/GPU.
- Em v0.2.1 eles observaram que **o boost 1785 piorava** o quadro (rouba energia
  de GPU/memória) e usavam clocks de fábrica; em v0.6 **removeram o controle de
  clocks do app** e recomendam `sys-clk` por app: CPU **1581 MHz** no `low` e CPU
  máxima em `medium`/`ultra`. O gargalo segue sendo CPU (x86 recompilado).
- O gargalo é **CPU: o x86 recompilado num único Cortex-A57**; a GPU
  espera 80-90% do tempo. NPDM deles limita a 3 núcleos (cpu ids 0..2).
- Memória: heap do jogo substituído por slab allocator (`fo3_memmgr.cpp`);
  texturas têm cópia CPU no heap guest para Lock/Unlock; `evict_hook`
  libera cópias já enviadas à GPU quando falta memória.
- Launcher in-game com presets e `fps_limit`; cache de pipelines/shaders
  (Mesa) e cache próprio; telemetria + log no SD (`megaton.log`).
- PGO no aparelho falhou (morre após mapear a janela); TSO=1 travou o FNV.

## O que serve para o nosso port do Fallout 4 e o que não serve

Reutilizável diretamente (sob GPL-3.0):
- A ideia/estrutura do recompilador (`recomp.py`, `lift_stubs.py`,
  `x87_static.py`, `relink.py`, `gen_import_table.py`) adaptando os
  endereços/constantes do `Fallout4.exe 1.10.163` e usando o `f4_decomp`
  (`build/units/*.json`) como fonte de inícios de função/nomes.
- O desenho do PAL, heap guest, host_posix (janela + `svcSetHeapSize`),
  NSP via hacBrewPack, `stage_sd.sh`, launcher/telemetria/atualizador,
  Makefile e scripts de build.

Não coberto pelo Megaton (o Fallout 4 é bem mais difícil):
- **D3D11** (não D3D9): o `pal_d3d9`/`renderer_vk` não serve; D3D11 exige
  tradução própria ou vkd3d-proper (features mais complexas: geometry/
  compute/hull/domain shaders, render targets múltiplos, estado imutável).
- **Havok** (física nativa proprietária) e **Scaleform GFx** (UI própria)
  são embutidos no engine do FO4; o Megaton não tem equivalente.
- **Papyrus** (scripts da BGS) e o sistema de dados ESM/F4SE; BA2 em vez
  de BSA (o `fo3_bsadbg` não serve direto).
- **4º núcleo** não é usado no Megaton (3 núcleos); nosso port quer 4.

## Aviso importante: o Fallout 4 é x86-64, o Megaton recompila x86 de 32 bits

O `Fallout4.exe` verificado (1.10.163.0, PE32+ x64, 65.319.936 B, sha256
`5b2a5800…539623`) é **x86-64** (base 0x140000000). Os lifter do Megaton
(`tools/recomp.py`, `lift_stubs.py`) são para **x86 de 32 bits** (Fallout 3:
`eax..edi`, `esp`, pilha de 32 bits, ABI cdecl/stdcall). Portanto não dá para
copiar o recompilador direto: adaptar significa escrever um lifter x86-64
(registradores de 64 bits, RIP-relativo, convenção Microsoft x64, etc.) ou
seguir pelo código C++ do `f4_decomp` (que é x64/MSVC 2012). O restante
(PAL, heap guest, renderer Vulkan, NSP, stage_sd) continua aproveitável.

## Próximo passo sugerido

Enquanto o PoC deko3d do Switch é destravado, o squad pode avaliar em
paralelo: (a) portar `tools/recomp.py` para o `f4_decomp`, rodando o
recompilador sobre uma amostra de funções do `Fallout4.exe 1.10.163`; e
(b) procurar/decidir o caminho gráfico do FO4 (D3D11 → Vulkan via vkd3d
próprio vs. camada nativa).
