# 22 - As 16 falhas de objeto Arm64 (100/116 -> 116/116)

Data: 2026-12-24. Escopo: `build-local/arm64-port/` apenas; `f4_decomp/` e `megaton/` intactos, sem USB/MTP.

## Antes / Depois
| categoria | unidades | antes OK | antes falha | depois OK | depois falha |
| f4global | 32 | 26 | 6 | 32 | 0 |
| f4staging | 84 | 74 | 10 | 84 | 0 |
| total | 116 | 100 | 16 (82 erros) | 116 | 0 (0 erros) |

Artefatos: `compile_objects.tsv`, `compile_objects_summary.tsv`, `undefined_symbols.tsv`, `logs_obj/*.log`, `objects/*.o`.
Link parcial (`bash link_partial.sh`): 116 `.o` + `runtime.o` fecham EH/RTTI/new, runtime e libc/libnx; PAL Win32 pendente = 0; restam só símbolos/dados do jogo e `entry_linkerscript`.

## Causas e correções
### Shims/headers (`shims/`, `runtime.cpp`)
- `windows.h` + `Windows.h`: `WaitForSingleObject` retornava `HANDLE` (`void*`) em vez de `DWORD` -> `static_cast<uint32_t>` inválido em `f4blk_141b60000_3_o2.cpp`.
- `shims/new` (`#include_next <new>` + `namespace std { void _Xbad_alloc(); }`) e definição em `runtime.cpp` (`throw bad_alloc()`): 3 erros `std::_Xbad_alloc` em `f4blk_141480000_8_o2.cpp`.
- `shims/intrin.h`: `struct alignas(16) _SETJMP_FLOAT128 { unsigned long long Part[2]; };` -> `_SETJMP_FLOAT128 (*m_jumpPoint)[16]` em `f4blk_141a00000_7_o2.cpp` (antes era parseado como função retornando array).

### Cópias normalizadas (`norm/` via `normalize_sources.py`; `compile_sample.py` usa `norm/<unit>` se existir)
- Forward-declaration de enum MSVC (`enum X;`) -> `enum X : int;` apenas para enums não definidos no arquivo: `f4g_140e52110.cpp` (14), `f4g_14160eef0.cpp` (1).
- `f4g_1423165c0.cpp`: declarados `FixedSizeHash`/`HashsetCachedEntry` em `Scaleform` e qualificado `typename BaseType::ValueType` em `ArrayData::PushBack`.
- `f4blk_1418b0000_6_o2.cpp`: `operator delete(void*, hk_size_t)` -> `size_t` (sized delete canônico em LP64, 3 locais).
- `f4blk_141480000_8_o2.cpp`: `operator new`/`delete` movidos para escopo global com chamadas qualificadas à heap do jogo.
- `f4blk_141890000_7_o2.cpp`: declarados `BSTArrayHeapAllocator` e `BSTArrayBase { void* data; unsigned size, capacity; }` (antes `-fpermissive` inferia `int` como base).
- `f4blk_140a60000_a_o2.cpp` e `f4blk_141d90000_f_o2.cpp`: chamada direta a construtor MSVC -> placement new (`#include <new>`).
- `f4g_1407a0160.cpp`: `unsigned int(-1)` -> `static_cast<unsigned int>(-1)` (além do `DirectXMath.h`/operadores SSE já atualizados).
- `f4g_141917810.cpp`: `__declspec(align(N))` -> `alignas(N)` (o macro descartava alinhamento; `Node==32`, `LeafData==512`).
- `f4g_1421c9220.cpp`: `SInt32`/`UInt32` de `long` (64-bit em LP64) -> `int32_t`/`uint32_t`, voltando a `AtomicOpsRaw<4>`.
- `f4blk_141050000_7_f5.cpp`: `typedef typename BSTScatterTableKernel<Key,Value>::Entry Entry;` (two-phase lookup).
- `f4blk_141590000_c_o2.cpp`: `this->m_nodes`, `this->allocateNode`, `this->metricSelect`, `typename Storage::MetricData`.
- `f4g_140e52110.cpp`: preenchidas lacunas de layout do modelo LP64 (`_padActor[0x97]` -> `Actor==0x490`, `_pad0` -> `MovementParameters`).
- `f4blk_141c60000_9_f2_...cpp`: `NiPoint3` trivial em cópia local de `NiPoint3.h` (+ cadeia `NiTransform/NiMatrix3/NiPoint3A`) para `FieldTransform` em união anônima; 2 `NiPoint3(a,b,c)` -> `NiPoint3{a,b,c}`.
- `tls_pal/normalize_tls` aplicado também às cópias normalizadas.

## Restantes
Nenhuma unidade falha (0/116). Ressalva: os pads de layout em `f4g_140e52110.cpp` são normalização para o modelo LP64 e devem ser revistos quando o layout completo de `Actor`/`MovementParameters` for preenchido no port.
