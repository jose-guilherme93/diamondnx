# 08 — Arenas por subsistema e picos de memória no PoC Switch

- **Data:** 2026-12-23
- **Autor:** execute (worker do squad, tarefa `mem-instrumentacao`)
- **Entradas:** `notes/04-orcamento-memoria.md` §2 (orçamento por subsistema),
  `notes/06-switch-poc.md` (PoC menu + 1 célula).
- **Escopo:** instrumentação de arenas por subsistema e contadores de pico no
  PoC (menu + 1 célula), com log de pico por arena e comparação com a meta da
  §2 (`MEM-02` da §6 de `notes/04`).

## Status em uma linha

O PoC compila para `.nro` AArch64 com 11 arenas por subsistema, contadores de
pico e rejeição explícita ao estourar o orçamento; o log `poc-mem[...]` sai
por arena no canal de debug (`svcOutputDebugString`) e o mesmo caminho de
alocação foi executado no host (`mem_arena_host_test`, ALL PASS). A coleta do
log no hardware Switch continua **pendente de hardware**, como o restante da
aceitação de runtime do PoC (ver `notes/06-switch-poc.md`).

## Implementação

Arquivos novos:

- `build-local/switch/poc/source/mem_arena.h`
- `build-local/switch/poc/source/mem_arena.cpp` — `MemTracker` sem dependência
  de deko3d/libnx (a mesma unidade compila no `.nro` e no host; o sink de log
  é `svcOutputDebugString` sob `__SWITCH__` e `stdout` no host).
- `build-local/switch/poc/tools/mem_arena_host_test.cpp` — executa o mesmo
  caminho `pocReserveGpuArenas()` com os tamanhos nominais do PoC, valida
  picos/rejeição e imprime a tabela medida vs orçamento.

Alterado: `build-local/switch/poc/source/main.cpp` — instancia o
`MemTracker`, contabiliza as alocações reais de GPU em `graphicsInitialize`
(via `pocReserveGpuArenas`), libera em `graphicsExit` e loga
`logAll("startup")` e `logAll("exit")`.

Comportamento:

- 11 arenas fixas espelhando a coluna **PoC** da §2 de
  `notes/04-orcamento-memoria.md` (total 896 MiB).
- `reserve(id, bytes, label)` soma em `used`, atualiza `peak` (watermark
  high-water) e `allocCount`; se `used + bytes > budget`, **rejeita
  explicitamente** (`rejects++`, log `poc-mem: REJECT ...`, retorno `false`),
  sem degradar silenciosamente (regra T4 da §3.4).
- `release(id, bytes)` reduz `used` e preserva `peak`.
- O log emite uma linha por arena com pico, uso, orçamento, percentual e
  `status=OK|OVER|OVER_REJECTED`, mais uma linha total com
  `status=WITHIN_BUDGET`.

### Mapa das alocações reais do PoC → arenas

| Alocação do PoC | Tamanho (nominal) | Arena (§2) |
|---|---:|---|
| Framebuffers 2 × 1280×720 RGBA8 | 7.372.800 B (7,03 MiB) | 2 — Render targets/framebuffers/command buffers |
| Command buffer (`DkCmdBuf`) | 65.536 B (64 KiB) | 2 — Render targets/framebuffers/command buffers |
| Memória de código dos shaders | 65.536 B (64 KiB) | 9 — Código + dados estáticos + heap geral + stacks |
| Vertex buffer (UI + célula sintética) | 4.194.304 B (4 MiB) | 3 — Geometria |

No Switch, o total dos framebuffers usa o tamanho real retornado por
`dkImageLayoutGetSize` (com `HwCompression` e alinhamento), não o nominal. As
demais arenas (texturas, animação, áudio, física, UI/Scaleform, scripts,
streaming, reserva dinâmica) têm pico 0 neste PoC porque esses subsistemas
ainda não alocam nada no marco menu + 1 célula.

## Tabela medida vs orçamento (PoC: menu + 1 célula)

Saída de `build-local/switch/poc/mem_arena_host_run.log` (mesmo caminho de
alocação do PoC, tamanhos nominais de GPU):

| # | Subsistema | Orçamento PoC (MiB) | Pico medido (MiB) | Pico medido (B) | Pico / orçamento | Status |
|---:|---|---:|---:|---:|---:|---|
| 1 | Texturas | 160 | 0,00 | 0 | 0,00% | OK |
| 2 | Render targets/fb/cmd | 32 | 7,09 | 7.438.336 | 22,17% | OK |
| 3 | Geometria | 64 | 4,00 | 4.194.304 | 6,25% | OK |
| 4 | Animação | 32 | 0,00 | 0 | 0,00% | OK |
| 5 | Áudio | 24 | 0,00 | 0 | 0,00% | OK |
| 6 | Física/Havok | 48 | 0,00 | 0 | 0,00% | OK |
| 7 | UI/Scaleform | 96 | 0,00 | 0 | 0,00% | OK |
| 8 | Scripts/Papyrus | 32 | 0,00 | 0 | 0,00% | OK |
| 9 | Código + heap + stacks | 256 | 0,06 | 65.536 | 0,02% | OK |
| 10 | Cache de streaming | 128 | 0,00 | 0 | 0,00% | OK |
| 11 | Reserva dinâmica | 24 | 0,00 | 0 | 0,00% | OK |
| | **Total** | **896** | **11,16** | **11.698.176** | **1,25%** | **WITHIN_BUDGET** |

Notas sobre a tabela:

- Os valores em bytes são exatos; as colunas em MiB são arredondadas para 2
  casas decimais (por isso a soma das linhas arredondadas pode diferir de
  11,16 MiB).
- A arena 2 é a que mais usa orçamento no PoC (7,09 de 32 MiB, 22,17%); a
  arena 3 usa 4,00 de 64 MiB (6,25%); a arena 9 usa 64 KiB de 256 MiB. Todas
  as 11 arenas ficam dentro da meta e não houve nenhuma rejeição
  (`rejects=0` em todas).
- O pico total de 11.698.176 B é 1,25% do alvo de 896 MiB do PoC, coerente
  com os ~11,16 MiB já documentados em `notes/06-switch-poc.md`.

Exemplo do log por arena (início do PoC; cada linha é emitida por
`MemTracker::logArena`):

```text
poc-mem[host-poc-startup]: arena=textures peak=0B (0.00MiB) used=0B (0.00MiB) budget=167772160B (160MiB) pct=0.00% status=OK allocs=0 rejects=0
poc-mem[host-poc-startup]: arena=rendertargets peak=7438336B (7.09MiB) used=7438336B (7.09MiB) budget=33554432B (32MiB) pct=22.17% status=OK allocs=2 rejects=0
poc-mem[host-poc-startup]: arena=geometry peak=4194304B (4.00MiB) used=4194304B (4.00MiB) budget=67108864B (64MiB) pct=6.25% status=OK allocs=1 rejects=0
poc-mem[host-poc-startup]: arena=codeheap peak=65536B (0.06MiB) used=65536B (0.06MiB) budget=268435456B (256MiB) pct=0.02% status=OK allocs=1 rejects=0
poc-mem[host-poc-startup]: total peak=11698176B (11.16MiB) used=11698176B (11.16MiB) budget=939524096B (896MiB) rejects=0 status=WITHIN_BUDGET
```

No Switch, o mesmo `logAll` roda em `main()` antes do loop de input
(`tag=startup`) e depois do loop, antes de `graphicsExit()` (`tag=exit`), no
canal `svcOutputDebugString` já usado pelos diagnósticos do PoC.

## Validação executada

1. **Build Switch** (`source notes/env.sh && make -C build-local/switch/poc
   -j"$(nproc)"`, e rebuild limpo duas vezes):

   ```text
   build-local/switch/poc/poc.nro  255.712 bytes
   sha256 baff4a6e6b250ee5424da490a55e7f1fe795b98d7b497cb12c31e4e0b3bf6a47
   build-local/switch/poc/poc.elf  4.187.512 bytes
   sha256 a3225548a29c5c6b777c3589d6ee9f56ea808d4d851a3462888abbe522cccfee
   ```

   Dois builds limpos consecutivos produziram os mesmos hashes. O
   `inspect_nro.py` confirma `NRO0`/`ASET`/NACP e RomFS com os dois shaders;
   `aarch64-none-elf-size` dá text 214.641, data 15.152, bss 35.728 B.
2. **Runner de host** (`mem_arena_host_test`, `-Wall -Wextra`, 0 warnings):
   compila `source/mem_arena.cpp` + teste e executa o caminho
   `pocReserveGpuArenas` com os tamanhos nominais; todos os checks passam
   (`ALL PASS (0 failures)`):
   - pico por arena e total batem com as alocações do PoC;
   - `release` zera `used` e preserva `peak`;
   - pico high-water de 12 MiB permanece após liberar e realocar 2 MiB;
   - reserva acima do orçamento (200 MiB em Texturas) é rejeitada sem alterar
     `used`/`peak`; soma cumulativa acima do orçamento (15+15 MiB em Áudio,
     orçamento 24 MiB) também é rejeitada e mantém a primeira alocação;
   - orçamentos somam 896 MiB (PoC) e 2.896 MiB (port completo), 11 arenas.
3. **Host-preview** continua compilando (`ui.cpp` inalterado).
4. **Limitação honesta:** não há Switch/emulador neste ambiente; o log
   `poc-mem[...]` não foi coletado em hardware. O binário Switch foi
   compilado e inspecionado, e a lógica de instrumentação foi executada no
   host pelo mesmo `mem_arena.cpp`; a evidência em hardware depende do teste
   manual do usuário descrito em `notes/06-switch-poc.md` (procurar as linhas
   `poc-mem[...]` no console de debug/Atmosphère; ver limitação do `nxlink`
   sem `nxlinkStdio()`).

## Reproduzir

```bash
cd /home/joseti/Projects/diamondnx
# build Switch
source notes/env.sh
make -C build-local/switch/poc clean all -j"$(nproc)"
# runner de host + tabela
g++ -O2 -std=c++17 -Wall -Wextra -I build-local/switch/poc/source \
    build-local/switch/poc/tools/mem_arena_host_test.cpp \
    build-local/switch/poc/source/mem_arena.cpp \
    -o /tmp/opencode/poc-mem-arena
/tmp/opencode/poc-mem-arena | tee build-local/switch/poc/mem_arena_host_run.log
```

## Regras do repositório

Nada em `f4_decomp/` foi modificado; os arquivos estão em `build-local/` e
`notes/`, fora do clone do jogo. Não há revisão de mantenedor do `f4_decomp`
a solicitar.
