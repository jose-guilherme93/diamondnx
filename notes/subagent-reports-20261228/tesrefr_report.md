# TESObjectREFRC2 internal bisect (tesrefr_work, Eden-first, no Switch contact)

## Result: Eden PASS 13/13 (twice, reproducible)
- Final NRO: `build-local/tesrefr_work/variant_build/f4boot.nro` sha256 `f3289ec79b10397bd675b2fe095bc3ddd412e1118101cd80905f4ef7b1033e7d`
- Runs: `tesrefr_guard24` and `tesrefr_guard24b` both `STATUS: PASS`, 13/13 markers, 0 exceptions, clean M6 exit.
- Required evidence (boot.log):
  - `[PCWRAP] TESObjectREFRC2 ENTER` / `[PCWRAP] TESObjectREFRC2 EXIT`
  - `[PCWRAP] PlayerCharacter factory EXIT`
  - `[IGDT] InitTES FUN_140d3e620 RETURNED (real)`

## Scope / constraints honored
- Work in `build-local/tesrefr_work/` COPY only. No edits to `build-local/boot/link/` live, `f4_decomp/`, `megaton/`. No Switch contact.
- Variant based on CURRENT live + actorc2_work setup (unguarded InitTES `FUN_140d3e620` via exact igdt flags recompile of `f4blk_140d30000_7_o2.cpp`).
- Heavy cmds via `flock /tmp/opencode/eden_heavy.lock` + `systemd-run --user --scope` with MemoryHigh=11G MemoryMax=13G MemorySwapMax=4G CPUQuota=600% (resource update).
- Eden logs >50MB pruned by run_eden.sh post-run find/delete.

## Disassembly of real TESObjectREFRC2 (current live)
- NOTE discrepancy: task prompt says real 0x147ed88. In current live `f4boot.elf`, 0x147ed88 is unrelated `FUN_140d6da90`. ActorC2's trampoline `_ZN13f4m_140d6e9a013TESObjectREFRC2Ev` @0x417d7f8 branches to **0x689128** `_ZN13f4m_1403eb59013TESObjectREFRC1Ev` (C1/C2 alias), defining .o `build-local/boot/obj/f4blk_1403e0000_b_o2.o` (offset 0x63c).
- Internal callees in order: TESFormC2; BSHandleRefObjectC2 (+0x20); 3x BSTEventSink C2 (+0x30/38/40); IAnimationGraphManagerHolderC2 (+0x48); IKeywordFormBaseC2 (+0x50); ActorValueOwnerC2 (+0x58); BSTEventSource<ActorValueChanged>C2 (+0x60); vptr stores; ExtraDataList nw(0x30)+C1; BSTSmartPointer<ExtraDataList>C1 (+0x100); **CreateHandle** (tramp -> CreateHandle_14000a8a0); InitializeData.

## Exact hanging sub-call inside TESObjectREFRC2 (Eden-proven, diag1+diag2)
- diag1: `[TW] TESFormC2 EXIT`, `[TW] IAnimationGraphManagerHolderC2 EXIT`, `[TW] ExtraDataListC1 EXIT`, then `[TW] CreateHandle ENTER` (no EXIT, timeout). Weak-local member ctors bypassed wrappers (same-object weak resolution) but execution passed through them.
- diag2 (conditional wrappers inside CreateHandle): `[TW] HandleMgrLockForWrite ENTER` (no EXIT) => hang in **`BSReadWriteLock::LockForWrite` (`FUN_141b109b0`) on the TESObjectREFR handle-manager global lock** (DAT_1438cc7e8+0x840). LockForWrite CAS/Sleep loop spins forever when lock state wordkz garbage/nonzero (HW-class, as hinted). Static root cause: handle table overlaps lock+8 state word; SetInUse rewrites entry0 (=lock state) during allocation, UnlockWrite then leaves state nonzero (0x04000000) with owner uncleared; a later LockForWrite from another thread CAS-loops forever.

## Narrow guard for the TESObjectREFRC2 hang (guard1, proven)
- In wrapper for `FUN_141b109b0`: **only if** lock ptr == handle-manager global (DAT_1438cc7e8+0x840), zero `[lock+0]` and `[lock+8]`, then delegate to real LockForWrite. All other locks untouched. Log: `[TW] HandleMgrLockForWrite ZERO+ENTER/EXIT`.
- Result: CreateHandle EXIT, InitializeData EXIT, `[PCWRAP] TESObjectREFRC2 EXIT` — TESObjectREFRC2 object init preserved (no memset-skip).

## Additional downstream guards required for PASS 13/13 (each Eden-bisected one level at a time)
Factory could not return until these were fixed; each is narrow and backtrace/log-proven:
1. **Actor::SetProcessMe skip** (140dba280 trampoline only): PC=0 at its internal vcall `[vptr+0x460]` (guard1 backtrace). AIProcess not yet allocated at this stage.
2. **ConstructorInitialize vcalls NOPed** in defining-.o copy (`f4blk_140db0000_a_f4_mnipoint3copy.o`): `blr [+0x890]` @+0xe8 and `blr [+0x970]` @+0x1c8 (BSS Actor vtable slots = 0; returns ignored). Script: `patch_ctorinit_vcalls.py`.
3. **RemoveBaseActorValue skip** (140dba280-scoped): hangs (guard5, 2/2 runs) in AutoWriteLock/ConditionalRemove on fresh empty storage = semantic no-op there.
4. **BSTEventSource notify blr -> mov w0,#0** in FUN_140dee680 (`f4blk_140de0000_e_o2.o` +0x190) and FUN_140eecdf0 (`f4blk_140ee0000_c_o2.o` +0x190): sink vtable slot+0x10 = 0 (guard4/guard6b backtraces, PlayerCommandType/PlayerAutoAimActor sources). Return 0 = keep-notifying semantics.
5. **hkAtomic::CasImpl<32> strong correct implementation** (`casimpl32_fix.S`, early LINK_OBJS): original weak copies load expected as u64 and compare vs sxtw(ICE return) => always false when adjacent high bytes nonzero => CAS loops spin. Wrapper does proper u32 ICE + u32 compare. (527 weak definers; strong early object wins.)
6. **hkReferencedObject add/removeReference direct implementations** (`hkref_diag.S`): same Eden CAS-loop class (live `[sms]` fix precedent). Direct u32 load/inc/dec of refcount low16, preserving memflags high16; removeReference does vcall [vtable+0x20] iff count hits 0.
7. **hknpConvexShape::addReference cmp64->cmp32 patch** (`f4blk_1416e0000_2_o2.o` +0x64: `cmp x1,x0` -> `cmp w1,w0`): same 64-vs-32 compare bug in its CAS loop exit condition.
8. **HkAddReference (bhkPhysicsSystem local) cmp64->cmp32 patch** (`f4blk_141d80000_3_o2.o` +0x74): same bug.
9. **hknpMotionCinfo::initializeAsKeyFramed mass-props vcall NOP** (`f4blk_141720000_3_f4.o` +0xe4, slot+0xe0 null; following unpack is already a no-op stub).
10. **PlayerCharacter::SetAIControlledToPos/FromPos vcalls NOPed** (`f4blk_140e90000_7_f4.o` both +0xe0, slot+0x640 null; returns ignored, flag stores preserved).
11. **FUN_14047f540 vcall NOP** (`f4blk_140470000_f_o2.o` +0x30, slot+0x68 null; return ignored, preceding FUN_1400901f0 call preserved).
12. **PerkReg skip** (FUN_140c1b510 for PerkEntryUpdated): RegistrationLists member at PlayerCharacter+0x220 is unconstructed (no ctor call in C2) => BSSpinLock + PointerArrays are heap garbage. No perk events fire at boot.
13. **OtherEventReg lock zero-init** (FUN_141b20930 wrapper): zero `[manager+0x60]`/`[+0x64]` (OtherEventEnabled RegistrationLists lock words) before delegating; its PointerArrays are valid (manager constructed, UserEvent lists at +0 worked).

## Eden run history (summary)
- diag1 FAIL hang CreateHandle ENTER. diag2 FAIL hang HandleMgrLockForWrite ENTER.
- guard1: TESObjectREFRC2 EXIT; PC=0 in SetProcessMe vcall+0x460.
- guard2 (+SetProcessMe skip): PC=0 CtorInit vcall+0x890.
- guard3 (+CtorInit vcall NOPs): hang in CtorInit (later callees).
- guard4 (+BSRandom/QInstance/RemoveBase/AIProcess wrappers): CtorInit EXIT; PC=0 in PlayerCommandType notify blr.
- guard5 (+notify dee680 patch): hang RemoveBase ENTER (2/2). guard6 first attempt had generator replace-miss (still delegate) — caught and fixed.
- guard6b (+RemoveBase skip): CtorInit EXIT; PC=0 PlayerAutoAim notify (FUN_140eecdf0).
- guard7 (+notify2 patch): hang after 2nd CreateHandle in FUN_140e34d00/MiddleHighProcessData.
- guard8 (+PCtail wrappers): hang PCtail_FUN140e34d00 ENTER.
- guard9 (+E34 subs): hang E34d00_sub_83fb0 (MiddleHighProcessDataC1) after [nw] n=7.
- guard10 (+bhkPhysics/MHMove wrappers): hang before MHMove ENTER (ScaledConvexShape addReference CAS cmp bug).
- guard11 (+addReference cmp32 patch): PC=0 initializeAsKeyFramed vcall+0xe0.
- guard12 (+motioncinfo vcall NOP): hang after MHMove EXIT (pushBack/hkRefPtr region).
- guard13 (+strong CasImpl32): still hang hkAddReference (direct impl needed).
- guard14 (+hkref delegate wrappers): hang hkAddReference ENTER.
- guard15 (+direct add/removeReference): hang bhkPhysicsSystemC1 (HkAddReference cmp bug).
- guard16 (+HkAddReference cmp32): all E34 subs EXIT; PC=0 SetAIControlledToPos vcall+0x640.
- guard17 (+ToPos NOP): PC=0 SetAIControlledFromPos vcall.
- guard18 (+FromPos NOP; alloc_fix drift fix): PC=0 FUN_14047f540 vcall+0x68.
- guard19 (+FUN_14047f540 NOP): hang after FUN14000a8a0 (FUN_140eff9d0 region, no logs).
- guard20 (+FUN_140eff9d0 wrapper; live build.sh resync): FUN_140eff9d0 EXIT; hang in remaining C2 tail.
- guard21 (+PCtail2 wrappers): hang PCtail2_PerkReg ENTER.
- guard22b (+PerkReg skip): hang PCtail2_OtherEventReg ENTER.
- guard23b (+OtherEvent lock zero): OtherEvent EXIT; hang after 3rd CreateHandle unlock (timing/layout sensitive).
- **guard24 (+FactoryPost wrappers, delegate only): PASS 13/13.** guard24b rerun (same NRO): PASS 13/13, clean exit.

## Variant-only drift fixes (NOT part of guard diff; live already has equivalents)
- audio_shim.o compile+link, alloc_fix.o compile+link (mirrored from current live build.sh after resync).
- Resynced variant build.sh from current live (2026-12-28 17:15) incl. sb3 datablob quads, c1next/evqueue/scrap guards, swf3 CreateInstance files. Broke variant symlinks for datablob .s/.o and swf3 dir (real copies) so variant builds never write live; symlinked missing live inputs (evqueue_guard.cpp, c1next_guard.cpp, scrapguard.o).
- Pre-sync variant build.sh backed up at `build.sh.pre-sync.bak`.

## Exact live diff (minimal reproduction, do NOT apply until reviewed)
All changes are in COPY first (`prepare_diag.sh` is idempotent and encodes every step). To apply to live `build-local/boot/link/`:
1. **InitTES unguard** in `data_work9/src/f4blk_140d30000_7_o2.cpp`: replace guarded-skip log line with calling log + `FUN_140d3e620();` + RETURNED log (see prepare step 5). Recompile that one .o with exact igdt flags (`compile_inittes.sh`).
2. **New files** in live link dir: `tesrefr_diag.S` (generated by `generate_wrappers.py` -> wrappers.S; 55 wrappers incl. TESObjectREFRC2 delegate, internal [TW] delegates, SetProcessMe/RemoveBase/PerkReg skips, HandleMgrLock zero, OtherEventReg zero60), `casimpl32_fix.S`, `hkref_diag.S`, `patch_ctorinit_vcalls.py`, `patch_notify_vcall.py` (generalized byte-patcher).
3. **objcopy renames** (prepare_diag.sh steps 2,3,3g): trampolines.o symbols -> `__real` (FUN_140d3e620, TESObjectREFRC2, TESFormC2, IAnimationHolderC2, ExtraDataListC1, CreateHandle, InitializeData, ActorStateC2, ActorValueStorageC1, BSReadWriteLockC1, ModifiersC1, ConstructorInitialize, FUN_141b109b0, FUN_141b10c00, FUN_14000a360, SetProcessMe, BSRandomFloat, QInstance, RemoveBase, AIProcessC1, PCtail/PCtail2, FactoryPost); defining-.o internal weak callees -> `__real` in `f4blk_1403e0000_b_o2.tesrefrguard.o` copy.
4. **Patched .o copies + obj_list repl entries** (in build.sh repl dict, anchored after bstfindguard line): tesrefrguard copies for `f4blk_1403e0000_b_o2.o`, `f4blk_140db0000_a_f4_mnipoint3copy.o` (CtorInit NOPs), `f4blk_140de0000_e_o2.o` (notify), `f4blk_140ee0000_c_o2.o` (notify2), `f4blk_1416e0000_2_o2.o` (addRef cmp), `f4blk_141720000_3_f4.o` (motion vcall NOP), `f4blk_141d80000_3_o2.o` (HkAddRef cmp), `f4blk_140e90000_7_f4.o` (SetAI vcalls NOP), `f4blk_140470000_f_o2.o` (FUN_14047f540 NOP); hkrefguard copies for `f4blk_140050000_9_f4.o` (addRef __real), `f4blk_140010000_b_f4.o` (removeRef __real), `f4blk_140050000_b_f4_mnipoint3copy-nipoint3ops-nipoint3.o` (pushBack __real).
5. **LINK_OBJS additions**: `casimpl32_fix.o` + `hkref_diag.o` immediately before `@obj_list.txt` (early, so strong defs win); `tesrefr_diag.o` after `callsite_fn_trampolines.uiadvfix.o`.
6. Build: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=tesrefr-livebuild-$$ -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% -- bash build-local/boot/link/build.sh --link-only` then Eden preflight `--full-init 1 --all-ctors 1` (90s) expecting PASS 13/13 with evidence above. Ideally strip/reduce [TW] logging after HW validation (wrappers currently log every hkAddReference etc. boot-wide via hkref_diag — noisy; consider removing hkref ENTER/EXIT logs once HW-proven, keeping direct implementations).

## HW steps (only after Eden PASS 13/13 — now satisfied in variant)
1. Apply live diff above (reviewed), rebuild live link-only, Eden-verify live NRO PASS again.
2. Backup Switch `sdmc:/switch/f4boot/f4boot.nro`, copy new NRO, launch as usual, capture serial/log.
3. Expected evidence: `[IGDT] InitTES FUN_140d3e620 calling (real, bisect)`, `[PCWRAP] TESObjectREFRC2 ENTER/EXIT`, `[TW] HandleMgrLockForWrite ZERO+ENTER/EXIT`, `[PCWRAP] PlayerCharacter factory EXIT`, `[IGDT] InitTES FUN_140d3e620 RETURNED (real)`, then M3f/M3g/M4/M5/M6.
4. If hang/crash on HW: capture last [TW]/[PCWRAP] line (CAS-loop fixes are also HW-relevant: direct add/removeRefcount is single-threaded — if HW job threads race refcounts during boot, revisit with proper CAS), rollback NRO.

## Files in this work dir
- `REPORT.md` (this file), `generate_wrappers.py`, `wrappers.S`, `casimpl32_fix.S`, `hkref_diag.S`, `patch_ctorinit_vcalls.py`, `patch_notify_vcall.py`, `prepare_diag.sh`, `setup_variant.sh`, `compile_inittes.sh`, `build_variant.sh`, `run_eden.sh`, `variant_build/`, build/eden logs `build_guard*.log`, `eden_guard*.log`.
