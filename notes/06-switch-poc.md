# 06 — PoC Switch: menu deko3d + 1 célula

- **Data:** 2026-12-23
- **Autor:** executor (worker do squad)
- **Entrada:** `notes/03-switch-toolchain.md` (spike do toolchain),
  `notes/04-orcamento-memoria.md` (orçamento de RAM),
  `build-local/switch/{hello,cxx_smoke,deko3d_basic}` (spikes).
- **Alvo:** Nintendo Switch 1, homebrew (devkitA64 + libnx + deko3d),
  C++17.
- **Escopo:** 1º marco do port, PoC (menu + 1 célula).

## Status em uma linha

O projeto `build-local/switch/poc/` compila de forma reproduzível para
`.nro` AArch64 com menu navegável, 1 célula sintética e painel de memória.
**A execução em hardware Switch ou emulador não foi possível neste
ambiente**, então a aceitação de runtime do PoC permanece aberta
(**PARCIAL / PENDENTE DE HARDWARE**). O roteiro de verificação para o teste
manual do usuário está na seção
[Verificação no Switch 1 (passo manual do usuário)](#verificação-no-switch-1-passo-manual-do-usuário).

## O que o PoC faz

- **Menu navegável** com 3 itens (`CELL VIEW`, `MEMORY BUDGET`, `EXIT`),
  destaque do item selecionado e navegação por D-Pad Cima/Baixo.
- **1 célula renderizada**: uma sala sintética ("Synthetic Vault 111") com
  piso em grade, parede, porta e marcador do jogador.
- **Painel de memória**: alocações medidas do PoC vs. envelope da plataforma
  e o orçamento de `notes/04-orcamento-memoria.md`.
- Tudo desenhado com deko3d (sem `consoleInit`): shaders GLSL compilados por
  `uam`, geometria em vértices coloridos, sem texturas.

### Controles

| Botão | Ação |
|---|---|
| D-Pad Cima/Baixo | navegar no menu |
| A | selecionar item |
| B | voltar ao menu |
| + | sair para o hbmenu |

## Layout do projeto

```text
build-local/switch/poc/
  Makefile                    # template libnx + regras uam/RomFS
  source/main.cpp             # init deko3d, swapchain, cmdlists, input, loop
  source/ui.h                 # interface da camada de geometria (sem deko3d)
  source/ui.cpp               # menu, célula, painel de memória (triângulos)
  source/mem_arena.h          # arenas por subsistema + contadores de pico
  source/mem_arena.cpp        # MemTracker (sem deko3d), log pico vs meta
  source/ui_vsh.glsl          # vertex shader (posição + cor)
  source/ui_fsh.glsl          # fragment shader (cor)
  host-preview/main.cpp       # rasterizador de host para validar o layout
  tools/inspect_nro.py        # inspetor estático NRO0/ASET/NACP/RomFS
  tools/mem_arena_host_test.cpp # runner de host da instrumentação de arenas
  romfs/shaders/              # .dksh gerados pelo uam (não versionar)
```

A camada `ui.cpp` não depende de deko3d/libnx: ela só produz triângulos
(`UiVertex`, posição em clip space + cor). O mesmo fluxo de vértices usado no
Switch é reproduzido pelo `host-preview` com um rasterizador simples, o que
permitiu validar o layout sem hardware.

## Como compilar

```bash
cd /home/joseti/Projects/diamondnx
source notes/env.sh
make -C build-local/switch/poc clean all -j"$(nproc)"
```

Saída:

```text
build-local/switch/poc/poc.nro    255.712 bytes
build-local/switch/poc/poc.elf  4.187.512 bytes
build-local/switch/poc/poc.nacp   16.384 bytes
```

Build limpo duas vezes seguidas gera hashes idênticos (reproduzível; build
com a instrumentação de arenas de `notes/08-mem-arenas-poc.md`):

```text
baff4a6e6b250ee5424da490a55e7f1fe795b98d7b497cb12c31e4e0b3bf6a47  poc.nro
a3225548a29c5c6b777c3589d6ee9f56ea808d4d851a3462888abbe522cccfee  poc.elf
```

Opções de código: `-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft
-fPIE`, `-std=gnu++17 -fno-exceptions -fno-rtti`, link `-ldeko3d -lnx`.

## Verificação estática do artefato

`file poc.elf`:

```text
ELF 64-bit LSB pie executable, ARM aarch64, static-pie linked
```

`python3 build-local/switch/poc/tools/inspect_nro.py poc.nro`:

```text
NRO magic: 0x304f524e  header size: 237568
  text off=0x0 size=180224
  ro   off=0x2c000 size=36864
  data off=0x35000 size=20480
  bss=32768
ASET at 0x3a000 magic=0x54455341 version=0
  icon  off=0x0 size=0
  nacp  off=0x38 size=16384
  romfs off=0x4038 size=1704
NACP title:   'f4_decomp Switch PoC'
NACP author:  'f4_decomp port'
RomFS: 1704 bytes, data_off=0x200
  ui_fsh.dksh              off=0x0 size=512
  ui_vsh.dksh              off=0x200 size=512
```

O NRO tem header `NRO0` válido, assets `ASET`, NACP com título e os dois
shaders no RomFS. O `.nacp` gerado pelo template não preencheu o campo de
versão (o `nacptool` do toolchain local gravou título e autor).

## Orçamento de memória do PoC

Alocações de GPU feitas pelo PoC (medidas em `graphicsInitialize`; o painel
`MEMORY BUDGET` mostra os valores em runtime):

| Alocação | Tamanho |
|---|---:|
| Framebuffers (2 × 1280×720 RGBA8) | 2 × ~3,52 MiB = ~7,03 MiB |
| Memória de código dos shaders | 64 KiB |
| Command buffer | 64 KiB |
| Vertex buffer | 4 MiB |
| **Total GPU do PoC** | **~11,16 MiB** |

Observações:

- O tamanho exato do framebuffer é consultado em runtime
  (`dkImageLayoutGetSize` com `DkImageFlags_HwCompression`); o valor acima é
  o nominal `1280*720*4` por imagem.
- A geometria de todos os 5 estados (menu ×3, célula, memória) usa
  **46.506 vértices** de 149.796 de capacidade (~1,24 MiB dos 4 MiB).
- BSS do NRO: 32 KiB (sem buffers grandes em RAM estática do processo).
- Contexto de `notes/04-orcamento-memoria.md`: envelope de aplicação
  ~3,2 GB, planejamento 2.900 MB, orçamento do port completo 2.896 MB e
  **alvo do PoC 896 MB**. Os ~11 MB medidos são ~1,2% do alvo do PoC.
- **Instrumentação por arena (tarefa `mem-instrumentacao`):** as alocações
  reais de GPU são contabilizadas em 11 arenas por subsistema com orçamento
  fixo e contadores de pico (`source/mem_arena.h`/`.cpp`); o PoC emite linhas
  `poc-mem[...]` por arena e o total no canal de debug (`startup` e `exit`).
  Tabela medida vs orçamento, log e validação em `notes/08-mem-arenas-poc.md`.

## Validação em host (não é deko3d)

`host-preview` compila `source/ui.cpp` no host e rasteriza exatamente os
mesmos triângulos em imagens PPM:

```bash
g++ -O2 -std=c++17 -I build-local/switch/poc/source \
    build-local/switch/poc/host-preview/main.cpp \
    build-local/switch/poc/source/ui.cpp -o /tmp/opencode/poc-preview
mkdir -p /tmp/opencode/poc-shots
/tmp/opencode/poc-preview /tmp/opencode/poc-shots
# menu-0.ppm menu-1.ppm menu-2.ppm cell.ppm memory.ppm
```

Contagem de vértices por estado: menu 7.710 (cada seleção), célula 4.428,
memória 18.948. Isto valida o layout e a geometria, **não** a inicialização
da GPU, a swapchain nem o input.

## O que não foi validado (pendência de aceitação)

- **Execução em hardware ou emulador.** Não há Switch acessível neste
  ambiente e não há emulador instalado; um emulador Switch exigiria
  firmware/keys que não estão disponíveis. Portanto não foi provado que o
  `.nro` carrega via hbmenu, que o deko3d inicializa a GPU/swapchain, que o
  menu responde ao D-Pad e que a célula aparece na tela.
- **Desempenho real** (frame time, vsync, uso de banda) não medido.
- **Modo aplicação via forwarder NSP**: o PoC foi compilado como `.nro` de
  homebrew; a embalagem NSP/forwarder não faz parte deste marco.

Próximo passo para fechar a aceitação: rodar `poc.nro` em um Switch 1 com
hbmenu/Atmosphere (ou emulador com firmware), confirmar menu navegável + célula
e anexar foto/log. O roteiro completo, com o que deve aparecer em cada tela e
como capturar o log em caso de falha, está na seção seguinte.

## Verificação no Switch 1 (passo manual do usuário)

Status desta etapa: **PARCIAL / PENDENTE DE HARDWARE**. O artefato foi
verificado estaticamente e é reproduzível, mas a execução física é conduzida
pelo lead junto com o usuário. Por decisão do owner, este worker **não tentou
acessar USB, MTP nem o console**; nada foi gravado no cartão SD.

### Artefato a testar

```text
arquivo:  build-local/switch/poc/poc.nro
tamanho:  255.712 bytes
sha256:   baff4a6e6b250ee5424da490a55e7f1fe795b98d7b497cb12c31e4e0b3bf6a47
título:   "f4_decomp Switch PoC" (NACP; autor "f4_decomp port")
```

Rebuild reproduzível (hash idêntico): `source notes/env.sh && make -C
build-local/switch/poc clean all -j"$(nproc)"`. Os shaders (`ui_vsh.dksh`,
`ui_fsh.dksh`) vão embutidos no RomFS do próprio `.nro`; **não** é preciso
copiar a pasta `romfs/` nem qualquer asset do Fallout 4. O PoC é
single-threaded (não usa pthread nem o 4º núcleo) e depende apenas de
libnx + deko3d linkados estaticamente.

### Antes de começar

- Switch 1 com Atmosphère + hbmenu e o cartão SD acessível pelo PC (leitor de
  SD ou Hekate UMS). Anotar: versão de firmware, versão do Atmosphère/hbmenu,
  tipo de controle usado e se o hbmenu foi aberto pelo **Album** (applet
  mode) ou em **modo aplicativo completo** (title override segurando `R` ao
  abrir um jogo, ou forwarder NSP).
- Recomenda-se **modo aplicativo completo** se o applet mode falhar: o PoC
  usa ~11 MB de GPU, mas o applet mode tem menos memória e menos recursos de
  GPU disponíveis. O 4º núcleo enabler não é necessário para este PoC.
- **Controles:** o código lê apenas os botões digitais do D-Pad
  (`HidNpadButton_Up/Down`) — o analógico **não** navega o menu. `A` e `B`
  são os botões físicos da direita/baixo; `+` sai para o hbmenu.

### Passo a passo

1. **Copiar o NRO para o SD:** colocar `poc.nro` em `/switch/poc.nro` na raiz
   do cartão SD (substituir se já existir). Opcional: conferir o SHA-256 acima
   no PC antes de inserir o cartão no console.
2. **Abrir o hbmenu:** no Switch com Atmosphère, posicionar no ícone do
   **Album** e segurar **R** ao confirmar (applet mode). Para modo aplicativo
   completo, usar title override: segurar **R** ao abrir um jogo instalado ou
   iniciar pelo forwarder NSP.
3. **Rodar o PoC:** selecionar `poc.nro` no hbmenu (título `f4_decomp Switch
   PoC`) e pressionar **A**.
4. **Tela inicial (menu)** — deve aparecer em poucos segundos:
   - topo: `F4 SWITCH POC` à esquerda e `MENU` à direita; subtítulo
     `MENU + 1 CELL - DEKO3D HOMEBREW POC`;
   - painel esquerdo com `CELL VIEW`, `MEMORY BUDGET` e `EXIT`; o item
     selecionado tem faixa/borda laranja, fundo mais claro e o marcador `>`;
   - painel direito com `CELL PREVIEW - 1 CELL`, grade 10×6, marcador azul e
     `SYNTHETIC VAULT 111`;
   - rodapé `UP/DOWN NAVIGATE   A SELECT   + QUIT`;
   - fundo escuro (azul quase preto, `#0D1117`).
   - **Foto desta tela** e confirmar que o deko3d inicializou (sem isso, não
     haveria imagem; `consoleInit` não é usado).
5. **Navegação (D-Pad):** pressionar D-Pad **Baixo** e **Cima** e confirmar que
   o destaque percorre `CELL VIEW` → `MEMORY BUDGET` → `EXIT` → `CELL VIEW`
   (com wrap-around nos dois sentidos). O painel direito de preview permanece
   na tela. **Foto** com uma seleção diferente da inicial.
6. **Render da célula:** deixar `CELL VIEW` destacado e pressionar **A**.
   Esperado:
   - topo: `CELL 0 - SYNTHETIC VAULT` à esquerda e `1 CELL` à direita;
   - sala sintética: parede cinza contornando um piso em grade 16×7, porta
     laranja na parte inferior central e marcador azul do jogador no piso;
   - legenda `CELL RENDER: 1 ROOM GRID + DOOR + PLAYER MARKER`;
   - rodapé `B BACK   + QUIT`.
   - **Foto**. Pressionar **B** e confirmar a volta ao menu.
7. **Painel de memória:** no menu, D-Pad **Baixo** até `MEMORY BUDGET` e
   pressionar **A**. Esperado:
   - topo: `MEMORY BUDGET` à esquerda e `POC` à direita;
   - painel esquerdo `MEASURED ALLOCATIONS THIS POC`:
     `FRAMEBUFFERS 2 X 3.52 MB = 7.03 MB`, `SHADER CODE 64 KB`,
     `COMMAND BUFFER 64 KB`, `VERTEX BUFFER 4 MB`, `POC GPU TOTAL 11.16 MB`
     (os valores de framebuffer vêm de `dkImageLayoutGetSize` em runtime e
     podem variar levemente com alinhamento/compressão, mas devem ficar
     próximos de 3,52 / 7,03 / 11,16 MB);
   - painel direito `PLATFORM ENVELOPE`: `APP MODE APROX 3.2 GB`,
     `PLANNING 2900 MB`, `PORT BUDGET 2896 MB`, `POC TARGET 896 MB`,
     `POC MEASURED 11 MB` (verde), `POC FITS EASILY` (verde),
     `SOURCE: NOTES/04`;
   - rodapé `B BACK   + QUIT`.
   - **Foto**. Pressionar **B** e confirmar a volta ao menu.
8. **Saída:** pressionar **+** em qualquer tela (ou destacar `EXIT` no menu e
   pressionar **A**) e confirmar que o PoC encerra limpo e volta ao hbmenu.
   **Foto do hbmenu** após a saída.

### Evidência a devolver

Anexar no retorno do teste:

- fotos do menu (inicial + após D-Pad), da célula, do painel de memória e do
  hbmenu após sair (ou da tela de erro);
- firmware, versão do Atmosphère/hbmenu, modo (applet ou aplicativo completo),
  controle usado, data e se foi preciso repetir a execução;
- resultado por item: carga do `.nro` (OK/falha), deko3d/swapchain (OK/falha),
  D-Pad (OK/falha), A/B (OK/falha), célula renderizada (OK/falha), painel de
  memória (OK/falha), `+` retorna ao hbmenu (OK/falha), ponto exato da falha
  se houver.

### Se falhar: como capturar o log (nxlink) e o ponto de falha

1. **Preparar o nxlink no PC** (mesma rede do Switch):
   ```bash
   cd /home/joseti/Projects/diamondnx
   source notes/env.sh
   # nxlink fica em tools-local/devkitpro/tools/bin/nxlink
   ```
2. **Descobrir o IP do Switch:** no console, Configurações do Sistema →
   Internet → Configurações de Conexão → Status da Conexão (o endereço IP
   aparece na tela).
3. **Enviar e executar via netloader, gravando o terminal:**
   ```bash
   tools-local/devkitpro/tools/bin/nxlink -a <IP_DO_SWITCH> -s \
     build-local/switch/poc/poc.nro 2>&1 | tee /tmp/opencode/nxlink-poc.log
   ```
   O `-s` mantém o servidor de stdout/stderr aberto; o hbmenu recebe o NRO
   pelo netloader e o executa. Deixar o terminal aberto durante o teste e,
   ao final, salvar o log (o arquivo acima) como evidência. Para interromper
   o nxlink, `Ctrl+C` no PC.
4. **Limitação conhecida do canal de debug:** o PoC escreve o diagnóstico de
   inicialização com `svcOutputDebugString` (`poc: <N> vertices used of
   149796, fb=<B> B x 2, poc gpu total=<B> B`, 46.506 vértices e ~11,16 MB
   de GPU no build atual), seguido das linhas `poc-mem[startup]` / `poc-mem[exit]`
   com pico por arena (ver `notes/08-mem-arenas-poc.md`), e **não** chama
   `nxlinkStdio()` nem usa `printf`.
   Portanto, no hardware, o nxlink pode não exibir nada além do upload: essa
   linha aparece no console de depuração de emuladores (ex.: Ryujinx/Yuzu) e
   nos logs do Atmosphère, não necessariamente no terminal do nxlink. Se for
   preciso capturar stdout pelo nxlink, é um follow-up de código adicionar
   `#include <switch/runtime/nxlink.h>` e `nxlinkStdio();` no início de
   `main.cpp` e recompilar (isso muda o hash do `.nro`; não é necessário
   para a aceitação do PoC).
5. **Outras fontes de log em caso de crash/travamento:**
   - fotografar a tela de erro do hbmenu/Atmosphère (código de erro, título);
   - copiar o relatório mais recente de `/atmosphere/fatal_errors/` e/ou
     `/atmosphere/crash_reports/` do SD (ex.: `report_*.bin`);
   - se o console congelar, anotar a última tela vista e o passo do roteiro;
     segurar o botão Power por ~12 s para desligar.
6. **Falhas comuns a checar:**
   - `.nro` não aparece no hbmenu ou dá erro ao abrir: conferir caminho
     `/switch/poc.nro`, SHA-256, versão do hbmenu/Atmosphère; tentar modo
     aplicativo completo;
   - tela preta/volta ao hbmenu imediatamente: provável falha em
     `graphicsInitialize` ou shader ausente no RomFS (mensagem
     `poc: missing shader romfs:/shaders/...` no debug output); re-copiar o
     `.nro` e verificar o hash;
   - imagem aparece mas controles não respondem: confirmar que está usando o
     **D-Pad** (não o analógico) e um controle conectado no modo handheld ou
     Joy-Con/Pro Controller;
   - artefatos de imagem/cores erradas: registrar foto, firmware e versão do
     Atmosphère/deko3d.

## Regras do repositório

Nada em `f4_decomp/` foi modificado. Os arquivos estão em `build-local/` e
`notes/`, fora do clone do jogo, então não há revisão de mantenedor do
`f4_decomp` a solicitar.

## Correção da tela preta (2026-12-23) — culling de faces

Sintoma: no Switch 1 real (title override, fora do applet mode) o `poc.nro`
apresentava só o clear (`#0D1117`, quase preto); o laço rodava e `+` voltava ao
hbmenu. O `pocdiag.nro` isolou o problema: fase 0 (clear vermelho) OK, fase 1
(clear azul + quadrado CCW de 6 vértices) OK, fase 2 (menu, 46.506 vértices) preto.

**Causa:** `dkRasterizerStateDefaults()` define `cullMode = DkFace_Back` e
`frontFace = DkFrontFace_CCW`. Os quads de `ui.cpp` são emitidos em sentido
horário no espaço de clip (y cresce para baixo), portanto eram todos
descartados como back-faces — só sobrava o clear. O `host-preview` não pegou
porque seu rasterizador de host não faz culling.

**Correção:** em `build-local/switch/poc/source/main.cpp` (`recordState`),
`rasterizer.cullMode = DkFace_None;`.

- `build-local/switch/poc/poc.nro` recompilado: 255.712 B,
  sha256 `6cb36a1072136aaf68327bf549ba013068b5b9709b2b1a90fa0fbc5325a23d29`
- copiado para `sd:/switch/poc.nro` e conferido por SHA-256 (baixado de volta).

## Validação no hardware após a correção (2026-12-23) — MENU OK

Com o `poc.nro` corrigido (`cullMode = DkFace_None`, sha256
`6cb36a10…5a23d29`) no SD, o usuário confirmou no Switch 1 (hbmenu em title
override): o menu aparece com **CELL VIEW**, **MEMORY BUDGET** e **EXIT** e
tudo está renderizando. O diagnóstico de caminho ficou registrado em
`notes/10-poc-diag.md` (fase 0 vermelha = clear/present OK; fase 1 azul +
quadrado CCW = draw OK; fase 2 menu preto = quads CW descartados por culling).
Falta confirmar a navegação (D-Pad), a tela da célula (`A` em CELL VIEW), o
painel de memória e a saída com `+` para fechar a aceitação do PoC.
