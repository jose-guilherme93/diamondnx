# 05 — Smoke test em Switch 1 real: hello_switch.nro

Status: **BLOQUEADO** — o `.nro` foi verificado estaticamente, mas não foi possível
executá-lo no console a partir deste ambiente (sem controle físico do Switch).

Data: 2026-12-23

## Artefato alvo

- `build-local/switch/hello/hello_switch.nro` (159.800 B)
- SHA-256: `2fb137240787df2dbc7896853600b77d25e76047838ee84d320e6197209bda41`
- NACP: título `f4_decomp Switch hello`
- Rebuild limpo (`make -C build-local/switch/hello clean all`) reproduz o mesmo
  SHA-256 bit a bit.

## O que foi verificado

- `NRO0` em 0x10: size 0x23000, text 0x17000, ro 0x7000 @0x17000,
  data 0x5000 @0x1e000, bss 0x4000.
- `ASET` em 0x23000: NACP em +56, 16.384 B; ícone e RomFS vazios.
- `.elf` correspondente: ELF64 AArch64, PIE estático.
- `source/main.c`: `consoleInit`, texto, `padUpdate`/`padGetButtonsDown` e saída
  com `HidNpadButton_Plus` (`+`), depois `consoleExit`.

## Console observado

- Switch 1 via USB, serial `XJE10013192876`.
- Durante a sessão esteve em modo **DBI MTP** (`057e:201d`), com o cartão SD
  exposto como storage `0x00010001`; `hbmenu.nro` (5.249.349 B) está na raiz do
  SD.
- A sessão MTP encerrou antes da cópia do `.nro`; o console passou a enumerar
  apenas como HID (`057e:2000`), sem armazenamento acessível.
- Versões de firmware e do hbmenu **não registradas** (não legíveis sem MTP/UI).

## Como executar (pendente, no hardware do usuário)

1. Copiar `hello_switch.nro` para o SD em `/switch/` (renomear se quiser:
   `f4_decomp_hello_switch.nro`).
2. Abrir o hbmenu (Atmosphère) no Switch 1.
3. Selecionar o `.nro` e confirmar que aparece:
   - `f4_decomp Switch 1 toolchain spike`
   - `libnx consoleInit OK - Hello from devkitA64 + libnx`
   - `Press + to exit.`
4. Pressionar `+` e confirmar que volta ao hbmenu.
5. Registrar firmware, versão do hbmenu e foto/log da tela.

## Limitações

- Nenhum cartão SD do Switch está montado neste host e não há emulador Switch.
- Sem entrada física (botões) não é possível abrir o hbmenu nem confirmar a saída
  com `+`; o teste depende de ação do usuário no console.
