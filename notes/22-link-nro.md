# 22 — Entrypoint, marcos de boot e link do `f4boot.nro`

Data: 2026-12-24. Escopo: `build-local/boot/link/`, `build-local/boot/norm/`,
`build-local/boot/data/` (reindexação de símbolos) e esta nota. `f4_decomp/` e
`megaton/` **intocados** (`git status --short` vazio); nenhum dado do jogo
versionado nem embutido no NRO; sem USB/MTP/console; **sem Vulkan**
(`-lvulkan`/`-ldeko3d`/`-lvkd3d-shader` ausentes, zero refs `vk*`).
Pelo fact `boot-review-rule`, não exige PR/compare_builds.py nem aprovação de
mantenedor.

## Entregáveis

| arquivo | descrição |
|---|---|
| `build-local/boot/link/boot_entry.cpp` | `int main()` (crt0 libnx), `f4_boot_log` forte, marcos M0..M6, pontes para WinMain/init/loop/shutdown |
| `build-local/boot/link/build.sh` | gera `f4_datablob.o` via `gen_data_asm.py --assemble`, compila `boot_entry.o`, linka tudo, gera `f4boot.elf` + `f4boot.nro` |
| `build-local/boot/link/link.log` (+ `log`) | log da link final, `link rc=0 elapsed=13s`, `BUILD OK (rc=0)` |
| `build-local/boot/link/obj_list.txt` | lista ordenada dos 22.068 `.o` de `build-local/boot/obj/` |
| `build-local/boot/link/static_checks.txt` | evidências de `file`, `nm`, `readelf`, header NRO0, `f4_decomp` limpo |
| `build-local/boot/link/boot.log` | cópia do `sdmc:/switch/f4data/boot.log` do sanity run no Eden |
| `build-local/boot/link/{f4boot.nacp,f4boot.elf,f4boot.nro}` | NACP mínimo, ELF64 AArch64 PIE e NRO |
| `build-local/boot/norm/f4blk_140d30000_6_o2.cpp` | cópia normalizada e instrumentada de init (`FUN_140d360a0`) + loop (`FUN_140d36d50`), sem tocar `f4_decomp/` |

## Comando reprodutível

```bash
cd /home/joseti/Projects/diamondnx
source notes/env.sh
bash build-local/boot/link/build.sh          # completo (regera blob + link + elf2nro)
bash build-local/boot/link/build.sh --link-only   # só entrypoint + link + elf2nro
```

Flags finais do link:
`-std=c++17 -fexceptions -frtti -specs=$DEVKITPRO/libnx/switch.specs
-Wl,--gc-sections -Wl,--allow-multiple-definition -Wl,-z,notext
-Wl,-z,nopack-relative-relocs -L$DEVKITPRO/libnx/lib
-L$DEVKITA64/aarch64-none-elf/lib ... -lnx -lstdc++ -lsupc++ -lm
-Wl,--start-group -lgcc -lc -lsysbase -Wl,--end-group`
(-sem `--unresolved-symbols=ignore-all`, sem `-lvulkan`/`-ldeko3d`/`-lvkd3d-shader`).

Ordem dos objetos: `runtime.o`, `pal_win32.o`, `pal_core.o`, `pal_d3d11.o`,
`@obj_list.txt` (22.068 `.o` do fullcompile), `f4_datablob.o`, `boot_entry.o`,
`boot_stubs.o` (por último, `.global`+`.weak`).

## Marcos implementados (`sdmc:/switch/f4data/boot.log`, append + `fflush`)

- **M0** — `constructor(101)` + `__libc_init_array` chamado explicitamente:
  `fsdevMountSdmc()`, `mkdir`, log de entrada; `f4_boot_log` forte vence os hooks
  fracos de `pal_core.o`/`pal_d3d11.o` e liga `pal_d3d11_set_log`.
- **M1** — arrays `__xi` (`0x142c48858..0x142c48880`, 4 ponteiros) e `__xc`
  (`0x142c18670..0x142c48850`, 24.635 ponteiros) lidos de `f4_datablob` e
  executados em ordem. Por padrão chamam-se os 4 `__xi` e os 7.446 `__xc`
  mapeados para `f4_fn_unresolved` (`ret`), adiando os 17.189 construtores
  compilados reais (evita crash em `FUN_14299fdf0` → tabela de atexit);
  `sdmc:/switch/f4data/f4boot_all_ctors` libera todos. `__libc_init_array`
  da newlib é substituído para não executar os `.init_array` duplicados das
  22k UTs (crash prévio com PC=0x4); a mesma flag libera a execução deles.
- **M2** — `main()` chama `FUN_140d35930` (`WinMain`) com `hInstance=0x140000000`.
- **M3a..M3b** — normalização de `f4blk_140d30000_6_o2.cpp` instrumenta
  `FUN_140d360a0` (`FUN_140d35930::FUN_140d360a0EPv` → ponte → `f4m_140d360a0::FUN_140d360a0Ev`)
  com marcos por etapa. Modo headless rápido (padrão) retorna `true` após M3b
  para exercitar M4/M5/M6 sem depender de subsistemas ainda não normalizados;
  `sdmc:/switch/f4data/f4boot_full_init` desliga o atalho para a triagem.
  As pontes fortes `_ZN13f4m_140d3593013FUN_140d360a0EPv`,
  `...FUN_140d36d50Ev`, `...FUN_140d36e50Ev` vencem os stubs weak de
  `boot_stubs.o` e despacham para os símbolos compilados reais.
- **M4** — retorno de `FUN_140d360a0` (`0x01 OK`).
- **M5** — `Main::FUN_140d36d50` instrumentado: **100 iterações**, uma linha
  `M5 FUN_140d36d50 iter=i/100` por iteração, `svcSleepThread(20ms)` para
  não girar CPU, saída limpa ao completar N (sem girar no `do...while(true)`).
- **M6** — `FUN_140d36e50` (`Main::Shutdown`): no modo rápido, loga e retorna
  sem desreferenciar singletons nulos; `WinMain` retorna `0` ao Eden.

## Iterações de link (até rc=0)

1. `--start-group`/`--end-group` direto no driver `g++` → rejeitado; trocado
   por `-Wl,--start-group`/`-Wl,--end-group`.
2. `FUN_140d360a0`/`FUN_140d36d50`/`FUN_140d36e50` ausentes do fullcompile
   (7 erros de shim em `f4blk_140d30000_6_o2.cpp`: `__time64_t`, `_time64`,
   `HWND`, `GetActiveWindow`) → cópia normalizada instrumentada compilada em
   `build-local/boot/obj/f4blk_140d30000_6_o2.o`; `svcSleepThread` declarado
   `extern "C"` para casar com `libnx.a`.
3. ~500 indefinidos novos da unidade normalizada → `gen_stubs.py` regenerado
   (507.677 → **507.927** stubs, 0 duplicatas com providers).
4. 870 colisões de labels de dados entre `f4_datablob.o` e os `.o` compilados
   → reexecutado `symbol_map.py --objects-dir build-local/boot/obj`
   (1.132.135 símbolos GCC; cobertura de função **89,00%** = 177.808/199.793)
   + `gen_data_asm.py --assemble`, que suprime labels já definidos.
5. 95 símbolos duplicados entre UTs compiladas (Scaleform inline, `operator new`,
   NvAPI vs `pal_core.o`) → `-Wl,--allow-multiple-definition` com PALs antes
   dos `.o` do jogo (PAL vence).
6. `read-only segment has dynamic relocations` (PIE + `-z text`) → `-Wl,-z,notext`.
7. **`read-only segment has dynamic relocations` resolvido, mas `-z pack-relative-relocs`
   de `switch.specs` emitiu `.relr.dyn`, que `elf2nro` NÃO converte** →
   `-Wl,-z,nopack-relative-relocs` produz `.rela.dyn` (320.829
   `R_AARCH64_RELATIVE`, `RELASZ=7.699.896`) que o `elf2nro`/loader aplica
   no NRO (NRO cresceu 101 MB → 108 MB com a tabela de relocações).

## Verificações estáticas (`link/static_checks.txt`)

- `file`: `f4boot.elf` = ELF 64-bit LSB **pie executable, ARM aarch64**
  (188.563.056 B); `f4boot.nro` = 112.779.320 B (~107,6 MiB, ≪ 3,2 GB).
- `nm` confirma **T** para `f4_boot_log`,
  `_ZN13f4m_140d3593013FUN_140d35930EPvS0_S0_` (WinMain 0x140d35930),
  `_ZN13f4m_140d360a013FUN_140d360a0Ev` (init 0x140d360a0),
  `_ZN13f4m_140d36d504Main13FUN_140d36d50Ev` (loop 0x140d36d50),
  `_ZN13f4m_140d36e504Main8ShutdownEv`, além das pontes fortes `f4m_140d35930::*`.
- **`U vk*` = 0**; nenhuma referência a `vk*`/`libvkd3d`/`deko3d`.
- Header **NRO0** em `0x10` (version 0, size 112.762.880, text 28.057.600,
  ro 16.859.136, data 67.846.144, bss 2.899.968); `.dynamic` com `RELA`/
  `RELACOUNT=320829`.
- Nenhum magic de BA2 (`BTDX`) nem arquivos de `Data/` embutidos no NRO:
  o blob vem exclusivamente de `Fallout4.exe` (imagem de dados + relocações).

## Sanity run no Eden (`eden-link-sanity.log`, 12 s)

`tools-local/run_eden_headless.sh build-local/boot/f4boot.nro 12 ...` produziu
`sdmc:/switch/f4data/boot.log` com 136 linhas: M0 → M1 (xi=4, xc_called=7446,
xc_deferred=17189) → M2 → M3a → M3b → M4 `0x01` → M5 `iter=1/100..100/100`
→ M6 `WinMain returned rc=0; clean exit to Eden`, **sem `ExceptionRaised`**.
Cópia em `build-local/boot/link/boot.log`.

## Riscos / próximos passos (boot-verify, boot-triage)

- O boot headless padrão usa o atalho após M3b; o init completo (D3D11 PAL,
  FileFinder, ESM/BA2, JobSystem) e os 17.189 construtores reais ainda não
  foram validados no Eden — habilitar `f4boot_full_init` / `f4boot_all_ctors`
  na triagem iterativa para localizar a primeira falha real (já observada em
  `FUN_14299fdf0` → `FUN_142936bcc` durante M1 com todos os construtores).
- 507.927 símbolos ainda são stubs weak (principalmente das 4.970 UTs com erro
  de compilação); vtables/RTTI de 8 bytes podem corromper vizinhos quando o
  init completo for habilitado.
- `boot-verify` deve reexecutar o Eden a partir de `boot.log` limpo e conferir
  o veredito independentemente.
