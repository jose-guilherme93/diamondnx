# 15 — TexDemo: textura real do Fallout 4 (BCn) no Switch com deko3d

Data: 2026-12-23. App em `build-local/switch/texdemo/` (base: PoC + `Example04_TexturedCube`).
O worker `tex-real` foi bloqueado pelo provedor no meio (deixou o rascunho do
`main.cpp` e os DDS extraídos); o lead completou e compilou.

## Artefato

- `build-local/switch/texdemo/texdemo.nro` — 310.080 B
- SHA-256: `740d33f19e5a873bae2d787ea40bc67d19765397b1d678fb693612b9da539166`
- AArch64 PIE estático; NRO0/ASET/NACP/RomFS válidos; RomFS com
  `tex_vsh.dksh`, `tex_fsh.dksh` (textura) e `ui_vsh.dksh`, `ui_fsh.dksh` (fallback cor).
- Título NACP: `f4_decomp Tex Demo`.

## O que ele faz

- Lê `sdmc:/switch/f4data/texdemo.dds` (textura DDS com cabeçalho DX10; BC1/BC3/
  BC4/BC5/BC7). Cria `DkImage` no formato BCn correspondente (mip 0), faz upload
  linear→imagem via `dkCmdBufCopyBufferToImage` e desenha um quad texturizado
  cobrindo a tela (shader `sampler2D` com uam; image descriptor set + sampler
  descriptor set).
- Se a textura não carregar, cai para um quad vermelho sólido (`ui_vsh/ui_fsh`).
- Pressionar `+` sai para o hbmenu.
- Log em `sdmc:/switch/f4data/texdemo.log`: `texdemo: start`, `gfx init ok`,
  `textura ... dxgi=... WxH payload=... img=...`, `render list recorded
  (useTexture=1)`, `first frame presented (slot=...)`, `loop exit`, `exit ok`.

## Textura de exemplo usada (extraída do próprio jogo do usuário)

- `build-local/switch/texdemo/sample/PipBoy01_Black.dds` — 2048×2048, DXGI 71 (BC1),
  mip 0, 2.097.300 B (148 de cabeçalho + 2.097.152 de payload BC1).
- Também disponível: `sample/PipBoyLabels01_Black.dds` — 512×512, DXGI 77 (BC3).
- Extraídas de `Data/ccBGSFO4001-PipBoy(Black) - Textures.ba2` pelo
  `build-local/switch/texdemo/tools/extract_ba2_dds.py` (não versionar).

## Como instalar e rodar no Switch

1. Copiar `texdemo.nro` → `sd:/switch/texdemo.nro`
2. Criar `sd:/switch/f4data/` e copiar `PipBoy01_Black.dds` → `sd:/switch/f4data/texdemo.dds`
3. hbmenu (title override) → rodar `texdemo.nro`.
4. Esperado: a textura do Pip-Boy (2048×2048) cobrindo a tela; `+` volta ao hbmenu.
   Se aparecer quad vermelho: a textura não carregou — ver `sdmc:/switch/f4data/texdemo.log`.
5. (Opcional) trocar `texdemo.dds` por `PipBoyLabels01_Black.dds` (BC3) para testar outro formato.
