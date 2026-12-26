# 17 — Pipeline de NSP do port (fo4.nsp) e instalação no Switch

Data: 2026-12-23. Primeiro NSP do port ("shell") gerado, verificado e copiado para o SD do Switch.

## O que é

- Projeto: `port/switch/fo4shell/` (app deko3d do texdemo reempacotado; carga a textura real do
  FO4 em `sdmc:/switch/f4data/texdemo.dds`, fallback vermelho, `+` sai).
- Título NACP: **Fallout 4 Switch Port** (autor f4_decomp port, versão 0.1).
- **Title ID: `0100000000ff4000`**; NPDM `fo4shell.json`: application_type=1, `highest_cpu_id=3`
  (permite os 4 núcleos do Switch 1 com o enabler do 4º núcleo), is_64_bit, pool_partition 0,
  svc list completa (base no npdm.json do Megaton).
- Ícone: `port/switch/fo4shell/icon.jpg` (do `goggame-1998527297.ico` da instalação do usuário).

## Artefatos

- `port/switch/fo4shell/fo4shell.elf` / `.nso` (185.554 B) / `.npdm` (972 B) / `.nacp` (16.384 B)
- `dist/fo4.nsp` — **322 KB**, sha256 `891a5771ac008fded520c04e4e5b7bdf1fee1c1c2159be1ccf52871cbf657245`
- Build do NSP: `sh tools-local/make_nsp.sh` (usa `local/tools/hacbrewpack/hacbrewpack`,
  compilado do `rlaphoenix/hacBrewPack` v3.05, e o keyset `local/prod_sanitized.keys`
  derivado de `~/.switch/prod.keys`; o prod.keys tinha chaves malformadas de 34 hex
  (`master_kek_source_*`, `mariko_master_kek_source_*`) que o hacBrewPack recusa, então o
  script filtra para valores 32/64 hex).
- Copiado para o SD: **`sd:/switch/fo4.nsp`** (hash conferido baixando de volta via MTP).

## Como instalar / rodar no Switch

1. No Switch, abrir o **DBI** → Browse SD card → `switch/fo4.nsp` → instalar (Atmosphere + sigpatches).
2. O app aparece no menu inicial como **Fallout 4 Switch Port** (Title ID 0100000000ff4000) e
   roda em **modo aplicação** (3 núcleos garantidos + 4º núcleo com o enabler do usuário, ~3.2 GB).
3. A textura fica em `sd:/switch/f4data/texdemo.dds`. Log em `sd:/switch/f4data/texdemo.log`.

## Notas / limitações

- O `eden-cli` (nightly Dec 19, `tools-local/emulators/eden/nightly`) rejeita o NSP com
  "NCA file has a bad header"/assert (Eden não aceita NSP caseiro sem assinatura retail;
  o RPC "Removed NCA verification bypass"). No hardware com Atmosphère + sigpatches o
  DBI instala normalmente. O mesmo app como **.nro** roda no Eden nightly (o estável
  v0.2.1 quebra qualquer NRO com `std::length_error`).
- O conteúdo do NSP ainda é o shell/texdemo (textura real do FO4 em deko3d). Será substituído
  pelo binário do engine quando o pipeline de compilação/renderer fechar.
- Próximo passo de dados do jogo: `stage` do `Fallout4.exe` + `Data/` para `sd:/switch/f4/`
  (36 GB; copiar em lotes/leitor de SD; falta espaço a confirmar no cartão).

## Correção 1 (24/12): RomFS no Program NCA

O primeiro `fo4.nsp` (322 KB) foi empacotado com `--noromfs`; o app lê os 4 shaders
`*.dksh` do RomFS, então no NSP eles faltavam e o Switch fechava com o erro genérico
("software foi fechado porque ocorreu um erro"). Corrigido: `make_nsp.sh` agora usa
`--romfsdir port/switch/fo4shell/romfs` ("Program NCA RomFS Section: Yes").
Novo `dist/fo4.nsp`: 418 KB, sha256 `39e97ece…` (regerar muda o hash por timestamp).
Ainda não reinstalado/testado no hardware (o console estava em uso).

## Eden e o deko3d

- `eden-cli` nightly (19/12) roda NROs deko3d, mas o nosso app (fo4shell/texdemo)
  **trava em `dkQueuePresentImage`** no Eden (log `texdemo.log` mostra até
  `submitted render list`; não chega a `first frame presented`) — inclusive no
  fallback de cor sólida (sem copy de textura). O mesmo tipo de app apresenta
  no Switch real (o poc.nro mostra o menu). O Eden estável 0.2.1 quebra qualquer
  NRO com `std::length_error`.
- O NSP caseiro (nosso e o fo3.nsp oficial do Megaton) não carrega no Eden:
  `Eden: The NCA file has a bad header` — Eden não aplica sigpatches a NSP homebrew.
