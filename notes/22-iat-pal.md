# 22 — IAT do PE + callbacks DAT_ em .text + promoção compile_fix (24/12)

Escopo: `build-local/boot/`, `build-local/arm64-port/` (cópias normalizadas), notas.
`f4_decomp/` e `megaton/` intocados. Sem Vulkan/console; rodando no Eden headless.

## 1. Fix da IAT do PE (692 slots)

Diagnóstico anterior: `NiMemManager`/ctor `ThreadCursor` chamava `DAT_142c17528` (IAT
`KERNEL32!TlsAlloc`) e saltava para o RVA on-disk `0x036c9f76` (hint/name) → crash
`PC=0x36c9f76`.

Feito:
- `build-local/boot/data_recon/gen_data_asm.py` lê `data/iat_fixups.tsv` e, em cada
  slot IAT dentro do blob, emite `.quad <expr>` no lugar dos 8 bytes on-disk.
- `data/iat_fixups.tsv`: 692 imports (26 DLLs) → 577 expressões para símbolos
  definidos (PAL/runtime/libc/libstdc++/libnx/etc.) e 115 `f4_iat_stub` (ret 0).
  `f4_iat_stub` também emitido por `gen_data_asm.py`.
- `f4_datablob.s/.o` regenerados (14:47 UTC): `expr kinds: text 171414, data 88899,
  iat 692`; `f4_datablob.o` 81,534,368 B; `f4_datablob_aliased.o` 91,131,584 B.
- Link PIE-safe e run Eden: passou do crash `0x36c9f76` para o próximo ponto
  (`DAT_140830730`) — a IAT funcionou.

## 2. Callbacks decompilados como `DAT_` mas em `.text`

Crash seguinte: `PC` em `DAT_140830730` (weak `.bss` de 8 B em `boot_stubs.o`).
- `f4blk_140820000_f_o2.cpp` declara `extern "C" char DAT_140830730[]` e
  `DAT_140830780[]` e passa como callback a `FUN_141c91bd0`.
- Endereços originais `0x140830730`/`0x140830780` estão em `.text`; são
  `OnSidechainAttackSecsChanged` / `OnSidechainReleaseSecsChanged` (unidade
  `f4blk_140830000_0_o2.cpp`, que falhou compilar por 1 erro: temporário
  `BSTArrayAllocatorFunctor` ligado a `IAllocatorFunctor&` não-const).
- Corrigido no fonte normalizado (`build-local/arm64-port/norm/src/f4staging/
  f4blk_140830000_0_o2.cpp`): variável local `__alloc` antes de `AddUninitialized`.
  Compilado `f4blk_140830000_0_o2.o` (28,288 B) adicionado a `boot/obj/`.
- `symbol_map.py` regenerado (out2): `0x140830730`/`780` agora têm linha `function`
  com `_ZN13f4m_14083073028OnSidechainAttackSecsChangedERK7Setting` /
  `_ZN13f4m_14083078029OnSidechainReleaseSecsChangedERK7Setting` (addr rows
  585,355; 232,099 funções). `gen_callsite_aliases.py` resolveu os dois
  (`--defsym=DAT_140830730=...`, `DAT_140830780=...`).
- `gen_stubs.py`: classificação nova — nome `DAT_<9hex>` cujo endereço original cai
  em `[0x140001000, 0x142c0c000)` (`.text`) vira stub de função (`.text`), nunca
  objeto `.bss`; 151 símbolos `DAT_` nessa faixa no `boot_stubs.o`.
- Run iter8 (NRO 14:58, `f4boot_full_init`): passou dos callbacks e chegou a
  `_time64` (stub PAL) e depois `NiStaticDataManager::Init` (`NiMemManager::_SDMInit`,
  L418), crash `PC=0x4` por `NiInitOptions::GetAllocator()` weak stub retornando 0.

## 3. Promoção dos objetos reparados de `compile_fix`

`compile_fix` (worker boot-compile-fails) tinha **2.671 objetos `.o` OK** ainda não
copiados para `build-local/boot/obj/` (mais 3 já promovidos manualmente:
`f4blk_140830000_0_o2`, `f4blk_140d30000_6_o2`, `f4blk_141b30000_f_o2`).
Promovidos em 15:01 UTC → `boot/obj/` passa de 22.069 para ~24.740 objetos.
Em seguida, pipeline completo: `symbol_map.py` (out2) → cópia para `data/` →
`gen_data_asm.py --assemble` (blob novo) → `gen_stubs.py` →
`gen_callsite_aliases.py` → `gen_reloc_aliases.py` → `build.sh --link-only`.

Observação: `f4blk_141b30000_f_o2.o` (promovido) define
`NiInitOptions::NiInitOptions()` e `FUN_141b3f980` (= `GetAllocator` por endereço
`0x141b3f980`) em namespaces diferentes; o aliasador por endereço deve ligá-los.

Status/resultado: ver `notes/22-verify.md`/`build-local/boot/triage/`.
