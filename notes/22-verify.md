# 22 — Verificação independente do boot headless (boot-verify)

**Veredito: PASS** (estática PASS + dinâmica PASS; todos os marcos em ordem monotônica, loop iterando, sem crash/abort/trap no Eden).

Data: 2026-12-24 11:43–11:46 (-03:00). Alvo: `build-local/boot/f4boot.nro` (sha256 `cc4d3e43f3a1f7f8607f90c88a09aad6aac9b3d74c5c537a2af1f8e4fdd9bb2c`) e `build-local/boot/f4boot.elf` (sha256 `113cf8ee380479aeabe81bb772bad6ee7c0a3e4fe27cde843ed77a8da5613ded`). Nenhum arquivo em `f4_decomp/`, `megaton/`, PALs ou NRO foi alterado (`git status --short` vazio nos dois repositórios).

## 1. Estática (`build-local/boot/verify/static_checks.txt`, `static_check.py`)

| Checagem | Resultado |
|---|---|
| `f4boot.elf` | ELF64 LSB PIE, AArch64, static-pie linked, 188.563.056 B |
| `f4boot.nro` | magic `NRO0` @0x10, version 0, module_size 112.762.880, arquivo 112.779.320 B; text 28.057.600 / ro 16.859.136 / data 67.846.144 / bss 2.899.968 |
| WinMain `FUN_140d35930` | `0000000000678b88 T _ZN13f4m_140d3593013FUN_140d35930EPvS0_S0_` presente |
| init `FUN_140d360a0` | `T _ZN13f4m_140d360a013FUN_140d360a0Ev` + ponte `T _ZN13f4m_140d3593013FUN_140d360a0EPv` |
| loop `FUN_140d36d50` | `T _ZN13f4m_140d36d504Main13FUN_140d36d50Ev` + ponte `T _ZN13f4m_140d3593013FUN_140d36d50Ev` |
| `f4_boot_log` | `00000000016c4f88 T f4_boot_log` (símbolo forte) |
| Vulkan / vkd3d / deko3d | `U vk*` = 0; `NEEDED` = nenhum; `libvkd3d`, `libvulkan`, `vulkan`, `deko3d`, `vkCreateInstance` = 0 ocorrências no ELF e no NRO |
| string do log | `sdmc:/switch/f4data/boot.log` presente (2× no ELF e 2× no NRO) |
| dados do jogo embutidos | `BTDX` (magic de `.ba2`) = 0 no NRO; tamanho do NRO ≈ 108 MiB vs ~36 GB de `Data/`. Strings `Fallout4.exe`, `.ba2`, `.esm` são literais de código do decompilado, não arquivos de dados |

`STATIC_PASS True`.

## 2. Dinâmica (`tools-local/run_eden_headless.sh build-local/boot/f4boot.nro 120`)

Execução real no Eden nightly `master-8aeb5cdd3d-master`, `DISPLAY=:0`, `SDL_AUDIODRIVER=dummy`, `SDL_VIDEODRIVER` unset; `eden_cli_rc=124` (timeout normal, o CLI não encerra quando o NRO retorna). `HARNESS_RC=0` (boot.log novo encontrado). Capturas em `build-local/boot/verify/`: `boot.log` (136 linhas), `eden_excerpt.log` (127 linhas), `eden_headless.log` (completo), `marker_times.tsv` (tempos de chegada de cada linha), `dynamic_checks.txt`, `run_meta.txt`, `boot.log.prior`.

**Ordem dos marcos (índice da linha em `boot.log`, monotônica):**

| Marco | Linha | Evidência |
|---|---|---|
| M0 | 0 | `M0 entry (f4boot.nro headless, no Vulkan, no consoleInit)` |
| M1 | 1 | `M1 CRT initterm start: xi=5 xc=24636 (mapped data blob)` … `M1 CRT initterm done: xi_called=4 xc_called=7446 xc_deferred=17189 all_ctors=0` |
| M2 | 23 | `M2 WinMain enter (FUN_140d35930)` |
| M3 | 24 | `M3 init enter (FUN_140d360a0), hInstance=0x140000000` |
| M3a | 25 | `M3a COM + paths + FindWindowA`, `[M3a SDM/UserIdentityCache]` |
| M3b | 28 | `[M3b INI/settings/heap]`, `M3 headless fast-path (init truncado apos M3b; ...)` |
| M4 | 30 | `M4 init returned 0x01 (OK)` |
| M5 | 31 | `M5 loop enter (FUN_140d36d50), limit=100`, `M5 FUN_140d36d50 iter=1/100` … `iter=100/100`, `M5 loop done (100 iterations)` (linha 132) |
| M6 | 135 | `M6 WinMain returned rc=0; clean exit to Eden` |

**Iterações do loop: N = 100** (`1/100`..`100/100` contíguas, sem lacunas; `N >= 1` satisfeito).

**Tempo até M5:** 2,787 s desde o início do runner (M0 a 2,776 s; Eden `Loading ...` a 0,415 s; M0→M5 = 0,011 s). `M5 loop done` a 4,829 s; `M6` a 4,840 s. O loop roda com `svcSleepThread(20ms)` por iteração (~2,04 s para 100 iterações).

**Ausência de crash/abort/trap:** 0 ocorrências de `ExceptionRaised`, `Crash`, `Abort`, `TRAP`, `Unhandled`, `SIGSEGV`, `Segmentation`, `Assertion`, `Core::CPU`, `Halt` no log do Eden. Os 6 `<Error>` de `play_time/playtime.bin` são mensagens do frontend do Eden no desligamento por timeout (após 119,987 s), não do NRO. Última linha do `boot.log`: `M6 WinMain returned rc=0; clean exit to Eden`; última linha do log do Eden: a mesma (ecos do app log).

`DYNAMIC_PASS True`.

## 3. Observações (não bloqueantes para este critério)

- O NRO usa o atalho headless documentado em `notes/22-link-nro.md`: o `FUN_140d360a0` real é executado até M3b e então retorna `true`, sem executar o init integral (que falha em M3b por subsistemas INI/settings/heap ainda não normalizados). A cadeia `WinMain → init → loop` é exercitada com os símbolos reais compilados; o init completo permanece para `boot-triage` via flag `sdmc:/switch/f4data/f4boot_full_init`.
- `M1` adia 17.189 construtores `__xc` reais (flag `f4boot_all_ctors`), por compatibilidade com a tabela de atexit/stubs.
- O log do Eden mostra Vulkan apenas como backend do próprio emulador; o NRO não referencia Vulkan, deko3d nem libvkd3d.

## 4. Evidências

- `build-local/boot/verify/static_checks.txt` + `static_check.py`
- `build-local/boot/verify/boot.log` (cópia de `~/.local/share/eden/sdmc/switch/f4data/boot.log` do run independente)
- `build-local/boot/verify/eden_excerpt.log` (cabeçalho + seção `eden_log.txt`, sem dados do jogo)
- `build-local/boot/verify/eden_headless.log`, `eden_headless.log.raw`, `marker_times.tsv`, `dynamic_checks.txt`, `analyze.py`, `watch_log.py`, `run_meta.txt`
- Nenhum arquivo de dados do jogo foi copiado para `build-local/boot/verify/`.
