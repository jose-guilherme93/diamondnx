# 02 - Baseline de compilação fora do MSVC x86 (host x86-64 e Arm64)

Data: 2026-12-23. Autor: analista (worker do squad).
Clone analisado: `f4_decomp/` (somente leitura; nada foi compilado dentro dele, nenhum commit).
Alvo do port: Nintendo Switch 1 (Cortex-A57, ARMv8-A, devkitA64 + libnx + deko3d).

## Objetivo

Provar se o código do f4_decomp compila fora do MSVC x86 e coletar os erros de
portabilidade. Não é preciso casar bytes com o jogo: interessa o que quebra ao trocar de
compilador/arquitetura. Dois alvos pedidos:

1. **host** x86-64 Linux com clang;
2. **aarch64-linux-gnu** com toolchain oficial da Arm (sem sudo).

Como o squad já instalou o devkitA64 no projeto (fato do worker `switch-spike`), o mesmo
subconjunto foi compilado também para **aarch64-none-elf (Switch)** com o GCC do
devkitA64, que é o alvo real do port.

## Ambiente

| item | valor |
|---|---|
| máquina | x86_64, 14 núcleos, Linux |
| host compiler | clang 23.1.7 (target x86_64-pc-linux-gnu) |
| C++ std usado | `-std=c++17` |
| aarch64-linux | Arm GNU Toolchain 14.3.rel1 (`aarch64-none-linux-gnu`), extraída em `tools-local/` sem sudo |
| Switch | devkitA64 GCC 15.2.0 (`aarch64-none-elf-g++`), `-march=armv8-a+crc+crypto -mtune=cortex-a57` |

Versões exatas:

```
$ clang++ --version
clang version 23.1.7
Target: x86_64-pc-linux-gnu
```

```
$ tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++ --version
aarch64-none-elf-g++ (devkitA64) 15.2.0
```

(Arm GNU Toolchain: ver `tools-local/arm-gnu-toolchain-*/bin/aarch64-none-linux-gnu-g++ --version`.)

## Subconjunto representativo (16 arquivos)

10 arquivos de `src/f4global/` e 6 de `src/f4staging/`, escolhidos por faixa de
complexidade (0 a 49 `#include`) para cobrir unidade mínima, unidade média e unidade
"gorda" com muitos headers. Lista em `tools-local/subset.txt`:

| arquivo | includes | por que está na amostra |
|---|---|---|
| src/f4global/f4g_1423165c0.cpp | 0 | unidade sem includes (só tipos locais) |
| src/f4global/f4g_14082ae00.cpp | 1 | menor com 1 include |
| src/f4global/f4g_141a97000.cpp | 1 | arquivo minúsculo (314 B) |
| src/f4global/f4g_14021e490.cpp | 2 | caso simples com headers |
| src/f4global/f4g_1417eb9d0.cpp | 2 | 24 KB |
| src/f4global/f4g_14151a9b0.cpp | 2 | |
| src/f4global/f4g_140b7c520.cpp | 3 | |
| src/f4global/f4g_141af69c0.cpp | 4 | usa CRT seguro (`memcpy_s`) |
| src/f4global/f4g_14051ec50.cpp | 6 | CRT seguro e cópias locais de tipos |
| src/f4global/f4g_140e52110.cpp | 49 | unidade gorda (105 KB, muitos headers) |
| src/f4staging/f4blk_140b10000_2_f4.cpp | 1 | staging mínimo |
| src/f4staging/f4blk_142a60000_5_o2.cpp | 2 | staging médio (27 KB) |
| src/f4staging/f4blk_140b30000_2_f4_mbstarray.cpp | 3 | |
| src/f4staging/f4blk_141190000_6_f4_mnipoint3copy.cpp | 5 | usa intrinsics/atomic |
| src/f4staging/f4blk_1418b0000_6_o2.cpp | 7 | 48 KB |
| src/f4staging/f4blk_141480000_8_o2.cpp | 26 | staging gordo, inclui `<xutility>` |

## Comandos reproduzíveis

Driver em `tools-local/run_baseline.py` (lê `tools-local/subset.txt`, grava
`build-local/logs-<pass>/<arquivo>.log` e `summary.tsv`; roda sempre com cwd no clone e
nunca escreve dentro dele):

```bash
# toolchain Arm64: baixa o tarball oficial da Arm e extrai em tools-local/ (sem sudo)
bash tools-local/fetch-arm-toolchain.sh

# host x86-64, sem flags MSVC (passada "raw")
python3 tools-local/run_baseline.py --pass host-raw --cc clang++ --flags=-ferror-limit=50

# host x86-64, com extensões MS e shim de <intrin.h>
python3 tools-local/run_baseline.py --pass host-msext --cc clang++ \
  --flags="-ferror-limit=50 -fms-extensions -fdeclspec -idirafter ../tools-local/msvc_shim"

# Switch (devkitA64 GCC), sem compat
python3 tools-local/run_baseline.py --pass switch-raw \
  --cc ../tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++ \
  --flags="-march=armv8-a+crc+crypto -mtune=cortex-a57 -fmax-errors=50"

# Switch (devkitA64 GCC), com compat (macros no lugar de __declspec e shim)
python3 tools-local/run_baseline.py --pass switch-compat \
  --cc ../tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++ \
  --flags="-march=armv8-a+crc+crypto -mtune=cortex-a57 -fmax-errors=50 -D__declspec(x)= -D__stdcall= -D__cdecl= -D__fastcall= -D__thiscall= -idirafter ../tools-local/msvc_shim"

# aarch64-linux-gnu com clang e sysroot da Arm GNU Toolchain
python3 tools-local/run_baseline.py --pass arm-raw --cc clang++ \
  --flags="--target=aarch64-linux-gnu --sysroot=../tools-local/arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-linux-gnu/aarch64-none-linux-gnu/libc -isystem ../tools-local/arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-linux-gnu/aarch64-none-linux-gnu/include/c++/14.3.1 -isystem ../tools-local/arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-linux-gnu/aarch64-none-linux-gnu/include/c++/14.3.1/aarch64-none-linux-gnu -isystem ../tools-local/arm-gnu-toolchain-14.3.rel1-x86_64-aarch64-none-linux-gnu/lib/gcc/aarch64-none-linux-gnu/14.3.1/include -ferror-limit=50"
```

O shim `tools-local/msvc_shim/intrin.h` substitui só o `<intrin.h>` do MSVC: no x86
inclui os headers de intrinsics do próprio clang; no Arm declara a família
`_Interlocked*`/`__rdtsc`/`__debugbreak` mantendo as assinaturas de 32 bits do MSVC (para
o erro de largura de `long` aparecer, não para escondê-lo). Nenhum outro header é
alterado.

## Resultados por passada

| passada | alvo | compilador | arquivos | compilam | falham | linhas de erro |
|---|---|---|---|---|---|---|
| host-raw | x86-64-linux | clang 23.1.7 | 16 | 3 | 13 | 26 |
| host-msext | x86-64-linux | clang 23.1.7 | 16 | 4 | 12 | 255 |
| arm-raw | aarch64-linux-gnu | clang 23.1.7 (+ sysroot Arm) | 16 | 3 | 13 | 226 |
| arm-msext | aarch64-linux-gnu | clang 23.1.7 (+ sysroot Arm) | 16 | 4 | 12 | 343 |
| switch-raw | aarch64-none-elf | devkitA64 GCC 15.2.0 | 16 | 3 | 13 | 63 |
| switch-compat | aarch64-none-elf | devkitA64 GCC 15.2.0 | 16 | 3 | 13 | 102 |

("compilam" = `-fsyntax-only` retorna 0. O limite de erros por arquivo é 50, então as
contagens são truncadas por desenho.)

Os três arquivos que compilam em todas as passadas são os pequenos sem SSE
(`src/f4global/f4g_14021e490.cpp`, `src/f4staging/f4blk_140b30000_2_f4_mbstarray.cpp`,
`src/f4staging/f4blk_142a60000_5_o2.cpp`); no host e no Arm com shim,
`src/f4staging/f4blk_140b10000_2_f4.cpp` também passa.

## Categorias de erro

Contagem pelo script `tools-local/categorize.py` (primeira regra que casa vence; a mesma
causa raiz pode aparecer em mais de uma mensagem do compilador).

### Passada host x86-64 com extensões MS (host-msext, clang)

| categoria | erros | exemplo |
|---|---|---|
| `size_t` (operator new/delete, dtor "deleted") | 200 | `include/hkPlanarPrelude.h:3253` |
| largura de `long` (Interlocked, TlsGetValue) | 31 | `include/NiRefObject.h:49` |
| cópias locais de tipos / includes faltando | 12 | `src/f4global/f4g_1423165c0.cpp:6` |
| CRT seguro do MSVC (`*_s`) | 4 | `src/f4global/f4g_14051ec50.cpp:173` |
| headers MSVC/Windows | 2 | `src/f4staging/f4blk_141480000_8_o2.cpp:5` |
| outros (overloads locais divergentes) | 2 | `src/f4global/f4g_141af69c0.cpp:205` |

Exemplos concretos:

- **`size_t`**: `include/hkPlanarPrelude.h:3253:31: error: 'operator new' takes type
  size_t ('unsigned long') as 1st parameter` — a declaração é
  `operator new(hk_size_t, void*)` e `hk_size_t` é `typedef unsigned __int64`
  (`include/havok_base.h:22`, `include/hkPlanarPrelude.h:534`). No LP64 `size_t` é
  `unsigned long`: mesmo tamanho, tipo diferente. A mesma causa gera
  `src/f4staging/f4blk_1418b0000_6_o2.cpp:83:13: error: no suitable member 'operator
  delete' in 'hkReferencedObject'` (membro declarado na linha 78 com `hk_size_t`) e
  `include/hkPlanarPrelude.h:3472:8: error: deleted function '~hkLifoAllocator' cannot
  override a non-deleted function` (o destrutor vira deleted porque o `operator delete`
  não casa).
- **largura de `long`**: `include/NiRefObject.h:49:63: error: cannot initialize a
  parameter of type 'volatile int *' with an rvalue of type 'volatile long *'` (idem
  `include/BSSpinLock.h:68:41`, `include/BSIntrusiveRefCounted.h:20:58`). Em `f4staging/f4blk_1418b0000_6_o2.cpp:405:50`
  o mesmo tema aparece como `error: conflicting types for 'TlsGetValue'` contra a
  declaração da linha 22 (`uint32_t` vs `unsigned long`).
- **CRT seguro**: `src/f4global/f4g_14051ec50.cpp:173:5: error: use of undeclared
  identifier 'strcpy_s'` (também 218, 219 e `_strlwr_s` em 221);
  `src/f4global/f4g_141af69c0.cpp:205:17: error: use of undeclared identifier 'memcpy_s'`
  (e `memmove_s` em 216).
- **headers MSVC/Windows**: `src/f4staging/f4blk_141480000_8_o2.cpp:5:10: fatal error:
  'xutility' file not found`; `src/f4global/f4g_140e52110.cpp:31:10: fatal error:
  'DirectXMath.h' file not found`.
- **cópias locais de tipos**: `src/f4global/f4g_1423165c0.cpp:6:9: error: unknown type
  name 'size_t'` (arquivo sem nenhum include), `:223:33: error: no template named
  'FixedSizeHash'`, `src/f4global/f4g_14051ec50.cpp:69:28: error: no matching function for
  call to 'FUN_141b47920'` (a cópia local da assinatura tem 3 parâmetros, a chamada passa 4).

Na passada "raw" (sem `-fms-extensions`), os bloqueios anteriores são:
`include/Setting.h:20:8: error: '__declspec' attributes are not enabled` e
`src/f4global/f4g_1423165c0.cpp:4:9: error: unknown type name '__int64'`, além do
`intrin.h` ausente em 10 dos 16 arquivos.

### Passada Switch com compat (switch-compat, devkitA64 GCC)

| categoria | erros | exemplo |
|---|---|---|
| outros (consequências em templates, `Wtemplate-body`) | 54 | `src/f4staging/f4blk_140b10000_2_f4.cpp:260` |
| cópias locais de tipos / includes faltando | 18 | `src/f4staging/f4blk_141190000_6_f4_mnipoint3copy.cpp:269` |
| largura de `long` | 16 | `include/NiRefObject.h:49` |
| SSE x86 | 7 | `include/hkPlanarPrelude.h:9` |
| CRT seguro | 4 | `src/f4global/f4g_14051ec50.cpp:173` |
| tipos MSVC (`__int64`) | 3 | `src/f4global/f4g_1423165c0.cpp:4` |

Bloqueios fatais mais comuns no Switch: `include/hkPlanarPrelude.h:9:10: fatal error:
emmintrin.h: No such file or directory` (4 arquivos), `include/NiPoint3A.h:16:10: fatal
error: xmmintrin.h: No such file or directory`, `src/f4staging/f4blk_1418b0000_6_o2.cpp:6:10:
fatal error: xmmintrin.h: No such file or directory` e `src/f4staging/f4blk_141480000_8_o2.cpp:5:10:
fatal error: xutility: No such file or directory`. O GCC também acusa
`__int64` (ex.: `src/f4staging/f4blk_141190000_6_f4_mnipoint3copy.cpp:370:98: error:
'__int64' was not declared in this scope; did you mean '__int64_t'?`), que o clang
aceita via `-fms-extensions`.

### aarch64-linux-gnu (clang + sysroot Arm)

| categoria | erros | exemplo |
|---|---|---|
| SSE x86 | 268 | `/usr/lib/clang/23/include/xmmintrin.h:14` |
| largura de `long` | 23 | `include/NiRefObject.h:49` |
| cópias locais de tipos / includes faltando | 12 | `src/f4global/f4g_1423165c0.cpp:6` |
| CRT seguro | 4 | `src/f4global/f4g_14051ec50.cpp:173` |
| headers MSVC/Windows | 1 | `src/f4staging/f4blk_141480000_8_o2.cpp:5` |
| `size_t` | 1 | `src/f4global/f4g_1423165c0.cpp:12` |
| outros (limite de erros, templates) | 28 | `/usr/lib/clang/23/include/mmintrin.h:732` |

Exemplos concretos:

- **SSE no Arm**: `/usr/lib/clang/23/include/xmmintrin.h:14:2: error: "This header is
  only meant to be used on x86 and x64 architecture"` e a cascata de
  `error: use of undeclared identifier '__builtin_ia32_...'` vinda de
  `/usr/lib/clang/23/include/mmintrin.h:68` (por exemplo `__builtin_ia32_emms`,
  `__builtin_ia32_packsswb128`, `__builtin_ia32_pmulhw128`). É o mesmo bloqueio que no
  Switch: `include/hkPlanarPrelude.h:9` inclui `<emmintrin.h>` e `include/NiPoint3A.h:16`
  inclui `<xmmintrin.h>`.
- **largura de `long`**: `include/NiRefObject.h:49:63: error: cannot initialize a
  parameter of type 'volatile int *' with an rvalue of type 'volatile long *'` (idem
  `include/BSSpinLock.h:68`, `include/BSIntrusiveRefCounted.h:20`,
  `src/f4staging/f4blk_141190000_6_f4_mnipoint3copy.cpp:22`).
- **cópias locais/includes**: `src/f4global/f4g_1423165c0.cpp:6:9: error: unknown type
  name 'size_t'`, `:226:24: error: no template named 'HashsetCachedEntry'`.
- **CRT seguro**: `src/f4global/f4g_14051ec50.cpp:173:5: error: use of undeclared
  identifier 'strcpy_s'` (218, 219; `_strlwr_s` em 221).
- **headers MSVC**: `src/f4staging/f4blk_141480000_8_o2.cpp:5:10: fatal error:
  'xutility' file not found`.

Na passada "raw" do Arm, `<intrin.h>` some em 6 arquivos e `<xutility>` em 1; o resto
morre antes nos headers SSE (51 erros por arquivo até o limite).

## Os 5 consertos mais comuns

Medidos no subconjunto e conferidos no clone inteiro (contagens por arquivo em `src/`):

1. **Camada de compatibilidade MSVC** (`__declspec`, convenções de chamada, `__int64`,
   `<intrin.h>`): 9.223 arquivos usam `__declspec`, 9.100 usam `__int64`, 8.302 incluem
   `<intrin.h>`. Conserto: um header de port (`__declspec(x)` vazio, `__stdcall`/`__cdecl`
   vazios, `typedef long long __int64`) e `_Interlocked*` implementados com
   `__atomic_*` ou `std::atomic`.
2. **SSE x86 → NEON/escalar**: 1.729 arquivos incluem `<xmmintrin.h>`, 751
   `<emmintrin.h>`, 26 outros headers SIMD; 2.315 arquivos usam `__m128`. O
   `include/hkPlanarPrelude.h` (incluído por 3.982 arquivos) começa com `<emmintrin.h>`.
   Conserto: camada SSE→NEON (ex.: sse2neon) ou tipos vetoriais próprios.
3. **Hipóteses de 32 bits em `long`/`size_t`**: `(long*)` passado a `_Interlocked*`
   (26 erros no host), `hk_size_t` (`unsigned __int64`) em `operator new/delete` contra
   `size_t` do LP64 (200 erros no host), protótipos duplicados de `TlsGetValue`
   (`uint32_t` vs `unsigned long`). Conserto: usar `int`/`size_t` exatos e
   `std::atomic<unsigned int>` em vez de casts para `long*`.
4. **CRT seguro do MSVC (`*_s`)**: no clone inteiro, `memcpy_s` 4.633 usos, `strcat_s`
   509, `strcpy_s` 496, `memmove_s` 388, `strncpy_s` 108, `sscanf_s` 15, `_strlwr_s` 13.
   Conserto: implementações portáveis (ou macros para `memcpy`/`snprintf`).
5. **Headers MSVC-only e cópias locais incompletas**: `<xutility>` e `<DirectXMath.h>`
   não existem fora do MSVC (2 arquivos do subconjunto morrem aí), e unidades como
   `src/f4global/f4g_1423165c0.cpp` usam `size_t`/templates sem o include/declaração
   correspondente (`:6: unknown type name 'size_t'`, `:223: no template named
   'FixedSizeHash'`). Conserto: substitutes padrão (`<algorithm>`, `<utility>`,
   `<cmath>`, header de vetores próprio) e incluir `<cstddef>`, `<new>` e os headers de
   tipo que cada unidade usa.

## Implicações para o port

- Fora do MSVC x86, o código não compila "de graça": no subconjunto, só 3/16 arquivos
  compilam sem erro em cada alvo bruto (host, aarch64-linux e Switch); com a camada
  mínima de compatibilidade, 4/16 no host e no aarch64-linux e 3/16 no Switch (as
  unidades que ainda compilam são as pequenas, sem SSE/headers pesados).
- Host x86-64 e aarch64-linux dão exatamente o mesmo número de sucessos: até a camada
  MSVC/CRT/`size_t`, os erros são de portabilidade do código, não da arquitetura. A
  arquitetura muda o jogo no SSE: no Arm aparecem 268 linhas de erro só disso (contra
  zero no host).
- O bloqueio número 1 para o Switch é SSE: `hkPlanarPrelude.h` (3.982 usuários) e
  `NiPoint3A.h` puxam `<emmintrin.h>`/`<xmmintrin.h>`, que não existem para AArch64.
  Antes de qualquer coisa séria, é preciso uma camada SSE→NEON.
- O bloqueio número 2 é a camada MSVC (`<intrin.h>`, `__declspec`, `__int64`): barata de
  resolver com um header de port + `_Interlocked*` via `__atomic`.
- O bloqueio número 3 (`long`/`size_t` de 32 bits) é sorrateiro: compila no MSVC x86 e
  no MSVC x64 (LLP64) mas quebra no LP64 do Arm64 (Linux e Switch são LP64).
  `hk_size_t = unsigned __int64` contra `size_t = unsigned long` é o caso mais frequente.
- Nada disso é específico do Arm64 vs x86-64: o host x86-64 com clang sofre os mesmos
  erros de `size_t`/`long`/CRT, então a maior parte da portabilidade pode ser validada
  sem hardware.
- O `.nro` do Switch gerado pelo spike do squad (hello world com deko3d) comprova o
  toolchain; o que falta é justamente a camada de compatibilidade acima.

