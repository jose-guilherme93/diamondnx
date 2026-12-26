# 21 - PAL Win32: Sleep / CriticalSection / GetCurrentThreadId (Arm64 Switch)

Data: 2026-12-24. Escopo: só `build-local/arm64-port/` (`f4_decomp/` e `megaton/` intocados; sem USB/MTP/console; nenhum dado do jogo versionado).

## Declarações reais lidas no `f4_decomp`

`grep -rnE '\b(Sleep|EnterCriticalSection|LeaveCriticalSection|GetCurrentThreadId|CRITICAL_SECTION|...)\b' f4_decomp/src f4_decomp/include`:

- `Sleep`: ~390 declarações `extern "C" __declspec(dllimport) void __stdcall Sleep(unsigned long|uint32_t|int|DWORD)` (ex.: `f4global/f4g_140192910.cpp:17`, `f4g_141c90580.cpp:7`, `f4g_141cd6540.cpp:21`). 6 refs no link parcial (`BSSafeSleep`, `CacheLock::Acquire`, `CompactingStore::SpinWait`, `f4blk_140190000_7_o2.o`, `f4blk_141b10000_7_f4.o`, `f4g_140104fd0.o`).
- `GetCurrentThreadId`: ~180 declarações retornando `unsigned long` ou `uint32_t`/`DWORD`/`unsigned` (ex.: `f4g_14086b570.cpp:263`, `f4g_1407f8e10.cpp:10`, `f4g_141b0e470.cpp:5`). 1 ref (`f4blk_141b10000_7_f4.o`).
- `EnterCriticalSection`/`LeaveCriticalSection`: declarações com `void*`, `_RTL_CRITICAL_SECTION*`, `CRITICAL_SECTION*`, `CriticalSection*` ou `LPCRITICAL_SECTION` (ex.: `f4g_141e22330.cpp:11-12`, `f4g_141fea7a0.cpp:385-386`, `f4blk_142140000_0_f4.cpp:470-471`, `f4blk_1421291f0.cpp:75-78`). 2 refs cada (`f4blk_142140000_0_f4.o`, `Scaleform::Lock`).
- `CRITICAL_SECTION`: struct Windows x64 de **40 bytes** em 9 lugares (`f4g_141fea7a0.cpp:376`, `f4g_141fdbfc0.cpp:277`, `f4g_141efcbe0.cpp:57`, `f4blk_141760000_2_o2.cpp:13,294`, `f4blk_1418f0000_0_o2.cpp:78`, `f4blk_141b10000_c_o2.cpp:273`, `f4blk_141ef0000_e_f4_mhkdisablemathconstructors.cpp:398`): `DebugInfo(8) / LockCount(4) / RecursionCount(4) / OwningThread(8) / LockSemaphore(8) / SpinCount(8)`. `f4blk_142140000_0_f4.cpp:12` confirma "the system's 40-byte one: only its address is used here".
- Todos os imports têm C linkage (`__stdcall` é macro vazia em `shims/intrin.h`), então os nomes não são manglados e **uma única definição `extern "C"` canônica serve para todas as variantes de tipo**; não foi preciso normalizar cópias (ao contrário de `Tls*` em `notes/19-win32-tls.md`).

## Implementação (`build-local/arm64-port/pal_win32.cpp`)

Assinaturas canônicas (`DWORD = uint32_t`):

```cpp
extern "C" {
void     Sleep(uint32_t dwMilliseconds);
uint32_t GetCurrentThreadId(void);
void     InitializeCriticalSection(void*);
void     EnterCriticalSection(void*);
int      TryEnterCriticalSection(void*);
void     LeaveCriticalSection(void*);
void     DeleteCriticalSection(void*);
}
```

- `Sleep`: `svcSleepThread(int64_t(ms) * 1000000LL)` com clamp `ms <= 0x7FFFFFFF` (ns cabe em `s64` positivo); `Sleep(0)` faz yield.
- `GetCurrentThreadId`: `svcGetThreadId(&tid, threadGetCurHandle())` truncado a `uint32_t`; fallback = handle da thread se a syscall falhar.
- `CRITICAL_SECTION`: `PalCriticalSection` de 40 bytes com `RMutex mtx` nos primeiros 8 bytes (slot `DebugInfo`). `RMutex` do libnx/newlib (`_LOCK_RECURSIVE_T`, `{0,0}` = destravado, kernel-backed via `svcArbitrateLock`) dá **recursividade e bloqueio justo sem alocação e sem init**: um `CRITICAL_SECTION` estático zero-inicializado funciona ao receber `EnterCriticalSection` direto. `InitializeCriticalSection` zera e chama `rmutexInit` (`LockCount = -1`); `DeleteCriticalSection` zera; `TryEnterCriticalSection` usa `rmutexTryLock`.
- Headers libnx inclusos dentro de `extern "C"` (libnx.a exporta nomes C; sem isso os símbolos saem manglados e não fecham no link).

Arquivos: `pal_win32.cpp`, `pal_win32_host_stubs.hpp` (stubs libnx só para teste host), `pal_win32/test_pal_win32.cpp`, `build_pal_win32.sh`. `link_partial.sh` agora chama `build_pal_win32.sh` na etapa 0 (então `objects/pal_win32.o` entra no glob `objects/*.o`).

## Comandos e resultado

```bash
source notes/env.sh
bash build-local/arm64-port/build_pal_win32.sh
bash build-local/arm64-port/link_partial.sh
```

- `pal_win32.o`: **0 warnings**, sha256 `4719d04ca77797517e0e92c4eb3a5e1dd3f6a3ea2cfe75bb45e57e4fc7114cdd`.
- Define: `Sleep`, `GetCurrentThreadId`, `InitializeCriticalSection`, `EnterCriticalSection`, `TryEnterCriticalSection`, `LeaveCriticalSection`, `DeleteCriticalSection`.
- Indefinidos: só `memset` (newlib) + `rmutex{Lock,TryLock,Unlock}`, `svcGetThreadId`, `svcSleepThread`, `threadGetCurHandle` (todos C do `libnx.a`, fechados no link).
- Teste de lógica em host com stubs (`pal_win32/host-test.log`): **OK** — `Sleep(0)` yield, `Sleep(2)` ≥1 ms, clamp `0xFFFFFFFF → 0x7FFFFFFF*1e6 ns`, TID estável por thread e distinto entre threads, lock recursivo em `CRITICAL_SECTION` zero-inicializado sem init, exclusão mútua com 4 threads × 500 incrementos (=2000), `Initialize`/`TryEnter`/`Delete`.
- `link_partial.sh` (101 `.o`: 100 jogo + `runtime.o` + `pal_win32.o`): pós-link **2313 únicos / 4527 refs**; categorias `game_cpp 1533/2149`, `game_data 715/2253`, `game_rtti_vtable 50/90`, `entry_linkerscript 15/35`, **`pal_win32 = 0 únicos / 0 refs`** (antes: 5 únicos / 25 refs). `TlsGetValue` também aparece agora como resolvido por `runtime.o`.
- Evidências: `build-local/arm64-port/link/summary.txt`, `link/classification.tsv`, `link/undefined_after_link.tsv`, `pal_win32/build.log`, `pal_win32/host-test.log`, `logs_obj/runtime.cpp.log` (inalterado).
