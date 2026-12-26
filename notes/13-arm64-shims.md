# 13 - Shims Arm64 para o port de f4_decomp (aarch64-none-elf / devkitA64)

Data: 2026-12-23.
Autor: executor (worker do squad).

## Objetivo

Criar os shims de compatibilidade MSVC usados pelo `f4_decomp` para compilar
(unicamente com `-fsyntax-only`) unidades de `src/f4global` e `src/f4staging`
com o compilador `aarch64-none-elf-g++` (devkitA64, alvo do port). Nada em
`f4_decomp/` nem em `megaton/` é modificado; nenhum dado do jogo é versionado.

## Ambiente

* compilador: `aarch64-none-elf-g++` (devkitA64) 15.2.0
* flags (igual nas duas passes): `-std=c++17 -fsyntax-only -fpermissive -march=armv8-a+crc+crypto -mtune=cortex-a57`
* `before`: sem shims (apenas `-I<f4_decomp>/include`)
* `after`: com shims (`-I<build-local/arm64-port/shims>` e `-include <shims>/intrin.h`)
* `-fpermissive` é usado para baixar erros de narrowing/width que o MSVC
  aceita como warning; é documentado como decisão da task ("compilar o máximo").

## Unidades

* 16 unidades de `tools-local/subset.txt`
* +100 unidades aleatórias (50 de `src/f4global`, 50 de `src/f4staging`;
  seed `20261223`, seleção determinística em `build-local/arm64-port/compile_sample.py`)

## Shims entregues (`build-local/arm64-port/shims/`)

| arquivo | papel |
|---|---|
| `intrin.h` | macros de compatibilidade MSVC (`__declspec`, `__int64`, `__stdcall`, `_stdcall`, `__cdecl`, `__thiscall`, `__fastcall`, `__forceinline`, `__inline`, `__unaligned`, `__ptr64`), `#include <cstddef>` (para unidades sem includes) e `#include <xmmintrin.h>`; declarações das variantes CRT seguras (`memcpy_s`, `memmove_s`, `strcpy_s`, `strcat_s`, `strncpy_s`, `_strlwr_s`, `_stricmp`, `_strnicmp`, `_strupr_s`, `_strlow_s`) e dos intrínsecos MSVC (`_Interlocked*`, `__rdtsc`, `__debugbreak`, `_ReadBarrier`, `_WriteBarrier`, `_ReadWriteBarrier`, `_BitScan*`) |
| `xmmintrin.h`, `emmintrin.h`, `immintrin.h` | typedefs de vetor (`__m128`, `__m128i`, `__m128d`, `__m64`) e declarações dos ~209 nomes `_mm_*` usados em `src/` e `include/` (parâmetros abertos; apenas o tipo de retorno importa para `-fsyntax-only`) |
| `smmintrin.h`, `tmmintrin.h` | incluem `<xmmintrin.h>` (as declarações ficam no xmmintrin.h) |
| `xutility` | stand-in mínimo (a task não encontra uso de `std::hash` etc. nessas unidades) |
| `DirectXMath.h` | superfície mínima usada pelas unidades que incluem `<DirectXMath.h>` (`XMFLOAT4`, `XMFLOAT4A`, `XMVECTOR`, `XMMATRIX`, `g_XMIdentityR0..3/RC`, `XMLoadFloat4A`, `XMStoreFloat4A`, `XMMatrixRotationX/Y/Z`, `XMVector3LengthSq`, `XMVectorGetX`) |
| `windows.h`, `Windows.h` | tipos básicos (`DWORD`, `HANDLE`, `BOOL`) e `INVALID_HANDLE_VALUE`, `WaitForSingleObject`, `FlushFileBuffers`, `GetFileSize`, `Sleep` |

A geração dos cabeçalhos de intrinsics é reproduzível:
`python3 build-local/arm64-port/gen_shims.py`
(e escreve `xmmintrin.h`, `emmintrin.h`, `immintrin.h`, `smmintrin.h`, `tmmintrin.h`).

## Comandos reproduzíveis

```bash
# regenerar os cabeçalhos de _mm_*
python3 build-local/arm64-port/gen_shims.py

# rodar as duas passes (before/after) sobre as 16 + 100 unidades
python3 build-local/arm64-port/compile_sample.py
```

Saída:
* `build-local/arm64-port/compile_sample.tsv` (por unidade)
* `build-local/arm64-port/compile_sample_summary.tsv` (por categoria f4global/f4staging)
* `build-local/arm64-port/logs/<unit>.log` (saída do pass `after`)

## Tabela antes/depois (resumo por categoria)


| category | units | before_ok | before_errors | after_ok | after_errors |
| --- | --- | --- | --- | --- | --- |
| f4global | 32 | 1 | 58 | 18 | 831 |
| f4staging | 84 | 11 | 815 | 63 | 1025 |


## Tabela antes/depois (por unidade)


| unit | category | before_rc | before_errors | after_rc | after_errors | before_seconds | after_seconds |
| --- | --- | --- | --- | --- | --- | --- | --- |
| src/f4global/f4g_1423165c0.cpp | f4global | 1 | 13 | 1 | 6 | 0.1 | 0.0 |
| src/f4global/f4g_14082ae00.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_141a97000.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.9 |
| src/f4global/f4g_14021e490.cpp | f4global | 0 | 0 | 0 | 0 | 0.2 | 0.2 |
| src/f4global/f4g_1417eb9d0.cpp | f4global | 1 | 1 | 1 | 76 | 0.0 | 0.8 |
| src/f4global/f4g_14151a9b0.cpp | f4global | 1 | 1 | 1 | 76 | 0.0 | 0.8 |
| src/f4global/f4g_140b7c520.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_141af69c0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_14051ec50.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_140e52110.cpp | f4global | 1 | 1 | 1 | 111 | 0.0 | 0.9 |
| src/f4staging/f4blk_140b10000_2_f4.cpp | f4staging | 1 | 2 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142a60000_5_o2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140b30000_2_f4_mbstarray.cpp | f4staging | 0 | 0 | 0 | 0 | 0.2 | 0.2 |
| src/f4staging/f4blk_141190000_6_f4_mnipoint3copy.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1418b0000_6_o2.cpp | f4staging | 1 | 1 | 1 | 3 | 0.0 | 0.1 |
| src/f4staging/f4blk_141480000_8_o2.cpp | f4staging | 1 | 1 | 1 | 5 | 0.0 | 0.6 |
| src/f4staging/f4blk_1422c0000_1_f4.cpp | f4staging | 1 | 3 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141b10000_7_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141820000_4_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142280000_a_o2.cpp | f4staging | 1 | 12 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_1414a34b0.cpp | f4global | 1 | 1 | 0 | 0 | 0.6 | 0.6 |
| src/f4staging/f4blk_141b90000_a_f4_mbsfixedstring.cpp | f4staging | 1 | 11 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142740000_2_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142ba0000_7_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_141ef5090.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_141da6390.cpp | f4global | 1 | 3 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_142180430.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140190000_7_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141b50000_c_f4_mbstarray.cpp | f4staging | 1 | 50 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1421b0000_2_o2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140870000_e_f4_mbstarray.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141890000_7_o2.cpp | f4staging | 1 | 1 | 1 | 1 | 0.0 | 0.1 |
| src/f4global/f4g_140a0aaa0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142550000_e_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140d00000_2_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_1410ce5f0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.2 |
| src/f4staging/f4blk_142160000_5_f4.cpp | f4staging | 1 | 357 | 0 | 0 | 0.1 | 0.0 |
| src/f4staging/f4blk_140a60000_a_o2.cpp | f4staging | 1 | 1 | 1 | 3 | 0.0 | 0.0 |
| src/f4staging/f4blk_141820000_8_f5_mhkdisablemathconstructors.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_140e42980.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_14168a110.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_141720000_6_f4.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_1418f0000_6_o2.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_1418b0000_c_f2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141a00000_7_o2.cpp | f4staging | 1 | 1 | 1 | 79 | 0.0 | 0.8 |
| src/f4global/f4g_140ba4cf0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142090000_d_o2.cpp | f4staging | 1 | 88 | 0 | 0 | 0.2 | 0.1 |
| src/f4staging/f4blk_1409c0000_b_f2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140d20000_5_o2.cpp | f4staging | 1 | 12 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1428b0000_d_o2.cpp | f4staging | 1 | 6 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_14160eef0.cpp | f4global | 1 | 1 | 1 | 3 | 0.0 | 0.0 |
| src/f4staging/f4blk_1425f0000_e_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.2 |
| src/f4staging/f4blk_142750000_e_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140240000_0_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140720000_9_o2.cpp | f4staging | 1 | 4 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1423e0000_d_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.1 |
| src/f4staging/f4blk_1411e0000_b_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140af0000_b_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1418b0000_a_o2.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_1407a0160.cpp | f4global | 1 | 1 | 1 | 17 | 0.0 | 0.2 |
| src/f4global/f4g_141bd0d70.cpp | f4global | 1 | 3 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142150000_1_o2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.1 | 0.2 |
| src/f4staging/f4blk_142850000_0_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141720000_8_o2.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_14168a630.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_142000000_c_f2.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_141500000_6_o2.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4global/f4g_140104fd0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_140b203e0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141440000_f_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.1 |
| src/f4staging/f4blk_140480000_9_f4.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141c90000_5_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140e20000_4_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142160000_1_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1411c0000_5_f4.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140a10000_e_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142860000_d_f4.cpp | f4staging | 1 | 3 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142010000_a_o2_mhkdisablemathconstructors.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_140750000_4_o2.cpp | f4staging | 1 | 6 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_141f127e0.cpp | f4global | 1 | 1 | 1 | 77 | 0.0 | 0.8 |
| src/f4staging/f4blk_1427b0000_0_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_1414655a0.cpp | f4global | 1 | 3 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_14076ed30.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141d90000_f_o2.cpp | f4staging | 1 | 1 | 1 | 1 | 0.0 | 0.0 |
| src/f4staging/f4blk_142770000_8_o2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.1 | 0.1 |
| src/f4staging/f4blk_140a90000_d_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_141917810.cpp | f4global | 1 | 1 | 1 | 78 | 0.0 | 0.9 |
| src/f4staging/f4blk_141970000_3_f2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142a00000_6_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141c70000_3_f4.cpp | f4staging | 1 | 9 | 0 | 0 | 0.0 | 0.0 |
| src/f4global/f4g_1421c9220.cpp | f4global | 1 | 1 | 1 | 2 | 0.0 | 0.0 |
| src/f4staging/f4blk_141c60000_9_f2_mnipoint3copy-nipoint3ops-nipoint3.cpp | f4staging | 1 | 1 | 1 | 2 | 0.0 | 0.0 |
| src/f4staging/f4blk_141eb0000_f_f4.cpp | f4staging | 1 | 1 | 1 | 77 | 0.0 | 0.9 |
| src/f4global/f4g_142416b90.cpp | f4global | 1 | 10 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142410000_e_o2.cpp | f4staging | 1 | 161 | 0 | 0 | 0.1 | 0.0 |
| src/f4staging/f4blk_141300000_7_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.1 | 0.3 |
| src/f4staging/f4blk_141050000_7_f5.cpp | f4staging | 1 | 1 | 1 | 1 | 0.0 | 0.0 |
| src/f4staging/f4blk_141590000_c_o2.cpp | f4staging | 1 | 1 | 1 | 82 | 0.0 | 0.8 |
| src/f4staging/f4blk_141bb0000_4_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140610000_b_o2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140ff0000_0_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_142ac0000_4_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140fe0000_c_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1410d0000_4_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_1401d0000_1_f4.cpp | f4staging | 1 | 5 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140920000_4_f2.cpp | f4staging | 0 | 0 | 0 | 0 | 0.1 | 0.2 |
| src/f4staging/f4blk_140710000_c_f5.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.2 |
| src/f4staging/f4blk_141f20000_3_f2_mhkdisableimplicitsimdrealfloatconversion-hkdisablemathconstructors.cpp | f4staging | 1 | 1 | 1 | 76 | 0.0 | 0.8 |
| src/f4staging/f4blk_142bf0000_e_f4.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141650000_d_f4.cpp | f4staging | 1 | 1 | 1 | 78 | 0.0 | 0.9 |
| src/f4staging/f4blk_142140000_0_f4.cpp | f4staging | 1 | 10 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140170000_4_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141260000_5_o2.cpp | f4staging | 1 | 1 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_140c00000_6_o2.cpp | f4staging | 1 | 20 | 0 | 0 | 0.0 | 0.0 |
| src/f4staging/f4blk_141b60000_3_o2.cpp | f4staging | 1 | 1 | 1 | 1 | 0.0 | 0.0 |
| src/f4global/f4g_1402feba0.cpp | f4global | 1 | 1 | 0 | 0 | 0.0 | 0.0 |


## Top-10 erros restantes (pass `after`)


- 1. cannot convert '__m128' {aka '__vector(4) float'} to 'hkBool32' {aka 'unsigned int'} in return
- 2. cannot convert '__m128d' {aka '__vector(2) double'} to 'hkBool32' {aka 'unsigned int'} in return
- 3. cannot convert '__m128' {aka '__vector(4) float'} to 'const int' in initialization
- 4. cannot convert 'int' to '__m128i' {aka '__vector(4) int'} in initialization
- 5. cannot convert '__m128i' {aka '__vector(4) int'} to 'const __m128' {aka 'const __vector(4) float'} in initialization
- 6. cannot convert '__m128d' {aka '__vector(2) double'} to 'const int' in initialization
- 7. cannot convert 'int' to 'hkQuadUint' {aka '__vector(4) int'} in initialization
- 8. cannot convert '__m128i' {aka '__vector(4) int'} to 'hkSingleFloat32' {aka '__vector(4) float'} in assignment
- 9. cannot convert '__m128i' {aka '__vector(4) int'} to 'const hkQuadFloat32' {aka 'const __vector(4) float'} in initialization
- 10. cannot convert '__m128i' {aka '__vector(4) int'} to '__m128' {aka '__vector(4) float'} in initialization
