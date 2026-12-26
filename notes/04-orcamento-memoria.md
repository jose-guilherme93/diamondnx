# 04 — Orçamento de memória, compressão, overclock e desempenho (Nintendo Switch 1)

- **Data:** 2026-12-23
- **Autor:** analista (worker do squad)
- **Entradas:** `notes/01-inventario.md` (inventário do f4_decomp), `notes/02-build-arm64.md`, `notes/03-switch-toolchain.md`, fatos do squad (modo aplicação ~3,2 GB, 3 núcleos, prioridade de 4 núcleos).
- **Alvo:** Fallout 4 PC 1.10.163 (f4_decomp) → Switch 1 via homebrew, modo aplicação por forwarder NSP, devkitA64 + libnx + deko3d.
- **Escopo do 1º marco:** PoC (menu + 1 célula).
- **Regras:** o clone `f4_decomp/` não foi modificado; este documento está em `notes/` (fora do clone), então nenhuma revisão de mantenedor do f4_decomp é necessária. Nenhum dado do jogo foi baixado, copiado ou versionado.

> **Como ler os números.** `[M]` = medido neste projeto ou citado de fonte externa (ver §8); `[E]` = estimativa de engenharia, a ser confirmada pelos experimentos da §6. O orçamento é um **modelo**, não uma medição do jogo: o censo real de assets depende da cópia do jogo na máquina do usuário e de decisão do owner (nada de dados do jogo entra neste repositório).

---

## 0. Resumo executivo

1. **Envelope:** modo aplicação dá ~3,2 GB de RAM ao processo `[M]`. Reservando 300 MB de margem, o **orçamento de planejamento é 2.900 MB**. A tabela da §2 soma **2.896 MB** (port completo) e **896 MB** (PoC menu + 1 célula).
2. **O limite real é banda, não capacidade.** O Tegra X1 entrega 25,6 GB/s teóricos compartilhados entre CPU e GPU `[M]`; a CPU satura abaixo de 8 GB/s com 2–3 núcleos `[M]`. Em 30 fps o orçamento é ~853 MB/frame; em 60 fps, ~427 MB/frame. Texturas precisam ficar comprimidas (BCn/ASTC decodificados na GPU) para não estourar a banda.
3. **Boa notícia de formatos:** o deko3d 0.5.0 do toolchain local expõe BC1, BC2, BC3, BC4, BC5, BC6H e BC7, ASTC 4×4–12×12 (com variantes sRGB) e ETC2 `[M]`. As texturas DDS do Fallout 4 são BC1/BC3/BC4/BC5/BC6H/BC7 `[M]` → **carregam direto, sem transcodificação**, e continuam comprimidas na memória.
4. **PoC não é limitado por memória:** 896 MB de alvo deixam ~2 GB de folga. O PoC serve para provar função e instrumentar; o orçamento de 2,9 GB protege o port completo.
5. **Overclock alvo:** CPU 1785 MHz, GPU 768–921 MHz, MEM 1600 MHz são os **máximos da tabela oficial do sys-clk** `[M]`; GPU > 768 MHz exige o carregador oficial `[M]`. O risco é térmico/energético, não de silício. Critérios na §5.

---

## 1. Plataforma e envelope de recursos

### 1.1 Hardware relevante

| Item | Valor | Fonte |
|---|---|---|
| SoC | NVIDIA Tegra X1 (GM20B, Maxwell, 4× Cortex-A57 + 4× A53 não usados) | Chips and Cheese `[M]` |
| RAM total | 4 GB LPDDR4 | Chips and Cheese `[M]` |
| Banda de RAM | 25,6 GB/s teóricos @ 1600 MHz | Chips and Cheese `[M]` |
| Banda prática da CPU | < 8 GB/s; satura com 2–3 núcleos | Chips and Cheese `[M]` |
| Latência DRAM | ~250 ciclos | Chips and Cheese `[M]` |
| L2 CPU | 2 MB compartilhados (4 núcleos) | Chips and Cheese `[M]` |
| RAM no modo aplicação | **~3,2 GB** | fato do owner `[M]` |
| Núcleos de aplicação | **3** (4º núcleo depende de CFW) | fato do owner `[M]` |
| CPU oficial / máxima | **1020 / 1785 MHz** | sys-clk `[M]` |
| GPU oficial handheld | 307,2 e 384 MHz | sys-clk `[M]` |
| GPU oficial docked | 768 MHz | sys-clk `[M]` |
| GPU máxima (sys-clk) | **921 MHz** | sys-clk `[M]` |
| MEM oficial handheld / docked | 1331 / 1600 MHz | sys-clk `[M]` |

### 1.2 Memória unificada: orçamento e banda juntos

No Switch 1 não existe VRAM separada: texturas, framebuffers, geometria, áudio, código e heaps saem todos dos mesmos ~3,2 GB e da mesma banda LPDDR4. O deko3d aloca de pools/heaps do processo (o exemplo oficial usa `CMemPool`), então **cada MB residente de textura também custa banda** quando é lido pela GPU.

Consequências de projeto:

- Textura expandida para RGBA8 custa 4–8× mais memória **e** banda que BCn/ASTC. A regra é nunca expandir textura.
- Render target é bandwidth-hungry: 720p RGBA8 = 3,6 MB, mas ler+escrever várias vezes por frame custa centenas de MB/s. Preferir 1 passe de sombra, sem MSAA no PoC, HDR FP16 só se necessário.
- Cache de streaming e filas de trabalho da CPU competem com a GPU pela banda. Medir banda efetiva é tão importante quanto medir ocupação.

### 1.3 Banda por frame (referência)

| Taxa | Orçamento de banda/frame (25,6 GB/s) |
|---|---:|
| 30 fps | 853 MB/frame |
| 60 fps | 427 MB/frame |

Para comparação, um único framebuffer 720p RGBA8 com depth consome ~7 MB por frame de ida e volta; 10 passes a 30 fps já são ~2,1 GB/s. O orçamento de texturas/geometria precisa caber no restante.

---

## 2. Orçamento de RAM por subsistema

### 2.1 Tabela de orçamento

Duas colunas de meta: **port completo** (alvo de longo prazo) e **PoC** (menu + 1 célula). A coluna "Base" diz se o número é medido/citado (M) ou estimativa (E); as justificativas vêm logo abaixo.

| # | Subsistema | Port completo (MB) | PoC (MB) | Base |
|---|---|---:|---:|---|
| 1 | Texturas (pool BCn/ASTC com mip cutoff) | 960 | 160 | E |
| 2 | Render targets, framebuffers, sombras, command buffers | 64 | 32 | E |
| 3 | Geometria (meshes, BVH, LODs, materiais) | 320 | 64 | E |
| 4 | Animação (clips, poses, blend graph, Havok animation) | 96 | 32 | E |
| 5 | Áudio (Opus decode ring, mix, bancos) | 64 | 24 | E |
| 6 | Física/Havok (world, colisão, ragdolls, cloth) | 160 | 48 | E |
| 7 | UI/Scaleform (heaps GFx, SWFs, atlases) | 192 | 96 | E |
| 8 | Scripts/Papyrus (VM, instâncias, stacks) | 128 | 32 | E |
| 9 | Código + dados estáticos + heap geral + stacks | 448 | 256 | E/M |
| 10 | Cache de streaming (packs comprimidos + blocos decodificados) | 384 | 128 | E |
| 11 | Reserva dinâmica compartilhada (picos, fragmentação, shader cache) | 80 | 24 | E |
| | **Total** | **2.896** | **896** | |

**Envelope:** 3.200 MB disponíveis − 2.896 MB = 304 MB de margem livre no port completo (≈ 300 MB pedidos). PoC: 3.200 − 896 = 2.304 MB livres.

### 2.2 Justificativa de cada linha

1. **Texturas (960 MB) [E]** — maior consumidor. No PC em 1080p/high são vários GB; em 720p com mip cutoff e BCn médio ~6 bpp, 960 MB ≈ 1,3 Gtexel. É a linha que mais muda com o experimento de mip cutoff (MEM-05) e com o censo de assets.
2. **Render targets (64 MB) [E]** — 720p: cor RGBA8 3,6 MB ou FP16 7,4 MB, depth 3,6 MB, 2–3 buffers, sombra 2048² + buffers de comando/ring do deko3d. Em 1080p docked os alvos de cor dobram.
3. **Geometria (320 MB) [E]** — uma célula + personagens com BVH e 3–4 LODs. A fonte é float32; quantização (posição 16 bits, normal octaédrica) reduz 2–3×.
4. **Animação (96 MB) [E]** — skeletons, clipes, grafo de blend e animação Havok para os NPCs visíveis.
5. **Áudio (64 MB) [E]** — ring de decodificação Opus, mixers, metadados de banco; streams moram no cache de streaming.
6. **Física/Havok (160 MB) [E]** — mundo, colisão, ragdolls e cloth. O clone mostra 19.597 referências a `hkMemoryAllocator` e 8.988 a `hkMemoryRouter`; é um heap próprio e opaco até instrumentarmos o stub.
7. **UI/Scaleform (192 MB) [E]** — heaps GFx + SWFs + atlases. O menu do PoC é Scaleform e fica em tela o tempo todo; 96 MB no PoC é o mínimo a validar.
8. **Scripts/Papyrus (128 MB) [E]** — VM, instâncias de script, stacks e estado salvo.
9. **Código + heap (448 MB) [E/M]** — código: 39,7 MB de código x64 medido `[M]`, fator ~1,3 para AArch64 → ~52 MB, arredondado para 64 MB; dados estáticos ~96 MB; heap geral 256 MB; stacks/guardas ~32 MB. Referência do toolchain: `deko3d_basic.elf` tem 238.634 B de text + 14.768 B de data + 35.776 B de bss `[M]`.
10. **Cache de streaming (384 MB) [E]** — packs comprimidos + janela de blocos decodificados. A 64 MB/s de SD `[E]` e ~1,5× de LZ4, dá poucos segundos de stream; o suficiente para streaming por proximidade com prefetch.
11. **Reserva dinâmica (80 MB) [E]** — picos (carregamento de célula, troca de menu), fragmentação e cache de shaders.

**Meta do PoC:** ~896 MB, com folga deliberada. O PoC deve instrumentar watermarks (§6) para substituir as estimativas `[E]` por medições `[M]` antes de apertar o orçamento.

---

## 3. Plano de compressão agressiva

### 3.1 O que o jogo usa hoje (medido no clone)

| Camada | Evidência no f4_decomp | Consequência para o port |
|---|---|---|
| Texturas | `DXGI_FORMAT_*` BC1/BC2/BC3/BC4/BC5/BC6H/BC7 (565 ocorrências `BC[1-7]_`), DDS 348 `[M]` | BCn é decodificado nativamente pelo deko3d `[M]`; nenhuma expansão é necessária |
| Arquivos | zlib (`inflateInit`/`deflateInit` ~380 cada), `BSResource` 10.459 refs `[M]` | packs do FO4 são zlib; trocar por LZ4 (quente) / zstd (frio) reduz CPU |
| Áudio | XAudio2, `XMA2WAVEFORMATEX`/`XMA2` (XMA2 refs 13, WAVEFORMATEX 244) `[M]` | transcodificar para Opus sob demanda |
| UI | Scaleform GFx, `ScaleformHeap` 295 refs `[M]` | heaps GFx instrumentáveis |
| Física | Havok, `hkMemoryAllocator`/`hkMemoryRouter` `[M]` | heap Havok próprio |

### 3.2 Formatos disponíveis no deko3d local (fato)

O header `deko3d.h` do toolchain instalado expõe `[M]`:

- **BCn:** `RGBA_BC1`, `RGBA_BC2`, `RGBA_BC3`, `R_BC4`, `RG_BC5`, `RGBA_BC6H`, `RGBA_BC7` (+ variantes sRGB);
- **ASTC:** `RGBA_ASTC_4x4` … `RGBA_ASTC_12x12` (+ sRGB);
- **ETC2** e formatos sem compressão (RGBA8, Z16, Z24S8, ZF32…).

Isso cobre 100% dos formatos de textura do FO4 listados no inventário. A escolha padrão é **manter BCn** (custo zero de CPU, GPU decodifica); **ASTC** entra como opção de espaço onde a qualidade justificar.

### 3.3 Técnicas, priorizadas por impacto × custo de CPU

`Ganho` e `Custo` são estimativas `[E]`; a prioridade P0–P3 é a ordem de implementação.

| # | Técnica | Ganho de memória [E] | Custo CPU em runtime [E] | Custo de implementação | Prioridade |
|---|---|---|---|---|---|
| T1 | Manter texturas BCn comprimidas no deko3d (nunca expandir) | 4–8× vs RGBA8 | ~0 (GPU decodifica) | baixo | **P0** |
| T2 | Mip cutoff: carregar só mips necessárias para 720p | 25–50% do pool de texturas | baixo | baixo | **P0** |
| T3 | Streaming do SD com cache LRU + blocos LZ4 | evita residente total (GBs) | baixo–médio (decode) | médio | **P0** |
| T4 | Pools/arenas fixas por subsistema (sem fragmentação) | 10–20% do heap | ~0 | médio | **P0** |
| T5 | Quantização de geometria (16-bit, normal octaédrica) | 2–3× na geometria | baixo (decode) | médio | **P1** |
| T6 | LOD + redução de polígonos offline | 30–60% da geometria | baixo | médio | **P1** |
| T7 | ASTC para texturas grandes (6×6/8×8) | 10–45% vs BC7/BC5 | ~0 | médio (offline) | **P1** |
| T8 | Render targets enxutos: 720p, sem MSAA, depth 24 | ~40 MB | ~0 | baixo | **P1** |
| T9 | Áudio Opus sob demanda (XMA2 → Opus offline) | bancos de áudio residentes | médio (decode) | médio | **P2** |
| T10 | zstd para packs frios, LZ4 para quentes | 20–40% de espaço | médio (decode) | baixo | **P2** |
| T11 | Compartilhar atlases de UI e carregar SWFs sob demanda | dezenas de MB | baixo | médio | **P2** |
| T12 | Papyrus/scripts sob demanda | dezenas de MB | baixo | médio | **P3** |

### 3.4 Detalhamento

**Texturas (T1, T2, T7).** Carregar o DDS BCn direto no pool do deko3d com `DkImageFormat` correspondente. Mip cutoff: para 720p, uma textura 4K só precisa das mips até ~1024² quando o objeto nunca chega perto da câmera; um heurístico por tamanho projetado (texel: pixel ≤ 1) evita mips inúteis. ASTC entra depois do censo, priorizando conjuntos grandes onde BC7 (8 bpp) pode virar ASTC 6×6 (3,56 bpp) com perda controlada.

**Geometria (T5, T6).** Posição 16-bit normalizada dentro do bounds do modelo, normal/ tangent octaédrica 8 ou 16 bits, UV 16 bits, índices 16 bits quando < 65.536 vértices por mesh. LOD0–3 offline, com BVH por LOD. Armazenamento em zstd; em runtime só o LOD carregado fica residente.

**Áudio (T9).** Transcodificar XMA2 → Opus offline (48 kHz, estéreo 64–96 kbps; 5.1 quando o Switch usar 6 canais), com decode ring pequeno e bancos lidos do SD. Opus decodifica muito mais rápido que tempo real no A57 `[E]`; medir no hardware junto de MEM-04.

**Packs e streaming (T3, T10).** Formato próprio: índice por arquivo + blocos de 256 KiB–1 MiB. LZ4 para o que é lido em gameplay (decode rápido), zstd nível 10–19 para o que é frio/distribuição (mais espaço). Como a fonte é o SD (~30–90 MB/s `[E]`), a descompressão não deve ser o gargalo; LZ4 deixa folga mesmo em 1 núcleo. Nunca descomprimir para RGBA: descomprimir só blocos de geometria/áudio/dados.

**Heap (T4).** Arenas por subsistema com orçamento fixo, pools homogêneos (ex.: blocos de 64 KiB para texturas), rings para streaming e threads, contadores de pico por arena em builds de instrumentação. Regra: falha explícita ao estourar o orçamento (não degradar silenciosamente).

---

## 4. O que dá para medir agora vs no hardware

| Medição | Agora (PC Linux, sem Switch) | No Switch 1 |
|---|---|---|
| Tamanho de código/dados AArch64 do PoC | sim: `aarch64-none-elf-size`, `nm --size-sort` no `.elf` `[M]` | confirmação |
| Throughput de LZ4/zstd/Opus | sim, mas em x86: só ordem de grandeza, não representativo do A57 | **sim** (obrigatório) |
| Banda de memória efetiva | não (Tegra específico) | sim: contadores + tempo de frame |
| Teto real de RAM do processo | não | sim: `svcGetInfo(InfoType_TotalMemorySize/UsedMemorySize)` `[M]` |
| Clocks reais aplicados | não | sim: `pcvGetClockRate(PcvModule_CpuBus/GPU)` + `sys-clk context.csv` `[M]` |
| Throughput do SD | não | sim: leitura sequencial via `fsOpenSdCardFileSystem` `[M]` |
| Temperatura/throttle | não | sim: `tsGetTemperatureMilliC` `[M]` + CSV do sys-clk |
| Watermark por subsistema | não | sim, depois de instrumentar o PoC |
| Censo de assets do jogo | na máquina do usuário, se o owner autorizar; só agregados numéricos aqui | não |

O que já se sabe do toolchain `[M]`: binários Switch do spike são pequenos (`hello` 119.594 B de text, `cxx_smoke` 113.983 B, `deko3d_basic` 238.634 B de text), então o código do port (dezenas de MB) domina o segmento de código.

---

## 5. Perfil de overclock (sys-clk) e limites

### 5.1 Frequências alvo

A tabela do sys-clk `[M]` tem exatamente estes valores máximos: **CPU 1785 MHz** (boost), **GPU 921 MHz**, **MEM 1600 MHz** (docked/boost). Todos são pontos oficiais da tabela do Tegra X1/console, não overvolt exótico; o perfil alvo é "máximo da tabela" e o risco é térmico/energético.

| Perfil | CPU | GPU | MEM | Observações |
|---|---:|---:|---:|---|
| Portátil conservador | 1020 | 307/384 | 1331 | clocks oficiais; bateria longa |
| Portátil OC | 1428–1785 | 460 (teto sys-clk) | 1600 | GPU capada em 460 MHz no modo handheld `[M]` |
| Carregando (oficial) | 1785 | 768–921 | 1600 | GPU > 768 exige o carregador oficial `[M]` |
| **Docked OC (alvo)** | **1785** | **768–921** | **1600** | dock com alimentação e ventoinha |

Sem o 4º núcleo liberado, o CPU OC ajuda mais (job system 4 núcleos é prioridade do owner, mas o PoC roda em 3). O ganho de CPU de 1020→1785 é +75% teórico; GPU 768→921 é +20%; a RAM já roda a 1600 no dock, então não há ganho de banda por "OC de RAM" no dock — apenas garantia de não cair para 1331.

### 5.2 Limites térmicos e de energia (critérios propostos)

- **Temperatura do SoC:** ≤ 70 °C no dock e ≤ 65 °C no portátil em regime sustentado (30 min). São critérios de engenharia a calibrar no hardware, não valores medidos do console.
- **Bateria:** ≤ 45 °C durante carga; não carregar+OC máximo no portátil por períodos longos.
- **Energia:** no dock há alimentação externa; no portátil, a bateria limita. Estimativa grosseira: CPU 1785 + GPU 921 + MEM 1600 podem chegar a ~12–18 W de SoC `[E]`, contra uma bateria de ~16 Wh `[E]` → menos de 1,5 h; o perfil portátil OC deve ser usado por curtos períodos ou com clocks menores.
- **Sem throttle:** os clocks aplicados devem permanecer nos valores pedidos ≥ 95% das amostras do `sys-clk context.csv` `[M]`.

### 5.3 Critério de estabilidade (aceitação do perfil OC)

1. 30 min de carga combinada (CPU + GPU + memória) no perfil alvo sem crash, artefato visual, glitch de áudio ou queda de clock por throttle;
2. 3 boots a frio seguidos repetindo a carga;
3. 2 h de gameplay do PoC (menu + 1 célula) sem instabilidade;
4. temperatura do SoC estabilizada dentro dos limites acima e bateria dentro do limite;
5. teste de estresse de memória a MEM 1600 sem erros (o Switch não tem ECC);
6. registro em CSV (clocks, temperatura, potência, frame time) anexado como evidência.

### 5.4 Configuração sys-clk (chaves documentadas)

O `config.ini` em `/config/sys-clk/config.ini` usa por título `[M]`:

```ini
[<title-id-do-forwarder>]
docked_cpu=1785
docked_gpu=921
docked_mem=1600
handheld_cpu=1428
handheld_gpu=460
handheld_mem=1331
handheld_charging_official_cpu=1785
handheld_charging_official_gpu=921
handheld_charging_official_mem=1600
[values]
temp_log_interval_ms=1000
freq_log_interval_ms=1000
power_log_interval_ms=1000
csv_write_interval_ms=1000
```

O `title-id` do forwarder NSP só existe depois de empacotá-lo. As chaves de log em `[values]` habilitam o `context.csv` (clocks, temperaturas e potência) usado como evidência dos experimentos.

---

## 6. Experimentos de medição para o primeiro build no Switch

Cada experimento tem ID, ferramenta, métrica e critério de aceite. Rodam no PoC do 1º marco; os resultados substituem as estimativas `[E]` do orçamento.

| ID | Experimento | Ferramenta/API | Métrica | Critério de aceite |
|---|---|---|---|---|
| MEM-01 | Teto de memória do processo | `svcGetInfo(InfoType_TotalMemorySize/UsedMemorySize)` + alocação até falhar | MB disponíveis | ≥ 3.100 MB |
| MEM-02 | Watermark por subsistema | contadores nos alocadores/arenas do PoC | pico por arena por 10 min | cada arena ≤ orçamento da §2 |
| MEM-03 | Throughput do cartão SD | `fsOpenSdCardFileSystem` + blocos de 1 MiB por 60 s | MB/s sustentado, p99 de latência | ≥ 30 MB/s, p99 < 50 ms |
| MEM-04 | Decode LZ4 e zstd no A57 | microbench com blocos de 256 KiB | MB/s por núcleo | LZ4 ≥ 200 MB/s; zstd ≥ 50 MB/s (calibrar) |
| MEM-05 | Mip cutoff de texturas | carregar a mesma célula com 2 presets de mip | MB de textura, tempo de frame, qualidade visual | ≥ 25% de economia sem diferença visível |
| MEM-06 | Frame time e banda | timestamps do deko3d + contadores de banda | ms/frame, GB/s efetivos | 33,3 ms (30 fps) no PoC; 16,6 ms desejável |
| MEM-07 | Escalabilidade do job system | 1/2/3/4 threads sintéticos | speedup | ≥ 2,5× com 3 threads; 4º núcleo a validar |
| MEM-08 | Térmico/energia por perfil | `tsGetTemperatureMilliC` + `context.csv` do sys-clk por 30 min | °C, clocks, potência, % de bateria | §5.2–5.3 |
| MEM-09 | Estabilidade de memória | estresse de RAM a MEM 1600 por 1 h | erros/crashes | 0 erros |
| MEM-10 | Hitch de streaming | voo/teleporte entre células, log de frames | p99.9 e pior frame | 0 frame > 100 ms; p99.9 < 50 ms |
| MEM-11 | Qualidade ASTC vs BCn | PSNR/SSIM offline + tempo de transcode | dB, SSIM, minutos | Δ < 1 dB ou SSIM > 0,98 |

Sugestão de ordem: MEM-01, MEM-03, MEM-08 primeiro (caracterizam a plataforma), depois MEM-02/05/06/07 com o PoC funcional, e MEM-04/09/10/11 quando o streaming e os packs existirem.

---

## 7. Riscos e decisões pendentes

| Risco | Impacto | Mitigação |
|---|---|---|
| Banda de RAM saturada antes da capacidade | frame time alto mesmo com RAM sobrando | BCn/ASTC sempre, mip cutoff, LOD, medir banda (MEM-06) |
| Heap Havok/Scaleform opaco | orçamento das linhas 6–7 incerto | instrumentar alocadores dos stubs; validar no PoC |
| Assets do jogo não podem ser analisados neste repo | orçamento de texturas/áudio vira estimativa | censo agregado na máquina do usuário, se o owner autorizar |
| OC térmico no portátil | throttling, bateria curta | perfil docked como alvo; portátil conservador (§5) |
| 4º núcleo depende de CFW | escalabilidade do job system | dimensionar por núcleos disponíveis (prioridade do owner) |
| Sem ECC na RAM | corrupção silenciosa sob OC | MEM-09 e limite ao relógio oficial 1600 |

**Decisões para o owner:** (a) autorizar o censo de assets na máquina do usuário (só números agregados entram em `notes/`); (b) resolução/fps alvo do PoC (sugestão 720p30 piso, 720p60 meta); (c) perfil OC padrão do PoC (conservador ou máximo docked); (d) se o pipeline ASTC entra já no PoC ou só depois.

---

## 8. Fontes

**Externas (consultadas em 2026-12-23):**

1. Chips and Cheese, *Cortex A57, Nintendo Switch's CPU*, 2023-12-12 — 4 GB LPDDR4, 25,6 GB/s teóricos, CPU < 8 GB/s saturando em 2–3 núcleos, A57 até 1,78 GHz, L2 2 MB, latência DRAM ~250 ciclos. https://chipsandcheese.com/p/cortex-a57-nintendo-switchs-cpu
2. retronx-team/sys-clk, README da branch `develop` — tabela de clocks (CPU 1785 máx/boost, GPU 921 máx, MEM 1600 máx/docked, 1331 handheld, 1020 oficial), caps (GPU handheld 460, charging 768 sem carregador oficial), chaves do `config.ini`, `context.csv`. https://github.com/retronx-team/sys-clk
3. Digital Foundry, *New performance mode boosts Switch mobile clocks by 25 per cent* (2017) — tabela de clocks undocked/docked e clocks de memória 1331,2/1600 MHz. https://digitalfoundry.net/articles/digitalfoundry-2017-new-performance-mode-boosts-handheld-switch-clocks-by-25-per-cent
4. TechSpot, *Overclocking the Switch can boost performance in Zelda: Tears of the Kingdom* — GPU 768 → 921 MHz como OC conhecido. https://www.techspot.com/news/98706-overclocking-switch-can-boost-performance-zelda-tears-kingdom.html

**Locais deste projeto:**

5. `notes/01-inventario.md` e clone `f4_decomp` (commit `ac7151ed`) — contagens de referências a BCn/DXGI, zlib, XMA2, BSResource, ScaleformHeap, hkMemory*, tamanho de código 39.707.018 B.
6. `notes/03-switch-toolchain.md` / `build-local/switch/*` — versões do toolchain (devkitA64 GCC 15.2.0, libnx 4.12.0, deko3d 0.5.0) e tamanhos de ELF (`aarch64-none-elf-size`).
7. Header local `tools-local/devkitpro/libnx/include/deko3d.h` — enum `DkImageFormat` (BC1–BC7, ASTC 4×4–12×12 sRGB, ETC2, Z16/Z24S8/ZF32).
8. Headers locais do libnx `switch/kernel/svc.h` (`InfoType_TotalMemorySize/UsedMemorySize`), `switch/services/pcv.h` (`pcvGetClockRate`), `switch/services/ts.h` (`tsGetTemperatureMilliC`), `switch/services/fs.h` (`fsOpenSdCardFileSystem`).
9. Fatos do squad (owner) — modo aplicação ~3,2 GB, 3 núcleos de aplicação, 4º núcleo com CFW, prioridade de fundação para 4 núcleos.
