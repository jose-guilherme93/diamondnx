# 22 — Callsite aliases (re-binding cross-unit GCC symbols por endereço)

Escopo: somente `build-local/boot/link/`, `build-local/boot/data_recon/out2/` (leitura) e esta nota.
`f4_decomp/`, `megaton/`, `build.sh`, `boot_entry.cpp`, `f4boot.nro`, PALs e blob intactos.
Sem Vulkan, sem USB/MTP/console. Modelo: `opencode-go/hy4-flash`.

## Problema

O `f4_decomp` tem nomes decorados inconsistentes entre unidades (o projeto original resolve
por endereço via `f4_decomp/build/units/*.json`). Com GCC, uma chamada cross-unit emite um
símbolo Itanium divergente da definição real; `boot_stubs.o` preenchia o nome com um stub
`weak` que retorna 0 — silenciosamente errado (ex.: `DAT_14609bdc0` NULL no M3b do init).

## Descoberta crítica sobre `.set` (GAS / ld)

GAS **não emite** o símbolo quando `.set S, <alvo>` ou `.weakref S, <alvo>` tem `<alvo>`
indefinido no próprio `.o` (testado com `aarch64-none-elf-gcc -c` + `nm`: só aparecem os
`U <alvo>`; `S` desaparece). `.set` só funciona quando o alvo está definido na MESMA
unidade de compilação (é o caso de `f4_datablob.s`, que define `f4_datablob:` e seus
`f4_dat_<hex>` no mesmo arquivo).

Solução adotada: `callsite_aliases.s`/`.o` são a renderização assembly fiel dos aliases
(`.globl S; .set S, <alvo>`), mas o **link que re-binding de fato** usa a linha do GNU ld:

```
-Wl,@/home/joseti/Projects/diamondnx/build-local/boot/link/callsite_aliases.defsym
```

(`--defsym=S=<alvo>`, 351.857 linhas, uma por alias; expressões de dado sem espaços,
ex. `--defsym=DAT_142c17130=f4_datablob+0xb130`). Variante equivalente:
`-Wl,-T,/home/joseti/Projects/diamondnx/build-local/boot/link/callsite_aliases.ld`
(`S = <alvo>;`). Teste em PIE confirmou `R_AARCH64_RELATIVE` correto para ambos.

## Gerador e comandos

```
source notes/env.sh
python3 build-local/boot/link/gen_callsite_aliases.py
bash build-local/boot/link/test_alias.sh
aarch64-none-elf-nm -n build-local/boot/link/test_alias.elf > build-local/boot/link/test_alias.nm
```

`gen_callsite_aliases.py` (reexecutável):
1. `nm -A` único sobre os 22.068 `.o` de `build-local/boot/obj/` + fontes normalizados
   de `build-local/boot/norm/` (1: `f4blk_140d30000_6_o2.cpp`, já compilado em `obj/`).
2. Subtrai definições dos próprios `.o`, de `runtime.o`, `pal_win32.o`, `pal_core.o`,
   `pal_d3d11.o`, `f4_datablob.o` (+ labels `.set` de `f4_datablob.s`), libs devkitA64
   (`libnx`, `libstdc++`, `libm`, `libgcc`, `libc`, `libsysbase`) e símbolos de linker script.
3. Para cada candidato S na unidade U, acha o endereço original A:
   - **(a)** `llvm-cxxfilt` de S (ou S cru) contém identificador `FUN_<9 hex>` / `DAT_<9 hex>` → `A=0x<hex>`;
   - **(b)** `llvm-undname` dos símbolos MSVC de `f4_decomp/build/units/*.json` ↔ nome
     normalizado do Itanium de S (full/qname/template/bare; aparando membros e qualificadores);
     índice por U, fallback global;
   - **(c)** S C puro buscado direto no mapa `symbols` de U / `addr_by_name`.
4. A → alvo vivo:
   - função compilada (`addr_to_sym.tsv` classe `function` + `nm --defined-only` em `obj/`,
     type `T`/`W`) → `.set S, <símbolo GCC real>`;
   - dado em `[BLOB_BASE=0x142c0c000, +0x40ad000)`: `f4_dat_<hex>` se o label existir em
     `f4_datablob.s`, senão `f4_datablob+0x<offset>` (label `f4_datablob:` confirmado);
   - caso contrário deixa para `boot_stubs.o`.

Mapa de endereços usado: `build-local/boot/data_recon/out2/addr_to_sym.tsv`
(277.054 linhas, 100% de cobertura de função, 199.836 funções / 0 unmatched; mesmo
formato de 4 colunas `hex<TAB>classe<TAB>símbolo<TAB>unidade` do mapa `data/` de 89%).

## Contagens (2026-12-24 17:30 UTC)

| item | valor |
|---|---|
| objetos / norm | 22.068 / 1 |
| `nm -A` indefinidos / definidos | 514.530 / 830.756 |
| providers / libs / blob labels / known_defs | 81.098 / 15.742 / 131.246 / 978.569 |
| subtraídos | obj_defs 1.148, providers 5.266, libs 188 |
| **candidatos** | **507.928** |
| **resolvidos** | **351.857 (69,27%)** |
| por método (a) | 296.214 |
| por método (b) | 55.243 (b_unit 50.890 + b_global 4.353) |
| por método (c) | 400 |
| por tipo: função | 186.007 |
| por tipo: dado | 165.850 (`data_blob_offset` 165.728 + `data_blob_label` 122) |
| não resolvidos | 156.071: `no_live_target_for_addr` 81.437, `no_address_found` 45.900, `no_addr_to_sym_row` 28.734 |

Arquivos: `callsite_aliases.s` (49 MB), `callsite_aliases.o` (4,3 MB, ELF64 AArch64),
`callsite_aliases.defsym` (33 MB), `callsite_aliases.ld` (30 MB),
`callsite_aliases_report.json` / `.txt`.

## Validação (link de teste em staging, sem sobrescrever o NRO)

`build-local/boot/link/test_alias.elf` (ELF64 AArch64 PIE, 246 MB, rc=0) linkado com
`-Wl,@callsite_aliases.defsym` antes de `boot_stubs.o` e `callsite_aliases.o`;
`nm -n` em `test_alias.nm`:

```
0000000000fcc79c T FUN_140d4d290
0000000000fcc79c T _ZN13f4m_140d360a013FUN_140d4d290Ev
0000000002b8d1d0 T _ZN13f4m_14292ca4013FUN_14292ca40Ev
0000000002b8d1d0 T _ZN13f4m_140d360a013FUN_14292ca40Ev
0000000004f8b0d0 D f4_datablob
0000000004f96200 A DAT_142c17130        (= f4_datablob + 0xb130)
```

Ambos os exemplos pedidos resolvem exatamente para o símbolo real; alias de dado aponta
para o byte correto do blob.

## Como integrar (sem editar build.sh nesta task)

Em `build-local/boot/link/build.sh`, dentro de `LDFLAGS=(...)`, adicionar:

```
  -Wl,@"$here/callsite_aliases.defsym"
```

e em `LINK_OBJS=(...)`, **antes** de `"$here/boot_stubs.o"`:

```
  "$here/callsite_aliases.o"
```

`callsite_aliases.o` não define símbolos (GAS descarta aliases externos), mas é entregue e
pode ser incluído sem efeito; o re-binding efetivo é feito pelo `-Wl,@callsite_aliases.defsym`.
Como `--defsym` cria definições fortes, não conflita com os stubs `weak` de `boot_stubs.o`.

## Limitações

- 156.071 candidatos permanecem com stub fraco: 81.437 têm A conhecido mas nenhum símbolo
  GCC vivo (unidade não compilada ou dado em `.text`/`.rdata` fora do blob); 45.900 sem
  A identificável (ex.: `EntryCache_*`, funções de runtime/libstdc++ sem `FUN_`/`DAT_`);
  28.734 com A fora do mapa `addr_to_sym` (ex.: `FUN_142343cf0`, `DAT_140000000`).
- Aliases de dado para `f4_datablob+offset` assumem que o conteúdo do blob reconstruído
  é válido naquele endereço (o blob já contém as 260.313 relocações DIR64 do PE).
- Aliases de função cujo A tem apenas `f4_fn_<hex>` → `f4_fn_unresolved` (stub `ret`) não
  são emitidos; esses continuam resolvidos por `boot_stubs.o`.
- Reexecutar o gerador após mudanças em `build-local/boot/obj/` (ex.: `boot-compile-fails`)
  para atualizar `known_defs` e ampliar a cobertura.
