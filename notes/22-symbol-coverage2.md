# 22 — Cobertura do mapa endereço original → símbolo GCC (89,00% → 98,36%)

Data: 2026-12-24. Escopo: `build-local/boot/data_recon/`, `build-local/boot/data/`
(apenas `addr_to_sym.tsv` + `symbol_coverage.*`) e esta nota. `f4_decomp/` e
`megaton/` **intocados**; nenhum dado do jogo versionado nem embutido no NRO;
sem USB/MTP/console; **sem Vulkan**. Pelo fato `boot-review-rule`, não exige
PR/`compare_builds.py` nem aprovação de mantenedor.

## 1. Diagnóstico dos 21.985 `unmatched` da versão v1

`build-local/boot/data/symbol_coverage.json` (v1, `symbol_map_v1.py`) media
**89,00%** = 177.701/199.793 funções de unidades com `.o` compilado
(`full_signature` 108.897, `qname_or_template` 68.804, `template_only` 296,
`unmatched` 21.985) sobre 22.068 objetos e 27.037 unidades; `addr_to_sym.tsv`
tinha 531.064 linhas (177.808 `function`).

**Nenhum** dos 21.985 `unmatched` vinha de unidade que falhou compilar: todas
as 199.793 funções do denominador pertencem a unidades com `.o` presente
(22.067 OK + 1 normalizada de init/loop; as 4.970 UTs sem `.o` não entram no
denominador). Categorias reais dos 21.985 (contagem por origem no v1):

| causa | qtd | explicação |
|---|---:|---|
| `??__E` / `??__F` (inicializador dinâmico / destrutor atexit) | 12.922 | GCC funde todos os inicializadores de uma UT em `_GLOBAL__sub_I_*` / `_GLOBAL__sub_D_*` com ligação local (`nm t`), não referenciável fora do `.o`; o MSVC tinha um endereço por variável global |
| C linkage (`extern "C"`, nome simples `FUN_...`) | 4.905 | o v1 só indexava símbolos GCC com `(` no nome demanglado, ignorando funções C sem mangling |
| ctor/dtor (`??0`, `??1`, `?$_...`) | 2.340 | MSVC repete argumentos de template no nome injetado do construtor (`Cls<T>::Cls<T>(...)`) e difere em tipo/cv; Itanium usa `C1/C2/C3` e `D0/D1/D2` |
| namespace anônima `?A0x` | 920 | GCC emite `_GLOBAL__N_1...` com ligação interna (`nm t`), incluindo 4 chamadas de topo de `FUN_140d360a0` |
| demais nomes MSVC / `operator` / `thunk` | 898 | `??_G` (deleting dtor), `[thunk]` de `adjustor`, divergência de argumentos de template não-tipo (`$1?...`), nomes de operadores |

 Ferramentas de diagnóstico: `diag_unmatched.py`, `build_markers.py` e
 `measure_coverage.py` em `build-local/boot/data_recon/`.

## 2. Melhorias em `symbol_map.py` (v2)

`symbol_map_v1.py` preserva o original. O `symbol_map.py` agora:

1. **Indexação paralela** (`ProcessPoolExecutor`, 64 `.o`/chunk) com cache
   opcional `--nm-cache out2/nm_index.pkl` e `dem_msvc` em lote único
   (500 chamadas a `llvm-undname` em vez de 22.068).
2. **Normalização canonizada** dos dois lados: inteiros LP64 (`unsigned long
   long` ≡ `unsigned long`, `__int64` ≡ `long long`, etc.), `const`/`volatile`,
   namespaces anônimas (`` `anonymous namespace' ``, `(anonymous namespace)`,
   `_GLOBAL__N_1`, `?A0x`), apelidos de ctor/dtor (`C1↔C2↔C3`, `D0↔D1↔D2`
   via `#ctor`/`#dtor`) e remoção de argumentos de template nos nomes injetados
   pelo MSVC (`template_arg_strip`).
3. **Âncora de source `// @f4 0x<addr>` + namespace** (`markers.json`: 264.136
   marcadores em 21.347 fontes; 173.904 namespaces GCC `f4m_<addr>` ancorados à
   própria unidade): quando a assinatura MSVC não casa, os símbolos GCC do
   namespace `f4m_<addr>` daquele endereço são usados por nome, unicidade ou
   aridade (`marker_name`, `marker_unique`, `marker_arity`).
4. **C linkage**: funções `T`/`W` com nome simples são indexadas à parte e
   casadas diretamente (`c_linkage_local`/`c_linkage_global`).
5. **Aliases de thunk / vtables / dtor**: `[thunk]` e `??_G`/`??_9` são mapeados
   para `D0/D1/D2` ou para a função real do mesmo `f4m_<addr>`
   (`special_alias`, `thunk_alias`).
6. **Aliases por variedade de símbolo no mesmo endereço**: `addr_to_sym.tsv`
   passa a conter até 12 variantes GCC por endereço (ex.: `...C1Ev`, `...C2Ev`,
   `...D0Ev`, `...D1Ev`, `...D2Ev`), em vez de uma única por unidade; `gen_data_asm.py`
   escolhe a primeira definida (`T`/`W`).
7. **Aliases de inicializadores estáticos** (`static_init_alias`, 12.922):
   `??__E` → construtor `T`/`W` da UT; `??__F` → destrutor `T`/`W` da UT.

> **Ressalva de semântica**: `static_init_alias` e `thunk_alias` são aliases
> reais de função compilada, mas **não** reproduzem 1:1 o código do
> inicializador/thunk original (que no GCC é local `t` ou não existe). São
> contados na `coverage_pct` (mesma métrica do v1), mas separados em
> `strict_coverage_pct`; em boot com todos os construtores habilitados
> (`f4boot_all_ctors`) é necessário deduplicar/validar esses aliases.

## 3. Antes / Depois (mesma métrica de `symbol_coverage.json`)

| métrica | antes (v1) | depois (v2, `out2/`) | Δ |
|---|---:|---:|---:|
| cobertura de funções | **89,00%** (177.701/199.793) | **98,36%** (196.568/199.836) | +9,36 pp |
| cobertura estrita (sem `static_init_alias`/`thunk_alias`) | 89,00% | **91,76%** (183.379/199.836) | +2,76 pp |
| `unmatched` | 21.985 | **3.268** | −18.717 |
| linhas `addr_to_sym.tsv` | 531.064 | **585.334** | +54.270 |
| linhas `function` (com aliases) | 177.808 | **232.078** | +54.270 |
| endereços de função distintos com símbolo | 177.701 | **196.568** | +18.867 |
| objetos / `defined_gcc_symbols` | 22.068 / 1.132.135 | 22.068 / 1.132.135 | = |

Distribuição dos 196.568 casamentos por tier: `full` 108.912,
`qname` 52.138, `full_canon` 16.356, `c_linkage_local` 4.896,
`static_init_alias` 12.922, `thunk_alias` 267, `marker_*` 620,
`template`/`template_arg_strip`/`global_template_arg_strip` 395, demais 64.

### Cobertura dos ponteiros do CRT e da cadeia de init (`measure_coverage.py`)

| conjunto | alvos | antes | depois (`out2`) |
|---|---:|---:|---:|
| `__xc` (`0x142c18670..0x142c48850`, 24.635 construtores) | 24.635 | 17.189 (**69,77%**) | **23.787 (96,56%)** |
| `__xi` (`0x142c48858..0x142c48880`, 4 ponteiros) | 4 | 2 (50,00%) | 2 (50,00%) |
| 126 chamadas de topo de `FUN_140d360a0` (`notes/22-boot-cadeia.md §2`) | 126 | 75 (**59,52%**) | **78 (61,90%)** |
| todos os 75.351 alvos `.text` distintos das DIR64 | 75.351 | 51.089 (**67,80%**) | **58.701 (77,90%)** |

`out2/f4_datablob_asm_stats.json`: 58.701 aliases `f4_fn_*` resolvidos para
símbolos GCC `T`/`W` e 16.650 stubs `f4_fn_unresolved` (antes: 51.089 / 24.262).
`gen_data_asm.py --data-dir out2 --out-s out2/f4_datablob.s --assemble`
montou `out2/f4_datablob.o` (81.496.384 B, 260.313 relocações) sem erros.

### Causas dos 3.268 remanescentes

- **2.233 ctor/dtor**: instanciações de template com argumentos não-tipo
  (`$1?kProcedureHeadtrackParamTypes@2@...` vs `XadL_Z...` do GCC) ou
  construtores inline não emitidos como `T`/`W` no `.o`.
- **849 `?A0x`** (namespace anônima): GCC emite `_GLOBAL__N_1...` com ligação
  interna (`nm t`), logo **não é referenciável** por `f4_datablob.o`; inclui
  4 das 126 chamadas de topo de init (`0x140d3eff0` Main_InitGameData,
  `0x140d3f5c0` Main_InitStartCell, `0x140d40840` ShaderTimer,
  `0x140d42310` Main_InitRenderer).
- **154 `operator` / 27 outros / 5 thunk**: símbolos locais ou destructors
  ausentes no namespace.
- **Init chain (48 não resolvidos)**: **44 pertencem a UTs que falharam
  compilar** (`rc=1`, sem `.o` — trabalho de `boot-compile-fails`) e 4 são os
  `?A0x` locais acima. `__xi` permanece 2/4 porque `0x14293792c`
  (`__isa_available_init`) e `0x142937c58` (`_setargv`) estão em UTs CRT sem `.o`.

## 4. Regeneração sem quebrar o build atual

Staging (já executado e validado):

```bash
source notes/env.sh
python3 build-local/boot/data_recon/build_markers.py
python3 build-local/boot/data_recon/symbol_map.py \
    --objects-dir build-local/boot/obj \
    --out build-local/boot/data_recon/out2 \
    --nm-cache build-local/boot/data_recon/out2/nm_index.pkl
python3 build-local/boot/data_recon/measure_coverage.py \
    --data-dir build-local/boot/data_recon/out2 \
    --json build-local/boot/data_recon/out2/coverage_segments.json
python3 build-local/boot/data_recon/gen_data_asm.py \
    --data-dir build-local/boot/data_recon/out2 \
    --out-s build-local/boot/data_recon/out2/f4_datablob.s --assemble
```

Promoção segura do índice para o build vivo (**sem** regerar
`f4_datablob.bin/.s/.o`, usados pelo `f4boot.nro` e pela triagem):

```bash
bash build-local/boot/data_recon/promote_out2.sh
```

O script preserva o backup original em `out_old/` (não sobrescreve backup
existente) e copia apenas `addr_to_sym.tsv`, `symbol_coverage.json` e
`symbol_coverage.tsv` para `build-local/boot/data/`. `defined_gcc_symbols.tsv`
é idêntico (sha256 `7470d7d3…129e9`) e não precisa ser copiado. O blob vivo
permanece com timestamp de 11:30 (link estável). Para adotar o novo blob num
link futuro, usar `--data-dir out2 --out-s out2/f4_datablob.s`, ou copiar
`out2/f4_datablob.{s,o}` para `build-local/boot/data/` **antes** de rodar
`build-local/boot/link/build.sh`; não foi feito nesta tarefa (link pertence a
outra task).
