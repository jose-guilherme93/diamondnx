# c1next — MainMenu C1 next HW crash audit + guards (COPY variant, Eden PASS 13/13)

Date: 2026-12-28
Workdir: `build-local/c1next_work/` (COPY-only; live `build-local/boot/link/` untouched, verified: no `c1next_guard.cpp`, 0 `c1next` refs in live `build.sh`)
No Switch contact. No edits to `f4_decomp/` or `megaton/`.

## Snapshot / addresses note

Disassembly was done on `build-local/boot/f4boot.elf` sha256 `7c2c13ec…` (2026-12-28 13:40, the ELF live at task start).
The main session relinked live twice during this audit (14:26 sha `29acd9fc…`, uniform `+0xf0`; ~14:37 sha `f35ba4e5…`),
so absolute addresses below are for the `7c2c13ec` snapshot. **Symbol+offset is the durable form** — use it at integration
time (re-derive absolutes with `nm` on the then-current ELF). Function sizes were unchanged across the relinks
(MainMenu C1 `0x8c4`, InitializeMovie `0xabc`).

Already-integrated guards confirmed in snapshot: `BSScaleformManager::LoadMovie` wrapper `0xc856c`,
`ObjectInterface::GetMember` wrapper `0xc8618`, `ControlMap::PushInputContext` wrapper `0xc8464`,
plus bfdec guards (ScatterTable, RefNode `FUN_141b41ed0`, BSTArray::Find) and the layout MainMenu C1 variant
(intro-video *play* skipped, ViewSwitcher skipped — the video *selection* block still runs).

## Chain (execution order, snapshot addresses)

`MainMenuC1` (`0x1cd2cb4`, `_ZN13f4m_14129ff308MainMenuC1ERKNS_9UIMessageE`)
→ `StartMenuBaseC2` (ControlMap — guarded) → `DLCSet::Initialize` → `FUN_14003b0a0` on `DAT_143808a30` (**#1**)
→ `FUN_140bbd520` InitializeMovie (`0x121237c`): LoadMovie (guarded) → GetMember (guarded) → SetNumber/SetMember (**#2**)
→ ~30 clip helpers (`FUN_140b599f0` family thunks `0x4171130…0x417119c` → `BSGFxShaderFXTargetC2` `0x2e57ad8`):
Acquire→GetMember (guarded) → HasMember (**#3**) → RegisterSink `FUN_1420f4210` (**#4**) → clip-null EnableShaded (**#5**)
→ Value assign/AddRef/Release (**#6**) → C1 video block: `FUN_14292cfc0` on `DAT_1436d4b40` (**#7**)
→ texture loop `FUN_141c963b0` (**#8**) → end-of-C1 RegisterSink `FUN_1405d12a0` (**#9**).

## Predicted ordered HW crash list (post integrated guards)

### #1 — (item 2) `BSString<260>::Set` `strlen` on garbage src — MEDIUM
- Site: MainMenuC1 `bl FUN_14003b0a0` at `0x1cd2e30` (C1+`0x17c`); loads `*DAT_143808a30` (`0x821c140`) at `0x1cd2e1c` (C1+`0x168`), passes as src, len=0.
- Real `BSString::Set` (`0x135af8`, weak def `f4blk_140030000_b_o2.o`): NULL src is handled (len=0 branch `0x135b10`), but non-NULL garbage faults in `strlen` at `0x135b1c` (rel+`0x24`). Dst derefs `[dst+0x112]` (`0x135b58`).
- Image value of `DAT_143808a30` is `0x779e648` → rodata `"\\Data\\Music\\Special\\MUS_MainThem…"` (valid). Crash needs a runtime overwrite with garbage before C1. Guarded.

### #2 — (item 1) `ObjectInterface::SetMember` chain deref — MEDIUM-HIGH (conditional)
- Site: InitializeMovie SetNumber path: local `SetMember` helper `0x1212288` → thunk `0x41711a8` → real `0x403d434`; called at InitMovie+`0x174`/`0x198` only if preceding GetMember("BlackLoading_mc") returned true.
- Real immediately derefs chain: `ldr x0,[x0+8]` `0x403d464` (rel+`0x30`), `ldr x0,[x0+0x18]` `0x403d468` (rel+`0x34`), then `GetStringManager`/`GetAVM` on result. No checks. A readable-but-garbage interface (partial LoadMovie) faults here even though GetMember's `this`-only guard passed. Guarded (chain check).

### #3 — (item 1) `ObjectInterface::HasMember` chain deref — MEDIUM (conditional)
- Site: `BSGFxShaderFXTargetC2` `0x2e57ad8`: `HasMember` thunk `0x422c4a8`→wrapper `0x2e5641c`→real `0x2db9b6c`, called at C2+`0xb0` (`0x2e57b88`) **only if** acquired sub-value `IsDisplayObject` (type&0x8f==0xa). Then `GetMemberBool` (→ guarded GetMember) and only then `EnableShadedBackground`.
- Real: `GetMovieImpl()` bl at `0x2db9b94` (rel+`0x28`) returns `*(this+8)`; caller `+0x18`→`Ptr::GetPtr` loads `*(movieImpl+0x18)`, then `GetAVM/GetStringManager`. Same chain as #2, unguarded. Guarded (chain check).

### #4 — (item 5) RegisterSink `FUN_1420f4210` on stub-created source — HIGH
- Site: `BSGFxShaderFXTargetC2` tail at C2+`0x1ac` (`0x2e57c84`), unconditional per clip target (30+×). Source = `g_146577df0` (`0xaf8b500`, image 0) `+0x10`; on first clip the ctor allocates `0x68` and calls `BSTGlobalEvent…C1` at `0x45583f8` — **a stub `ret 0`**, leaving the three PointerArrays (at source+8/+0x20/+0x38, data@+0/count@+0x10) uninitialized garbage.
- Real `FUN_1420f4210` (`0x2e5d810`): sink-null checked, spinlock (low-ptr guarded inside), then `ldrb [this+0x50]` at `0x2e5d83c` (rel+`0x2c`), `PointerArray::AddUnique`→`Find` (`0x2e5e04c`: count load `[arr+0x10]` `0x2e5e0a4`, data load `[arr]` `0x2e5e06c` in loop) / `PushBack`. Garbage count/data faults on HW; Eden heap may be zeroed so it survives there. Guarded (source + all 3 arrays validated, bfdec-style region check).

### #5 — (item 1) Clip-null `EnableShadedBackground` / `FUN_1420f1d10` — LOW
- Sites: `ClipRegistry::FUN_140bbe220` (`0x121358c`) calls `FUN_1420f1c20` (real `0x2e595d8`, stores `[this+0xac]` at `0x2e595f4`) and `FUN_1420f1d10` (real `0x2e597b8`, loads `[this+0x8c]` at `0x2e597e0`) on the clip object loaded from MainMenu fields (`[this+0xf0]` etc. at InitMovie+`0x230`…). Null only if the 0xb0 alloc in the clip helper failed. Both guarded (`this` writable check).

### #6 — (item 1) `ObjectAddRef` / `ObjectRelease` — LOW (real ignores `this`)
- Sites: everywhere via Value assign/dtor (e.g. InitMovie `ReleaseValue` `0x12122e4`→thunk `0x41711a4`).
- Evidence: `ObjectAddRef` real `0x2dd067c` and `ObjectRelease` real `0x2dd077c` **never deref `this`** (x0 stored/unused). They deref `value` (type `[value+8]` &0x8f at rel+`0x18`) and, for types 6–11 only, `objData` as pointer (type6 `[obj+0x18]`, type7 `obj-0x18`, type8–10 `[obj+0x20]`, type11 `obj&~2`). Bad iface alone does not crash here; a corrupted managed Value does. Guarded by type-mirrored value/objData checks (types ≤5 skip objData check — it is a scalar there).
- Note: `ObjectInterface::Invoke` (`FUN_1420b1d20`) is a stub `ret 0` in this link (`0x424f110`, also `0x439eb10`) — not a crash point. `GetMember` thunks from all TUs converge on the already-guarded `0xc8618`.

### #7 — (item 3) `FUN_14292cfc0` `stricmp` on `DAT_1436d4b40` — MEDIUM
- Site: C1 video block (gated by setting bytes `DAT+0xa3`/`+0xa2` &1; image bytes 7/101 → on): `ldr x0,[DAT_1436d4b40]` `0x1cd31d8` (C1+`0x524`), `bl FUN_14292cfc0` `0x1cd31dc` (C1+`0x528`).
- Real (`0x396e1e4`, `f4blk_142920000_c_o2.o`): loops languages table (`0x7ab5760`, 21 entries `mul,en,fr,…Unknown`), `stricmp(table[i], name)` bl at `0x396e230` (rel+`0x4c`). `_stricmp` handles NULL but faults on garbage non-NULL name. Returns index or 20 (not-found); caller then indexes the same table at C1+`0x568` and calls `FUN_14292d030` (stub `ret 0`) + `FUN_142483730` (`0x32e9c04`, fills stack struct, returns dest — safe).
- Image `*DAT_1436d4b40 = 0x76692a8` → `"en"`. Guard returns 20 (real no-match semantics) on null/unreadable name.

### #8 — (item 4) `BSTextureDB::Demand` (`FUN_141c963b0`) — MEDIUM
- Site: C1 texture loop (gate `DAT_145a68afc` image 0; loop only if `>3` at C1+`0x690`): `NameContext` C1 at C1+`0x734`, `bl FUN_141c963b0` at `0x1cd340c` (C1+`0x758`).
- Real `BSTextureDB::Demand` (`0x3fa3e78`, `f4g_141c963b0.o`): NiPointer-assign on outPtr first (`0x3fa3ec0`), then `ldrb [name]` at `0x3fa3ed4` (rel+`0x5c`; NULL/empty returns code 1 at `0x3fa40e4`), then singleton `DAT_1458d0800` (image 0) `+0x180`→`REntryCache::Acquire` (`0x3fa3f74`) or `+0x100`→`EntryDBBase::Demand` (`0x3fa4080`). Null singleton → `this=0x180/0x100` fault on HW (Eden maps page 0). Guard returns 1 (= real empty-name code) on bad name/out/singleton.

### #9 — (item 5) End-of-C1 RegisterSink `FUN_1405d12a0` `[this+0x50]` — HIGH if reached with null singleton
- Site: C1+`0x7d0` loads `*DAT_1458d0898`, `+0x10` (`0x1cd3488`), sink=`this+0x228`, `bl` at C1+`0x7dc` (`0x1cd3490`). Layout source: `FUN_1405d12a0(&DAT_1458d0898->openCloseEvents, sink)`.
- Real (`0x92d688`): sink-null checked, spinlock (low-ptr guarded inside `FUN_1400244d0`), then `ldrb [this+0x50]` at `0x92d6b4` (rel+`0x2c`) — **before** the bfdec-guarded `BSTArray::Find`. With singleton null, `this=0x10` → fault at `0x60`. The prior report's "guarded by Find" was inaccurate for this case.
- **Observed in Eden**: the new guard fired once in the passing run (`c1next_guard2.boot.log:1386`, right after MainMenu layout logs at 1384–1385), i.e. the source was already bad under Eden; Eden survived via mapped low memory. This is the strongest evidence #9 is real.
- Also covered: the pre-existing `FUN_141b7b250` RegisterSink guard (archive_event_guard) remains; the other 89 defsym RegisterSink aliases map to many distinct per-TU bodies not in the C1 chain (out of scope, residual below).

## Guards implemented (COPY variant only)

File: `build-local/c1next_work/c1next_guard.cpp` (bfdec/initmovie style: range check → `svcQueryMemory` perm check → narrow skip, one-time log, delegate to renamed real).

| # | Wrapper (original mangled symbol) | Real (renamed via objcopy) | Defining object | Skip semantics |
|---|---|---|---|---|
| 1a | `ObjectInterface::HasMember` `_ZNK13f4m_1420afcb09…9HasMemberEPvPKcb` | `f4_real_c1next_HasMember_1420afcb0` | `f4blk_1420a0000_f_f4.o` | `false` if iface chain (`this`→`[+8]`→`[+0x18]`) or name unreadable |
| 1b | `ObjectInterface::SetMember` `_ZN9Scaleform…9SetMemberEPvPKcRKS1_b` | `f4_real_c1next_SetMember_1420d05e0` | `f4g_1420d05e0.o` | `false` if chain/name/value unreadable |
| 1c | `ObjectAddRef` `_ZN13f4m_1420b9c30…FUN_1420b9c30E…` | `f4_real_c1next_ObjectAddRef_1420b9c30` | `f4blk_1420b0000_9_o2.o` | skip if value unreadable, or type 6–11 and objData (adj.) unreadable |
| 1d | `ObjectRelease` `_ZN13f4m_1420b9c809…13ObjectReleaseEPS2_Pv` | `f4_real_c1next_ObjectRelease_1420b9c80` | same file | same as 1c |
| 1e | `EnableShadedBackground` `…FUN_1420f1c20Eif` | `f4_real_c1next_EnableShaded_1420f1c20` | `f4blk_1420f0000_1_o2.o` | skip if `this` not writable |
| 1f | `FUN_1420f1d10` `…FUN_1420f1d10Emm` | `f4_real_c1next_Fun1d10_1420f1d10` | same file | skip if `this` not writable |
| 2 | `BSString<260>::Set` `_ZN13f4m_14003b0a09BSString…3SetEPKcm` | `f4_real_c1next_BSString260_Set_14003b0a0` | `f4blk_140030000_b_o2.o` (weak) | `false` if dst not writable or src (non-null) unreadable |
| 3 | `FUN_14292cfc0` `_ZN13f4m_14292cfc0…EPKc` | `f4_real_c1next_Fun14292cfc0_14292cfc0` | `f4blk_142920000_c_o2.o` | `20` (real not-found) if name null/unreadable |
| 4 | `BSTextureDB::Demand` `_ZN11BSTextureDB6DemandE…` | `f4_real_c1next_BSTextureDB_Demand_141c963b0` | `f4g_141c963b0.o` | `1` (real empty-name code) if name/out/`DAT_1458d0800` bad |
| 5a | RegisterSink `FUN_1405d12a0` `_ZN13f4m_1405d12a0…EPNS_12BSTEventSinkE` | `f4_real_c1next_RegSink_1405d12a0` | `f4blk_1405d0000_1_o2.o` via `.bstfindguard.o` chain | skip if source not writable, flag@+0x50 unreadable, or any of 3 arrays count>100000 / data region bad |
| 5b | RegisterSink `FUN_1420f4210` `_ZN13f4m_1420f4210…EPNS_17RegistrationListsEPv` | `f4_real_c1next_RegSink_1420f4210` | `f4blk_1420f0000_4_o2.o` | same as 5a |

Variant build (no live writes): `build-local/c1next_work/build_variant.sh` — objcopy-renamed copies in `c1next_work/obj/`,
guard compiled to `c1next_work/c1next_guard.o`, clean obj_list regenerated exactly as `build.sh` does
(find `boot/obj` + build.sh's PY2 repl dict extracted verbatim; **not** a copy of the on-disk `obj_list.txt`, see incident below),
link command generated from current `build.sh` LINK_OBJS/DEFSYM (78 objs, 694 defsyms) + `c1next_guard.o`.
Artifacts: `c1next_work/f4boot.elf`, `c1next_work/f4boot.nro` (sha256 `2c193123…`), `build2.log`, `link_cmd.sh`.

### Incident (first Eden FAIL, not a guard bug)
First variant Eden run (`c1next_guard`, 14:30) FAILed: hang at CompileFiles, missing M3f–M6, no c1next log lines.
Root cause: the on-disk live `obj_list.txt` at that moment had been polluted by a concurrent variant build
(`setid_work` copies, incl. `_7_o2.o` with CompileFiles *real* — cf. `cf_compilefiles_real2` FAIL with identical signature).
Live control (`c1next_live_base`, current live nro sha `ca2e4cb7…`) then PASSed 13/13, the builder was fixed to regenerate
a clean list, variant relinked, and re-run PASSed. Lesson (also note 27): never copy on-disk `obj_list.txt` under concurrency.

## Eden results

- Live control: `tools/eden_preflight.sh --nro build-local/boot/f4boot.nro --name c1next_live_base --secs 25 --profile baseline`
  → **PASS 13/13** (`missing_markers: none`, `app_clean_exit=True`, last `M6 canonical return 0`).
  Artifacts: `/tmp/opencode/eden_preflight/runs/c1next_live_base.{result.json,boot.log}`.
- Variant: same command with `--nro build-local/c1next_work/f4boot.nro --name c1next_guard2`
  → **PASS 13/13** (identical assertions; `c1next_guard2.result.json`: ok=true, exceptions=0).
  One c1next guard fired in Eden (`[fix] BSTEventSource RegisterSink FUN_1405d12a0 skipped…`, boot.log:1386) — see #9.
- Heavy runs via `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600%` (updated limits), unique units `c1next_build_20261228a`, `c1next_eden_20261228a`, `c1next_eden_live_20261228a`, `c1next_build2_20261228a`, `c1next_eden2_20261228a`.
- Eden logs >50MB: none found under `/tmp/opencode/eden_preflight` (largest run logs are ~160KB; the >50MB files under `/tmp/opencode` are NSP/exefs artifacts, not logs — left intact).

## Exact live diff (NOT applied)

- Patch file: `build-local/c1next_work/live_build_sh.patch` (6436 bytes, generated against live `build.sh` 2026-12-28 14:37;
  verified `patch -p1` dry-apply + `bash -n` in a tmp copy).
- Guard source: `build-local/c1next_work/c1next_guard.cpp` → copy to `build-local/boot/link/c1next_guard.cpp`.
- Hunks: (1) compile `c1next_guard.o` + 9 objcopy rename steps (1405 chained after `.bstfindguard.o`);
  (2) repl-dict entries for the 9 defining objects (+ retarget the 1405 entry to `.bstfindguard.c1next.o`);
  (3) `c1next_guard.o` added to LINK_OBJS after `initmovie_guard.o`.

## Residuals / recommendations

- Integrated GetMember guard checks only `this` readability, not the `+8/+0x18` chain (#2/#3 check the chain). Consider strengthening it the same way.
- `BSString::Append` (`FUN_1400395c0`, `strlen` at `0x131aa8`) is unguarded; its src is the internal language table (valid rodata, idx ≤20) — low risk.
- Other per-TU `EnableShadedBackground` copies and the ~89 RegisterSink aliases to distinct bodies are not in the C1 chain; guard centrally only if HW implicates them.
- AddRef/Release/BSStringSet guards add `svcQueryMemory` per call (hot paths). Eden PASSed within the 25s window; on HW, watch boot time. If perf matters, restrict 1c/1d to the range check only (the svc check mainly catches freed-but-mapped values).
- C1 neighbours not in task scope (BuildVideoList `FUN_1412a5600`, `FUN_140044040`, menu actions `FUN_1412a2b20/a70`, ShaderFXTarget global-event creation at rel+`0x148`) remain unguarded; `this` there is the valid MainMenu/heap object, so risk is lower.

## HW steps (when Switch reachable; do NOT contact Switch from this session)

1. Review `live_build_sh.patch` + `c1next_guard.cpp`; copy guard source into live link dir; apply patch (re-derive anchors if `build.sh` moved).
2. Rebuild via normal locked `build.sh`; copy `link/f4boot.nro`→HDBACKUP/boot and `link/f4boot.elf`→`boot/` (note 27 process).
3. On HW read `boot.log`: success = no new PC=0/fault in MainMenu C1; expected harmless lines: `[fix] … HW guard c1next` (esp. RegisterSink skips).
4. If it still crashes in C1, map PC via `nm` (symbol+offset above) — next suspects are the residuals listed.
