# 22 — Reconhecimento e reconstrução da imagem de dados do Fallout4.exe

Data: 2026-12-24. Escopo: `build-local/boot/data_recon/` e `build-local/boot/data/`;
nota em `notes/`. `f4_decomp/` e `megaton/` intocados; nenhum dado do jogo
versionado; sem USB/MTP/console; toolchain via `source notes/env.sh`.
Entrada: cópia legal local `/home/joseti/HDBACKUP/Fallout4_Linux/game_info/data/Fallout4.exe`
(1.10.163 x64, 65.319.936 B, sha256 em `data_image.json`).

## 1. Scripts e comandos reproduzíveis

```bash
source notes/env.sh
python3 build-local/boot/data_recon/dump_data_image.py
python3 build-local/boot/data_recon/symbol_map.py
python3 build-local/boot/data_recon/gen_data_asm.py --sample-relocs 200 --assemble
python3 build-local/boot/data_recon/gen_data_asm.py --sample-relocs 200 --start-reloc 9000 \
    --out-s build-local/boot/data/f4_datablob_mixed_sample.s --assemble
python3 build-local/boot/data_recon/gen_data_asm.py --assemble     # blob completo
```

Tudo que os scripts produzem fica em `build-local/boot/data/`:

| arquivo | conteúdo |
|---|---|
| `f4_datablob.bin` | imagem de memória das seções não-`.text` (67.817.472 B) |
| `data_image.json` | image_base, blob_base, blob_size, seções (VA, RVA, raw, blob_offset, mapped/zero_tail), sha256, resumo de relocações |
| `relocs_dir64.tsv` | 260.313 linhas `site_va \t target_va \t site_section \t target_section` |
| `addr_to_sym.tsv` | `addr_orig \t classe \t nome_gcc \t unidade` (354.325 linhas) |
| `defined_gcc_symbols.tsv` | símbolos GCC definidos nos `.o` compilados (`mangled \t tipo_nm \t objeto`) |
| `symbol_coverage.tsv`, `symbol_coverage.json` | cobertura do casamento MSVC ↔ Itanium por objeto/agregado |
| `f4_datablob.s`, `f4_datablob.o` | assembly completo (20,8 MB) e objeto AArch64 (79,5 MB, 260.313 relocs `R_AARCH64_ABS64`) |
| `f4_datablob_sample*.s/.o`, `f4_datablob_sample_zeroed.bin` | amostras montadas com `aarch64-none-elf-gcc -c` |

## 2. Layout da imagem de dados

- `ImageBase = 0x140000000`, `SizeOfImage = 0x6cb9000` (`image_end = 0x1406cb9000`),
  `SectionAlignment = 0x1000`, `FileAlignment = 0x200`.
- Excluída apenas `.text` (`VA 0x140001000`, `VSize 0x2c0af8f`). `BLOB_BASE =
  0x142c0c000` (primeira seção não-`.text`), `blob_size = 0x40ad000`
  (67.817.472 B ≈ 65 MiB). As posições relativas ao `ImageBase` são preservadas:
  `offset = VA - BLOB_BASE`; lacunas e cauda `.bss` são zeradas.
- Para obter a imagem completa começando em `ImageBase` (com prefixo `.text`
  zerado, `0x6cb9000` B): `dump_data_image.py --full-image`.

| seção | VA | VSize | raw_size | blob_offset | mapeado | zeros (.bss/pad) |
|---|---|---|---|---|---|---|
| `.interpr` | `0x142c0c000` | `0xa6dc` | `0xa800` | `0x0` | `0xa6dc` | `0` |
| `.rdata` | `0x142c17000` | `0xab3e30` | `0xab4000` | `0xb000` | `0xab3e30` | `0` |
| `.data` | `0x1436cb000` | `0x306b318` | `0x201a00` | `0xabf000` | `0x201a00` | `0x2e69918` |
| `.pdata` | `0x146737000` | `0x354c60` | `0x354e00` | `0x3b2b000` | `0x354c60` | `0` |
| `.tls` | `0x146a8c000` | `0x3571` | `0x3600` | `0x3e80000` | `0x3571` | `0` |
| `.rsrc` | `0x146a90000` | `0xa67a0` | `0xa6800` | `0x3e84000` | `0xa67a0` | `0` |
| `.reloc` | `0x146b37000` | `0x181126` | `0x181200` | `0x3f2b000` | `0x181126` | `0` |

## 3. Relocações DIR64 (tipo 10)

Total: **260.313**, todas do tipo 10 (`IMAGE_REL_BASED_DIR64`), nenhuma
desalinhada (múltiplos de 8). Targets distintos: **75.351 em `.text`** e
**47.591 em dados** (122.942 no total); nenhum target fora da imagem.

| origem → destino | contagem |
|---|---:|
| `.rdata → .text` | 166.653 |
| `.data → .rdata` | 48.257 |
| `.rdata → .rdata` | 26.390 |
| `.data → .data` | 7.635 |
| `.rdata → .data` | 6.615 |
| `.data → .text` | 4.760 |
| `.rdata → .tls` | 2 |
| `.tls → .text` | 1 |

Por destino: `.text` 171.414, `.rdata` 74.647, `.data` 14.250, `.tls` 2.
Por origem: `.rdata` 199.660, `.data` 60.652, `.tls` 1.
Os primeiros 24.635 relocs de `.rdata` (`0x142c18670..0x142c48850`) são o
array `__xc` de construtores CRT (ver `notes/22-boot-cadeia.md`).

## 4. `symbol_map.py`: MSVC ↔ Itanium

- `f4_decomp/build/units/*.json`: **27.037 unidades**, **269.826 funções**
  (269.823 em `.text`) e **776.762 símbolos distintos** em `symbols`
  (776.768 endereços; 4 valores são listas de alias). 1.029 referências são
  placeholders fora da imagem
  (`__ImageBase = 0x140000000`), filtradas pelo intervalo da imagem.
- Casamento de funções: para cada um dos **118 `.o`** em
  `build-local/arm64-port/objects` (116 do jogo + `runtime.o` + `pal_win32.o`),
  acha-se a unidade pelo basename, demanglam-se os símbolos MSVC com
  `llvm-undname` e os símbolos definidos com `nm --defined-only` + `llvm-cxxfilt`,
  e casam-se por assinatura normalizada (sem return type / calling convention /
  `class`/`struct`, `unsigned __int64` → `unsigned long long`), com fallback
  para nome qualificado e nome sem argumentos de template.
  **Cobertura: 1.069 / 1.238 funções das 116 unidades = 86,35%**
  (706 assinatura exata, 363 por nome qualificado/template, 169 sem par).
  Detalhes por objeto em `symbol_coverage.tsv`.
- Dados: os nomes decorados MSVC em `symbols` são traduzidos diretamente para
  Itanium (validado com `aarch64-none-elf-g++ -c` + `nm`):
  - global: `?DAT_1438cc980@@3PAEA` → `DAT_1438cc980`;
  - em namespace: `?DAT_1458d44a0@f4m_140171780@@3VBSFixedString@1@A` → `_ZN13f4m_14017178013DAT_1458d44a0E`;
  - estático local: `?cbuffer@?1??Instance@MemoryManager@@...` → `_ZZN13MemoryManager8InstanceEvE7cbuffer`;
  - vtable: `??_7IAIWorldLocation@f4m_1400036b0@@6B@` → `_ZTVN13f4m_1400036b016IAIWorldLocationE`;
  - RTTI: `??_R0?AVTESForm@f4m_140009eb0@@@8` → `_ZTIN13f4m_140009eb07TESFormE`;
  - literais/constantes e COL: rótulos sintéticos `f4_str_<addr>`,
    `f4_const_<addr>`, `f4_rtti_<addr>`; `__imp_X` → `X`.
- `addr_to_sym.tsv` (354.325 linhas): 1.069 `function` (verificadas em `.o`),
  293.183 `data`, 26.702 `string`, 12.752 `constant`, 8.998 `vtable`,
  7.307 `import`, 2.778 `data_local`, 1.539 `rtti`. Classes desconhecidas
  não recebem nome GCC inventado.

## 5. `gen_data_asm.py`: `.quad` com expressões de link

Gera `.section .data.f4_datablob,"aw",@progbits`, `.balign 8`,
`.global f4_datablob` e, para cada slot DIR64 em ordem de offset:

- lacunas entre slots → `.incbin "f4_datablob.bin", skip, count` (mantém o
  `.s` em 20,8 MB em vez de centenas de MB);
- slot com alvo em dados → `.quad f4_datablob + (T - 0x142c0c000)` (88.899 slots);
- slot com alvo em `.text` → `.quad f4_fn_<T>` (171.414 slots), onde
  `f4_fn_<T>` é `.set` para o símbolo GCC resolvido via `addr_to_sym.tsv`
  **e** confirmado como definido (`T`/`W`) em `defined_gcc_symbols.tsv`;
  caso contrário `.set f4_fn_<T>, f4_fn_unresolved` (stub `ret` em
  `.text.f4_fn_stub,"ax"`). Com os 116 `.o` atuais: **208 aliases resolvidos,
  75.143 stubs** (1.156 relocs apontam para funções do mapa).
- alvo inválido → `.quad 0` (0 ocorrências nesta PE).
- Rótulos de dados: `.global` + `.set <nome_gcc>, f4_datablob + (T - BLOB_BASE)`
  para **56.669 nomes** (incluindo `f4_dat_<addr>` de fallback para cada um dos
  47.591 alvos de dados), pulando nomes já definidos pelos `.o`.

Validação (`aarch64-none-elf-gcc -c`, 0 erros/0 warnings):
`f4_datablob_sample.s` (200 relocs, stub), `f4_datablob_mixed_sample.s`
(200 relocs a partir do índice 9000: 62 aliases GCC reais + 138 stubs),
`f4_datablob_data_sample.s` (8 expressões de dados + 192 de texto) e
`f4_datablob.s` completo (260.313 relocs, 2,6 s, `f4_datablob.o` com
260.313 relocações `R_AARCH64_ABS64`).

## 6. Uso no boot e próximos passos

- `f4_datablob.o` fornece o segmento de dados com ponteiros já endereçáveis
  no layout AArch64 (sem Vulkan, sem dados do jogo versionados).
- Conforme `boot-fullcompile` produz `build-local/boot/obj/*.o`, reexecutar:
  ```bash
  python3 build-local/boot/data_recon/symbol_map.py --objects-dir build-local/boot/obj
  python3 build-local/boot/data_recon/gen_data_asm.py --assemble
  ```
  para substituir os stubs `f4_fn_*` pelos símbolos GCC reais (meta: cobrir
  os 75.351 alvos `.text` distintos, em especial `__xc` e `__xi`).
- O `.data.f4_datablob` deve ser colocado no link do NRO antes/ junto dos
  objetos do jogo; a seção é `aw` porque `.data` e `.tls` são graváveis.
- Convenção de higiene: `f4_decomp/README.md:62-70` não permite incluir bytes
  do jogo no repositório; todos os artefatos binários ficam apenas em
  `build-local/boot/data/` (local, não versionado). Nenhuma mudança em
  `f4_decomp/` ou `megaton/`; pelos fatos do squad `boot-review-rule` e
  `boot-fullcompile-no-review`, o escopo restrito a `build-local/boot/` e
  `notes/` não exige PR/`compare_builds.py` nem aprovação de mantenedor.
