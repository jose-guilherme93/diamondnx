# 20 - Link parcial Arm64 (100 .o + runtime.o)

Data: 2026-12-24. Escopo: `build-local/arm64-port/` (f4_decomp/ e megaton/ intocados; sem USB/MTP).
Entrada: 100 objetos de `build-local/arm64-port/objects/` (f4_decomp compilados com shims SSE) + `runtime.o` = 101 `.o`.

## Comando reproduzível

`bash build-local/arm64-port/link_partial.sh` (`source notes/env.sh`; `ld` = devkitA64 15.2.0).

Passo 1 — link relocatable (só os `.o`, sem bibliotecas):

```bash
aarch64-none-elf-ld -r --no-demangle -o link/partial-r.o objects/*.o 2> link/ld-r.log
# rc=0; 2338 símbolos indefinidos (nm -u)
```

Passo 2 — link com as bibliotecas do devkitA64 (mesma ordem do driver g++ + `-lnx` do `switch_rules`, `--no-demangle` para nomes exatos):

```bash
GCCDIR="$(dirname "$(aarch64-none-elf-g++ -print-libgcc-file-name)")"
aarch64-none-elf-ld --no-demangle -o link/partial.elf objects/*.o \
  -L"$GCCDIR" -L"$DEVKITA64/aarch64-none-elf/lib" -L"$DEVKITPRO/libnx/lib" \
  -lnx -lstdc++ -lm --start-group -lgcc -lc -lsysbase --end-group \
  2> link/ld-partial.log
grep -oP "undefined reference to \`\K[^']+" link/ld-partial.log \
  | sort | uniq -c | sort -rn > link/undefined_after_link.tsv
```

`rc=1` (esperado: restam símbolos do jogo, da PAL e do script de link do Switch).
`ld-partial.log` tem 4586 linhas `undefined reference`; 4552 são referências listadas individualmente e 34 são linhas-resumo `more undefined references to ... follow` (limite de 10 por objeto), excluídas do TSV.
Nota: `-lstdc++` já incorpora `libsupc++`; `-lsysbase` fornece `__getreent` e os stubs `pthread_*` exigidos por newlib/libstdc++; sem ele sobram 52 refs a `__getreent` e ~55 a `pthread_*`. Com `-lnx` antes do grupo (ordem real do devkitPro) somem também `exit`/`setenv` do `switch_crt0.s`/`newlib.c`.

## Resultado: biblioteca vs jogo vs PAL

| estágio | símbolos únicos | refs |
|---|---:|---:|
| pré-link (`nm -u` nos 100 `.o`, `undefined_symbols.tsv`) | 2345 | 2779 |
| pós-link (`ld` + devkitA64 libs, `link/undefined_after_link.tsv`) | **2318** | **4552** |
| resolvidos no fechamento (presentes no pré, ausentes no pós) | 42 | 306 |
| novos (dependências de membros de lib + script de link) | 15 | 35 |

Dos 42 resolvidos (atribuição por `nm --defined-only` nos `.o`):

| origem | qtd | exemplos |
|---|---:|---|
| `runtime.o` | 11 | `_Interlocked{Decrement,Increment,CompareExchange,Exchange,ExchangeAdd}`, `__rdtsc`, `memcpy_s`, `memmove_s`, `strcpy_s`, `strcat_s`, `_strlwr_s` |
| outros `.o` do jogo | 3 | `BSFixedString::C1/D1`, `_Znwm` (`f4g_1402feba0.o`, `f4g_14021e490.o`) |
| bibliotecas devkitA64 | 28 | `__gxx_personality_v0`, `_Unwind_Resume`, `_ZTVN10__cxxabiv1*`, `_ZdlPvm`, `_Znwm`, `_Znam`, `__dynamic_cast`, `__cxa_throw_bad_array_new_length`, `_ZSt*__throw_*`, `memcpy/memmove/memset/strlen/strchr/strstr/sqrt/sqrtf`, `hkMath::DAT_142db9ea0/eb0`, `BSTArrayAllocatorFunctor<...>` |

**Indefinidos de EH/RTTI/new: 0.** Política `-fexceptions -frtti` + `libstdc++.a/libgcc.a` (fact `arm64-eh-rtti`) confirmada no link: nenhum `__gxx_personality_v0`, `_Unwind_Resume`, vtable `__cxxabiv1*` ou `_ZdlPvm/_Znwm` permanece.

### Categorias pós-link (`link/classification.tsv`)

| categoria | únicos | refs | interpretação |
|---|---:|---:|---|
| `game_cpp` | 1533 | 2149 | funções/métodos/membros estáticos C++ do jogo (esperados: outras UTs ou dados de `Fallout4.exe`) |
| `game_data` | 715 | 2253 | globals/dados (`DAT_*`, `g_*`, `f4m_*::DAT_*`) — esperados do segmento de dados |
| `game_rtti_vtable` | 50 | 90 | vtables/typeinfo do próprio jogo — esperadas |
| `pal_win32` | **5** | **25** | API Win32 a implementar no PAL/Switch |
| `entry_linkerscript` | 15 | 35 | `main`, `_DYNAMIC`, `__got_*`, `__tls_*`, `__tdata_lma*`, `__eh_frame_hdr_*`, `__relro_start`, `_init`, `_fini` (exigidos pelo `switch.ld`/crt0) |

Top indefinidos pós-link: `DAT_1438cc980` (40), `DAT_1438cce00` (40), `DAT_146a8c9c0` (39), `BSTArrayHeapAllocator::Deallocate()` (32), `DAT_14382a4d0` (24), `DAT_1438cce04` (20), `g_vectorfConstants` (18), `f4m_141b9aa00::Json::Value::~Value()` (16), `SettingT<INISettingCollection>::pCollection` (16), `hkVector4f::setRotatedDir(...)` (15).

### PAL Win32 pendente (25 refs, 5 símbolos)

| símbolo | refs | origem |
|---|---:|---|
| `TlsGetValue` | 14 | `hkThreadLocalData`, `hkMonitorTimer`, `f4blk_141820000`, `f4blk_1418f0000` (escopo: `arm64-tls-pal`) |
| `Sleep` | 6 | `BSSafeSleep`, `CacheLock::Acquire`, `CompactingStore::SpinWait` |
| `EnterCriticalSection` | 2 | `Scaleform::Lock::DoLock` |
| `LeaveCriticalSection` | 2 | `Scaleform::Lock::Unlock` |
| `GetCurrentThreadId` | 1 | `f4blk_141b10000_7_f4.cpp` |

Nenhum símbolo `D3D11*`/`DXGI*`/`kernel32`/`user32` além desses 5 aparece nesta amostra; os imports D3D11 do subconjunto são só `D3D11CreateDeviceAndSwapChain`/`CreateDXGIFactory` (ver `notes/16-pal-d3d11.md`) e ficam para as unidades ainda não compiladas.

## Leitura e próximos passos

- A fronteira está limpa: **tudo que é biblioteca (C++ EH/RTTI/new, newlib, libm, pthread/reent via libsysbase/libnx) e runtime.o fecha**; sobram só símbolos do próprio jogo (esperados até compilar as demais unidades e ligar os dados do exe) + 5 shims Win32 do PAL.
- Implementar os 5 símbolos PAL acima (TLS em `arm64-tls-pal`; `Sleep`/`CriticalSection`/`GetCurrentThreadId` sobre `svcSleepThread`/mutex libnx) e usar `-specs=.../libnx/switch.specs` + `switch.ld` no link final do NSO/NSP.
- Evidências: `build-local/arm64-port/link_partial.sh`, `link/ld-partial.log`, `link/undefined_after_link.tsv`, `link/classification.tsv`, `link/summary.txt`, `link/partial-r.o`.
