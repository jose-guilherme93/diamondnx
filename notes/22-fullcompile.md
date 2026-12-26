# 22 - Full compile AArch64 das 27.037 unidades f4_decomp

Data: 2026-12-24. Escopo: `build-local/boot/` apenas; `f4_decomp/` e `megaton/` intactos, sem USB/MTP, nenhum dado do jogo versionado. Toolchain: `tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++`.

## Scripts
- `build-local/boot/compile/compile_all.py`: lê os 19 shards `f4_decomp/build/units/*.json` (27.037 `source`), compila com `ProcessPoolExecutor(jobs=14)`, `subprocess timeout=300`, flags idênticas a `compile_sample.py::object_flags()` (`-std=c++17 -fpermissive -march=armv8-a+crc+crypto -mtune=cortex-a57 -I f4_decomp/include -I shims -include shims/intrin.h`), `cwd=ROOT`. Se existir `build-local/arm64-port/norm/<unit>`, compila a cópia normalizada e prefixa `-I norm/inc/<stem>` e `-I norm/inc` (somente se existirem).
  - Saída: `build-local/boot/obj/<stem>.o`, log só de falhas em `build-local/boot/logs/<basename>.log` (200 linhas), `build-local/boot/compile_results.tsv` (`unit\tcategory\trc\terrors\tseconds\tbytes`, gravado a cada unidade), progresso em `build-local/boot/compile/all.log`.
  - Incremental: pula unidade com `rc=0` no TSV e `.o` presente; guarda de disco interrompe se `.o` > 6 GB ou livres < 2 GB.
  - `--sample N --out-tmp` usa diretório isolado `compile/tmp_sample/` (seed 20261224, distribuição evenly pelos 19 shards).
- `build-local/boot/compile/summary.py`: totais ok/fail, por fase/categoria e por shard (000..018), top erros normalizados (primeira linha `error:`).

## Teste rápido (300 unidades, 19 shards, seed 20261224)
`python3 build-local/boot/compile/compile_all.py --sample 300 --out-tmp`: **251/300 OK (83,67%)**, 49 falhas; 14,0 s de parede, **0,047 s/unidade**, cpu somada 191,8 s, 7,5 MB de `.o`. Estimativa para 27.037 unidades: **~21 min** (cpu ~4,8 h / 14 jobs), ~670 MB de `.o` (muito abaixo do limite de 6 GB).

| fase | unidades | OK | falha | taxa |
|---|---:|---:|---:|---:|
| f4global | 50 | 38 | 12 | 76,00% |
| f4staging | 228 | 191 | 37 | 83,77% |
| vs2008 | 5 | 5 | 0 | 100% |
| vs2010 | 17 | 17 | 0 | 100% |

Top-10 categorias de erro normalizadas (49 falhas): `other: instantiating erroneous template` 13; `unknown-type` 7; `not-declared` 5; `value-category` 3; `other: x may not be` 3; `other: cannot call constructor x` 2; `missing-include` 2; `expected-token` 2; `no-matching-call` 1; `other: x is not a` 1. Exemplos de primeira linha: `__assume` não declarado, `CRITICAL_SECTION` sem typedef, `use of enum 'CastingSource' without previous declaration`, `cannot call constructor ... directly`, `std::_Tree_alloc` inexistente. São lacunas de sources/shims para normalização incremental em `norm/`, não falha da toolchain.

## Full run
Taxa 83,67% ficou abaixo do gate de 90% previsto, mas o objetivo exige catalogar/compilar todas as unidades; full run disparado destacado (`setsid nohup`), ver `compile/STATUS.md` para PID e acompanhamento. A cada lote de 100 o script checa disco; reexecutar `--all` retoma os `.o` já OK.

Sem mudanças em `f4_decomp/`, `include/` ou `build/units/*.json`: não exige PR/`compare_builds.py` nem revisão de mantenedor (fact `boot-review-rule`).
