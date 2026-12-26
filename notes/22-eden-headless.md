# 22 — Eden headless: harness de boot sem Vulkan/janela do app

Data: 2026-12-24. Escopo: `tools-local/run_eden_headless.sh`, `build-local/boot/data_probe/`
e este note. `f4_decomp/`, `megaton/` e `~/.config/eden/sdl2-config.ini` **intocados**
(sha256 da config antes/depois: `e418977896e8…c26d`). Nenhum dado do jogo versionado;
sem USB/MTP/console.

## Descoberta: headless real no Eden nightly?

Binário: `tools-local/emulators/eden/nightly/AppDir/bin/eden-cli` (sharun wrapper →
`AppDir/shared/bin/eden-cli`, ELF x86-64, **Eden master 8aeb5cdd3d-master**, nightly 19/12).

| investigação | resultado |
|---|---|
| `--help` | **não existe `--headless`, `--nogui`, `--null`**. Opções: `-c/--config`, `-f/--fullscreen`, `-g/--game`, `-h/--help`, `-m/--multiplayer`, `-p/--program`, `-u/--user`, `-d/--debug`, `-v/--version` |
| `strings` por `headless` | só 5 ocorrências, todas de Vulkan (`VK_EXT_headless_surface`, `vkCreateHeadlessSurfaceEXT`, mensagens de extensão ausente). Nenhum modo headless do frontend |
| `strings` por `null`/`offscreen`/`renderer` | existem `EmuWindow_SDL3_Null`, `EmuWindow_SDL3_VK`, `EmuWindow_SDL3_GL`, `SDL dummy video driver`, `SDL offscreen video driver`, `SDL_VIDEODRIVER`, mas **nenhuma chave de config nem flag CLI para selecionar `EmuWindow_SDL3_Null`**; `backend=0` em config customizada (`-c`) ainda instancia `EmuWindow_SDL3_VK` |
| `SDL_VIDEODRIVER=dummy` | **FALHA** em 0,08 s: `yuzu_cmd/emu_window/emu_window_sdl3_vk.cpp:85: EmuWindow_SDL3_VK: Unable to determine native window backend from SDL properties` (também com `env -u DISPLAY` e com `backend=0`) |
| `SDL_VIDEODRIVER=offscreen` | **FALHA** idêntica (0,08 s) |
| `xvfb-run` / `Xvfb` | **não instalados** |
| `DISPLAY=:0` (Xwayland de Plasma Wayland, ativo) | **FUNCIONA**: `EmuWindow_SDL3_VK: Eden Version: Eden Nightly … (Vulkan)` e o NRO roda |

**Definição adotada de "headless"**: `eden-cli` em `DISPLAY=:0` (sem `SDL_VIDEODRIVER`
forçado), com o **app NRO sem criar janela nem chamar present** (sem `consoleInit`,
sem `deko3d`/`dkQueuePresentImage`, sem `nvx` surface). O Eden cria a janela SDL/Vulkan
do frontend, mas o app boot **não depende de janela, apresentação nem render** —
é exatamente o modo do futuro NRO de boot (lógica + `sdmc:/switch/f4data/boot.log`).
Se o app NRO usar deko3d/present (ex.: `fo4shell.nro`), ele trava em
`dkQueuePresentImage` no Eden (ver `notes/17-nsp-pipeline.md`), mas ainda grava o log.

## Caminhos dos logs

| arquivo | conteúdo |
|---|---|
| `~/.local/share/eden/log/eden_log.txt` | log do Eden (mesma streams de stdout/stderr, com `censor_username=true` substituindo `/home/joseti` por `/home/user`). Rotaciona para `eden_log.txt.old.txt` |
| `~/.local/share/eden/log/eden_gpu.log` | log GPU do Eden (referência em strings; não usado no boot headless) |
| `~/.config/eden/sdl2-config.ini` | config global (`[Renderer] backend=1` = Vulkan, `[Miscellaneous] log_filter="*:Info"`, `censor_username=true`) |
| `~/.local/share/eden/sdmc/switch/f4data/*.log` | **logs do app NRO** gravados via `sdmc:/switch/f4data/` — alvo do harness (`boot.log`, `texdemo.log`, `data_probe.log`) |
| `~/.local/share/eden/sdmc/switch/f4data/Data` | **symlink** → `/home/joseti/HDBACKUP/Fallout4_Linux/game_info/data/Data` (36 GB, 82 entradas) |
| `~/.local/share/eden/play_time/playtime.bin` | ausente; Eden registra `Failed to update play time database!` ao fim — inofensivo |

## Harness: `tools-local/run_eden_headless.sh`

```bash
tools-local/run_eden_headless.sh <nro> [segundos_timeout] [arquivo_saida_log]
# padrões: timeout=20s, saída=build-local/boot/eden-headless.log
```

- `source notes/env.sh` **não é necessário** (não compila; só executa `eden-cli`).
- Env: `DISPLAY=${DISPLAY:-:0}`, `SDL_AUDIODRIVER=dummy`; `SDL_VIDEODRIVER` **não é
  definido** (definir quebra o Eden; `EDEN_SDL_VIDEODRIVER` permite experimentar).
- Roda `timeout -s TERM -k 2 <segundos> eden-cli -g <nro>`, captura stdout+stderr
  (limpa ANSI/NUL), anexa `eden_log.txt` e **todos os `*.log` do sdmc criados após o
  marcador de início** (`find -newer`), grava a captura completa em `<arquivo_saida_log>`
  e **imprime o log do app ao final**.
- `eden_cli_rc=124` (timeout) é **esperado** para apps que entram em loop (o `eden-cli`
  não encerra quando o NRO retorna; timeout é o mecanismo de parada). O script retorna
  `0` se algum `*.log` novo do app apareceu, `1` caso contrário.
- Arquivo `.raw` fica ao lado da saída para depuração.

### Tempo até o app iniciar

| métrica | `fo4shell.nro` | `data_probe.nro` |
|---|---:|---:|
| `Loading <app>` (tempo interno Eden) | 0,245 s | 0,480 s |
| `EmuWindow_SDL3_VK` pronto | 0,105 s | 0,216 s |
| primeiro `*.log` do app em `sdmc` (parede) | **3,17 s** | **3,02 s** |
| última linha do app (parede) | 3,26 s (`pad ok`) | 3,05 s (`RESULT PASS`) |
| overhead do `timeout -k 2` ao encerrar | +2 s | +2 s |

Orçamento prático: **≥ 6 s** para um NRO que só escreve `boot.log` e entra em loop;
**10–20 s** para boot com leitura de dados do jogo.

## Validação executada

1. **App existente (aceitação)** — `fo4shell.nro` (log `texdemo.log`):
   ```bash
   tools-local/run_eden_headless.sh \
     port/switch/fo4shell/fo4shell.nro 6 \
     build-local/boot/eden-headless-fo4shell.log
   ```
   `SCRIPT_RC=0`, `eden_cli_rc=137`; `sdmc/switch/f4data/texdemo.log` capturado com
   `texdemo: start`, `gfx init ok`, `textura … dxgi=71 512x512`, `pad ok, entering loop`,
   `submitted fb/render list` (trava conhecido em `dkQueuePresentImage`, sem
   `first frame presented`). Evidência: `build-local/boot/eden-headless-fo4shell.log`.

2. **Symlink `Data` funcional dentro do NRO** — probe headless novo
   `build-local/boot/data_probe/data_probe.nro` (sem `consoleInit`, sem deko3d, sem
   present; `stat`/`opendir`/`fopen` em `sdmc:/switch/f4data/Data`):
   ```bash
   tools-local/run_eden_headless.sh \
     build-local/boot/data_probe/data_probe.nro 10 \
     build-local/boot/eden-headless-data-probe.log
   ```
   Log `sdmc/switch/f4data/data_probe.log`:
   ```
   data_probe: stat OK mode=040777 isdir=1 size=0
   data_probe: opendir OK entries=82
   data_probe: fopen OK n=8 magic=BTDX
   data_probe: RESULT PASS (symlink Data resolvido)
   ```
   Confirma que o Eden resolve o symlink `sdmc` para os 36 GB da cópia legal do jogo
   e que um NRO **realmente sem janela/present** executa até o fim. Evidência:
   `build-local/boot/eden-headless-data-probe.log`; fonte/Makefile em
   `build-local/boot/data_probe/`.

## Como o harness de boot usará isto

1. Compilar o NRO de boot em `build-local/boot/` (`f4_boot_log` fraco → implementação
   que abre `sdmc:/switch/f4data/boot.log` com `fopen("w")` + `fflush`), **sem
   Vulkan, sem deko3d, sem `consoleInit`/present**. `WinMain` (0x140d35930) →
   `FUN_140d360a0` (init) → `FUN_140d36d50` (loop) deve logar marcos em `boot.log`.
   O `Data` do jogo já está acessível em `sdmc:/switch/f4data/Data` (verificado).
2. Rodar:
   ```bash
   tools-local/run_eden_headless.sh build-local/boot/f4boot.nro 20 \
     build-local/boot/eden-boot.log
   ```
3. O script imprime `sdmc:/switch/f4data/boot.log` ao final e grava tudo (Eden +
   stdout + boot.log) em `build-local/boot/eden-boot.log`; o boot é bem-sucedido
   quando os marcos de `WinMain`/init/loop aparecem e `SCRIPT_RC=0`.
4. Para iterar rápido: `6 s` basta para ver os primeiros marcos; aumentar para
   `20–60 s` ao medir avanço do loop. Não definir `SDL_VIDEODRIVER`.

## Limitações

- O frontend do Eden **sempre abre uma janela Vulkan/SDL** em `:0` (não há modo
  headless de verdade neste nightly); "headless" aqui = app sem janela/present.
- `SDL_VIDEODRIVER=dummy`/`offscreen` e `xvfb-run` não funcionam/disponíveis; sem
  display `:0` não há boot.
- Apps que usam `deko3d` e apresentam frames travam em `dkQueuePresentImage` no Eden
  (o log até esse ponto ainda é capturado).
- Ao encerrar por timeout o Eden tenta gravar `playtime.bin` (ausente) e loga erro
  inofensivo; `~/.config/eden/sdl2-config.ini` é reescrito com o mesmo conteúdo.
