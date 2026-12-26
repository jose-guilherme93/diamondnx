# 22 - Recuperação das falhas de compilação AArch64 (fullcompile)

Data: 2026-12-24. Escopo: `build-local/boot/`, `build-local/arm64-port/{shims,norm}` e `notes/`.
`f4_decomp/` e `megaton/` intactos; nenhum dado do jogo versionado; sem USB/MTP/console; sem Vulkan.
Toolchain: `source notes/env.sh` + `tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++`.
Sem PR/`compare_builds.py` nem revisão de mantenedor (fact `boot-review-rule`).

## Artefatos reproduzíveis (`build-local/boot/compile/`)
- `classify_fails.py` → `fail_categories.tsv` (baseline: 4.970 falhas / 19.658 erros) e `fail_categories_final.tsv` (1.993 restantes).
- `normalize_fails.py` → 4.970 cópias `norm/src/` + 94 headers saneados `norm/inc/` (árvore única de includes).
- `gen_shim_headers.py` → 45 headers MSVC em `arm64-port/shims/`.
- `auto_repair_strict.py` / `auto_repair.py` → reparo orientado pelo compilador (`this->` em lookup dependente, `.template`, `template<>`, enum, static_assert, goto).
- `compile_all.py`: `--obj-dir/--results/--log-dir/--units-from`; `-fext-numeric-literals -w`; `merge_staging.py`.

## Shims principais
`intrin.h` (`__declspec(...)` variádico, `__assume`, `__int8/16/32`, `_MM_HINT_*`, `_MM_TRANSPOSE4_PS`, CRT/Interlocked canônicos),
`windows.h`/`Windows.h` (`CRITICAL_SECTION` 40 B, `LONG`, `FILETIME`, `Tls*`, `Enter/LeaveCriticalSection`, `GetActiveWindow`, `__time64_t`),
`f4_compat.h` (internos MSVC STL, Scaleform fallback, `operator new` placement template, `HRESULT`/`errno_t`),
`DirectXMath.h` (constants/XMVector*/PackedVector), `d3d11.h`, `dxgiformat.h`, `new`, `xutility`.

## Antes / Depois (staging `build-local/boot/compile_fix/`)
| item | antes | depois |
|---|---:|---:|
| fullcompile original (`boot/obj`) | 22.067 / 27.037 (81,62%) | — |
| falhas recuperadas no staging | 0 / 4.970 | **2.977 / 4.970 (59,90%)** |
| total objetos compilando no staging | 22.067 (81,62%) | **25.044 / 27.037 (92,63%)** |
| amostra 116/116 | 116/116 | **116/116** |

Diferença para a meta de 25.400 (94,00%): **356 objetos**.

## Categorias raiz iniciais → finais (primárias)
| categoria | antes | depois |
|---|---:|---:|
| syntax-parse-template | 1.069 | 377 |
| semantic-lp64-types | 608 | 817 (expostas após remover cascatas) |
| shim-win32-types | 329 | ~0 |
| shim-msvc-intrinsics | 303 | ~0 |
| syntax-direct-ctor-call | 265 | 32 |
| semantic-layout-static-assert | 249 | ~0 (headers saneados) |
| syntax-namespace-operator | 212 | 23 |
| shim-msvc-header | 210 | ~0 |
| shim-msvcrt-stl | 196 | residuais (`_Mybase`, `_Func_base`) |
| syntax-extern-linkage | 182 | 0 |
| syntax-dynamic-exception-spec | 53 | 0 |

## Restantes / por que não foi possível (1.993 unidades)
- 817 `semantic-lp64-types`: incompatibilidades profundas MSVC↔libstdc++ (`_Mybase`, `_Tree_node`, `_Pmf_wrap`, `_Copy`, `_Growmap`, overloads `Value::VU` em LP64, `AtomicOpsRaw` de 8 B com `_Interlocked` de 32 bits).
- 377 `syntax-parse-template` / `instantiating erroneous template` (337 em modo `-fpermissive`): cascatas de templates de Havok/Scaleform cuja causa exige reescrita semântica de `BSTArray`/`BSTSmallArray`/`hkPlanarPrelude.h`.
- 242 `other: x is not a` / `other: x in namespace x`: tipos ausentes de headers privados do jogo (Scaleform GFx AS3, `MeshKeyManager`, `MovieDefImpl`, `ID3D11*`, `LARGE_INTEGER`).
- Demais: enum underlying mismatch (`ENUM_FORM_ID`, `BSContainer::ForEachResult`), `register`/atributos em headers, `goto` cruzando inicialização, layouts LP64 com `static_assert`.

## Integração
Os `.o` ficaram em `build-local/boot/compile_fix/obj` (não copiados para `boot/obj/`: meta de 25.400 não atingida; nenhum `eden-cli`/`boot-triage`/`compile_all` ativo no momento). `f4_decomp/`, `megaton/` e `boot/f4boot.nro` não foram alterados.

## Onda 3 (`compile-fails-remaining`) — meta atingida
Diagnóstico completo em modo estrito das 1.993 falhas residuais (`compile/strict_diag.py` → `compile_fix/strict_diag.tsv`, 103,5 s), seguido de 4 frentes sistemáticas:

| frente | artefato | ganho |
|---|---|---:|
| `auto_repair_strict.py` pass5 (`this->` dependente, `unqual-this`, `fwd-*`) | `compile_fix/auto_repair_strict_pass5.tsv` | +120 |
| `f4_compat.h` wave 2 (STL interno MSVC: `_Tree_simple_types`, `_Tree_unchecked_const_iterator`, `_Nil`, `_Callable_obj`, `_Align_type<T,N>` LP64; CRT C `<math.h>`/`<wchar.h>`, `_errno`, `_wcsicmp`, `LARGE_INTEGER`, `_RTL_CRITICAL_SECTION`, `E_INVALIDARG`, `WAIT_OBJECT_0`) | `shims/f4_compat.h` | — (habilitou as demais) |
| `batch_normalize.py` (454 arquivos: `T::operator delete`→`::operator delete` 483, `UInt32`/`SInt32` Scaleform 32-bit em LP64 523, `::_Mybase` 21) | `compile_fix/batch_normalize_wave2.tsv` | +211 |
| `auto_repair.py` canônico (263 `this-member`, 211 `fwd-struct`, 30 `fwd-enum`) | `compile_fix/auto_repair_canon_wave3.tsv` | +12 |
| `norm/inc/hkPlanarPrelude.h`: `hkIsCompleteType<T>` + `hkSizeOfTypeOrVoidImpl` e `if constexpr` no destructor de `hkRefPtr<TYPE>` (backup `compile_fix/hkPlanarPrelude.h.bak`) | `norm/inc/hkPlanarPrelude.h` | +42 |

Resultado: **25.417 / 27.037 objetos (94,01%)** no staging (`compile_fix/results.tsv`, `fail_categories_wave4.tsv`: 1.620 falhas residuais, sobretudo 726 `semantic-lp64-types` e 236 `syntax-parse-template`). Amostra 116/116 revalidada no estado final (`compile_fix/sample116_results_final.tsv`). Após `merge_staging.py`, os **550 `.o` ausentes** foram promovidos para `build-local/boot/obj/` (total 25.417 `.o` ELF64 AArch64). `f4_decomp/`, `megaton/` e `f4boot.nro` intactos; sem USB/MTP/console/Vulkan; sem revisão de mantenedor (`boot-review-rule`).

## Onda 5 (`compile-fails-last-1620`) — 95,32%
Parte de 25.417/27.037 (94,01%, 1.620 falhas: 726 `semantic-lp64-types`, 236 `syntax-parse-template`). Frentes sistemáticas em `build-local/boot/compile/`, `build-local/arm64-port/{shims,norm}` e `notes/`:

| frente | artefato / mecanismo | ganho / efeito |
|---|---|---:|
| `wave5_norm.py` (10 regras guiadas por erro canônico) | `compile_fix/wave5_norms*.tsv`; backup em `compile_fix/wave5_backup/`: especializações explícitas fora de `f4m_*` (fecha namespace + `using namespace`), instantiações/definições internas MSVC STL (`std::_Tidy`, `_Reallocate`, `_Growmap`, `_Copy` em jsoncpp/bnet), `ValueType DefaultValue`→`T`, construtor direto→placement new, `operator new/delete` em namespace, `noexcept` divergente, cast MSVC `unsigned __int64(x)`, `this->` em contexto de tipo, `enum` subjacente, `goto` cruzando inicialização, `AtomicOpsRaw<8>`, exclusão de `_RTL_CRITICAL_SECTION` local | +153 na primeira leva; +104, +43, +30 em ondas seguintes |
| `strict_diag.py` + `auto_repair_strict.py` (ondas 5/6) | `compile_fix/strict_diag_wave5.tsv` (1.363), `strict_diag_wave6.tsv` (1.296), `auto_repair_strict_wave5.tsv`, `auto_repair_strict_wave6.tsv` | +21 + 2 (`this->` dependente, `unqual-this`, `fwd-*`) |
| `f4_compat.h` wave 3/3b | forward declares de tipos de jogo (`MeshKeyManager`, `LoadStates`, `Bundle`, `DICommandQueue`, `FontManager*`, `MeshKeySet`), Win32 (`WIN32_FIND_DATAA`, `SYSTEM_INFO`, `ULARGE_INTEGER`, `GUID` struct, `PM_REMOVE`, `ERROR_NOT_SUPPORTED`, `FAILED`, `InterlockedIncrement`/Decrement/ExchangeAdd, `_wfopen`, `FindFirstFileA`, CRT safe, `GENERIC_*`, `bsearch_s`, `localtime_s`), templates internos MSVC STL (`std::_Tree`, `_List_alloc`, `_Deque_val`, `_Vector_iterator`, …) | habilitou +104/+43 |
| `intrin.h` wave 3 | sobrecargas 32-bit de `_Interlocked*` (Scaleform `AtomicOpsRaw_4ByteImpl`), constantes `_CMP_*` e `XM_SWIZZLE_*` | habilitou AtomicOpsRaw / DirectXMath |
| `windows.h` | overloads C++ de `Initialize/Enter/Leave/DeleteCriticalSection` para `_RTL_CRITICAL_SECTION*`, `typedef struct _GUID GUID` | +43 |
| `DirectXMath.h` wave 3 | `XMVECTORF32::f[4]`, `XMLoadFloat4`, `XMStoreFloat4`, `XMLoadFloat4x4A`, `XMVectorMax/Min/SetY/SetZ/2Dot/2LengthSq`, `XMMatrixTranslation/Scaling/Transpose`, `XMVectorSwizzle<...>`, `PackedVector::XMLoadHalf4/U565` | +43 |
| `norm/inc/hkPlanarPrelude.h` | trait SFINAE `hkHasRemoveReference<T>` em `~hkRefPtr` (backup `compile_fix/hkPlanarPrelude.h.bak`) | +6 |
| reescritas globais em `norm/src` | remoção de `class __single_inheritance` (20 arquivos), de `std::allocator_arg, BSTThreadScrapSTLAllocator<void>()` (11 arquivos), de `struct _RTL_CRITICAL_SECTION` conflitante (`wave5_critsec.py`) | +30 + 3 |

Resultado final: **25.771 / 27.037 objetos (95,32%)**, **+354** sobre o ponto de partida; 1.266 falhas residuais (principalmente `instantiating erroneous template` 172, membros internos MSVC STL 98, tipos incompletos/jogos privados e cascatas Havok/Scaleform). Amostra **116/116 OK** revalidada no estado final (`compile_fix/sample116_results_wave5.tsv`). Os 904 `.o` ausentes foram promovidos para `build-local/boot/obj/`: 25.771 objetos ELF64 AArch64, 0 vazios/inválidos; `build-local/boot/compile_results.tsv` sincronizado. `f4_decomp/` e `megaton/` com 0 arquivos modificados após 15:00; sem Vulkan/USB/MTP/console; sem revisão de mantenedor (`boot-review-rule`).
