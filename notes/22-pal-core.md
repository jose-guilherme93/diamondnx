# 22 — PAL Win32 core headless (`build-local/boot/pal/pal_core.o`)

Data: 2026-12-24. Escopo: **somente** `build-local/boot/pal/` e `notes/22-pal-core.md`.
`f4_decomp/` e `megaton/` intocados (somente leitura); nenhum dado do jogo versionado;
sem USB/MTP/console; sem Vulkan. Toolchain: `source notes/env.sh` +
`tools-local/devkitpro/devkitA64/bin/aarch64-none-elf-g++` 15.2.0.

## Entregáveis

| arquivo | conteúdo |
|---|---|
| `build-local/boot/pal/pal_core.cpp` | PAL Win32 core: implementações reais + stubs logados 1× |
| `build-local/boot/pal/include/pal_core.h` | tipos/constantes/structs Win32 LP64 + hooks weak |
| `build-local/boot/pal/include/pal_stub_list.h` | X-macro `PAL_FOR_EACH_STUB(X)` (340 nomes) |
| `build-local/boot/pal/gen_pal_core.py` | gera a lista de stubs e `stub_classification.tsv` |
| `build-local/boot/pal/stub_classification.tsv` | classificação de cada símbolo candidato |
| `build-local/boot/pal/build_core.sh` | build AArch64 → `pal_core.o` (+ `build_core.log`, `pal_core_exports.txt`, `pal_core_undef.txt`) |
| `build-local/boot/pal/host/` | teste de lógica no host com stubs libnx (`ALL PASS`, 0 falhas) |

> `build.sh` neste diretório é do task `boot-pal-d3d11` (`pal_d3d11.o`); para não
> sobrescrever o trabalho paralelo, o build da PAL core está em `build_core.sh`.
> Ambos usam os mesmos flags de compilação.

## Build

```bash
source notes/env.sh
python3 build-local/boot/pal/gen_pal_core.py
bash build-local/boot/pal/build_core.sh
bash build-local/boot/pal/host/build_host_test.sh
```

Flags (idênticos aos especificados, mais `-D_POSIX_C_SOURCE=200809L` para expor
`open/lseek/ftruncate/dirent` no newlib sob `-std=c++17`):

```
aarch64-none-elf-g++ -std=c++17 -fpermissive -D__SWITCH__ -D_POSIX_C_SOURCE=200809L \
  -march=armv8-a+crc+crypto -mtune=cortex-a57 \
  -I tools-local/devkitpro/libnx/include \
  -I build-local/boot/pal/include \
  -I build-local/arm64-port/shims \
  -c build-local/boot/pal/pal_core.cpp -o build-local/boot/pal/pal_core.o
```

Resultado: `ELF 64-bit LSB relocatable, ARM aarch64`, 130.488 B, **0 warnings**,
**477 símbolos exportados, todos `extern "C"` sem mangling** (`nm` conferido),
**47 indefinidos** (apenas newlib/libc/libm/libnx: `open`, `lseek`, `fstat`,
`memalign`, `svcSleepThread`, `threadCreate`, ...).

## Inventário e contagens

Entradas: `build-local/arm64-port/pal/imports_inventory.tsv` (404 linhas / **403
símbolos distintos**; `GFSDK_SSAO_CreateContext_D3D11` duplicado) e a tabela de
imports do PE de `/home/joseti/HDBACKUP/Fallout4_Linux/game_info/data/Fallout4.exe`
extraída com `pefile`: **692 imports em 26 DLLs** (689 nomes + 3 ordinais de
`XINPUT1_3.dll`). União: **721 nomes**, dos quais **614 identificadores C** e
**107 símbolos C++ MSVC manglados / ordinais** (fora do escopo de `extern "C"`;
`MSVCP110`/`MSVCR110` são atendidos por `libstdc++` no port).

Classificação dos **614 identificadores C** (`stub_classification.tsv`):

| categoria | qtd | motivo |
|---|---:|---|
| `real` (implementados aqui) | 96 | PAL core real/headless |
| `stub` (log 1× + retorno neutro) | **340** | demais imports do inventário/PE |
| `exclude_lib` | 158 | newlib/libm/libstdc++/libsysbase/libnx já definem |
| `exclude_explicit` | 18 | `runtime.cpp`, `pal_win32.cpp`, dados CRT |
| `exclude_d3d` | 2 | `D3D11CreateDeviceAndSwapChain`, `CreateDXGIFactory` (PAL separada) |

Além dos 96 candidatos, `pal_core.cpp` exporta mais **37 variantes W/auxiliares
reais** (ex.: `CreateFileW`, `GetMessageW`, `VirtualProtect`, `lstrcmpW`,
`AdjustWindowRectEx`), totalizando **133 funções reais** + **340 stubs** + 3 hooks
weak (`f4_boot_log`, `f4_boot_command_line`, `f4_boot_data_root`) +
`pal_core_log_stub_once` = **477 exports**.

Do inventário de 403 símbolos: **298 são definidos por `pal_core.o`** e **105
são deliberadamente excluídos** (**91** newlib/libnx/libstdc++, **12**
`runtime.cpp`/`pal_win32.cpp`, **2** D3D11/DXGI — ver `stub_classification.tsv`).

**Zero colisões** confirmadas com `build-local/arm64-port/objects/runtime.o`,
`pal_win32.o` e `build-local/boot/pal/pal_d3d11.o` (`comm -12` dos `nm
--defined-only --extern-only` vazio).

## Implementações reais (libnx / newlib / POSIX)

- **Log**: `extern "C" __attribute__((weak)) void f4_boot_log(const char*)` →
  `stdout` + append em `sdmc:/switch/f4data/boot.log` com `fflush` e `mkdir`
  preguiçoso de `sdmc:/switch/f4data`. Entrypoint pode sobrescrever com definição
  forte (a declaração no header **não** tem `weak`, para não rebaixar a definição
  forte do entrypoint). Stubs chamam `pal_core_log_stub_once` (tabela hash de
  1024 slots com CAS atômico): cada nome é logado **1×** como
  `[pal-core] stub <nome>`.
- **Memória**: `VirtualAlloc` (`memalign(0x1000)` + `svcSetMemoryPermission`),
  `VirtualFree`, `VirtualProtect`, `VirtualQuery` (48 B), `GetProcessHeap`,
  `HeapAlloc/HeapFree`, `Global*/Local*` (`malloc/calloc/free`).
- **Arquivos/paths**: mapeamento `C:\...\Data\...` e relativos →
  `sdmc:/switch/f4data/Data/...` ou `sdmc:/switch/f4data/`, com normalização
  `\\?\`, `../`, conversão `\`→`/`, fallback para `<root>/Data/<basename>` e
  **resolução case-insensitive** por componente (sync com o `Data/` do usuário).
  `CreateFileA/W`, `ReadFile`, `WriteFile`, `SetFilePointer(Ex)`,
  `GetFileSize(Ex)`, `CloseHandle`, `FlushFileBuffers`,
  `GetFileAttributesA/W`, `GetFileAttributesExA/W`,
  `FindFirst/NextFileA/W` (glob `*`/`?`, `WIN32_FIND_DATAA` 320 B / `W` 592 B),
  `FindClose`, `DeleteFileA/W`, `CreateDirectoryA/W` (recursivo),
  `GetFileTime`, `SetFileTime`, `SetEndOfFile` (`ftruncate`),
  `GetModuleFileNameA/W`, `GetCurrentDirectoryA/W`, `SetCurrentDirectoryA/W`,
  `GetCommandLineA/W`. `NUL` → `/dev/null`.
- **Strings**: `MultiByteToWideChar`/`WideCharToMultiByte` (UTF-8 ↔ UTF-16LE,
  `WCHAR = uint16_t`, tratamento de `-1`/buffer-zero), `lstrlenA/W`,
  `CompareStringA/W`, `lstrcpyA/W`, `lstrcmpA/W`, `lstrcmpiA/W`,
  `GetEnvironmentVariableA/W`.
- **Threads/sync/timers**: `CreateThread` sobre `threadCreate`/`threadStart`
  (libnx), `ExitThread` → `threadExit` (marca `done` antes), `WaitForSingleObject(Ex)`
  p/ event/mutex/semaphore/thread com `WAIT_OBJECT_0`/`WAIT_TIMEOUT`,
  `CreateEventA/W`, `SetEvent`, `ResetEvent`, `CreateMutexA/W`, `ReleaseMutex`,
  `CreateSemaphoreA/W`, `ReleaseSemaphore`, `QueryPerformanceCounter/Frequency`
  (`armGetSystemTick`/`armGetSystemTickFreq`), `GetTickCount(64)`,
  `GetSystemTimeAsFileTime`, `timeGetTime`. `GetLastError`/`SetLastError` usam
  `__thread`.
- **Janela headless**: `FindWindowA/W` → `NULL` (necessário para
  `FUN_140d360a0` não abortar), `CreateWindowExA/W` e `GetActiveWindow` →
  mesmo `PAL_FAKE_HWND` (`0x00F40001`), `PeekMessageA/W` → 0,
  `GetMessageA/W` → `Sleep(1 ms)` + `WM_QUIT` e retorno 0,
  `RegisterClassA/W`, `ShowWindow`, `TranslateMessage`, `DispatchMessageA/W`,
  `DefWindowProcA/W`, `PostQuitMessage`, `GetClientRect` (1280×720),
  `AdjustWindowRect(Ex)`, `GetSystemMetrics`.
- **Misc**: `CoInitialize(Ex)`/`CoUninitialize` (S_OK), `OutputDebugStringA/W`
  → log, `IsDebuggerPresent` = 0, `SetUnhandledExceptionFilter`, `GetSystemInfo`
  (ARM64, 4 CPUs, 4 KiB page), `GetVersion(Ex)` (Win10),
  `GetACP`/`GetOEMCP`/`GetLocaleInfoA/W`, `LoadLibrary*`/`GetProcAddress`/
  `FreeLibrary`/`GetModuleHandle*` → 0 + log, `ExitProcess` → `exit`.

## Exclusões obrigatórias (não redefinidas)

`Sleep`, `SleepEx`, `GetCurrentThreadId`, `EnterCriticalSection`,
`LeaveCriticalSection`, `TryEnterCriticalSection`, `InitializeCriticalSection`,
`DeleteCriticalSection`, `InitializeCriticalSectionAndSpinCount`,
`TlsAlloc/TlsFree/TlsGetValue/TlsSetValue`, `_Interlocked*`, `__rdtsc`,
`_mm_*`, CRT `*_s` (`runtime.cpp` / `pal_win32.cpp`), símbolos libc/libm/libstdc++/libnx,
`D3D11CreateDeviceAndSwapChain`/`CreateDXGIFactory` (PAL D3D11 separada) e
dados `_HUGE`, `_acmdln`, `_commode`, `_fmode`, `_FInf`.

## Evidências / teste de lógica no host

`build-local/boot/pal/host/build_host_test.sh` compila o mesmo `pal_core.cpp`
com stubs libnx (`host/switch_stubs/`) e roda `host/test_pal_core.cpp`:
**`RESULT ALL PASS (failures=0, logs=3)`** — cobre mapeamento de caminho
Win32→sdmc, leitura/escrita/tamanho/seek, `FindFirstFile*`, UTF-16↔UTF-8,
memória virtual/heap, event/mutex/thread, timers, janela headless e log 1× de
stubs. Log em `host/host-test.log`.

## Próximo passo (integração)

Incluir `pal_core.o` e `pal_d3d11.o` no link do NRO ao lado de `runtime.o` e
`pal_win32.o`; `boot-stubs` deve excluir os 477 símbolos de
`build-local/boot/pal/pal_core_exports.txt` para não gerar duplicatas.
