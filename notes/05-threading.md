# 05 — Fundação de threading do port (job system + benchmark sintético)

- **Data:** 2026-12-23
- **Autor:** executor (worker do squad)
- **Alvo:** Nintendo Switch 1, homebrew (devkitA64 + libnx), C++17, x86/AArch64
- **Entradas:** `notes/03-switch-toolchain.md` (toolchain local),
  `notes/04-orcamento-memoria.md` (cotas e MEM-07), fatos do squad
  (3 núcleos em modo aplicação, 4º núcleo via enabler do CFW, prioridade
  de fundação para 4 núcleos).
- **Escopo:** fundação de threading do port + benchmark .nro; não altera
  `f4_decomp/` (clone somente leitura).

## Status em uma linha

O job system C++17 com pthreads/libnx, fila MPMC lock-free, workers
dimensionados em runtime (1–4) e benchmark de hash + arena de objetos
**compila para `.nro` AArch64** em `build-local/threading/threading_bench.nro`
e foi validado no host x86_64 (lógica, afinidade, escalabilidade). **A
execução no Switch 1 e a tabela de tempos reais ainda dependem do usuário
rodar o `.nro` no console**; a tabela abaixo é de resultados *esperados*,
não de medições no Tegra.

## Entregáveis e layout

```text
build-local/threading/
  Makefile                    # template libnx (devkitA64), C++17
  source/job_system.h/.cpp    # CoreBudget + JobSystem (pthreads, fila MPMC)
  source/arena.h              # FixedArena (bump allocator por tarefa)
  source/benchmark.h/.cpp     # workloads hash + arena de objetos
  source/main.cpp             # console libnx; host usa o mesmo main
  tests/selftest.cpp          # testes de estresse no host (não vai no .nro)
  threading_bench.nro         # ENTREGÁVEL: .nro 270.392 B
  threading_bench.elf         # ELF64 AArch64 PIE estático (3.275.840 B)
  threading_bench.nacp        # NACP 16.384 B
  threading_bench_host        # build de validação x86_64 (não é Switch)
  selftest_host               # build de testes x86_64
  host-run-3cores.log         # validação host com máscara 0x7 (3 núcleos)
  host-run-4cores.log         # validação host com máscara 0xf (4 núcleos)
  selftest-host-*.log         # testes de estresse (1/3/4 núcleos)
  build-switch.log            # build limpo do .nro
  inspect-nro.log             # inspeção estática NRO0/ASET/NACP
  sha256-run1.txt/run2.txt    # builds limpos reproduzíveis
notes/05-threading.md         # este documento
```

### Como compilar

```bash
cd /home/joseti/Projects/diamondnx
source notes/env.sh
make -C build-local/threading clean
make -C build-local/threading -j"$(nproc)"
```

Saída: `build-local/threading/threading_bench.nro` (270.392 B), `.elf`
(3.275.840 B) e `.nacp` (16.384 B). Dois builds limpos seguidos geram os
mesmos SHA-256 (`.nro` e `.elf`):

```text
743afb12534563709e541beecbf3febe888498f125eaa096bfee22b91903ebf2  threading_bench.nro
6ebcd3ac377406b539e1d82b0d4cf59eb2fe4f54b789f438a521568622e85d48  threading_bench.elf
df5647a3474c16cd3747a04e0b1d98d48801542a7f19425939e2f4367261ce6b  threading_bench.nacp
```

Opções: `-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE`,
`-std=gnu++17 -fno-exceptions -fno-rtti`, `-O2`, link `-lnx` (o
`pthread_create`/mutex/condvar do newlib vem de `libsysbase.a`, via
`switch.specs`; não foi preciso `-lpthread`). Inspeção estática do `.nro`:

```text
NRO magic: 0x304f524e  header size: 253952
  text off=0x0      size=192512
  ro   off=0x2f000  size=40960
  data off=0x39000  size=20480
  bss=16384
ASET at 0x3e000: icon=0, romfs=0, nacp em +0x38 (16.384 B)
NACP title: 'f4_decomp Switch threading bench'  author: 'f4_decomp port'
ELF: AArch64, static-pie linked, DYN, símbolos pthread_* e svc* presentes
```

## Arquitetura

### 1. Orçamento de núcleos em runtime (`CoreBudget`)

`detect_core_budget()` pergunta ao kernel quais núcleos o processo pode usar:

```cpp
u64 mask = 0;
svcGetInfo(&mask, InfoType_CoreMask, CUR_PROCESS_HANDLE, 0); // id0 = 0
```

- Máscara resultante é limitada aos 4 bits de núcleo do Tegra X1. Cada bit
  ligado vira um ID em `CoreBudget::ids[]`, em ordem crescente (0,1,2,3).
- **Modo aplicação normal:** `mask = 0x7` → 3 núcleos (IDs 0,1,2).
  **Com 4º core enabler:** `mask = 0xf` → 4 núcleos (IDs 0,1,2,3).
  Restrições diferentes (ex.: `0x3`, `0xe`) também funcionam, sem hardcode.
- Se `svcGetInfo` falhar ou devolver 0, o fallback é `0x7` (3 núcleos,
  `source=fallback` no cabeçalho do bench). O código nunca tenta usar o
  núcleo 3 fora da máscara permitida.
- `effective_worker_count(pedido, budget)`: `pedido <= 0` → todos os núcleos
  permitidos; qualquer valor é limitado a `[1, budget.count]` (portanto
  1–4, e no máximo 3 sem o enabler).
- O `pthread_create` do libnx/newlib já consulta `InfoType_CoreMask` e aplica
  a máscara do processo à thread nova (`svcSetThreadCoreMask(handle, -1,
  process_mask)` dentro de `__syscall_thread_create`). O `JobSystem` então
  **estreita** a máscara de cada worker para um único núcleo.

### 2. `JobSystem`: fila e workers

```cpp
JobSystem jobs(JobSystem::Config{/*workers=*/0, /*queue=*/4096, &budget});
jobs.parallel_for(256, task_fn, ctx);   // bloqueia até as 256 tarefas acabarem
jobs.submit(fn, arg, index);            // fire-and-forget
jobs.wait_idle();                       // espera todos os jobs (inclusive submit)
jobs.worker_info(i);                    // núcleo atribuído, pin_ok, máscara observada
```

- **Fila MPMC limitada e lock-free** (algoritmo de Vyukov): anel de células
  `Cell { atomic<size_t> seq; Job job; }` alinhadas a 64 B (64 B por célula),
  com `enqueue_pos`/`dequeue_pos` em cache lines separadas, `compare_exchange_weak`
  e `seq` em acquire/release. Capacidade arredondada para potência de 2
  (default 4096 → ~256 KiB). `Job` = `fn`, `arg`, `task_index`, `completion`.
- **Backpressure:** se a fila encher, o produtor acorda workers e cede a
  thread (`sched_yield`) até abrir vaga; não aloca memória no caminho quente.
- **Workers:** `pthread_create` com stack de 256 KiB (atributo
  `pthread_attr_setstacksize`; prioridade default do libnx newlib, 0x3B).
  Cada worker tem `worker_index` 0..N-1; `task_fn(arg, task_index,
  worker_index)` pode usar isso para scratch/arena por worker.
- **Dormir/acordar sem lost wakeup:** worker tenta `try_pop` lock-free; se
  vazio, pega `sleep_mutex`, **recheca a fila** e só então
  `pthread_cond_wait(&sleep_cond, &sleep_mutex)`. O produtor, depois de
  enfileirar o lote, pega `sleep_mutex` e faz `pthread_cond_broadcast`
  (uma notificação por lote, não por job). Como o worker recheca a fila
  segurando o mutex, um push concorrente não se perde entre o teste de
  vazio e o `wait`.
- **Conclusão:** `parallel_for` cria um `Completion { atomic<uint32_t>
  remaining }` no stack do chamador; cada job decrementa com
  `fetch_sub(acq_rel)` ao terminar; o chamador espera `remaining == 0`
  (`svcSleepThread(20 µs)` no Switch / `usleep(50)` no host), sem executar
  jobs. `in_flight_` rastreia `submit` e `wait_idle`; `shutdown()`/destrutor
  drena os jobs pendentes, marca `stopping_`, acorda e faz `pthread_join`.
- **Capacidade e custo:** fila 4096 ≈ 256 KiB; 4 workers × 256 KiB de stack =
  1 MiB; `JobSystem` não aloca por job. O benchmark soma ~64 MiB de buffers
  (32 MiB hash + 32 MiB arena) — dentro do envelope do PoC (896 MB) e do
  orçamento de 2.896 MB do port completo.

### 3. Afinidade e distribuição dos núcleos

- Worker `i` recebe `CoreBudget::ids[i]`: no Switch `0x7` → workers em
  0,1,2; `0xf` → 0,1,2,3. Com `w=1` usa o primeiro núcleo permitido, com
  `w=2` os dois primeiros, etc. (o benchmark varre `w = 1..budget.count`).
- No início da thread, antes de qualquer job, o worker chama:

```cpp
svcSetThreadCoreMask(threadGetCurHandle(), assigned_core, 1u << assigned_core);
// fallback, se preferir rejeitar o "ideal core": (handle, -1, 1u << assigned_core)
```

  O resultado é guardado em `pin_ok`; a partir daí cada job registra
  `svcGetCurrentProcessorNumber()` em `observed_mask`. `all_workers_pinned()`
  e `observed_core_mask()` são impressos pelo bench (`pin=ok obs=0,1,2`).
- **Main thread:** não é fixada; continua livre na máscara permitida. O
  benchmark usa `workers = N` (todos os núcleos) e a main **dorme** em
  `parallel_for` esperando o lote — por isso os N workers ficam 1:1 nos N
  núcleos sem oversubscription. O mesmo vale para fases do engine em que a
  main só coordena.
- **Se a main precisar trabalhar junto (ex.: submit de GPU/render):** use
  `workers = max(1, N - 1)` no `Config` (2 workers + main em 3 núcleos;
  3 workers + main em 4). Assim um núcleo fica reservado para a main e os
  outros para os workers fixados.
- Limite: workers não rodam no núcleo fora da máscara (ex.: sem o enabler,
  pedir 4 workers é limitado a 3; `pin=FAIL` só apareceria se o
  `svcSetThreadCoreMask` fosse recusado — nesse caso o worker continua na
  máscara herdada e `obs` mostra os núcleos reais).

### 4. Como o engine usa

- **Main thread (produtora/coordenadora):** por frame monta os lotes de jobs
  (atualização de componentes, animação, culling/visibilidade, física,
  decodificação de chunks) e chama `parallel_for` ou `submit`; quando o lote
  termina, emite os command buffers deko3d e apresenta. A main não deve
  bloquear em leitura de disco/rede; operações assíncronas vão para o
  serviço de IO ou para o pool.
- **Workers:** pool de 1–4 threads fixadas, tamanho default = núcleos
  permitidos. Granularidade alvo **~0,5–2 ms por tarefa** (o bench usa 256
  tarefas): muitas tarefas pequenas aumentam o custo de fila/atômico; poucas
  tarefas grandes causam desbalanceamento. Resultados devem ser escritos em
  slots por `task_index` (sem false sharing; alinhar contadores/estruturas
  quentes a 64 B). Scratch e arenas devem ser por worker (`worker_index`) ou
  por tarefa — nunca um `malloc`/arena compartilhada com lock no caminho
  quente.
- **IO/streaming:** um serviço de IO separado (thread própria ou `fs`
  assíncrono do libnx) lê blocos de 256 KiB–1 MiB do SD/cartão em buffers
  duplos e enfileira jobs de decode (LZ4 para gameplay, zstd para frio) e
  upload no `JobSystem`. Workers não bloqueiam em IO; o serviço de IO pode
  ficar bloqueado em `fsRead` sem consumir CPU. Se a thread de IO for
  CPU-pesada, conte-a no orçamento de núcleos (ex.: `workers = N - 1`).
  O SD entrega ~30–90 MB/s; decode LZ4 fica bem abaixo disso em um núcleo,
  então o gargalo esperado é banda de memória/CPU, não o barramento do SD.
- **Regra de ouro de submissão:** produtores (main, IO) podem chamar
  `submit`/`parallel_for` concorrentemente; **workers não devem enfileirar
  em `parallel_for`/`submit` enquanto a fila pode encher** (todos os workers
  poderiam bloquear em backpressure). Dependências entre jobs, prioridades
  e filas por worker ficam para a próxima fase (DAG/work-stealing).
- **Shim Win32/TLS:** o `f4_decomp` usa `CreateThread`,
  `SetThreadAffinityMask`, `CRITICAL_SECTION`, eventos e `__declspec(thread)`
  (ver `notes/01-inventario.md`). A camada de shim deve mapear isso para
  pthreads/atômicos do libnx; o `JobSystem` é a fundação nativa para o
  trabalho paralelo novo, sem depender do wrapper Win32. `_Interlocked*` →
  `std::atomic`; `__rdtsc` → `armGetSystemTick()`/contador do sistema.

## Benchmark sintético

### Cargas (fixas, independentes do nº de workers)

| Carga | Composição | Trabalho total | O que mede |
|---|---|---|---|
| `hash` | 256 tarefas × 128 KiB × 16 passes | 512 MiB lidos; `mix64` por palavra de 8 B | ler memória + cadeia de ALU dependente por núcleo |
| `arena` | 256 tarefas × 2048 objetos × 64 B × 8 passes | 256 MiB escritos + 256 MiB lidos = 512 MiB; `FixedArena` por tarefa | criar objetos em arena bump (sem lock/malloc), escrever e reler cache-line de 64 B |

- Buffer de hash: 32 MiB; memória de arena: 32 MiB; cada tarefa tem sua
  fatia fixa (hash 128 KiB; arena 128 KiB) e grava o resultado em
  `results[task_index]`; o checksum final é o combine ordenado dos 256
  resultados. Não há escrita compartilhada entre tarefas.
- `BenchObject` = 64 B exatos (posição/velocidade em Q16.16, id, flags,
  3×u64 payload, checksum); inteiros/fixed-point para checksum determinístico
  (sem variação de FPU). O `FixedArena` aloca alinhado, checa overflow e
  falha explícita (não usa `malloc` dentro da tarefa).
- Por configuração de workers: 1 *warm-up* não cronometrado de cada carga +
  **3 repetições cronometradas**; imprime a **mediana** em ms, o speedup
  relativo a `w=1`, a taxa em MiB/s (tráfego lógico) e `chk=OK/FAIL`. O
  checksum é comparado ao de `w=1` em todas as repetições; no fim imprime
  `consistency across workers: PASS/FAIL`.
- Tempo inclui dispatch + execução + join do lote (workers já criados; a
  criação das threads fica fora da região cronometrada). Timer no Switch:
  contador do sistema ARM (`armGetSystemTick`/`armGetSystemTickFreq`,
  normalmente 19,2 MHz), convertido por diferença para não estourar 64 bits.
  No host: `std::chrono::steady_clock`.

## Validação sem Switch (host x86_64)

> Estes números são de um **host x86_64**, servem só para validar o
> algoritmo, a fila, o pinning e o determinismo. **Não são previsão de ms
> no Tegra X1.**

Testes de estresse (`F4_CORES_MASK=0x1/0x7/0xf`, logs
`selftest-host-*.log`): 2000 tarefas com fila de capacidade 16 (força
backpressure), 120 ciclos idle→burst com `usleep(300)` (perda de wakeup),
2000 jobs assíncronos (`submit`+`wait_idle`) e dreno no destrutor.
Resultado: `SELFTEST PASS` nas três máscaras; pinning observado nos núcleos
permitidos; `tasks_run` soma 2000.

Resumo da saída real do bench no host com **3 núcleos**
(`F4_CORES_MASK=0x7`; log completo com MiB/s e `chk=OK` em
`host-run-3cores.log`):

```text
f4_decomp threading bench (HOST validation build, NOT Switch)
cores: mask=0x7 allowed=3 [0,1,2] source=env
hash:  256 tasks x 128 KiB x 16 passes = 512 MiB
arena: 256 tasks x 2048 objs x 64 B x 8 passes = 512 MiB
w=1 cores=0      hash 179.4 ms x1.00   arena 116.4 ms x1.00
w=2 cores=0,1    hash  95.9 ms x1.87   arena  62.4 ms x1.86
w=3 cores=0,1,2  hash  64.6 ms x2.78   arena  41.7 ms x2.79
checksums: hash=0x63b00757e3b07b41 arena=0x81da0575b495eb87
consistency across workers: PASS
```

Com **4 núcleos** (`F4_CORES_MASK=0xf`): speedups de 1,96×/1,93× (w=2),
2,92×/2,85× (w=3) e 3,89×/3,80× (w=4) para hash/arena, mesmo checksum e
`PASS`; `pin=ok`, `obs=0..3` em todos os blocos. Esses resultados mostram
que o custo da fila/atomic é desprezível frente às tarefas e que o
determinismo se mantém.

## Resultados esperados no Switch 1 (hipóteses de aceitação)

Como não houve execução no console neste ambiente, a tabela é **normalizada
pelo tempo de 1 worker medido no próprio Switch** (`T1_h` = mediana do hash
com `w=1`; `T1_a` = mediana da arena com `w=1`, no mesmo perfil de clock).
Tempo esperado ≈ `T1 / speedup`; eficiência = speedup / workers.

| Workers | Núcleos fixados | Ideal | Speedup hash esperado | Speedup arena esperado | Tempo hash / arena | Eficiência alvo |
|---:|---|---:|---|---|---|---|
| 1 | 0 | 1,00× | 1,00× (`T1_h`) | 1,00× (`T1_a`) | `T1_h` / `T1_a` | 100% (baseline) |
| 2 | 0,1 | 2,00× | 1,80–1,96× | 1,85–1,98× | `T1_h`/1,80–1,96 / `T1_a`/1,85–1,98 | 90–98% |
| 3 | 0,1,2 | 3,00× | 2,55–2,90× | 2,65–2,92× | `T1_h`/2,55–2,90 / `T1_a`/2,65–2,92 | 85–97% |
| 4† | 0,1,2,3 | 4,00× | 3,20–3,75× | 3,35–3,85× | `T1_h`/3,20–3,75 / `T1_a`/3,35–3,85 | 80–96% |

† `w=4` só aparece se o 4º core enabler fizer o kernel reportar
`mask=0xf` (`allowed=4`); sem ele o bench para em `w=3`. **Meta mínima de
aceitação:** com 3 workers, `speedup ≥ 2,5×` nas duas cargas (gate MEM-07
de `notes/04-orcamento-memoria.md`); com 4 workers, espera-se `≥ 3,2×`.
A faixa inferior reflete saturação de banda/latência DRAM do Tegra X1
(CPU satura abaixo de ~8 GB/s com 2–3 núcleos) e escalonamento do SO; a
superior, trabalho quase ideal. Exemplo ilustrativo: se `T1_h = 800 ms` e
`T1_a = 600 ms`, a expectativa é ~800/410–450/280–315/215–250 ms para hash
e ~600/305–325/205–225/155–180 ms para arena (w=1..4); os ms absolutos
dependem do clock de CPU (1020 MHz oficial vs 1785 MHz no sys-clk) e do
modo docked/handheld (MEM 1600 vs 1331 MHz).

### Como medir no hardware (passo a passo)

1. **Build** (com o toolchain local; sem `sudo`):
   ```bash
   cd /home/joseti/Projects/diamondnx
   source notes/env.sh
   make -C build-local/threading clean
   make -C build-local/threading -j"$(nproc)"
   ```
2. **Copiar** `build-local/threading/threading_bench.nro` para o SD em
   `/switch/` (ex.: `threading_bench.nro`). Iniciar pelo hbmenu (Álbum
   segurando R) ou pelo forwarder; use o **mesmo modo de execução** em todas
   as medições (modo aplicação via forwarder é o alvo do port).
3. **Sem o 4º core enabler** (ou com o patch desligado no boot): a tela deve
   mostrar `cores: mask=0x7 allowed=3 [0,1,2] source=svc` e blocos
   `w=1..3`. **Com o enabler ativo** (reinicie o console após ativar):
   `cores: mask=0xf allowed=4 [0,1,2,3] source=svc` e blocos `w=1..4`.
   Se aparecer `source=fallback`, o `svcGetInfo` falhou; se aparecer
   `allowed=3` mesmo com o enabler, o enabler não alterou o core mask do
   processo — registre a saída e avise o owner (o benchmark não tentará o
   núcleo 3 fora da máscara).
4. **Conferir cada bloco**: `pin=ok`; `obs=` deve listar os mesmos núcleos de
   `cores=` (ex.: `cores=0,1,2 pin=ok obs=0,1,2`); `chk=OK` nas duas linhas;
   no fim `consistency across workers: PASS` e
   `RESULT: PASS - press + to exit`. Só então pressione **+**.
   A tela atualiza o progresso após cada `w`; no perfil stock (CPU 1020 MHz)
   o total leva em torno de 10–20 s (bem menos no OC), então aguarde o
   `RESULT` antes de concluir que travou.
5. **Perfis de clock**: rode no perfil stock (CPU 1020 MHz, GPU 768 docked /
   384 handheld, MEM 1600 docked / 1331 handheld) e, se usar `sys-clk`,
   repita com o perfil alvo `CPU 1785 / GPU 768–921 / MEM 1600` (tabela de
   `notes/04-orcamento-memoria.md`). O benchmark é CPU-only: o clock de GPU
   não deve mudar os tempos, mas mantenha o mesmo perfil em todas as
   execuções. Confirme os clocks aplicados no overlay/`context.csv` do
   sys-clk e anote modo (docked/handheld), temperatura e carga da bateria.
   Evite rodar outros apps/homebrew em paralelo.
6. **Registro**: para cada perfil, copie a tela (foto/screenshot) ou digite
   as linhas `w=1..N` e os checksums em `notes/05-threading.md`. Repita pelo
   menos 3 execuções do `.nro` por perfil e use a mediana dos speedups.
   O esperado é que o speedup relativo fique estável entre clocks; os ms
   absolutos caem com o CPU OC (1020→1785 MHz ≈ 1,75× menos tempo, se não
   houver outro gargalo).
7. **Critérios de aceitação de hardware:** `.nro` inicia e encerra com `+`;
   `source=svc`; `pin=ok` e `obs` coerentes; `chk=OK` e `PASS` em todos os
   blocos; 3 núcleos ≥ 2,5× nas duas cargas; 4º núcleo medido com o enabler
   (esperado ≥ 3,2×). Se `w=3` ficar abaixo de 2,5×, repetir com bateria
   carregada/perfil de clock confirmado e registrar `obs`/`pin` para
   diagnosticar oversubscription ou throttle.

## Limitações e próximos passos

- **Sem execução em Switch real neste ambiente**: `.nro` verificado
  estaticamente (NRO0/ASET/NACP, ELF AArch64 PIE, símbolos pthread/svc) e
  lógica validada no host; a aceitação de runtime/hardware é do usuário.
- **Sem prioridades, dependências, cancelamento ou work-stealing**: fila FIFO
  única. Próxima fase natural: filas por worker/deque com roubo para tarefas
  muito curtas, prioridade para streaming crítico e DAG de dependências;
  enquanto isso, manter tarefas ≥ ~0,5 ms e submissão só de produtores
  (main/IO).
- **Sem ajuda da main durante o wait**: `parallel_for` só coordena; se a main
  for executar trabalho pesado, configurar `workers = N - 1`.
- **`pthread_cond`/`pthread_mutex` do newlib/libnx**: linkam e funcionam no
  host; o comportamento de preempção/condvar no kernel do Switch precisa ser
  confirmado no hardware. O fallback seria usar `threadCreate`/`CondVar` do
  libnx diretamente, mantendo a mesma fachada `JobSystem`.
- **4º núcleo**: depende do enabler reportar `mask=0xf`. O desenho não
  assume 4; com 3 o bench e o engine operam normalmente. O enabler do
  usuário precisa ser validado com este `.nro` (passo 3 acima).
- **Custo de memória do bench**: ~64 MiB de buffers + 4×256 KiB de stacks +
  ~256 KiB de fila; o job system do engine em si custa ~256 KiB + stacks
  (1 MiB com 4 workers), dentro do orçamento de `notes/04-orcamento-memoria.md`.
- **Determinismo**: o benchmark não compartilha dados mutáveis entre tarefas
  e valida checksum idêntico em 1..N workers; isso testa a fila/join, não
  elimina a necessidade de revisar cada sistema do port quanto a races.

## Reproduzir a validação no host

```bash
cd build-local/threading
g++ -std=gnu++17 -O2 -Wall -Wextra -pthread -Isource \
    source/main.cpp source/job_system.cpp source/benchmark.cpp \
    -o threading_bench_host
g++ -std=gnu++17 -O2 -Wall -Wextra -pthread -Isource \
    tests/selftest.cpp source/job_system.cpp -o selftest_host
F4_CORES_MASK=0x7 ./selftest_host 3
F4_CORES_MASK=0xf ./selftest_host 4
F4_CORES_MASK=0x7 ./threading_bench_host
F4_CORES_MASK=0xf ./threading_bench_host
```

`F4_CORES_MASK` existe apenas no build host para simular `mask=0x7`/`0xf`;
no Switch a máscara vem sempre de `svcGetInfo`.
