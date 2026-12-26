# 03 — Spike do toolchain Nintendo Switch 1 (devkitA64 + libnx + deko3d)

Status: **OK** — hello-world libnx (`consoleInit`) compila e linka para `.nro`
neste PC, sem `sudo`, com tudo dentro de `tools-local/`.

Data: 2026-12-23
Host: `cachyos-x99` — Linux 7.3.9-1-cachyos, x86_64 (sem Switch físico conectado)
Escopo: apenas toolchain e compilação; **não houve execução em hardware Switch**.

## Resultado em uma linha

`source notes/env.sh && make -C build-local/switch/hello` gera
`build-local/switch/hello/hello_switch.nro` (159.800 bytes, ELF AArch64 PIE
estático com `consoleInit`, `padConfigureInput`, `padUpdate`, `consoleUpdate`)
e o `.elf` correspondente (2.879.224 bytes).

Extras validados de compilação/link (úteis para o PoC menu + 1 célula):

- `build-local/switch/cxx_smoke/` — C++17 (`g++` devkitA64) + `libnx` +
  `deko3d.hpp`, linkado contra `libdeko3d.a`.
- `build-local/switch/deko3d_basic/` — exemplo oficial `deko_basic` do pacote
  `switch-examples`, com shaders GLSL compilados por `uam` e RomFS, gerando
  `.nro` com assets (icon/nacp/romfs).

## Fonte oficial e adaptação necessária (rede)

O acesso direto ao repositório oficial de pacotes do devkitPro a partir deste
host foi bloqueado por Cloudflare:

```text
GET https://downloads.devkitpro.org/packages/  -> 302 -> https://pkg.devkitpro.org/packages/
GET https://pkg.devkitpro.org/packages/        -> HTTP 403 (Cloudflare "Sorry, you have been blocked")
```

Portanto não foi possível baixar `*.pkg.tar.xz` diretamente do
`pkg.devkitpro.org`. Em vez de recorrer a espelhos não oficiais, foi usada a
**imagem Docker oficial publicada pelo próprio devkitPro**, `devkitpro/devkita64:latest`
(Docker Hub), que é construída com `dkp-pacman -S switch-dev switch-portlibs ...`
e contém os pacotes oficiais já instalados em `/opt/devkitpro`.

Ela foi baixada sem `docker`, sem daemon e sem root, via API HTTP do Docker Hub
Registry (`auth.docker.io` + `registry-1.docker.io`), teve cada layer conferido
por SHA-256 e foi extraída apenas em `/opt/devkitpro` para
`tools-local/devkitpro/`. Nada foi instalado fora do diretório do projeto; não
houve `sudo`, `apt`, nem alteração em `f4_decomp/`.

Proveniência da imagem:

- Repositório: `devkitpro/devkita64`, tag `latest` (resolvida em 2026-12-23)
- Index OCI: `tools-local/downloads/manifest-index.json`
- Manifest linux/amd64: `sha256:82575ea78651b530b2e232bb3799cfd1fe331514e053d5f724bb4b28191fb79d`
- Config blob: `sha256:551247dfe0524421b8cb608117a767c77823e76608fa2058f0eb5d5398293641`
  (`created: 2026-02-19T17:58:02.285642469Z`), salvo em
  `tools-local/downloads/config.json`
- Layers (OCI tar+gzip), todos verificados por SHA-256:
  - `sha256:59e22667830bf04fb35e15ed9c70023e9d121719bb87f0db7f3159ee7c7e0b8d` — 28.230.270 B
  - `sha256:74701f26999d7854982cfa51dafd83beeaf644031b943c4cbd0a245139a742a4` — 265.076.006 B
  - `sha256:ea5d3216df1fb580c54c016ee13ff58eb965c0a0b0ef08afd8dfd5a1c03e95a8` — 28.381.973 B
  - `sha256:da5be4661c9ac4e389f9e5f939e58bff7d32bc60569fa7c14e849d5246881691` — 382.982.909 B
- Conteúdo instalado pelo `dkp-pacman` no build da imagem: `switch-dev`,
  `switch-portlibs`, `devkitARM`, `dkp-toolchain-vars`, `hactool`.

Limitação/decisão registrada: se for requisito absoluto baixar os tarballs
`.pkg.tar.xz` direto do repositório pacman do devkitPro, será necessário acesso
não bloqueado a `pkg.devkitpro.org` (ou um mirror oficial). A imagem Docker
oficial acima supre o mesmo toolchain para compilar agora.

## Versões instaladas (banco pacman local em `tools-local/devkitpro/pacman/.../local`)

| Componente | Versão / pacote |
|---|---|
| devkitA64 | `devkitA64-r29.2-1` |
| GCC AArch64 | `devkita64-gcc-15.2.0-7` — `aarch64-none-elf-gcc (devkitA64) 15.2.0` |
| Binutils | `devkita64-binutils-2.45.1-2` — GNU ld 2.45.1 |
| newlib | `devkita64-newlib-4.6.0.20260123-4` |
| libnx | `libnx-4.12.0-1` (inclui `libdeko3d.a`/`libdeko3dd.a` e headers deko3d) |
| deko3d | `deko3d-0.5.0-1` (+ `uam` para compilar shaders) |
| switch-examples | `switch-examples-20260201-1` |
| switch-cmake / catnip | `switch-cmake-1.5.2-1` / `catnip-0.2.0-1` |
| general-tools / hactool | `general-tools-1.4.4-1` / `hactool-1.4.0-3` |
| devkitARM (presente na imagem, não usado neste spike) | `devkitARM-r67.1-1` |

Switches também presentes: `elf2nro` (`tools/bin`), `nacptool`, `npdmtool`,
`build_romfs`, `nxlink`, `uam` e `portlibs/switch` (`switch-portlibs`, inclui
freetype, libpng, SDL2, etc.).

## Layout local

```text
notes/env.sh                      # ambiente (DEVKITPRO, DEVKITARM, DEVKITA64, PATH)
notes/03-switch-toolchain.md      # este documento
tools-local/fetch-devkitpro.sh    # baixa/verifica/extrai a imagem oficial (sem root)
tools-local/downloads/            # cache das layers + manifests + config (673 MB)
tools-local/devkitpro/            # /opt/devkitpro extraído (1,2 GB)
build-local/switch/hello/         # exemplo mínimo libnx consoleInit -> .nro
build-local/switch/cxx_smoke/     # C++17 + deko3d.hpp + libnx -> .nro
build-local/switch/deko3d_basic/  # exemplo oficial deko3d + uam + romfs -> .nro
```

## Ambiente — `notes/env.sh`

`devkita64.sh` do devkitPro fixa `DEVKITPRO=/opt/devkitpro`; como o toolchain
está realocado em `tools-local/devkitpro`, usamos `notes/env.sh`:

```bash
#!/usr/bin/env bash
_ENV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEVKITPRO="$_ENV_DIR/tools-local/devkitpro"
export DEVKITARM="$DEVKITPRO/devkitARM"
export DEVKITPPC="$DEVKITPRO/devkitPPC"
export DEVKITA64="$DEVKITPRO/devkitA64"
export PORTLIBS_ROOT="$DEVKITPRO/portlibs"
export PORTLIBS_PREFIX="$PORTLIBS_ROOT/switch"
export PATH="$DEVKITPRO/tools/bin:$DEVKITA64/bin:$PORTLIBS_PREFIX/bin:$PATH"
unset _ENV_DIR
```

Uso:

```bash
source notes/env.sh
which aarch64-none-elf-gcc elf2nro uam
```

## Como compilar o hello-world

```bash
cd /home/joseti/Projects/diamondnx
source notes/env.sh
make -C build-local/switch/hello clean
make -C build-local/switch/hello -j"$(nproc)"
```

Saída (tempo de build limpo ~0,3 s nesta máquina):

```text
build-local/switch/hello/hello_switch.nro   159.800 bytes
build-local/switch/hello/hello_switch.elf   2.879.224 bytes
build-local/switch/hello/hello_switch.nacp  16.384 bytes
```

O código em `build-local/switch/hello/source/main.c` usa
`consoleInit(NULL)` + `printf`, `padConfigureInput(1, HidNpadStyleSet_NpadStandard)`,
`padInitializeDefault`, `appletMainLoop()`, `padUpdate`, `padGetButtonsDown`
(sai com `+`), `consoleUpdate` e `consoleExit`. O `Makefile` é o template
oficial de aplicação do libnx (`$(DEVKITPRO)/libnx/switch_rules`) com
`TARGET := hello_switch`, `NO_ICON := 1` e metadados NACP
(`APP_TITLE := f4_decomp Switch hello`, autor `f4_decomp port`, versão `0.1.0`).

Verificações de artefato:

```text
$ file build-local/switch/hello/hello_switch.elf
ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV), static-pie linked, ...

$ file build-local/switch/hello/hello_switch.nro
data

$ python3 (parse NRO0 header):
NRO0 em 0x10 (precedido por NroStart de 0x10 bytes)
size_field=143360 (0x23000)
text  off=0x0      size=94208
ro    off=0x17000  size=28672
data  off=0x1e000  size=20480
bss=16384
ASET (asset header) em 0x23000: nacp off=56 size=16384; icon/romfs vazios
NACP contém o título "f4_decomp Switch hello"
```

SHA-256 (build limpo reproduz bit a bit):

```text
2fb137240787df2dbc7896853600b77d25e76047838ee84d320e6197209bda41  build-local/switch/hello/hello_switch.nro
1cf31f3c2fdd1f1a1a8c9e2f36f10cc80827f1e67bc5b4c63ac11778db2182d1  build-local/switch/hello/hello_switch.elf
```

## Extras validados (deko3d / C++17)

```bash
source notes/env.sh
# Exemplo oficial deko3d (C API + shaders uam + romfs)
make -C build-local/switch/deko3d_basic -j"$(nproc)"
# Smoke C++17 + deko3d.hpp + libnx
make -C build-local/switch/cxx_smoke -j"$(nproc)"
```

Resultados:

| Alvo | `.nro` | SHA-256 do `.nro` | Observação |
|---|---:|---|---|
| `hello/hello_switch` | 159.800 B | `2fb13724…7209bda41` | libnx consoleInit (C) |
| `cxx_smoke/cxx_smoke` | 155.704 B | `969f5dff…f284da93c99` | `g++ -std=gnu++17 -fno-rtti -fno-exceptions`, `-ldeko3d -lnx -lm`, instancia `dk::DeviceMaker` |
| `deko3d_basic/deko3d_basic` | 287.097 B | `f25fe88e…9e613a9f` | `uam` gerou `triangle_vsh.dksh`/`color_fsh.dksh`, RomFS embutido (icon/nacp/romfs no ASET) |

`deko3d_basic` foi copiado de
`tools-local/devkitpro/examples/switch/graphics/deko3d/deko_basic` sem
modificações; o build gera `.elf` AArch64 PIE estático e `.nro`.

## Como repetir do zero

```bash
cd /home/joseti/Projects/diamondnx
# 1) Toolchain (rede necessária só aqui; reutiliza layers já verificados)
bash tools-local/fetch-devkitpro.sh latest
# 2) Ambiente
source notes/env.sh
aarch64-none-elf-gcc --version
# 3) Exemplo
make -C build-local/switch/hello clean all -j"$(nproc)"
# 4) Opcional: deko3d e C++17
make -C build-local/switch/deko3d_basic clean all -j"$(nproc)"
make -C build-local/switch/cxx_smoke clean all -j"$(nproc)"
```

O script `fetch-devkitpro.sh`:

1. obtém token anônimo e resolve o manifest `linux/amd64` da tag pedida;
2. baixa cada layer para `tools-local/downloads/layer-XX.tar.gz` via curl e
   **confere SHA-256 e tamanho**; se já existir e bater, reutiliza (execução
   repetida levou ~25 s, sem rede para as layers);
3. extrai os layers em `tools-local/devkitpro-src/`, move `opt/devkitpro` para
   `tools-local/devkitpro/` e apaga o restante do rootfs;
4. exige ~1,9 GB livres durante o procedimento (673 MB de cache + 1,2 GB
   extraído; pico breve com o rootfs temporário).

Para recompilar offline depois de instalado, basta `notes/env.sh`; nenhum
acesso à rede ou root é necessário. Para liberar espaço, pode-se apagar
`tools-local/downloads/` após a extração (o script baixa de novo se preciso).

## Pendências / o que não foi provado

- **Execução em Switch real**: não há console nem emulador neste ambiente; foi
  validado apenas compilar/linkar/inspecionar os `.nro`. Falta carregar
  `hello_switch.nro` em um Switch 1 com homebrew (ex.: hbmenu/Atmosphere) e
  confirmar tela `consoleInit` e saída pelo botão `+`.
- **Tarballs `.pkg.tar.xz` diretos**: impossível neste host pelo bloqueio
  Cloudflare em `pkg.devkitpro.org`; substituídos pela imagem Docker oficial
  do devkitPro com os mesmos pacotes.
- **deko3d em hardware**: `deko3d_basic.nro` compilou e linkou, mas a validação
  de inicialização GPU/swapchain precisa de console real.

## Smoke no hardware Switch 1 (passo manual do usuário)

Status: **PARCIAL** — a verificação estática foi aceita como prova do build
(`hello_switch.nro` com 159.800 B, SHA-256 estável e rebuild idêntico, ELF
AArch64 PIE). A execução no console fica pendente do usuário; este ambiente não
grava no cartão SD nem acessa o console.

Passos para o usuário:

1. Copiar `build-local/switch/hello/hello_switch.nro` para `/switch/` no cartão
   SD (ex.: `/switch/hello_switch.nro`).
2. Inserir o cartão no Switch 1 e abrir o **hbmenu** pelo **Album**, segurando
   **R** ao tocar no ícone.
3. Iniciar `hello_switch` no hbmenu.
4. Confirmar a tela do `consoleInit` com a mensagem e pressionar **+** para
   sair.

Registrar no resultado a versão de firmware do console e do hbmenu (Atmosphere),
junto com a evidência (foto da tela ou log).

### Resultado no hardware (2026-12-23) — PASSOU

O usuário confirmou: `hello_switch.nro` executou no Switch 1 real (serial
`XJE10013192876`) e o hello world apareceu corretamente na tela.

- Cópia: `sd:/switch/hello_switch.nro` enviado via MTP (KIO), tamanho 159.800 B,
  SHA-256 `2fb13724…7209bda41` conferido baixando o arquivo de volta do SD.
- Resultado: tela do `consoleInit` exibida corretamente no hbmenu.
- Firmware e versão do hbmenu ainda não registrados.
- Conclusão: toolchain devkitA64 (gcc 15.2.0) + libnx (4.12.0) validado
  ponta-a-ponta em hardware — compila, linka, gera `.nro` AArch64 e carrega no
  Switch 1. Próximo teste: `poc.nro` (deko3d, menu + célula).
