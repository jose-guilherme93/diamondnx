# 19 - TLS Win32 sobre libnx (runtime/PAL)

Data: 2026-12-24. Escopo: `build-local/arm64-port/` (`f4_decomp/` e `megaton/` intocados).

## Implementação
- `runtime.cpp`: `TlsAlloc`, `TlsFree`, `TlsGetValue`, `TlsSetValue` (assinatura canônica `uint32_t` = Win32 `DWORD`), compiladas com `-D__SWITCH__ -I tools-local/devkitpro/libnx/include`.
- libnx tem só 12 slots TLS (`threadTlsAlloc`); o port reserva **1 slot** com destrutor (`threadTlsAlloc(&pal_tls_table_destructor)`) apontando para uma tabela `void*[256]` por thread (`calloc`/`free`). Cada `threadCreate()` recebe sua própria tabela e libera-a ao sair. `TlsAlloc` usa bitmap atômico global; índice inválido/livre retorna `nullptr`/`0` (`TLS_OUT_OF_INDEXES = 0xFFFFFFFFu`).
- `shims/windows.h` e `shims/Windows.h`: `DWORD` alinhado para `uint32_t` (em LP64 `unsigned long` tem 64-bit, mas Win32 `DWORD` é 32-bit).
- `compile_sample.py`: `rt_flags` inclui `-D__SWITCH__` e `-I libnx/include` para reproduzir `runtime.o`.

## Alinhamento das declarações (sem tocar em `f4_decomp/`)
`f4_decomp` declara `TlsGetValue` com `uint32_t` e `unsigned long`; no devkitA64 (LP64) são tipos distintos → GCC emite `conflicting C language linkage declaration`. `tls_pal/normalize_tls.py` copia `include/` + unidades para `tls_pal/norm/` e aligna só as declarações de `Tls*` para o protótipo canônico `uint32_t`/`void*`/`int`, mantendo números de linha.

## Verificação
```
aarch64-none-elf-g++ -std=c++17 -fpermissive -D__SWITCH__ -march=armv8-a+crc+crypto \
  -mtune=cortex-a57 -I tools-local/devkitpro/libnx/include -Wall -Wextra \
  -c build-local/arm64-port/runtime.cpp -o build-local/arm64-port/objects/runtime.o
python3 build-local/arm64-port/tls_pal/normalize_tls.py --all
```
- `runtime.o` compila com 0 warnings (sha256 `e421cab5da3a83e4957eda5faf554019acf0b208b5d1f639039bb14699417631`); define `TlsAlloc/TlsFree/TlsGetValue/TlsSetValue`, depende só de newlib + `threadTls{Alloc,Free,Get,Set}` do `libnx.a`.
- Normalização nas 116 unidades: **100/116 OK** (mesmo baseline), **0 warnings de linkage conflitante para `Tls*`** (restam 35 de outros símbolos do jogo), **0 objetos com `TlsGetValue` indefinido**; testes individuais `f4blk_1418f0000_6_o2.o` e `f4blk_1414a0000_e_o2.o` fecham `TlsGetValue` ao linkar `runtime.o`.
- Teste de lógica em host com stubs libnx (`TlsAlloc/Set/Get/Free`, índice inválido, free duplo): OK.
- Nota para o jogo: os globals `DAT_145b02960`/`DAT_145b02f18` devem receber índices de `TlsAlloc()` na inicialização do PAL, como no Windows.
