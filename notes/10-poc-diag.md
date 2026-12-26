# 10 — pocdiag.nro: diagnóstico de tela preta do PoC

Contexto: `poc.nro` abriu no Switch 1 real (fora do applet mode), o laço rodou
e `+` saiu limpo para o hbmenu, mas a tela ficou só preta (o fundo `#0D1117` do
PoC é quase preto). O `pocdiag.nro` separa "clear/apresentação funciona" de
"draw funciona" e grava um log no SD.

## Artefato

- `build-local/switch/pocdiag/pocdiag.nro` — 259.808 B
- SHA-256: `e21d1e8642fc2b4afc07a35baf662b7aed929195630866adbb9ec6a42d4f9953`
- ELF AArch64 PIE estático; NRO0/ASET/NACP/RomFS válidos; shaders
  `ui_vsh.dksh`/`ui_fsh.dksh` no RomFS (`shaders/`).
- Derivado de `build-local/switch/poc/source/main.cpp` (o PoC original não foi
  tocado). Build: `source notes/env.sh && make -C build-local/switch/pocdiag -j`.

## O que ele faz na tela (fases, troca com D-Pad DIREITA)

| Fase | Tela | Significado se aparecer |
|---|---|---|
| 0 (inicial) | **vermelho vivo** (clear 1,0,0,1, sem desenhar) | device, swapchain, clear e present funcionam; o problema está no draw (shader/estado/vértices) |
| 1 | **azul vivo + quadrado branco** grande (2 triângulos, mesmo shader/vértices do PoC) | draw com o pipeline do PoC funciona |
| 2 | menu normal do PoC (3 telas) | tudo funcionando |

Se a tela continuar preta na fase 0, o problema é antes do clear (swapchain /
present) ou o app nem chegou a `graphicsInitialize` — nesse caso `+` não
funcionaria. Apertar `+` a qualquer momento sai para o hbmenu.

## Log no cartão SD

Arquivo `sdmc:/poc_diag.log` (aberto com `fopen("sdmc:/poc_diag.log","w")`,
`fflush` a cada linha). Registra:

- `pocdiag start`, `romfsInit rc=0`
- `gfx: device created`, `gfx: swapchain created fbPerImage=… x2`,
  `shader open ok: romfs:/shaders/ui_vsh.dksh size=512` (ou `shader OPEN FAILED`),
  `shader open ok: … ui_fsh.dksh`, `gfx: vtx block ok cap=…`,
  `gfx: queue created`, `gfx: init OK` (ou `arena reserve FAILED` /
  `graphicsInitialize FAILED`)
- `ui built: verts=… diagFirst=…`
- `frame 0/1/2 slot=… phase=…`, `frames=30`, `frames=120`
- `phase=…` a cada troca
- `loop exit frames=…`, `pocdiag exit ok`

## Como testar

1. Copiar `pocdiag.nro` para `/switch/pocdiag.nro` no SD (via DBI MTP ou leitor).
2. Abrir o hbmenu (title override, como no PoC) e rodar `pocdiag.nro`.
3. Observar a cor: **vermelho** → D-Pad Direita → **azul + quadrado branco** →
   D-Pad Direita → menu; D-Pad Direita volta ao vermelho. `+` sai.
4. Devolver: cor que apareceu em cada fase, e `sdmc:/poc_diag.log` (copiar do SD
   via DBI MTP ou me mandar o conteúdo).

## Próximo passo conforme o resultado

- Preto na fase 0 e `+` sai: investigar swapchain/present (ex.: `deko3d_basic`
  oficial e logs de `gfx:`).
- Vermelho ok, azul+quadrado preto: investigar shader/vértices (comparar com
  `Example02_Triangle` do deko_examples; checar `shader OPEN FAILED` no log).
- Tudo ok: o bug do PoC era o mesmo caminho do quad (será corrigido no `poc.nro`).
