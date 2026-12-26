# 08 — Harness de medições MEM-01..MEM-11 no Switch 1

- **Data:** 2026-12-23
- **Autor:** execute (worker do squad, tarefa `switch-medicoes-hw`)
- **Entradas:** `notes/04-orcamento-memoria.md` §2 (orçamento por subsistema)
  e §6 (experimentos MEM-01..MEM-11), `notes/04-orcamento-memoria.md` §5
  (critérios térmicos/energia e sys-clk).
- **Escopo:** harness `.nro` de medição (`build-local/switch/medicoes`) que
  executa os experimentos MEM-01..MEM-11, grava `summary.csv`, `run.log` e
  um CSV cru por experimento, e compara os resultados com os critérios da §6
  e com o orçamento da §2. Sem acesso a USB/MTP e sem `consoleInit()`; a
  execução no hardware é do usuário (pendente).

## Status em uma linha

O harness compila como `.nro` AArch64 (NRO0/ASET/NACP/RomFS válidos, build
reprodutível) em `build-local/switch/medicoes/medicoes.nro`; o driver roda
os experimentos MEM-01..MEM-11 em ordem, escolhe rápido (`A`) ou completo
(`B`) no primeiro screen, mostra progresso no screen de status (via
`svcOutputDebugString`) e grava os CSVs em `sdmc:/switch/f4_medicoes/`.
A coleta dos experimentos no hardware Switch 1 continua **pendente de
hardware**, como o restante da aceitação de runtime deste projeto (sem
emulador/firmware/keys neste ambiente).

## Implementação

Arquivos novos em `build-local/switch/medicoes/`:

- `Makefile` — target `medicoes` (devkitA64 + libnx + deko3d + liblz4,
  libzstd, libopus); compila os shaders `ui_vsh.glsl`/`ui_fsh.glsl` para
  RomFS (`romfs/shaders/ui_vsh.dksh`, `ui_fsh.dksh`).
- `source/main.cpp` — driver: `romfsInit()`, `med::platformInit()`,
  `csvInit()`, `med::dashInit()` (dashboard deko3d com swapchain 2 imagens
  1280×720 RGBA8, shaders do RomFS), seletor de modo (`A` quick, `B` full,
  `+` sai), detecção do `CoreBudget` (`svcGetInfo(InfoType_CoreMask)`),
  execução dos experimentos na ordem MEM-01..MEM-11, `dashWaitExit()` e
  teardown (`csvShutdown()`, `dashShutdown()`, `platformShutdown()`,
  `romfsExit()`).
- `source/med_common.h/.cpp` — CSV (`summary.csv`) e log (`run.log`),
  redirecionamento stdout/stderr para nxlink no Switch, montagem de
  `sdmc:/switch/f4_medicoes` (`fsdevMountSdmc`), `logLine`,
  `progressUpdate`/callback de progresso.
- `source/med_mem.h/.cpp` — MEM-01 (teto de RAM via `svcGetInfo`).
- `source/mem_arena.h/.cpp` + `arena.h` — `MemTracker`/`pocReserveGpuArenas`
  (mesmo caminho do PoC, 11 arenas da coluna PoC da §2).
- `source/med_mem02.h/.cpp` — MEM-02 (watermark por subsistema).
- `source/med_sd.h/.cpp` — MEM-03 (throughput SD com `fsOpenSdCardFileSystem`).
- `source/med_decode.h/.cpp` — MEM-04 (LZ4, zstd Nível 3/10, Opus).
- `source/med_render.h/.cpp` — MEM-05 (tamanhos de layout BC7) e
  `runMem06Frame` (frame time via `dashBenchFrame`).
- `source/med_bw.h/.cpp` — MEM-06, lado CPU (read/write/copy com 1..N
  workers).
- `source/med_jobs.h/.cpp` — MEM-07 (job system: hash/arena, 1..N).
- `source/med_thermal.h/.cpp` — MEM-08 (ts/pcv/psm/apm, série CSV).
- `source/med_stress.h/.cpp` — MEM-09 (estresse de RAM via job system).
- `source/med_stream.h/.cpp` — MEM-10 (hitch de streaming sintético:
  swaps de célula de 4 MiB, blocos LZ4 de 512 KiB).
- `source/med_tex.h/.cpp` — MEM-11 (layouts deka3d BC7 vs ASTC_8x8).
- `source/job_system.h/.cpp`, `source/mem_arena.h/.cpp`,
  `source/ui.h/.cpp`, `source/arena.h` — job system (threading foundation)
  e UI geometrica (dashboard de status).
- `host-out/` — saídas da validação host (ver seção "Validação host").

Compartilhados com o PoC (mesma unidade `mem_arena.cpp`/`job_system.cpp`):
o harness não modifica o clone `f4_decomp/`; os fontes ficam fora dele.

## Como construir

```bash
source notes/env.sh
make -C build-local/switch/medicoes -j$(nproc)
```

Artefatos (hash de referência, build reproduzível — dois builds limpos
deram os mesmos hashes):

- `build-local/switch/medicoes/medicoes.nro` — 1.173.216 B,
  sha256 `d965d71f4abf881e999e0b61a54eab137e893eb750feec33c3921696dff8e70b`
- `build-local/switch/medicoes/medicoes.elf` — 11.848.648 B,
  sha256 `6ded318a54bf52af78ad8899f9cfa537fb7db21f84479b6a68551360feea9ff3`
- `build-local/switch/medicoes/medicoes.nacp` — 16.384 B
- `build-local/switch/medicoes/romfs/shaders/` — `ui_vsh.dksh`,
  `ui_fsh.dksh` (embutidos no RomFS)

Inspecção (`tools/inspect_nro.py`): NRO0/ASET/NACP/RomFS válidos; shaders
do RomFS.

## Driver

Ordem dos experimentos: MEM-01, MEM-02, MEM-03, MEM-04, MEM-05,
MEM-06 (bandwidth CPU depois frame time), MEM-07, MEM-08, MEM-09, MEM-10,
MEM-11.

- Primeiro screen (seleção de modo): `A` = quick, `B` = full, `+` = sair.
  Quick: MEM-03 5 s, MEM-08 20 s, MEM-09 10 s, menos repetições nos
  benchmarks. Full: MEM-03 60 s, MEM-08 30 min, MEM-09 1 h, 3 repetições
  nos benchmarks de decode/job.
- Durante o run, o progress callback redesenenha o screen de status
  (`dashStatus`) com a linha de progresso; `+` sai.
- Todas as linhas de diagnóstico saem por `svcOutputDebugString` (nxlink,
  quando houver host) e são coletadas em `run.log`.

## Experimentos (ID, implementação, critério §6, saída)

| ID | Experimento | Implementação | Critério (§6) | Saída |
|---|---|---|---|---|
| MEM-01 | Teto de memória do processo | `svcGetInfo(InfoType_TotalMemorySize/UsedMemorySize)` + alocação em blocos de 16 MiB (toca páginas) até falhar | total ≥ 3.100 MiB | `mem01_ram.csv` (+ linhas no `summary.csv`) |
| MEM-02 | Watermark por subsistema | `MemTracker`/`pocReserveGpuArenas` (11 arenas, orçamento da §2 PoC) com alocação de framebuffers/cod/vtx/cmd | pico por arena ≤ orçamento; total ≤ 896 MiB; 0 rejeições | `mem02_arenas.csv` |
| MEM-03 | Throughput do cartão SD | `fsOpenSdCardFileSystem`, arquivo temporário de 32 MiB, blocos de 1 MiB, duração 5 s (quick) / 60 s (full) | ≥ 30 MB/s sustentado; p99 < 50 ms | `mem03_sd.csv` |
| MEM-04 | Decode LZ4/zstd/Opus | microbench, bloco de 256 KiB; Opus 48 kHz stereo 64 kbps | LZ4 ≥ 200 MB/s; zstd ≥ 50 MB/s; Opus ≥ 1× realtime | `mem04_decode.csv` |
| MEM-05 | Mip cutoff de texturas | layouts deka3d BC7 1024×1024: 11 níveis vs corte em 128×128 (4 níveis) | economia ≥ 25%; PSNR/SSIM/visual SKIP (exige texturas reais) | `mem05_mip.csv` |
| MEM-06 | Frame time e banda | `runMem06Bandwidth` (read/write/copy, 1..N workers) + `runMem06Frame` (`dashBenchFrame`) | p99 ≤ 33,3 ms (30 fps); modelo de tráfego vs 25,6 GB/s teóricos | `mem06_bw.csv`, `mem06_frames.csv` |
| MEM-07 | Escalabilidade do job system | job system (hash 512 MiB / arena 512 MiB write+read), 1..N | speedup ≥ 2,5× com 3 workers; checksum idênticos; pinos | `mem07_jobs.csv` |
| MEM-08 | Térmico/energia por perfil | `tsGetTemperatureMilliC`, `pcvGetClockRate`, `psmGetBatteryChargePercentage`/`ChargerType`, `apmGetPerformanceMode`; 20 s (quick) / 30 min (full) | SoC ≤ 70 °C (carregando) / ≤ 65 °C (handheld); estabilidade dos clocks vs sys-clk `context.csv` | `mem08_thermal.csv` |
| MEM-09 | Estabilidade de memória | stress de escrita+verificação via job system: 256 MiB (10 s) / 1 GiB (1 h) | 0 erros/crashes | `mem09_stress.csv` |
| MEM-10 | Hitch de streaming | modelo sintético: 8 blocos LZ4 de 512 KiB (metade incompressible), swap de célula de 4 MiB lido do SD | p99.9 ≤ 50 ms; max ≤ 100 ms | `mem10_stream.csv` |
| MEM-11 | Qualidade ASTC vs BCn | layouts deka3d `RGBA_BC7` vs `RGBA_ASTC_8x8`, 256×256 | Δ < 1 dB ou SSIM > 0,98; transcode/PSNR/SSIM SKIP (exige texturas reais, passo offline) | `mem11_astc_bc7.csv` |

Itens que exigem assets reais ou passo offline (e por isso ficam
`SKIP` no `summary.csv`): qualidade visual da MEM-05
(`visual_quality_delta`), PSNR/SSIM e tempo de transcode da MEM-11
(`psnr_db`, `ssim`, `transcode_ms`). Na host esses experimentos são
`SKIP` por não existir deka3d; no Switch eles registram os tamanhos de
layout.

## Saídas

No hardware (e no host com `MED_OUT_DIR`), o diretório de saída é
`sdmc:/switch/f4_medicoes` no Switch (criado pelo harness) ou
`$MED_OUT_DIR` (default `medicoes-out`) no host.

- `summary.csv` — uma linha por métrica:
  `experiment,metric,value,unit,target,op,status,detail`
  (status: `PASS`/`FAIL`/`INFO`/`SKIP`).
- `run.log` — uma linha por `logLine`.
- CSV cru por experimento: `mem01_ram.csv`, `mem02_arenas.csv`,
  `mem03_sd.csv`, `mem04_decode.csv`, `mem05_mip.csv`, `mem06_bw.csv`,
  `mem06_frames.csv`, `mem07_jobs.csv`, `mem08_thermal.csv`,
  `mem09_stress.csv`, `mem10_stream.csv`, `mem11_astc_bc7.csv`.

## Como instalar e rodar no hardware (manual do usuário)

1. Copiar `build-local/switch/medicoes/medicoes.nro` para `/switch/` no
   SD (mesmo passo do `notes/03-switch-toolchain.md`).
2. Abrir o hbmenu (Álbum segurando R) e iniciar o app
   `f4_decomp Switch Measurements`.
3. No primeiro screen, escolher `A` (quick) ou `B` (full); `+` sai.
4. Os experimentos rodam; o progress redesenha o screen de status.
5. Pressionar `+` no screen de status encerra (`dashWaitExit`).
6. Os CSVs aparecem em `/switch/f4_medicoes/` no SD (via sdmc):
   `summary.csv`, `run.log` e os CSVs por experimento acima.
7. Não usar USB/MTP; o harness não chama `consoleInit()` nem `nxlinkStdio()`
   (o terminal nxlink pode ficar vazio; o log vai para `svcOutputDebugString`
   e para os arquivos).

A execução no console (e as observações por item) são do usuário; não
registradas aqui.

## Critérios de comparação com o orçamento

- **MEM-02 vs §2:** cada arena do PoC (coluna "PoC") com pico ≤ orçamento;
  total de pico ≤ 896 MiB; 0 rejeições (reserva rejeita explicitamente
  acima do orçamento).
- Os demais experimentos medem plataforma/performance (RAM, SD, decode,
  frame time, job system, térmico) e não consomem as linhas de orçamento;
  a validação conjunta do orçamento continua no PoC (`notes/08-mem-arenas-poc.md`)
  e no harness MEM-02.

## Validação host

Os mesmos fontes compilam para host (g++, `-std=gnu++17 -fno-exceptions
-fno-rtti -pthread`, includes de `libnx` e `portlibs/switch`), linkando
`-llz4 -lzstd -lopus`; rodando com `MED_OUT_DIR=<dir>` produz `summary.csv`,
`run.log` e CSVs. Resultados (host-out copiado em `build-local/switch/medicoes/host-out/`):

- MEM-02: 11 arenas, pico total 11.16 MiB ≤ 896 MiB, WITHIN_BUDGET,
  0 rejeições.
- MEM-04: LZ4 7.244 MB/s (≥ 200), zstd Nível 3 12.889 MB/s (≥ 50),
  zstd Nível 10 11.378 MB/s, Opus 463,8× realtime (≥ 1).
- MEM-07: speedup 2.76× (hash) / 2.92× (arena) com 3 workers (≥ 2,5);
  checksums e pinos OK.
- MEM-09: 0 erros em 397 rounds (10 s, 256 MiB).
- MEM-01/03/05/06-frame/08/10/11: SKIP no host (APIs exclusivas do
  Switch: `svcGetInfo`, SD fs, ts/pcv/psm, deko3d).

## Regras de repositório

O clone `f4_decomp/` não foi modificado (nenhum `.o`/`.log` dentro dele);
nada de dados do jogo foi baixado, copiado ou versionado. Como o trabalho
está fora do clone, **não há revisão de mantenedor do f4_decomp a
solicitar**.
