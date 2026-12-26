# 22 — Gerador de stubs para fechar o link do boot AArch64

Data: 2026-12-24. Escopo: `build-local/boot/link/` + esta nota. Sem alterações em
`f4_decomp/`, `megaton/` ou `build-local/arm64-port/`; sem USB/MTP/console; sem
Vulkan. Pelo fact `boot-review-rule`, não exige PR/compare_builds.py nem
aprovação de mantenedor.

## Arquivos
| arquivo | conteúdo |
|---|---|
| `gen_stubs.py` | coletor/subtrator/classificador/emissor/verificador (CLI reexecutável) |
| `boot_stubs.s` | 132 MB, fonte AArch64 gerada (507.677 símbolos) |
| `boot_stubs.o` | 39 MB, ELF64 AArch64 montado com `aarch64-none-elf-gcc -c` |
| `stubs_summary.json` | contagens, categorias, subtrações e checagem de duplicatas |
| `gen_stubs.log` | log da última geração |

## Comando reprodutível
```bash
cd /home/joseti/Projects/diamondnx
python3 build-local/boot/link/gen_stubs.py
# após um link real:
python3 build-local/boot/link/gen_stubs.py --link-log build-local/boot/link/ld-full.log --link-only
# log opcional de 1ª chamada (DESLIGADO por padrão):
python3 build-local/boot/link/gen_stubs.py --enable-log --log-limit 128
```

## Metodologia
1. **Indefinidos**: se `--link-log` contém `undefined reference to \`...'` (link
   real), usa esses símbolos; enquanto o link não fecha, usa a união de
   `nm -u` sobre todos os `.o` de `build-local/boot/obj/` (22.067 objetos do
   fullcompile concluído, 81,62% de sucesso / 4.970 unidades com erro) e,
   opcionalmente, `--undefined-tsv` (`build-local/arm64-port/link/undefined_after_link.tsv`).
2. **Subtração** (514.272 indefinidos brutos → 507.677 restantes):
   | origem | símbolos removidos do conjunto indefinido |
   |---|---:|
   | definições nos próprios `.o` do jogo (`--defined-only`) | 1.148 |
   | `runtime.o` + `pal_win32.o` + `pal_core.o` + `pal_d3d11.o` + `f4_datablob.o` | 5.270 |
   | aliases `.set` / labels de `f4_datablob.s` (boot-data-recon) | 4.994 |
   | `libnx.a`, `libstdc++.a`, `libm.a`, `libgcc.a`, `libc.a`, `libsysbase.a` | 192 |
   | símbolos de crt0 / `switch.ld` (lista explícita, nunca stubar) | 0 |
3. **Classificação função vs dado**: `llvm-cxxfilt` em lote + padrões
   (`DAT_`, `_DAT_`, `f4_dat_`, `f4_str_`, `f4_const_`, `__imp_`, `_ZT[VIS]`,
   `_ZGV`, `g_`, `^[bfidu][A-Z]`). Nome Itanium que desmangla sem `(` é dado;
   com `(` ou não desmanglável é função.
4. **Emissão**:
   - função (329.627): `.global` + `.weak`, `.type %function`, corpo neutro
     `mov w0,#0; fmov d0,xzr; ret` (GAS rejeita `fmov d0,wzr`; `xzr` é o
     equivalente de zero), sem clobber de x19-x28/x29/x30/SP;
   - dado (178.050): `.global` + `.weak`, `.type %object`, `.size 8`,
     `.zero 8` em `.bss.boot_stubs` com `.align 3`.
   - `.global` **e** `.weak`: o stub é global para satisfazer a aceitação e
     fraco para que uma definição forte de um `.o` compilado depois (ou na
     triagem) vença no link final sem multiple-definition. Reexecutar
     `gen_stubs.py` após o link alinha o conjunto ao link real.
   - log opcional de 1ª chamada (`--enable-log`, padrão **off** para não alagar
     `sdmc:/switch/f4data/boot.log`): guarda `.bss` por símbolo, chama
     `f4_boot_log` fraco via `adrp/add/cbz/blr` (seguro se o hook for nulo),
     preserva x29/x30/SP e devolve `w0=0`, `d0=0`.
5. **Verificação**: `nm --defined-only` em `boot_stubs.o` confere exatamente
   507.677 definições e **zero interseção** com PALs/runtime/blob:

| objeto | definições | duplicatas com `boot_stubs.o` |
|---|---:|---:|
| `build-local/arm64-port/objects/runtime.o` | 68 | 0 |
| `build-local/arm64-port/objects/pal_win32.o` | 10 | 0 |
| `build-local/boot/pal/pal_core.o` | 568 | 0 |
| `build-local/boot/pal/pal_d3d11.o` | 295 | 0 |
| `build-local/boot/data/f4_datablob.o` | 131.814 | 0 |

## Totais e categorias (snapshot final do fullcompile)
- **Total: 507.677 stubs** — **329.627 função (64,94%)** + **178.050 dado (35,06%)**.

| categoria | qtd | interpretação |
|---|---:|---|
| `itanium_func` | 319.241 | métodos/funções C++ mangladas de unidades falhas ou ausentes |
| `data_global` | 156.831 | globais/estáticos C++ (inclui `.bss`/`.data` do jogo) |
| `game_data` | 10.575 | `DAT_*`, `*_DAT_*`, `f4_dat_*` do exe |
| `named_game_func` | 10.307 | funções nomeadas `*_FUN_...` / `FUN_...` |
| `rtti` | 5.454 | `_ZTI` / `_ZTS` (typeinfo/nomes de tipo) |
| `vtable` | 5.188 | `_ZTV` (vtables do jogo) |
| `plain_c_func` | 79 | funções C sem mangling (ex.: `deflate` de zlib) |
| `datablob_or_import` | 2 | `f4_*` / `__imp_*` residuais |

## Riscos e limitações
- **Retorno de ponteiro / vtable**: stub de função devolve `w0=0` (e `d0=0`);
  código que espera `HANDLE`, `IDXGIFactory*`, ponteiro de tabela ou objeto
  recém-construído recebe NULL → risco de deref em 0. PALs reais
  (`pal_core.o`, `pal_d3d11.o`) já cobrem Win32/D3D11/DXGI; o restante é
  tripwire controlado para o boot até M5.
- **Construtores**: construtor stub não inicializa `this` nem chama bases;
  `__xc` (24.635 ponteiros, fact `boot-crt-arrays`) aponta para construtores
  das unidades compiladas, mas qualquer construtor não compilado vira stub
  neutro, podendo deixar objetos globais zerados.
- **Vtables/RTTI de 8 bytes**: 5.188 vtables e 5.454 typeinfo recebem só 8
  bytes zeroados; uma chamada virtual através delas saltaria para endereço 0.
  Para avançar além do init em triagem, aumentar `--data-size` (ex.: 256 para
  vtables) ou recondicionar via `boot-data-recon` (o blob real já contém as
  vtables em `f4_datablob.o` quando resolvidas).
- **Dados com extensão**: arrays/estruturas globais referenciadas por offset
  além de 8 bytes podem ler/escrever fora do stub (corrupção de `.bss`
  vizinho). Expandir `--data-size` conforme necessidade diagnosticada.
- **4.970 unidades com erro de compilação** (top: `instantiating erroneous
  template` 940, `not-declared` 735, `unknown-type` 477) não têm símbolos
  reais; seus símbolos ficam cobertos por estes stubs até normalização em
  `norm/`.
- **Ordem de link**: passar `boot_stubs.o` por último para não mascarar
  definições fortes dos objetos do jogo e das PALs.
