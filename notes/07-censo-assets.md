# 07 - Censo de assets do Fallout 4 local (agregados)

- **Data:** 2026-12-23
- **Ferramenta:** `tools-local/censo_assets.py` (somente leitura)
- **Fonte dos números:** instalação local do jogo do usuário, lida apenas para metadados/cabeçalhos; nenhum arquivo do jogo é copiado, gravado ou versionado neste repositório.
- **Autorizacao:** Autorizado pelo owner em 23/12/2026 (somente leitura; apenas agregados).

> **Como ler.** Todos os números vêm do censo da instalação local. Os bytes de textura são os tamanhos *descomprimidos* armazenados nos BA2 (isto é, o custo de memória quando carregados como BCn/ASTC, sem expansão). Nenhum nome de asset aparece aqui: só agregados.

## 1. Totais

| item | valor |
|---|---:|
| Arquivos censados | 505256 |
| Bytes descomprimidos (assets) | 47990344175 (44.69 GB) |
| Bytes comprimidos nos BA2 | 24052728777 (22.40 GB) |
| BA2: razão de compressão (descomprimido/comprimido) | 2.36x |
| BA2 lidos | 62 |

## 2. Categorias

| categoria | arquivos | descomprimido | comprimido |
|---|---:|---:|---:|
| texture | 41974 | 23.96 GB | 13.43 GB |
| audio | 170463 | 5.60 GB | 0.0 KB |
| geometry | 235364 | 6.69 GB | 2.75 GB |
| animation | 17511 | 422.3 MB | 190.8 MB |
| ui | 349 | 24.6 MB | 0.0 KB |
| shaders | 1 | 12.2 MB | 0.0 KB |
| scripts | 10282 | 14.2 MB | 0.0 KB |
| material | 9294 | 3.5 MB | 1.1 MB |
| data | 17170 | 1.32 GB | 609.1 MB |
| video | 19 | 5.02 GB | 5.02 GB |
| other | 2829 | 1.64 GB | 431.0 MB |

## 3. Texturas por formato

| formato | arquivos | descomprimido | % dos bytes de textura |
|---|---:|---:|---:|
| BC4 | 15712 | 7.82 GB | 33.1% |
| BC1 | 13830 | 7.49 GB | 31.8% |
| BC7 | 11471 | 8.21 GB | 34.8% |
| BGRA8 | 330 | 47.8 MB | 0.2% |
| BC3 | 2 | 12.0 MB | 0.0% |
| R8 | 2 | 8.0 MB | 0.0% |
| DXGI_98 | 1 | 2.0 MB | 0.0% |
| **total** | **41348** | **23.58 GB** | 100% |

## 4. Texturas por resolução

| faixa (maior dimensão) | arquivos | descomprimido |
|---|---:|---:|
| <=128 | 755 | 31.8 MB |
| 129-256 | 1083 | 78.9 MB |
| 257-512 | 22237 | 4.74 GB |
| 513-1024 | 14176 | 10.57 GB |
| 1025-2048 | 2972 | 7.39 GB |
| 2049-4096 | 125 | 790.0 MB |

## 5. Texturas: formato × resolução (arquivos)

| formato | <=128 | 129-256 | 257-512 | 513-1024 | 1025-2048 | 2049-4096 |
|---|---:|---:|---:|---:|---:|---:|
| BC4 | 106 | 213 | 12788 | 1823 | 740 | 42 |
| BC1 | 258 | 260 | 5302 | 6005 | 1963 | 42 |
| BC7 | 144 | 539 | 4136 | 6347 | 265 | 40 |
| BGRA8 | 247 | 71 | 11 | 1 |  |  |
| BC3 |  |  |  |  | 1 | 1 |
| R8 |  |  |  |  | 2 |  |
| DXGI_98 |  |  |  |  | 1 |  |

## 6. Extensões (top 25 por bytes)

| ext | categoria | arquivos | descomprimido |
|---|---|---:|---:|
| dds | texture | 41974 | 23.96 GB |
| nif | geometry | 226206 | 5.83 GB |
| bk2 | video | 19 | 5.02 GB |
| fuz | audio | 158065 | 3.36 GB |
| wav | audio | 2467 | 1.68 GB |
| uvd | other | 1422 | 1.50 GB |
| txt | data | 17163 | 893.8 MB |
| xwm | audio | 9931 | 568.6 MB |
| csg | geometry | 6 | 477.2 MB |
| esm | data | 7 | 459.6 MB |
| hkx | animation | 17510 | 422.3 MB |
| bto | geometry | 802 | 262.4 MB |
| btr | geometry | 8271 | 114.3 MB |
| ilstrings | other | 192 | 73.9 MB |
| cdx | other | 6 | 35.5 MB |
| strings | other | 192 | 26.4 MB |
| swf | ui | 344 | 24.5 MB |
| tri | geometry | 79 | 23.8 MB |
| pex | scripts | 10282 | 14.2 MB |
| fxp | shaders | 1 | 12.2 MB |
| dlstrings | other | 192 | 8.5 MB |
| bgsm | material | 8594 | 3.3 MB |
| (sem extensao) | other | 3 | 1.6 MB |
| max | other | 1 | 592.0 KB |
| ssf | other | 714 | 514.8 KB |

## 7. Método

1. Arquivos soltos: caminhada somente leitura no diretório `Data`, somando tamanho por extensão.
2. BA2: leitura do cabeçalho (`BTDX`, versão, tipo `GNRL`/`DX10`, número de arquivos, offset da tabela), das entradas e da tabela de nomes. Nada é extraído para disco.
3. Texturas: para cada DDS dentro de um BA2 `DX10`, descompressão em memória dos primeiros bytes para ler o cabeçalho DDS (magic, largura/altura, mips, fourCC ou DX10/DXGI). O buffer é descartado.
4. Agregação por extensão, categoria, formato e faixa de resolução; saída em JSON + este Markdown.

## 8. Regras respeitadas

- Clone `f4_decomp/` intocado; nenhum build dentro dele.
- Nenhum arquivo do jogo copiado, gravado ou versionado: a ferramenta só agrega números.
- Saídas em `notes/` e `build-local/`, nunca dentro da instalação.

