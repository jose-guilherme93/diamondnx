# DiamondNX — Fallout 4 (1.10.163) para Nintendo Switch 1

[![Status: Work in Progress](https://img.shields.io/badge/status-work%20in%20progress-yellow)](https://github.com/jose-guilherme93/diamondnx)
[![Platform: Nintendo Switch 1](https://img.shields.io/badge/platform-Nintendo%20Switch%201-red)](https://github.com/jose-guilherme93/diamondnx)
[![Releases: none yet](https://img.shields.io/badge/releases-none%20yet-lightgrey)](https://github.com/jose-guilherme93/diamondnx)

Port nativo do **Fallout 4 PC 1.10.163 (x64)** para **Nintendo Switch 1 (AArch64/libnx)**.
O executável é recompilado a partir de código C++ decompilado, o Direct3D 11 é traduzido para
Vulkan (Mesa NVK) e os dados do jogo são lidos do cartão SD.

> **Este projeto está em desenvolvimento e ainda NÃO dá boot no jogo.**
> Não há releases. Nenhum NSP será publicado até o jogo chegar ao **menu principal e ao início
> da jogabilidade**. Este repositório não distribui nenhum arquivo de jogo (nem executável
> original, nem `Data/`), e o código decompilado do jogo não é versionado aqui.

---

## Estado atual

Último teste em hardware (Switch 1 real, 26/12/2026): a cadeia de inicialização do CRT percorreu
**23.988 de 24.636 construtores estáticos** antes de crashar no próximo ponto de triagem.

| Etapa | Estado | O que existe hoje |
| --- | :-: | --- |
| M0 — Boot do harness | ✅ | Entry próprio, blob de dados mapeado, heap de 2 GiB, correção do `BSStringPool` |
| M1 — Construtores estáticos (CRT `__xc`) | 🟡 | **23.988 / 24.636** construtores executados em hardware; 6.473 pulados de propósito pelo harness |
| M2 — `WinMain` | 🟡 | Ponte headless para `WinMain` real (`FUN_140d35930`) |
| M3 — `FUN_140d360a0` (init do jogo) | 🟡 | Cadeia headless: vários subsistemas ainda pulados/neutralizados |
| M4 — Retorno do init | ✅ | Retorna OK no modo headless (Eden e hardware) |
| M5 — Loop principal (`FUN_140d36d50`) | 🟡 | 100 iterações em Eden; apenas frames de clear color via Vulkan NVK |
| M6 — Shutdown | 🟡 | Pulado no modo headless |
| `Renderer::Init` real (BSGraphics) | 🟡 | Closure com **1.664 / 1.834** unidades compilando; ainda não linkada no boot |
| PAL D3D11 real | 🟡 | Fatia real compilada; shaders DXBC → SPIR-V traduzidos; ainda não integrada ao link |
| Pipeline Vulkan de shaders | 🟡 | `libvkd3d-shader.a` para AArch64 construída; consumidor de `PAL_OP_CREATE_SHADER` pronto em cópia |
| Dados do jogo (`Data/`, BA2, ESM) | ❌ | `Data/` (~36 GB) ainda não está no SD; FileFinder/BA2/ESM pulados |
| UI / Scaleform / loading menu | ❌ | `ShowLoadingMenu` / `HideLoadingMenu` pulados |
| Job system / threads | ❌ | `FUN_140cbc250` pulado no modo headless |
| Grafo de cena (`FUN_140d37db0`) | ❌ | Pulado no modo headless |
| Áudio / Havok / input / save | ❌ | Não iniciado |

Legenda: ✅ funciona · 🟡 parcial / headless · ❌ ainda não iniciado

---

## O que já foi feito

| Área | Trabalho realizado |
| --- | --- |
| **Port para Switch** | Estrutura de app homebrew (`fo4shell`: NPDM, NACP, ícone, Makefile), empacotamento NSP com `hacbrewpack` (title ID `0100000000ff4000`), instalação via DBI MTP |
| **Linker AArch64** | Correção do segmento `.rodata` para RW (`switch_f4.ld` / `switch_f4.specs`) — o `__nx_dynamic` do hardware falhava ao escrever relocações em segmento somente leitura |
| **Harness de boot** | Entry próprio com marcos M0–M6, execução dos arrays `__xi`/`__xc` do PE, `f4_xc_skip.inc`, preenchimento de teste (`0xCD`), log em `/switch/f4data/boot.log` |
| **Heap / memória** | `memalign` corrigido; `__nx_heap_size` em 2 GiB; `BSStringPool` corrigido (lock de 24 B, struct de 16 B; pool zerado no boot) |
| **Vulkan NVK** | Inicialização `nvInitialize` + `appletInitialize`, janela de 100 frames de clear color, validado no Eden headless sem exceções |
| **PAL Win32/D3D11** | Fatia real do PAL D3D11 (`d3d11_vk_pal.cpp`), tradutor DXBC → SPIR-V (`shader_dxbc.cpp`), `libvkd3d-shader.a` compilada para AArch64, consumidor de `PAL_OP_CREATE_SHADER` criando `VkShaderModule` |
| **Closure do renderer** | 1.664 de 1.834 unidades da dependência de `BSGraphics::Renderer::Init` compiladas (283 → 170 falhas), com shims Win32/HID/COM e correções de artefatos de descompilação |
| **Estabilidade dos construtores** | Série de guardas/correções para o código decompilado rodar em AArch64/GCC/libstdc++: `ActorValueInfo`, `BSSpinLock`, `RegistrationLists`, `CombatBlackboardManager`, `UI::RegisterMenu`, `BSTScatterTable`, singletons `FactoryInstance`/`FactoryManager`/`MovementFactoryManager`/`BSTFactoryManager`, `SingletonArray` (Strafe/Blackboard/OptimalRange), `FUN_142b45a60` (ABI de `std::string` MSVC vs libstdc++) |
| **Progresso M1 em hardware** | 188 → 2.614 → 9.750 → 13.505 → 14.550 → 23.273 → 23.316 → 23.459 → 23.808 → **23.988 / 24.636** construtores |
| **Ferramentas de validação** | Eden headless isolado via `systemd-run` (limites de memória/CPU), scripts de compilação/relink, coleta de crash reports e `boot.log` do Switch via MTP |

---

## O que falta

| Prioridade | Etapa | Detalhe |
| :-: | --- | --- |
| 1 | **Terminar os construtores (M1)** | Faltam ~648 construtores; guardas proativas para getters fracos que retornam NULL e casos de ABI MSVC/libstdc++ |
| 2 | **M3 real** | Desfazer os skips: `Main` ctor real (hoje zerado), janela/`ApplicationWindow`, job lists/threads (`FUN_140cbc250`), grafo de cena (`FUN_140d37db0`), `Show/HideLoadingMenu`, FileStreamer, SaveLoadManager, `InitGameDataThread` |
| 3 | **Integrar `Renderer::Init` real** | Promover a closure para o link, resolver as 170 unidades restantes (ou contornar), conflitos de símbolos e indefinidos |
| 4 | **Integrar D3D11 PAL + Vulkan real** | Linkar PAL real, `d3d11_ring`, `shader_dxbc`, `libvkd3d-shader.a` e o renderer; consumir `PAL_OP_CREATE_SHADER` / `PAL_OP_SET_SHADER`; criar pipelines, bind/draw, texturas e swapchain |
| 5 | **Caminho de dados** | Colocar `Data/` (~36 GB) no SD; implementar FileFinder/BA2/ESM/BSA e I/O no PAL mapeado para o SD; carregar `Fallout4.esm` e recursos |
| 6 | **Subsistemas do jogo** | UI/Scaleform, loading menu, input, áudio, Havok/física, save/load, célula inicial |
| 7 | **Boot real de ponta a ponta** | Main loop real → menu principal → início do jogo |
| 8 | **Release** | Só depois de menu principal e início de jogo funcionando no Switch |

---

## Marcos para o primeiro release

| Marco | Critério |
| --- | --- |
| **M1 fechado** | Todos os 24.636 construtores executam sem crash no hardware |
| **M3 real** | Init do jogo sem skips críticos, com janela, threads e cena reais |
| **Primeiro frame real** | `Renderer::Init` + D3D11 PAL + shaders SPIR-V apresentando imagem no swapchain |
| **Dados carregados** | `Data/` no SD, `Fallout4.esm` e BA2 acessíveis |
| **Boot no menu** | Chegar ao menu principal do jogo no Switch |
| **Início do jogo** | Nova campanha / célula inicial carregando e renderizando |
| **Release WIP** | NSP publicado somente após os dois critérios acima |

---

## Estrutura do repositório

| Caminho | Conteúdo |
| --- | --- |
| `notes/` | Diário técnico do port: inventário, orçamento de memória, threading, PAL, boot headless, renders, relatórios |
| `port/switch/fo4shell/` | App homebrew Switch: fonte, `Makefile`, NPDM/NACP, ícone |
| `README.md` | Estado atual, feito, faltando e marcos |
| *(não versionado)* `f4_decomp/` | Código C++ decompilado do jogo (copyright, fica somente local) |
| *(não versionado)* `megaton/` | Base de referência de outro port (Fallout 3), mantida apenas localmente |
| *(não versionado)* `local/`, `tools-local/`, `build-local/`, `dist/` | Chaves, toolchains, artefatos de build, NSPs e logs locais |

---

## Notas técnicas principais

- [Boot headless completo](notes/23-boot-headless-completo.md) — histórico de todas as correções/iterações do M0–M6 e crashes em hardware
- [Cadeia de boot](notes/22-boot-cadeia.md) — ordem de inicialização de `FUN_140d360a0` e subsistemas
- [PAL D3D11](notes/16-pal-d3d11.md) — decisões do PAL Direct3D 11 → Vulkan
- [Orçamento de memória](notes/04-orcamento-memoria.md) — limites do Switch 1 e layout de heap
- [Wiring DXBC → PAL](notes/pal_dxbc_wiring_report.md) — tradução de shaders e packets do ring

---

## Aviso legal

Este é um projeto de fã, sem afiliação com a Bethesda Softworks ou a Nintendo.
Nenhum arquivo de Fallout 4 é distribuído neste repositório. Para usar o port será necessária
uma cópia legal do jogo para PC (versão 1.10.163). Marcas e direitos pertencem aos seus donos.
