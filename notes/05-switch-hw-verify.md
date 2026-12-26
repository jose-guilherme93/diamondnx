# 05 — Verificação do smoke test em hardware Switch 1

Status: **PARCIAL / BLOQUEADO no hardware** — o `.nro` foi verificado
estaticamente e é reproduzível, mas **não foi possível** copiá-lo para o cartão
SD nem executá-lo no console. A aceitação da tarefa (`switch-hw-smoke`) **não foi
cumprida**: falta a execução física e a evidência (foto/log).

Data: 2026-12-23
Host: `cachyos-x99` (x86_64 Linux)
Console: Nintendo Switch 1, serial `XJE10013192876` (visto via USB)

## Verificação estática do artefato (passou)

`build-local/switch/hello/hello_switch.nro`:

```text
tamanho:  159.800 B
sha256:   2fb137240787df2dbc7896853600b77d25e76047838ee84d320e6197209bda41
ELF:      ARM aarch64, static-pie (readelf), 2.879.224 B
NRO0:     text 0x17000 @0x0 | ro 0x7000 @0x17000 | data 0x5000 @0x1e000 | bss 0x4000
ASET:     em 0x23000; icon/romfs vazios; NACP 16.384 B em ASET+56
NACP:     título "f4_decomp Switch hello", autor "f4_decomp port"
```

Um `make clean all` (com `notes/env.sh`) **reproduz o mesmo SHA-256** do `.nro`
e do `.elf`, bit a bit. O código-fonte `source/main.c` usa `consoleInit`,
imprime três linhas, inicializa o pad e sai com `HidNpadButton_Plus` (`+`).

## Tentativa no hardware

O console estava conectado por USB em modo **DBI MTP Responder** e foi
acessível por alguns minutos:

- `lsusb`: `057e:201d Nintendo Co., Ltd DBI`, depois `mtp-detect` confirmou
  `Manufacturer: Nintendo`, `Model: Switch`, serial `XJE10013192876`,
  `Device version: 23.5.0` (valor reportado pelo DBI/MTP; **não confirmado**
  como versão de firmware).
- `mtp-files` enumerou 45.857 objetos na storage `0x00010001` (cartão SD):
  `hbmenu.nro` (5.249.349 B) na raiz do SD, `fusee.bin` (112.608 B),
  diretórios de Atmosphere/Hekate e muitos jogos/homebrew.
- `mtp-folders` falhou com `PTP I/O Error` e, logo depois, o console
  reenumerou como `057e:2000` (interface HID, serial `XAW00000000000`).
- `mtp-sendfile build-local/switch/hello/hello_switch.nro ...` retornou
  `No devices`: o modo MTP não estava mais disponível.

**Nada foi gravado no cartão SD** do console.

## O que não foi possível e por quê

- **Copiar o `.nro` para o SD**: a janela MTP fechou antes da escrita e não há
  como reabri-la sem interação física com o console.
- **Executar via hbmenu/Atmosphere**: exige navegar na tela e pressionar `+`;
  este ambiente não tem acesso físico a tela/botões do Switch.
- **Registrar firmware e versão do hbmenu**: dependem da UI do console. O
  `hbmenu.nro` existe no SD, mas não foi possível baixá-lo para inspecionar a
  versão antes de o MTP cair.

## O que falta (execução no hardware do usuário)

1. Com o Switch 1 em mãos, copiar `build-local/switch/hello/hello_switch.nro`
   para `/switch/` no cartão SD (hbmenu) ou abrir via netloader.
2. Abrir o hbmenu, executar o `.nro` e conferir na tela:
   `f4_decomp Switch 1 toolchain spike`,
   `libnx consoleInit OK - Hello from devkitA64 + libnx`,
   `Press + to exit.`
3. Sair com `+` e anexar foto ou log; registrar versões de firmware e hbmenu.
