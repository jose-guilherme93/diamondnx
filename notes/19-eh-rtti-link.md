# 19 - Política EH/RTTI/new no link Arm64 (devkitA64)

Data: 2026-12-24. Escopo: link de teste em `/tmp/opencode/eh-probe`, sem tocar `f4_decomp/`, `megaton/` nem USB/MTP.

## Decisão
Manter `-fexceptions -frtti` (padrão GCC; declarar explícito) e linkar `libstdc++` + `libsupc++` + `libgcc` do devkitA64, com `-specs=$(DEVKITPRO)/libnx/switch.specs -lnx` no link final do NSO/NSP.

- `-fno-rtti` é inviável: há **947 `dynamic_cast`** no `f4_decomp`; teste em `f4blk_140720000_9_o2.cpp` falha com `error: 'dynamic_cast' not permitted with '-fno-rtti'`.
- `-fno-exceptions` compila alguns objetos, mas o decomp vem de MSVC `/EHsc`; descartar unwind quebra semântica e não elimina a necessidade de RTTI/`operator new` da libstdc++.
- Runtime mínimo próprio para `__gxx_personality_v0`/`_Unwind_Resume`/vtables RTTI é desnecessário: os símbolos já existem nos archives do devkitA64.

## Flags
Compile (por objeto, como em `compile_sample.py`):
`-std=c++17 -fpermissive -fexceptions -frtti -march=armv8-a+crc+crypto -mtune=cortex-a57 -I f4_decomp/include -I build-local/arm64-port/shims -include build-local/arm64-port/shims/intrin.h`

Link:
`aarch64-none-elf-g++ -nostartfiles -nodefaultlibs -Wl,--start-group <objs> build-local/arm64-port/objects/runtime.o -lstdc++ -lsupc++ -lgcc -lc -lgcc -Wl,--end-group`
(no alvo final: `-specs=$(DEVKITPRO)/libnx/switch.specs -lnx`; `pthread_*`/`__getreent` são fornecidos por libnx/newlib sysbase).

Provedores verificados com `nm --defined-only`:
`__gxx_personality_v0`, `_ZTVN10__cxxabiv1*`, `_ZdlPvm`, `_Znwm`, `__cxa_*` → `libstdc++.a`/`libsupc++.a`; `_Unwind_Resume` → `libgcc.a`.

## Teste mínimo de link (6 objetos EH/RTTI + runtime.o)
Antes do link, `nm -u` listing `__gxx_personality_v0`, `_Unwind_Resume`, `_ZdlPvm`, `_ZTVN10__cxxabiv1{17,20,21}__*`.

```bash
source notes/env.sh
P=/tmp/opencode/eh-probe
aarch64-none-elf-g++ -o $P/min_probe.elf -nostartfiles -nodefaultlibs \
  -Wl,--start-group \
  build-local/arm64-port/objects/{f4blk_140170000_4_o2,f4blk_1401d0000_1_f4,f4blk_140240000_0_f4,f4blk_140480000_9_f4,f4blk_140710000_c_f5,f4blk_140720000_9_o2}.o \
  build-local/arm64-port/objects/runtime.o \
  -lstdc++ -lsupc++ -lgcc -lc -lgcc -Wl,--end-group \
  -Wl,--unresolved-symbols=ignore-all
```

Resultado: `MIN_LINK_RC=0`; símbolos definidos no ELF: `__gxx_personality_v0`, `_Unwind_Resume`, `_ZdlPvm`, `_ZTVN10__cxxabiv117/120/121__*`. **Indefinidos EH/RTTI/new: 0** (só `_start`, ausente por `-nostartfiles`).

## Link dos 100 .o + runtime.o (mesmos archives)
- Sem `--unresolved-symbols`: 2326 símbolos únicos indefinidos → **0 de EH/RTTI/new**; 14 `pthread_*`/`__getreent`/`__libc_lock_*` (esperados sem libnx); 2312 símbolos/dados do próprio jogo (fecham com os 16 `.o` restantes + PAL).
- Com `-Wl,--unresolved-symbols=ignore-in-object-files`: `rc=0` (nenhuma dependência de biblioteca faltando).

Logs: `/tmp/opencode/eh-probe/{link_libstd.log,undef_libstd.txt,min_probe.log,full_probe.log,libdeps.log}`.
