# 18 - SSE2 real + runtime Arm64 (objetos f4_decomp)

Data: 2026-12-23. Escopo: build-local/arm64-port/ (f4_decomp/ e megaton/ intocados; sem USB/MTP).

## O que mudou
- shims/{xmm,emm,imm,smm,tmm}intrin.h: __m128/__m128i/__m128d/__m64 agora são unions alinhados estilo MSVC (m128_f32, m128i_i32/u8/u32/i64, m128d_f64...), aceitando as conversões/atribuições do Havok; gen_shims.py gera os tipos e protótipos só dos nomes não implementados.
- shims/sse_impl.hpp: 241 _mm_* implementados de verdade (NEON via arm_neon.h + escalar): loadu/storeu/set/set1/setzero, add/sub/mul/div, cmpeq/cmplt, max/min, and/or/xor/andnot, shuffle/movehl/movelh, cvtps/epi32, epi32, shifts e cmpeq_epi32.
- runtime.cpp: CRT seguro (*_s), _Interlocked* (atômicos), __rdtsc, __debugbreak, barreiras, _BitScan*, __movsq/__stosd/__stosq, _mm_getcsr/_mm_setcsr; compila OK, só depende da newlib (fopen, malloc, memcpy, memmove, strlen, getenv, vsnprintf, wcstombs, __errno).
- compile_sample.py --object: compila com -c -o objects/<unit>.o, roda nm -u e escreve compile_objects.tsv, compile_objects_summary.tsv, undefined_symbols.tsv e logs_obj/.

## Resultado (objeto, -c)
| categoria | unidades | OK | falha | erros de compilação |
| f4global | 32 | 26 | 6 | 61 |
| f4staging | 84 | 74 | 10 | 21 |
| total | 116 | 100 | 16 | 82 |

Antes (só -fsyntax-only): 18/32 e 63/84 = 81/116 OK. Os 16 .o que faltam são erros de fonte/shims (enum sem declaração, std::bad_alloc, layout de nó, XMLoadFloat4A etc.), não de SSE.
Nos 100 .o: 0 símbolos _mm_* indefinidos (intrínsecos inline resolvidos); 10 helpers do runtime (5 _Interlocked*, memcpy_s, memmove_s, strcpy_s, strcat_s, __rdtsc) ficam indefinidos em cada .o e são resolvidos ao linkar runtime.o.

## Top-16 símbolos indefinidos (objetos que referenciam; total 2779 refs / 2345 únicos)
| # | símbolo | objs | o que pede |
| 1 | __gxx_personality_v0 | 61 | EH C++ (libgcc/libstdc++; ou -fno-exceptions) |
| 2 | _Unwind_Resume | 49 | unwinder C++ (libgcc_s) |
| 3 | _ZTVN10__cxxabiv120__si_class_type_infoE | 29 | vtable RTTI (libstdc++) |
| 4 | _InterlockedDecrement | 27 | runtime.cpp (linkar runtime.o) |
| 5 | _ZdlPvm | 26 | operator delete sized (libstdc++/new) |
| 6 | _ZTVN10__cxxabiv117__class_type_infoE | 24 | vtable RTTI (libstdc++) |
| 7 | _InterlockedIncrement | 16 | runtime.cpp |
| 8 | _InterlockedCompareExchange | 13 | runtime.cpp |
| 9 | DAT_146a8c9c0 | 9 | dado global do jogo (linkar demais .o) |
| 10 | TlsGetValue | 9 | Win32 TLS — resolvido em `runtime.cpp` (ver notes/19-win32-tls.md) |
| 11 | _ZN13MemoryManager8AllocateEmjb | 8 | símbolo do jogo (outra unidade .o) |
| 12 | _ZN21BSTArrayHeapAllocator10DeallocateEv | 8 | símbolo do jogo |
| 13 | DAT_1438cc980 | 7 | dado do jogo |
| 14 | DAT_1438cce00 | 7 | dado do jogo |
| 15 | _ZN14hkMemoryRouter14s_memoryRouterE | 7 | símbolo do jogo (Havok) |
| 16 | _ZN24BSTArrayAllocatorFunctorI21BSTArrayHeapAllocatorE10DeallocateEv | 7 | símbolo do jogo (template) |

Leitura: 8 dos 16 (RTTI/EH/new) são resolvidos por libstdc++/libgcc ou por flags; 5 por runtime.o; TlsGetValue precisa de shim; os demais são símbolos/dados do próprio jogo que só fecham no link parcial/total.
Reprodução: python3 build-local/arm64-port/gen_shims.py && python3 build-local/arm64-port/compile_sample.py --object [--limit N]
