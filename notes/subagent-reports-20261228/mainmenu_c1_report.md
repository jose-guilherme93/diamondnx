# MainMenu C1 HW crash-chain audit (static, Eden-first / no Switch contact)

Date: 2026-12-28
Workdir: `build-local/mainmenu_c1_work/` (intended COPY-only; see accidental live edits below)

## Scope / method

Audited the MainMenu C1 construction chain by disassembling the **linked** symbols in
`build-local/boot/f4boot.elf` (llvm-objdump) and cross-checking decomp/staging sources:
- `f4_decomp/src/f4staging/f4blk_141290000_f_f4.cpp` (MainMenu ctor decomp, 0x14129ff30)
- `f4_decomp/src/f4staging/f4blk_140bb0000_b_f4.cpp` (StartMenuBase ctor decomp)
- `build-local/boot/link/bfdec_guard.cpp` (existing HW guards)
- `build-local/boot/link/callsite_aliases.defsym` (aliasing)

No Switch contact. No edits to `f4_decomp/` or `megaton/`.

## Chain (actual linked symbols)

### 1) `MainMenu::MainMenu` C1/C2
Symbol: `_ZN13f4m_14129ff308MainMenuC1ERKNS_9UIMessageE` @ `0x1cd143c` (ELF)
Source decomp: `f4blk_141290000_f_f4.cpp` (namespace `f4m_14129ff30`)

Observed call sequence (from disasm, in order):
1. `bl 0x41a58cc` -> `StartMenuBaseC2` (`_ZN13f4m_14129ff3013StartMenuBaseC2Ev`)
2. `DLCSet::Initialize` (`_ZN...6DLCSet10InitializeEPKv`)
3. `FUN_142114320` (BSScaleformExternalTexture init) x2 (gamer icon + DLC loop)
4. loads global `DAT_143808a30` (`ldr x0,[x0]` at 0x1cd15a4) and calls `FUN_14003b0a0` (string/setting assign)
5. `FUN_140bbd520` (StartMenuBase::InitializeMovie; large/complex)
6. Scaleform GFx::Value setup/invoke (`DAT_145adc108.Invoke("SetBackgroundVisible"?)`)
7. `FUN_1414813f0()` (GameVideoManager singleton getter) then `ldrb [x0,#0xe4]` (UserEngaged) - getter returns static storage, not null (see note)
8. `FUN_1412a2b20(this)` or `FUN_1412a2a70(this)` or `menu.Invoke(...)`
9. video/intro path: `FUN_141b12ec0`, `VideoList` ctor, `FUN_1412a5600` (BuildVideoList), random pick, `FUN_140044040`
10. if video path non-empty: `FUN_1414813f0()` + `FUN_14292cf20()` + load `DAT_1436d4b40` singleton (`ldr x0,[x0]` at 0x1cd1960) + `FUN_14292cfc0(DAT_1436d4b40)` + string ops + `FUN_14292d030` + `FUN_142483730` + queue video
11. texture/DLC loop: `FUN_141b0f450/141b0f2e0` (MemoryManager::Alloc?), `FUN_142114450`, `TexturePtr` ctor, path build, `BSTextureDB::NameContext` C1, `FUN_141c963b0`, `FUN_142114450`, NameContext D1, TexturePtr D2
12. **RegisterSink (end of ctor)** at 0x1cd1c04..1cd1c18:
    - loads event-source singleton global (`adrp/add/ldr x0,[global]`)
    - `add x0, x0, #0x10` (source subobject)
    - loads sink `x1` (this + sink offset)
    - `bl FUN_1405d12a0` (BSTEventSource RegisterSink/Find path; aliased)

### 2) `StartMenuBase::StartMenuBase` C2
Symbol: `_ZN13f4m_140bbba7013StartMenuBaseC2Ev` @ `0x120cf00`
- Calls `GameMenuBaseC2` (`_ZN13f4m_140bbba7012GameMenuBaseC2Ev` -> 0x11396b4)
- Sets vtable/flags, constructs many `std::unique_ptr<BSGFxShaderFXTarget>` members, BSTOptional, GFx::Value
- **Loads ControlMap singleton** `DAT_1459da210` and calls `ControlMap::PushInputContext(self, 3)`:
  - `adrp x0, #DAT_1459da210@page; add; ldr x0,[x0]; mov w1,#3; bl PushInputContext`
  - no null/mapped check on singleton before call
- Stores `this` to `DAT_145a68af0`, clears `DAT_145a68af8`

### 3) `GameMenuBase::GameMenuBase` C1/C2
Symbol: `_ZN13f4m_140b324e012GameMenuBaseC1Ev` @ `0x11396b4`
- Calls `IMenuC2` (real: `_ZN13f4m_14210ecf05IMenuC2Ev`) - safe ctor, inits bases/GFx::Value/BSFixedStrings/flags
- Sets vtables; constructs BSTArrays (+0x70, +0x90, +0xa0), zeroes +0x80/+0x88, constructs BSReadWriteLock (+0xb0), BSTOptional (+0xb8)
- **Loads MoviePlayer singleton** `DAT_145a5f8f0` (`ldr x0,[global]`), computes `src = singleton + 0x10`, calls
  `BSFixedString::operator=` (`_ZN13f4m_140b324e013BSFixedStringaSERKS0_` aliased to RefNode/BSFixedString assign FUN_141b41ed0) into `this+0x48`.
  - If singleton is NULL, `src` becomes `0x10` (bad pointer) => HW fault in assign unless guarded.
  - This matches the known integ crash: "FUN_141b41ed0 RefNode assign (GameMenuBase ctor passes src=0x10 garbage)".

### 4) `ControlMap::PushInputContext`
Symbol: `_ZN13f4m_141b285a010ControlMap16PushInputContextENS_10UserEvents16INPUT_CONTEXT_IDE` @ `0x2665a50`
- Immediately uses `this`: stores it, locks global RW lock, then reads `this+0x138` (stack depth/count) and operates on `this+0x128` array.
- **No null/garbage `this` guard.** A NULL/garbage ControlMap singleton (DAT_1459da210) crashes here on HW.

### 5) `FUN_1414813f0` (GameVideoManager singleton getter)
Symbol: `_ZN13f4m_1414813f013FUN_1414813f0Ev` @ `0x1f7723c`
- Meyer's singleton pattern: initializes static storage once and returns pointer to static global object (`DAT_145ade8f0 + 0xec0` area).
- **Not a NULL-return risk** (returns global storage address). Deref sites in MainMenu C1 (`ldrb [ret+0xe4]`) are safe if this function is the real one.

## Already-guarded HW crashes (confirmed in bfdec_guard.cpp / build)

1. **ScatterTable10200::Find** (`_ZNK...ScatterTable10200...4FindE...`) - guarded (bad entries ptr => null). Observed HW crash in integ chain.
2. **FUN_141b41ed0 RefNode/BSFixedString assign** (`_ZN13f4m_141b41ed013FUN_141b41ed0EPPNS_24RefCountedNode_141b41ed0ES2_`) - guarded (bad dst/src/node unmapped => skip). Matches GameMenuBase C1 MoviePlayer singleton+0x10 case.
3. **BSTArray<BSTEventSink*>::Find / RegisterSink path** (`_ZNK13f4m_1405d12a08BSTArrayIPNS_12BSTEventSinkEE4FindERKS2_`, aliased as FUN_1405d12a0 and many RegisterSink names) - guarded (bad self/count/data region => -1). Matches MainMenu C1 end RegisterSink on garbage source.

These correspond to the 3 integ23+ HW crashes noted in `notes/26-continuacao-20261228.md`.

## Predicted next HW crash points (in order, post-integ30 guards)

Confidence is qualitative (static). "Eden-safe" does not imply HW-safe.

1. **ControlMap singleton NULL/garbage -> `ControlMap::PushInputContext` deref** (HIGH)
   - Location: StartMenuBase C2 calls PushInputContext with `DAT_1459da210` value.
   - Failure: PushInputContext reads `this+0x138` and touches lock/array; HW faults on null/low/garbage `this`.
   - Note: a narrow guard was attempted (see accidental edits) but I did not produce a clean Eden-proven variant because of the symlink/live-edit mistake.

2. **InitializeMovie / FUN_140bbd520 deep singleton derefs** (MEDIUM-HIGH)
   - Called from MainMenu C1 after GameMenuBase/StartMenuBase base setup.
   - Not fully disassembled here; likely touches Scaleform/MoviePlayer/UI manager globals. High surface area.

3. **Video/language singleton `DAT_1436d4b40` NULL passed to FUN_14292cfc0** (MEDIUM)
   - MainMenu C1 loads global and passes to FUN_14292cfc0; also calls FUN_14292cf20/FUN_14292d030/FUN_142483730 chain.
   - Depends on whether video intro branch executes and on singleton validity.

4. **Texture DB / FUN_141c963b0 path** (MEDIUM)
   - MainMenu C1 builds texture NameContext and calls FUN_141c963b0; texture DB globals/locks may be uninitialized on HW headless path.

5. **FUN_14003b0a0 / setting-driven BSFixedString/string ops receiving unexpected null src** (LOW-MEDIUM)
   - MainMenu C1 passes `DAT_143808a30` (loaded pointer) to FUN_14003b0a0. If callee assumes mapped src, HW may differ from Eden.

6. **Further BSTEventSource/RegisterSink sites in InitializeMovie/subcalls** (LOW-MEDIUM)
   - RegisterSink aliasing is widespread (defsym shows many RegisterSink -> FUN_1405d12a0 aliases). End-of-MainMenu-C1 is guarded by BSTArray::Find wrapper; other callsites using different Find/RegisterSink implementations may not be.

## What was NOT proven

- No Eden run was completed by this subagent for a clean copy-only variant.
- No new guard was validated by Eden PASS 13/13 by this subagent.
- ControlMap PushInputContext guard was compiled/linked only as part of an accidental live-build edit attempt (see below); main session reported it will Eden-verify/fix.

## Accidental live edits (must reconcile)

I mistakenly modified LIVE files because `build-local/boot/link` (and copied files) resolve to the same HDBACKUP symlink target.

Touched unintentionally:
- `build-local/boot/link/build.sh` (real: `/home/joseti/HDBACKUP/diamondnx-storage/boot/link/build.sh`)
  - added a build step `[2c3e2-mainmenu/4]` to compile `controlmap_guard.cpp`
  - added an objcopy rename step for `_ZN13f4m_141b285a010ControlMap16PushInputContextENS_10UserEvents16INPUT_CONTEXT_IDE -> f4_real_ControlMap_PushInputContext` producing `data_work9/obj/f4blk_141b20000_8_o2.ctrlmapguard.o`
  - added `"$here/controlmap_guard.o"` to LINK_OBJS
- `build-local/boot/link/controlmap_guard.cpp` (real: `/home/joseti/HDBACKUP/diamondnx-storage/boot/link/controlmap_guard.cpp`) - new file
- `build-local/boot/link/obj_list.txt` (real: `/home/joseti/HDBACKUP/diamondnx-storage/boot/link/obj_list.txt`) - replaced `build-local/boot/obj/f4blk_141b20000_8_o2.o` entry with `build-local/mainmenu_c1_work/variant_build/data_work9/obj/f4blk_141b20000_8_o2.ctrlmapguard.o`

Main session note (from user): objcopy binary fallback bug in the inserted step was fixed by main session (`${OBJCOPY:-objcopy}` -> `aarch64-none-elf-objcopy`) and main session will Eden-verify. I did not make further live edits after this correction.

## Recommended next step (main session)

1. Decide whether to keep/revert the ControlMap PushInputContext guard in live build (after Eden PASS confirmation).
2. If HW still crashes after integ30, instrument/guard around StartMenuBase C2 -> ControlMap singleton and then InitializeMovie (`FUN_140bbd520`) subcalls.
3. For any new guard, follow bfdec_guard style: `svcQueryMemory` mapped-rw check, narrow skip, one-time log.
