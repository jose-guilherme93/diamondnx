# 01 — Inventário técnico do f4_decomp (base do port Fallout 4 → Switch 1)

- **Data:** 2026-12-23
- **Clone analisado:** `/home/joseti/Projects/diamondnx/f4_decomp` (somente leitura)
- **Revisão:** `ac7151ed0bb37ac342190af869627c2e9fe00e5a` — "Credits: Crimson7077" (`git rev-parse HEAD`)
- **Escopo:** Fallout 4 PC 1.10.163, decompilação x86-64 compilada com MSVC 2012; base para port AArch64 (Nintendo Switch 1, devkitA64 + libnx + deko3d)
- **Método:** apenas leitura. Nada foi modificado, compilado ou versionado dentro do clone. Todos os números das seções 1–5 foram **medidos** com os comandos do Apêndice A; apenas a seção 6 contém estimativas, marcadas como tal.
- **Regras do repositório:** o clone não foi tocado, então nenhuma revisão de mantenedor é necessária. Se o port propuser mudanças dentro do `f4_decomp`, o README exige que apenas `src/`, `include/`, `build/units/*.json` e arquivos Markdown mudem; qualquer outro caminho precisa de mantenedor.

## Resumo executivo

| Métrica | Valor medido |
|---|---|
| Unidades (arquivos-fonte) | **27.037** |
| Funções listadas em `build/units` | **269.826** |
| Bytes de código das funções | **39.707.018** (≈39,7 MB) |
| Linhas de código em `src/` | **14.976.306** |
| Tamanho de `src/` em disco | 476 MB |
| Uso de asm inline (`__asm`/`asm`) | **0** |
| Usos de intrinsics SSE `_mm_*` | **49.833** em 3.233 arquivos |
| Unidades que incluem headers de intrinsics MSVC (transitivo) | **14.954** |
| Usos de `_Interlocked*` | **31.524** em 7.574 arquivos |
| `__declspec` | **27.390** em 9.223 arquivos |
| Símbolos importados `__imp_` (referências / distintos) | **8.631 / 1.281** |
| Compiladores MSVC usados | 4 (2012, 2010, 2008, 2005) |

README do projeto: 273.058 de 273.101 funções casadas e 39.782.651 de 39.784.765 bytes casados. A diferença para os totais acima (3.232 funções, 75.633 bytes) são peças geradas pelo compilador (thunks e código de limpeza) que não têm fonte própria.

---

## 1. Como funciona o build de referência

### 1.1 Receita: `build/units/*.json`

19 arquivos JSON (`000.json` … `018.json`, 18 × 1.500 unidades + 37 = 27.037), 89 MB no total. Cada unidade é:

```json
{"source": "src/f4global/f4g_140002460.cpp",
 "compiler": "vs2012",
 "flags": ["/O2", "/GS-", "/MD", "/EHsc", "/GR"],
 "functions": [{"address": "0x140002460", "symbol": "<nome decorado MSVC>", "size": 287}],
 "symbols": {"<nome decorado>": "0x1436cb110", "__imp_Sleep": "0x142c175b8"}}
```

- `source`: o arquivo a compilar; `compiler`: qual dos 4 cl; `flags`: opções do MSVC;
  `include` (opcional, só 2 unidades zlib): pastas adicionais de include;
- `functions`: por função, endereço original no `Fallout4.exe`, nome decorado MSVC e tamanho em bytes;
- `symbols`: para cada nome referenciado pelo código, o endereço original que ele deve resolver (dados, funções externas, imports `__imp_*`).

### 1.2 Compiladores

| Compilador | Versão | Unidades | Para quê |
|---|---|---|---|
| `vs2012` | Visual C++ 2012 Update 5, cl 17.00.61030 | 26.005 | o jogo (f4global 4.669, f4staging 21.335, zlib 1) |
| `vs2008` | Visual C++ 2008 SP1, cl 15.00.30729.01 | 623 | nvapi (todo `src/vs2008`) |
| `vs2010` | Visual C++ 2010, cl 16.00.30319.01 | 397 | libpng/PCRE/expat/zlib (`src/vs2010` 396 + zlib 1) |
| `vs2005` | Visual C++ 2005 SP1, cl 14.00.50727.762 | 12 | objetos XAPO de áudio do DirectX (bloco `141b00000` em f4staging) |

Todos são compiladores "cross" hospedados em x86 (`VC/bin/x86_amd64/cl.exe`) que geram código x64. Nenhum compilador está no repositório; `tools/get_vs*.py` apenas desempacotam os MSIs das imagens oficiais da Microsoft (ver 1.4).

### 1.3 Opções de compilação (flags)

O harness sempre acrescenta `/c /nologo /W3 /Gy` e `/Iinclude` (mais os includes da unidade) antes das flags da receita.

- Conjuntos mais comuns: 13.666 unidades `/O2 /GS- /MD /EHsc /GR`; 8.111 `/O2 /GS- /MD /GR`; 2.087 `/O2 /GS- /MD /EHsc /GR /fp:fast`; 769 `/O2 /GF /MD /GS- /fp:fast /GR`; 621 `/Od /Oi /GS /MD /GR`; 234 `/TC /O2 /GS /GF /Gy /MT /Zl`.
- Flags individuais: `/MD` 26.591, `/GR` 26.579, `/O2` 25.887, `/GS-` 25.113, `/EHsc` 16.344, `/fp:fast` 3.082, `/GS` 1.912, `/GF` 1.434, `/Oi` 847, `/Od` 630, `/MT` 446, `/TC` 402, `/Zl` 398, `/Ob1` 389, `/Ox` 271, `/O1` 249, `/fp:precise` 43, `/GR-` 43.
- Por função: `/O2` 265.766, `/O1` 3.128, `/Ox` 301, `/Od` 631; com `/EHsc` 237.981, sem 31.845.

### 1.4 `tools/` (10 arquivos, 108 KB)

- **`msvc.py`** — localiza e roda os cl. Variáveis `F4_MSVC_ROOT` (2012), `F4_MSVC2010_ROOT`, `F4_MSVC2008_ROOT`, `F4_MSVC2005_ROOT`; no Linux roda sob Wine (`F4_MSVC_PREFIX` = prefixo Wine, criado sob demanda) e monta `INCLUDE` com `VC/include` + headers do SDK (Windows Kits 8.0 para 2012; SDK 7.1 para 2010; WinSDK embutido do VC for Python para 2008).
- **`get_vs2012.py` / `get_vs2010.py` / `get_vs2008.py` / `get_vs2005.py`** — desempacotam os compiladores + SDK a partir das imagens oficiais da Microsoft (ISO do VS2012.5, ISO do SDK 7.1, `VCForPython27.msi`, ISO do Windows SDK Vista) via 7-Zip, sem instalar nada. `get_vs2012.py` chama `unpack_msi()` e o `msi_read.py` lê as tabelas File/Component/Directory do MSI para dar nome e pasta reais a cada arquivo.
- **`msi_read.py`** — leitor de MSI + wrapper do 7-Zip.
- **`build_and_match.py`** (206 linhas) — build + verificação contra o jogo:
  1. lê o `Fallout4.exe` como PE64 (base 0x140000000), seções e diretório de exceção (`.pdata`/unwind);
  2. confere 16 probes SHA-256 de `build/image_check.json` (exige 15 corretas; se não, sai com código 3);
  3. carrega as unidades e compila cada uma com `msvc.py` (ThreadPool, `--jobs`);
  4. compara por função contra a imagem: bytes idênticos **e** cada relocação (tipos 1, 3, 4–9, 11) apontando para o mesmo endereço original (via `functions`/`symbols` da receita);
  5. compara também os dados de exceção (entradas `.pdata`, unwind codes, handlers, tabelas e código de cleanup), contando à parte as funções que só diferem na flag de handler;
  6. `--only TEXT`, `--every K`, `--out results.json` (só nomes, endereços e contagens; nunca bytes do executável). Saída 0 = tudo casa, 1 = alguma função diverge, 3 = imagem errada.
  O executável do jogo **nunca** é impresso nem gravado.
- **`compare_builds.py`** (302 linhas) — a checagem de PR **sem** a cópia do jogo:
  - `plan BASE HEAD --out plan.json`: hash SHA-256 de cada arquivo dos dois checkouts limpos; valida as regras (só `src/`, `include/`, `build/units/*.json`, `*.md`; `--trusted` também `.github/`, `tools/`, `LICENSE`); valida a receita campo a campo; exige que cada função mantenha endereço e tamanho; descobre as unidades alteradas e todos os usuários transitivos dos headers alterados; agrupa unidades que compartilham funções; gera shards.
  - `shard REPO --plan --shard N --out result.json`: faz checkout de base e head no mesmo clone (destrutivo: "what it has checked out is replaced"), compila as unidades do shard nos dois commits e compara por função: digest do código, do tratamento de exceção e dos nomes usados só na exceção.
  - `report --plan RESULT...`: veredito; saída 0 só quando as regras valem e nada difere.
  - `tools/exception_data.json`: lista de **1.186 funções** cujos dados de exceção já divergem do jogo em `main`; nelas a diferença de exceção é tolerada.
- **`image_check.json`**: 16 probes (endereço + tamanho + SHA-256), `need: 15`.

---

## 2. Dependências externas e proprietárias (contagens medidas)

Cada linha conta ocorrências de identificadores por prefixo (proxy superior de acoplamento, não chamadas exatas) e includes do header correspondente no código-fonte.

| Dependência | Natureza / licença | Ocorrências | Arquivos | Includes no fonte |
|---|---|---|---|---|
| **zlib 1.2.7** (`third_party/`) | bundled, licença própria | 4.998 referências a símbolos zlib | 143 | 1 `zlib.h`; 22 arquivos no third_party, só 2 viram unidade (`adler32.c`, `compress.c`) |
| **Havok** | proprietária (Microsoft) | 713.321 identificadores `hk*` | 5.650 | 4.485 includes `hk*` (todos headers reconstruídos em `include/`: `hkPlanarPrelude.h` 3.987, `hkcdRay.h` 134, `hkAabb16.h` 119, `hknpSolverInfo.h` 73, `hkbContext.h` 69, `hkbGeneratorOutput.h` 50, `hknpCollisionTypes.h` 36, `hkMultiMap.h` 17) |
| **Scaleform GFx** | proprietária (Autodesk) | 90.168 identificadores `GFx*`/`Scaleform*`/`FGFx*` | 2.943 | 36 (`Scaleform_GFx_Value.h` 32, `BSScaleformExternalTexture.h` 4 — stand-ins locais) |
| **DirectX 11 / DXGI / DirectXMath** | proprietária (Microsoft) | 3.863 identificadores `D3D*`/`DXGI*`/`D3DX*`/`IDirect3D*` | 189 | 269: `DirectXMath.h` 171, `d3d11.h` 45, `dxgiformat.h` 23, `d3d11_1.h` 5, `dxgi.h` 1 |
| **XAudio2** | proprietária (Microsoft) | 305 identificadores `IXAudio2*`/`XAudio2*` | 43 | 11: `xaudio2.h` 8, `xaudio2fx.h` 3 |
| **NVIDIA nvapi** | proprietária (NVIDIA) | 623 identificadores `NvAPI_*` | 543 (538 em `vs2008`) | 0 (declarados à mão; sem header nvapi na árvore) |
| **Win32 API / CRT** | sistema (Microsoft) | 2.516 usos de tipos núcleo (`HANDLE`, `DWORD`, `HWND`, `CRITICAL_SECTION`…), 8.282 `__stdcall`, 8.631 refs `__imp_` (**1.281 distintos**) na receita | 728 arquivos incluem `windows.h` diretamente (752 linhas); 731 unidades transitivamente | `windows.h` 752 |
| **Intrinsics MSVC** | compilador | 49.833 `_mm_*`, 31.524 `_Interlocked*` | `intrin.h` direto em 8.302 arquivos; transitivo em 14.169 unidades | `intrin.h` 8.302, `xmmintrin.h` 1.730, `emmintrin.h` 751, `tmmintrin.h` 14, `nmmintrin.h` 15, `smmintrin.h` 5, `immintrin.h` 9 |

APIs Win32 mais chamadas no código (contagem de ocorrências): `Sleep` 2.403, `EnterCriticalSection` 805, `GetTickCount64` 176, `WaitForSingleObject` 168, `InitializeCriticalSection` 82, `CreateEventA` 76, `VirtualAlloc` 57, `GetProcAddress` 54, `VirtualFree` 52, `QueryPerformanceCounter` 29, `CreateThread` 13, `LoadLibraryA` 11, `GetSystemInfo` 10, `SetThreadAffinityMask` 4.

Observações:
- Havok, Scaleform, DirectX e XAudio2 são dependências **proprietárias de link**: o repositório tem apenas headers reconstruídos (a partir do PDB/SDK), nenhuma biblioteca. O jogo original linka essas libs x64.
- Os 4.485 includes Havok resolvem todos para stand-ins em `include/` (o maior, `hkPlanarPrelude.h`, tem 1.685.740 bytes e é "o texto completo do SDK" segundo o próprio header).
- Não há nenhum header proprietário de nvapi na árvore; as funções são declaradas manualmente nos arquivos `src/vs2008`.

---

## 3. Bloqueios de portabilidade (contagens medidas)

| Constructo | Ocorrências | Arquivos / unidades |
|---|---|---|
| **asm inline** (`__asm`/`asm`) | **0** | 0 |
| `_emit` | 0 | 0 |
| SSE `_mm_*` | 49.833 | 3.233 arquivos |
| Tipos `__m64`/`__m128`/`__m128d`/`__m128i` | 26.929 | — |
| AVX (`_mm256_*`, `__m256*`) | **0** | 0 |
| `intrin.h` (direto / transitivo) | 8.302 / 14.169 | arquivos / unidades |
| `xmmintrin.h`, `emmintrin.h`, `immintrin.h` (transitivo) | 3.123 / 4.664 / 9 unidades | — |
| `_Interlocked*` | 31.524 | 7.574 arquivos |
| **`__declspec` (total)** | 27.390 | 9.223 arquivos |
| ├ `dllimport` | 8.619 | — |
| ├ `thread` (TLS) | 7.215 | 3.323 arquivos |
| ├ `align` | 6.040 | — |
| ├ `novtable` | 2.757 | — |
| ├ `noalias` | 1.286 | — |
| ├ `noreturn` / `nothrow` | 576 / 562 | — |
| ├ `dllexport` | 233 | — |
| └ `deprecated` / `restrict` / `selectany` / `uuid` / `safebuffers` | 57 / 35 / 4 / 3 / 1 | — |
| `__int64` | 87.867 | — |
| `__forceinline` | 52.939 | — |
| `__restrict` | 8.783 | — |
| `__stdcall` | 8.282 | — |
| `__fastcall` | 4.034 | — |
| `__thiscall` | 45 | — |
| `__vectorcall` | 0 | — |
| `__based`/`__ptr64`/`__ptr32`/`__unaligned`/`__w64` | 82 | — |
| **SEH** `__try` / `__except` / `__finally` | 11 / 4 / 7 | 5 arquivos (`f4blk_142700000_f_o2.cpp`, `f4blk_142820000_1_f4.cpp`, `f4blk_142930000_6_o2.cpp`, `f4blk_142930000_7_f5.cpp`, `f4blk_142930000_7_o2.cpp`) |
| Exceções C++ `throw` / `catch (` | 39.580 / 322 | `/EHsc` em 237.981 funções |
| RTTI `dynamic_cast` / `typeid` | 954 / 8 | `/GR` em 26.579 unidades |
| `wchar_t` | 2.987 | 572 arquivos; 1.051 literais largos `L"` |
| `long` | 91.214 | — |
| `#pragma pack` | 695 | — |
| `#pragma push_macro` / `pop_macro` | 17.780 / 17.780 | — |
| `__rdtsc` / `__cpuid` / `_mm_pause` | 743 / 11 / 1 | 430 / 4 / 1 arquivos |
| `static_assert` / `offsetof` | 3.820 / 4.169 | — |
| `_WIN32` / `_MSC_VER` (condicionais) | 356 / 950 | 76 / 67 arquivos |

Leitura: o maior bloqueio quantitativo é o conjunto **intrinsics x86 + `__declspec` + dialeto MSVC**, não asm (que é zero). Não há AVX: o código é SSE1/SSE2 (mais 20 unidades com headers SSE4). Os 3.323 arquivos com TLS e os 5 arquivos com SEH são focos pequenos e bem delimitados.

---

## 4. Tamanho por subsistema

| Subsistema | Arquivos | Linhas | Disco | Unidades | Funções | Bytes de código | % linhas |
|---|---:|---:|---:|---:|---:|---:|---:|
| `src/f4staging` | 21.347 | 13.477.236 | 415 MB | 21.347 | 264.136 | 34.992.339 | 89,99% |
| `src/f4global` | 4.669 | 1.310.764 | 53 MB | 4.669 | 4.669 | 4.255.684 | 8,75% |
| `src/vs2008` | 623 | 28.399 | 2,5 MB | 623 | 623 | 215.525 | 0,19% |
| `src/vs2010` | 396 | 159.648 | 6,2 MB | 396 | 396 | 243.443 | 1,07% |
| `src/third_party` | 2 | 259 | 20 KB | 2 | 2 | 27 | 0,00% |
| **Total `src/`** | **27.037** | **14.976.306** | **476 MB** | **27.037** | **269.826** | **39.707.018** | 100% |

Fora de `src/`: `include/` 94 headers (2,2 MB; `hkPlanarPrelude.h` 1.685.740 B e `hknpCollisionTypes.h` 93.600 B dominam), `third_party/zlib-1.2.7` 22 arquivos (456 KB), `build/units` 19 JSON (89 MB).

Estatística dos tamanhos de função (269.826 funções): mínimo 3 B, mediana 71 B, p90 298 B, p99 1.386 B, máximo 35.688 B, média 147,2 B. `f4global` tem 1 função por arquivo; `f4staging` tem em média 12,4 funções por arquivo (264.136 / 21.347).

---

## 5. O que dá para compilar sem a cópia do jogo

**Resposta curta:** compilar não precisa do jogo; *casar* precisa. Mas o script de build+match não roda sem a imagem, e o build completo exige os compiladores MSVC + SDK, que também não estão no repositório.

1. **O jogo só é necessário para a comparação.** `build_and_match.py` exige `--image`, valida os 16 probes SHA-256 antes de compilar qualquer unidade e termina com código 3 sem a cópia. `compare_builds.py` nunca lê a imagem: compara dois checkouts do próprio fonte entre si.
2. **Compilar unidades isoladas também não precisa do jogo.** O caminho `msvc.py` + `compile_unit()` precisa apenas de cl.exe + headers do SDK + `include/` da árvore. Exemplo (equivalente ao que o harness faz):
   `python3 tools/msvc.py --compiler vs2012 /c /nologo /W3 /Gy /O2 /GS- /MD /EHsc /GR /Iinclude src/f4global/f4g_140002460.cpp /Fo/tmp/opencode/u.obj`
   com `F4_MSVC_ROOT` e `F4_MSVC_PREFIX` definidos.
3. **O que é preciso baixar da Microsoft (nada do jogo):** VS2012.5 + Windows 8 SDK (`get_vs2012.py`), SDK 7.1/VS2010 (`get_vs2010.py`), VS2008 SP1 (`get_vs2008.py`), VS2005 SP1 (`get_vs2005.py`); no Linux, Wine + 7-Zip. Neste host há `wine` e `7z`, mas **nenhum MSVC** (`F4_MSVC_ROOT` não definido).
4. **O que compila hoje com ferramentas que existem neste host** (medido; amostras determinísticas):
   - **devkitA64 g++ 15.2.0 (o toolchain Switch local), `-fsyntax-only -w -Iinclude`:**

     | Amostra | Arquivos | Passam | Falham | Falhas por header MSVC ausente | Outras falhas |
     |---|---:|---:|---:|---:|---:|
     | `f4global` (1 em 20) | 234 | 26 (11,1%) | 208 | 137 | 71 |
     | `f4staging` (1 em 100) | 214 | 29 (13,6%) | 185 | 130 | 55 |
     | `vs2010` `.c` (1 em 10) | 40 | 26 (65,0%) | 14 | 0 | 14 |
     | `vs2008` (1 em 10) | 63 | 27 (42,9%) | 36 | 0 | 36 |

     Motivos mais comuns: `intrin.h` ausente (94 em f4staging, 70 em f4global), `emmintrin.h` (30/54), `windows.h` (6), `xmmintrin.h` (4/5), `expected … before … token` (dialeto MSVC, sobretudo `__declspec` em vs2008) e problemas C89 em vs2010.
   - **gcc 16.2.1 do host:** 150 de 396 arquivos `.c` de `vs2010` passam em `-fsyntax-only` (37,9%).
   - **g++ 16.2.1 do host:** 51 dos primeiros 200 de `f4global` passam (25,5%) com `-Iinclude`.
   - **clang 23 com `--target=x86_64-pc-windows-msvc`:** 3 de 200 (1,5%) — sem a CRT/SDK da Microsoft não há `string.h`/`intrin.h`.
5. **Dependência transitiva de headers MSVC:** 14.954 unidades incluem `intrin.h`/`xmmintrin.h`/`emmintrin.h`/`immintrin.h`; 731 incluem `windows.h`; só 483 unidades não incluem nenhum header de SDK/CRT externo transitivamente.
6. **Conclusão:** sem o jogo dá para (a) compilar um subconjunto com MSVC + SDK e (b) validar mudanças com `compare_builds.py` em dois checkouts. Com o toolchain AArch64 atual, ~11–14% das unidades amostradas passam numa checagem de sintaxe "crua" — o resto exige a camada de compatibilidade (shims de `intrin.h`, `windows.h`, `__declspec` etc.). A verificação de matching (a razão de existir do repositório) é impossível sem a cópia do jogo.

---

## 6. Top-10 riscos para AArch64 com estimativa de esforço

Contexto: o critério de "match" byte a byte é específico de x64/MSVC 2012; num port AArch64 o critério deixa de ser igualdade de bytes e passa a ser **equivalência funcional**. Alvo confirmado pelo owner: modo aplicação via forwarder NSP (~3,2 GB de RAM, 3 núcleos de aplicação; 4º núcleo depende de CFW). Prioridade do owner: a fundação deve ser pensada para **4 núcleos desde já** (job system, afinidade, filas lock-free), não como otimização posterior. As estimativas abaixo são de esforço em semanas de uma pessoa, marcadas como estimativa (os números de evidência são medidos).

| # | Risco | Evidência medida | Impacto no PoC (menu + 1 célula) | Esforço estimado (PoC / port completo) |
|---|---|---|---|---|
| 1 | **Havok** (física, colisão, animação) — proprietário, só binário x64 Windows; a árvore tem apenas headers reconstruídos | 713.321 refs `hk*`, 5.650 arquivos, 4.485 includes | alto: colisão/animação da célula precisa de stub ou substituto | 2–4 sem (stub mínimo) / 16–28 sem (substituir por Bullet/Jolt ou reimplementar) |
| 2 | **Scaleform GFx** (UI) — proprietário, x64; o menu do PoC é Scaleform | 90.168 refs `GFx*`/`Scaleform*`, 2.943 arquivos | alto: o menu precisa ser reimplementado (deko3d texto/imGui) | 3–6 sem (menu mínimo) / 16–24 sem (UI completa) |
| 3 | **Intrinsics SSE → NEON** (`_mm_*`, `__m128`) | 49.833 usos em 3.233 arquivos; 14.954 unidades com headers de intrinsics; 0 AVX | médio-alto: math/render/colisão usam SSE2 intensamente | 3–6 sem (sse2neon + subset) / 8–14 sem (todos os padrões) |
| 4 | **Superfície Win32/CRT** (threads, mutex, eventos, memória virtual, imports) | 1.281 símbolos `__imp_` distintos; `Sleep` 2.403; `EnterCriticalSection` 805; `VirtualAlloc` 57 | alto: precisa de camada de shims sobre libnx (threads, svc, mutex) | 3–5 sem / 6–10 sem |
| 5 | **Dialeto C++ MSVC + ABI** (`__declspec`, `__int64`, `__forceinline`, `#pragma pack`, vftables/RTTI/name mangling/EH) | 27.390 `__declspec` em 9.223 arquivos; 87.867 `__int64`; 52.939 `__forceinline`; 695 `#pragma pack`; 39.580 `throw`; 954 `dynamic_cast`; 528.273 namespaces `f4m_*` com cópias locais de tipos (risco de ODR) | muito alto: GCC 15 rejeita boa parte sem camada de compatibilidade | 4–8 sem / 8–16 sem |
| 6 | **TLS `__declspec(thread)`** | 7.215 usos em 3.323 arquivos | médio: init estático do jogo depende de TLS | 1–2 sem / 2–4 sem |
| 7 | **Modelo de dados LLP64 vs LP64 e `wchar_t`** | `long` 91.214; `wchar_t` 2.987 em 572 arquivos; 1.051 literais `L"` (Windows wchar_t = 2 B; AArch64 GCC = 4 B) | médio: layouts de structs do PDB assumem 4/2 bytes | 2–4 sem / 4–8 sem |
| 8 | **DirectX 11 → deko3d** | 3.863 refs D3D/DXGI em 189 arquivos; `DirectXMath.h` 171 unidades; `d3d11.h` 45 | alto: render do menu/célula | 3–6 sem / 12–24 sem |
| 9 | **Áudio XAudio2 + nvapi** | XAudio2: 305 refs em 43 arquivos; nvapi: 623 refs em 543 arquivos | baixo no PoC: nvapi pode ser stub; áudio é opcional no PoC | 3–5 sem (nvapi stub 1 sem + áudio audren 2–4 sem) / 6–10 sem |
| 10 | **Orçamento de memória/desempenho e threading** | 39,7 MB de código x64 + dados do jogo; alvo 3,2 GB / 3 núcleos, com fundação para 4 núcleos; `__rdtsc` 743; `_Interlocked*` 31.524 | médio: Tegra X1 é muito mais lento que um PC; overclock (CPU/GPU/RAM) precisa de validação térmica no hardware do usuário | 2–4 sem (harness de perfil) / contínuo (8+ sem) |

Observações:
- As duas maiores fontes de risco não são de código do decomp, e sim das **bibliotecas proprietárias** (Havok e Scaleform), que não têm fonte nem build ARM64 disponível na árvore.
- O risco 3 é o mais "mecânico": sse2neon cobre a maior parte de SSE2, mas não `_Interlocked*` (31.524 usos), `__rdtsc` (743) nem `__cpuid` (11), que precisam de shims próprios (`__atomic`, `cntvct_el0`, stub de cpuid).
- O risco 5 cresce com a estratégia de link: 528.273 namespaces `f4m_*` significam que cada função carrega sua própria cópia de tipos, e cópias podem divergir (ODR). Para o PoC, o caminho mais curto é compilar só o subconjunto do menu + 1 célula com `-fpermissive`-style shims em vez de linkar tudo.

---

## Apêndice A — Comandos usados

Todos rodados a partir de `/home/joseti/Projects/diamondnx/f4_decomp` (somente leitura), salvo indicado. `G=`/`C=` são atalhos de `grep -r ... src --include='*.cpp' --include='*.c'`.

```bash
# estrutura
git rev-parse HEAD
find src -type f | wc -l; du -sh src
for d in src/f4staging src/f4global src/vs2008 src/vs2010 src/third_party; do
  find $d -type f | wc -l; du -sh $d; done
find src -type f | sed 's/.*\.//' | sort | uniq -c | sort -rn
find src -type f \( -name '*.cpp' -o -name '*.c' \) -print0 | xargs -0 wc -l | \
  awk '$2=="total"{s+=$1} END{print s}'          # linhas (soma de todos os lotes do xargs)

# receita de build (script lido de /tmp/opencode/analyze_units.py)
python3 analyze_units.py     # unidades, funções, bytes, compiladores, flags, includes
python3 analyze_units2.py    # por subsistema, otimização, exceções, símbolos

# asm / intrinsics / declspec / SEH
grep -rEo '\b(__asm|_asm)\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\basm\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\b_mm_[a-z0-9_]+' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\b__m(64|128|128d|128i|256|256d|256i)\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\b_mm256_[a-z0-9_]+' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '__declspec' src --include='*.cpp' --include='*.c' | wc -l
grep -rhoE '__declspec\([a-z ]+' src --include='*.cpp' --include='*.c' | sort | uniq -c | sort -rn
grep -rEo '__try\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '__except\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '__finally\b' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\b_Interlocked[A-Za-z0-9_]*' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\bthrow\b' ... ; grep -rEo '\bcatch[[:space:]]*\(' ...
grep -rEo '\bdynamic_cast\b' ... ; grep -rEo '\btypeid\b' ...

# dependências externas
grep -rEo '\bhk[A-Za-z0-9_]+' src --include='*.cpp' --include='*.c' | wc -l
grep -rEo '\b(GFx[A-Za-z0-9_]*|Scaleform[A-Za-z0-9_]*|FGFx[A-Za-z0-9_]*)' ...
grep -rEo '\b(IDirect3D[A-Za-z0-9_]*|D3D[A-Za-z0-9_]*|DXGI[A-Za-z0-9_]*|D3DX[A-Za-z0-9_]*)' ...
grep -rEo '\b(IXAudio2[A-Za-z0-9_]*|XAudio2[A-Za-z0-9_]*)' ...
grep -rEo '\bNvAPI_[A-Za-z0-9_]+' ...
grep -rhoE '"__imp_[^"]+"' build/units | wc -l; grep -rhoE '"__imp_[^"]+"' build/units | sort -u | wc -l
grep -rliE '#include[[:space:]]*[<"](windows|Windows)\.h[>"]' src --include='*.cpp' --include='*.c' | wc -l
grep -rhoiE '#include[[:space:]]*[<"]windows\.h[>"]' ... | sort | uniq -c
grep -rhoiE '#include[[:space:]]*[<"](d3d[^>"]*|dxgi[^>"]*|DirectXMath[^>"]*|xaudio2[^>"]*)' ... | sort | uniq -c

# análise transitiva de includes (script lido de /tmp/opencode/transitive.py)
python3 transitive.py    # unidades alcançando intrin.h, xmmintrin.h, windows.h, ...

# experimentos de compilação (logs em build-local/inventario/)
bash build-local/inventario/a64-syntax-check.sh   # devkitA64 g++/gcc, amostras determinísticas
for f in src/vs2010/*.c; do gcc -fsyntax-only -w "$f"; done   # 150/396
for f in $(ls src/f4global/*.cpp | head -200); do g++ -fsyntax-only -w -Iinclude "$f"; done  # 51/200
for f in $(ls src/f4global/*.cpp | head -200); do clang++ --target=x86_64-pc-windows-msvc -fsyntax-only -w -Iinclude "$f"; done  # 3/200
which wine 7z clang gcc g++; env | grep F4_MSVC   # wine+7z presentes, MSVC ausente

# tamanho do clone / partes
ls -l build/units | awk '{print $5, $9}' | sort -rn | head
```

Amostras do experimento AArch64: `f4global` 1 em cada 20 (234 arquivos), `f4staging` 1 em cada 100 (214), `vs2010` 1 em cada 10 (40), `vs2008` 1 em cada 10 (63); comando por arquivo:
`aarch64-none-elf-g++ -fsyntax-only -w -I f4_decomp/include -I f4_decomp/third_party/zlib-1.2.7 <arquivo>` (após `source notes/env.sh`).
