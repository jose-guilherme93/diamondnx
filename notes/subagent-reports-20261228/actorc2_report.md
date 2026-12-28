# ActorC2 ctor bisect (Eden-first, no Switch contact)

## Scope / constraints
- Work dir: `build-local/actorc2_work/` (COPY only). No edits to `build-local/boot/link/` live, no edits to `f4_decomp/` or `megaton/`.
- Heavy cmds run under `flock /tmp/opencode/eden_heavy.lock` + `systemd-run --user --scope --quiet` (MemoryHigh=4G MemoryMax=6G MemorySwapMax=1G CPUQuota=150%).
- Eden logs >50MB pruned (post-run find/delete in `run_eden.sh`).

## Base / setup
- Variant copied from CURRENT live `build-local/boot/link/` via `setup_variant.sh` (same recipe as `build-local/playerchar_work/`).
- Extra fix needed for current live: copied `data_work9/src/f4blk_140d30000_e_o2.cpp` into variant src because current live `build.sh` compiles it (line ~293) but playerchar-style setup only copied `f4blk_140d30000_7_o2.cpp`.
- InitTES unguarded in variant copy of `f4blk_140d30000_7_o2.cpp` (same recipe): calls real `FUN_140d3e620()` with ENTER/RETURNED logs. Compiled with exact igdt flags (`compile_inittes.sh`).
- Minor unblock (variant-only): `swf3/menu_swf_probe3.cpp` used undeclared `swf3_file_exists` in current source; replaced with local `fopen` check in variant copy so link-build could complete. Not a live change.

## ActorC2 real (disassembly-confirmed)
- `PlayerCharacterC2` real (`_ZN13f4m_140e9744015PlayerCharacterC2Ev` @ 0x16297bc, `f4blk_140e90000_7_f4.o`) first call: `ActorC2(this,false)`.
- `ActorC2` real (`_ZN13f4m_140d6e9a05ActorC2Eb` @ 0x147f760, `f4blk_140d60000_e_f4_mbstarray.o`) call sequence (normal path):
  1. TESObjectREFRC2 trampoline `0x417d7f8` (`_ZN13f4m_140d6e9a013TESObjectREFRC2Ev`)  **<-- HANG POINT**
  2. MagicTargetC1 (local inline)
  3. ActorStateC2 trampoline `0x417d7f0`
  4. 6x BSTEventSink ctors (local inline weak symbols, same .o)
  5. IPostAnimationChannelUpdateFunctorC1 (local inline)
  6. 4x BSTEventSource ctors (local inline weak symbols)
  7. vptr stores (inline)
  8. NiTFlagsC1 / BSTSmartPointer / ActorValueStorageC1 trampoline `0x417d804` / BSPointerHandle x3 / AITimeStamp / BSTSmallArray / BSTSmartPointer
  9. BSNonReentrantSpinLockC1 (local inline, trivial store 0)
  10. BSReadWriteLockC1 trampoline `0x417d800`
  11. ModifiersC1 trampoline `0x417d80c` x4
  12. ConstructorInitialize trampoline `0x417d808` (tail body)
- Note: report/playerchar "tail FUN_1403b30f0 @ 0x417d398" is not the ActorC2 tail; actual ActorC2 tail is ConstructorInitialize @ 0x417d808. 0x417d398 (`_ZN13f4m_140d6c10022TESObjectREFR140d6c10013FUN_1403b30f0Ev`) was still wrapped per task.

## Wrappers / trampoline renames
- `variant_build/callsite_fn_trampolines.o` (real copy) objcopy-renamed to `*__real`:
  - `FUN_140d3e620`
  - `_ZN13f4m_140d6e9a013TESObjectREFRC2Ev` (TESObjectREFRC2)
  - `_ZN13f4m_140d6e9a010ActorStateC2Ev` (ActorStateC2)
  - `_ZN13f4m_140d6e9a017ActorValueStorageC1Ev` (ActorValueStorageC1)
  - `_ZN13f4m_140d6e9a015BSReadWriteLockC1Ev` (BSReadWriteLockC1)
  - `_ZN13f4m_140d6e9a09ModifiersC1Ev` (ModifiersC1)
  - `_ZN13f4m_140d6e9a05Actor21ConstructorInitializeEb` (Actor::ConstructorInitialize)
  - `_ZN13f4m_140d6c10022TESObjectREFR140d6c10013FUN_1403b30f0Ev` (task-named tail)
- ASM wrappers: `build-local/actorc2_work/wrappers.S` compiled to `variant_build/actorc2_diag.o`, linked via `build.sh` OBJS.

## Eden results

### diag1 (actorc2_diag1) - PASS/FAIL: FAIL (hang, timeout)
- NRO: `build-local/actorc2_work/variant_build/f4boot.nro` sha256 `52b05b0938ee66cf5741bf1193d5e48efecfd3340e7f1f324b4347b000c03b12`
- Run: `/tmp/opencode/eden_preflight/runs/actorc2_diag1.*` (90s, full-init+all-ctors)
- Last markers:
  - `[IGDT] InitTES FUN_140d3e620 calling (real, bisect)`
  - `[PCWRAP] PlayerCharacter factory ENTER`
  - `[PCWRAP] TESObjectREFRC2 ENTER`
  - (no TESObjectREFRC2 EXIT / no later wrapper / no factory EXIT)
- Conclusion: **hang is inside TESObjectREFRC2** (first ActorC2 sub-ctor), before ActorStateC2.

### guard1 (actorc2_guard1) - TESObjectREFRC2 skipped (narrow guard attempt)
- NRO sha256 `9ea27b9f5b067a7ea29d15c0c3a41b7cb6b82595245d752e8650c320b7ff1d7c`
- Wrapper change: TESObjectREFRC2 logs ENTER, `memset(this,0,0xe10)`, logs SKIP, returns (does not call real).
- Run: `/tmp/opencode/eden_preflight/runs/actorc2_guard1.*` (90s)
- Markers:
  - `[PCWRAP] PlayerCharacter factory ENTER`
  - `[PCWRAP] TESObjectREFRC2 ENTER`
  - `[PCWRAP] TESObjectREFRC2 SKIP (guarded, memset 0xe10)`
  - `[PCWRAP] ActorStateC2 ENTER/EXIT`
  - `[PCWRAP] ActorValueStorageC1 ENTER/EXIT`
  - `[PCWRAP] BSReadWriteLockC1 ENTER/EXIT`
  - `[PCWRAP] ModifiersC1 ENTER/EXIT` x4
  - `[PCWRAP] Actor::ConstructorInitialize ENTER`
- Failure: `Core.ARM <Critical> core/arm/dynarmic/arm_dynarmic_64.cpp:126:ExceptionRaised: Cannot execute instruction at unmapped address 0x00000000000000` (~6.1s)
- last_marker_seen (result.json): `[M3e] ptrs ...` (same area), boot_log_tail ends at ConstructorInitialize ENTER.
- Conclusion: TESObjectREFRC2 hang is confirmed/isolated; but skipping TESObjectREFRC2 leaves object state insufficient for ConstructorInitialize (null call). "Skip TESObjectREFRC2" alone is not safe.

### guard2 (actorc2_guard2) - TESObjectREFRC2 + ConstructorInitialize skipped
- NRO sha256 `8890cd327ab792dbff65956dcfa6815d5800722f55613c090c064344294be939`
- Wrapper change: also skip `Actor::ConstructorInitialize` (ENTER + SKIP + return), because it depends on TESObjectREFRC2 init (guard1 null-deref).
- Run: `/tmp/opencode/eden_preflight/runs/actorc2_guard2.*` (90s)
- Markers (tail):
  - `[PCWRAP] TESObjectREFRC2 SKIP (guarded, memset 0xe10)`
  - ActorStateC2/ActorValueStorageC1/BSReadWriteLockC1/ModifiersC1 x4 all ENTER/EXIT
  - `[PCWRAP] Actor::ConstructorInitialize ENTER`
  - `[PCWRAP] Actor::ConstructorInitialize SKIP (guarded, depends on TESObjectREFRC2)`
  - `[fix] BSSpinLock::Lock(NULL/invalido) ignorado` (execution continued past ActorC2 into PlayerCharacterC2 body / later init)
- Failure: `Core.ARM <Critical> core/arm/dynarmic/arm_dynarmic_64.cpp:126:ExceptionRaised: Cannot execute instruction at unmapped address 0x00000000000000` (~7.0s)
- Conclusion: ActorC2 can be forced to return by skipping TESObjectREFRC2+ConstructorInitialize, but PlayerCharacterC2/factory still crashes later due to missing TESObjectREFRC2 initialization (null vptr/state). Factory/InitTES do NOT return; Eden NOT PASS. This confirms TESObjectREFRC2 is the necessary init point that also hangs.

## Exact live diff (minimal, for bisect/guard reproduction)

Do NOT apply to live until Eden PASS is proven. All changes in a COPY/work dir first.

### 1) InitTES unguard (same as playerchar recipe)
File: `build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp`
Replace:
```cpp
    // FUN_140d3e620 BLOCKED in Eden: ...
    f4_boot_log("[IGDT] InitTES FUN_140d3e620 guarded: ctor hangs in Eden (see report), skipped");
```
With:
```cpp
    // actorc2_work bisect: real call enabled (factory/ctor wrappers log ENTER/EXIT).
    f4_boot_log("[IGDT] InitTES FUN_140d3e620 calling (real, bisect)");
    FUN_140d3e620();
    f4_boot_log("[IGDT] InitTES FUN_140d3e620 RETURNED (real)");
```
Compile (exact igdt flags):
```bash
source notes/env.sh
aarch64-none-elf-g++ -I build-local/arm64-port/norm/inc -std=c++17 -fpermissive -fext-numeric-literals -w \
  -march=armv8-a+crc+crypto -mtune=cortex-a57 -I build-local/arm64-port/shims \
  -include build-local/arm64-port/shims/intrin.h \
  -c build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp \
  -o build-local/boot/link/data_work9/obj/f4blk_140d30000_7_o2.o
```

### 2) Trampoline rename (objcopy) - narrowest confirmed hang: TESObjectREFRC2
```bash
source notes/env.sh
cp -f build-local/boot/link/callsite_fn_trampolines.o build-local/boot/link/callsite_fn_trampolines.o.bak_actorc2
${OBJCOPY:-aarch64-none-elf-objcopy} \
  --redefine-sym FUN_140d3e620=FUN_140d3e620__real \
  --redefine-sym _ZN13f4m_140d6e9a013TESObjectREFRC2Ev=_ZN13f4m_140d6e9a013TESObjectREFRC2Ev__real \
  build-local/boot/link/callsite_fn_trampolines.o build-local/boot/link/callsite_fn_trampolines.o.tmp
mv build-local/boot/link/callsite_fn_trampolines.o.tmp build-local/boot/link/callsite_fn_trampolines.o
```
(For full bisect, also rename ActorStateC2/ActorValueStorageC1/BSReadWriteLockC1/ModifiersC1/ConstructorInitialize/0x417d398 as in this work dir.)

### 3) Wrapper object
Use `build-local/actorc2_work/wrappers.S` (diag/guard). Minimal live guard for confirmed hang only would wrap `TESObjectREFRC2`: log ENTER, `memset(this,0,0xe10)`, log SKIP, return. **But guard1 proved this is NOT safe alone** (ConstructorInitialize then null-derefs at 0x0). So TESObjectREFRC2 skip requires either (a) also skipping/guarding ConstructorInitialize and validating PlayerCharacter body survives, or (b) deeper bisect inside TESObjectREFRC2 real to find the actual hanging instruction/sub-call and guard only that.

Compile wrapper:
```bash
source notes/env.sh
aarch64-none-elf-g++ -c build-local/actorc2_work/wrappers.S -o build-local/boot/link/actorc2_diag.o
```

### 4) build.sh
Add `"$here/actorc2_diag.o"` to OBJS (after `callsite_fn_trampolines.uiadvfix.o`). No other live build.sh changes required (uiadvfix is derived from callsite_fn_trampolines.o by existing objcopy step).

### 5) Build
```bash
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=actorc2-livebuild-$$-$(date +%s) \
  -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% \
  -- bash build-local/boot/link/build.sh --link-only
```

## HW steps (only after Eden PASS 13/13 proven)
1. Copy built `build-local/boot/link/f4boot.nro` (or variant NRO) to Switch `sdmc:/switch/f4boot/f4boot.nro` (keep backup of previous NRO).
2. Ensure `sdmc:/switch/f4data/` has required data as before (no data layout changes).
3. Launch via hbmenu/title takeover as usual; capture serial/log.
4. Expected evidence: `[IGDT] InitTES FUN_140d3e620 calling (real, bisect)` + `[PCWRAP] PlayerCharacter factory ENTER` + `[PCWRAP] TESObjectREFRC2 ...` + `[PCWRAP] PlayerCharacter factory EXIT` + `[IGDT] InitTES FUN_140d3e620 RETURNED (real)`.
5. If crash/hang, capture last `[PCWRAP]` line + Eden log; rollback NRO.

## Next steps (required to get PASS 13/13)
- **guard2** (running): skips TESObjectREFRC2 + ConstructorInitialize. If this lets factory return, follow-up is to narrow which TESObjectREFRC2 internal sub-call hangs (bisect inside real TESObjectREFRC2 / its callees) and replace coarse skip with precise internal guard; also re-enable ConstructorInitialize once TESObjectREFRC2 is properly initialized.
- If guard2 still fails: bisect PlayerCharacterC2 body calls after ActorC2 returns (the existing body-call wrappers in playerchar_work can be reused) to find next broken dependency from skipped Actor base init.
- Preferred end-state per task: narrow guard on the specific hanging TESObjectREFRC2 sub-callee (objcopy-rename real callee + wrapper skipping it safely) so real FUN_140d3e620 enters AND returns, Eden PASS 13/13.

## Result summary
- **Exact hanging sub-ctor identified (Eden-proven):** `TESObjectREFRC2` (`_ZN13f4m_140d6e9a013TESObjectREFRC2Ev`, trampoline 0x417d7f8) — first call inside `ActorC2` real @ 0x147f760 (`f4blk_140d60000_e_f4_mbstarray.o`). diag1 shows ENTER then hang/timeout with no EXIT.
- **Narrow guard attempted:** skip TESObjectREFRC2 (+memset 0xe10). Proves isolation but NOT safe: ConstructorInitialize null-derefs (guard1). Skipping ConstructorInitialize too (guard2) lets ActorC2 return but later null-deref in PlayerCharacter path; factory/InitTES never return. **Eden PASS 13/13 NOT achieved.**
- **What is needed for PASS:** bisect inside real TESObjectREFRC2 (its callees/sub-steps) to find the actual hanging instruction/sub-call, then guard only that internal sub-call while keeping TESObjectREFRC2's required object initialization intact. Candidate approach: objcopy-rename TESObjectREFRC2 real body in a COPY of the defining .o (or wrap its trampoline targets) and add ENTER/EXIT wrappers around TESObjectREFRC2's internal calls; alternatively disassemble/trace TESObjectREFRC2 real at 0x147ed88.
