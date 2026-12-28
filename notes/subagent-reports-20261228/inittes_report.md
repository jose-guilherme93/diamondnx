# InitTES re-enable (inittes_work variant, Eden-first, no Switch contact)

Live tree untouched check: build.sh c301adbb..., InitTES src 2d4a1806... (before/after in inittes_live_before.txt).
Variant: build-local/inittes_work/variant_build/ (symlink farm to live link/, real build.sh with $here outputs,
real data_work9/obj/f4blk_140d30000_7_o2.o compiled from variant src by compile_inittes.sh mirroring build_all.sh igdt_init cmd).
NOTE incident: setup script initially wrote variant build.sh through a symlink into live build.sh; immediately restored
from pristine copy build.sh.real, hash verified c301adbb...; setup script fixed (rm symlink first). No other live file changed.

## Baseline (step0, all 5 skips as live)
- Eden inittes_base0 (90s): PASS 13/13. Boot log shows all 5 SKIP lines + EXIT.

## Step1 FUN_14019bf90 InitializeFurnitureAngleAndNames - REAL
- Body: DAT_1458d4740=cosf((DAT_1436d8d90+0.001)*deg2rad); FUN_141cc6620() = 5x BSFixedString assign.
  No singleton deref (string pool assign to static DAT_146098d50[]).
- Eden inittes_s1_furniture (60s): PASS 13/13, "after FUN_14019bf90 (real)" + EXIT. NRO 64e15217...

## Step2 FUN_1401ef280 (Workshop/event sinks) - split, ws2/ws6 init-fix
- Monolith real call: Eden FAIL (hang, app_hung, 0 exceptions), boot log ends "before FUN_1401ef280" + one
  "[fix] BSSpinLock::Lock(NULL/invalido) ignorado" (inittes_s2_workshop, 60s).
- Split diagnostic (subcalls logged, trampoline symbols _ZN...f4m_1401ef28013FUN_...EPv):
  ws1 FUN_140436ad0 returned, ws2 (spinlock fix log) returned, ws3 returned, ws4 returned, ws5 FUN_1402126e0 returned,
  ws6 FUN_140dfc9c0 HANG (inittes_s2b_wsdiag FAIL).
- Root cause ws6/ws2: owner getters are weak NULL stubs in linked ELF:
  _ZN13f4m_140dfc9c013FUN_140e07b30EPNS_6ObjectE @0x43e6180 "mov w0,#0; ret" (also Ev versions @43e6198/61b0),
  _ZN13f4m_14043588013FUN_140442690EPNS_6ObjectE @0x42d6830 same stub.
  Real getters (decomp f4blk_140e00000_7_o2 FUN_140e07b30, f4blk_140440000_2_o2 FUN_140442690) lazy-init static
  EventSourceState (lock 0, 3 sink arrays via FUN_141b10fd0/d00, notifying=0) - their defining objects are not in linked build.
  Subcalls do RegisterSink(NULL,sink): ldrb notifying at source+0x50, Find/Add arrays at NULL+8/0x20/0x38.
  ws2 instantiation survived Eden fastmem (returned); ws6 hangs looping over garbage sizes at NULL+offsets.
  HW would abort on NULL+0x50 for both.
- Fix (in InitTES.cpp only): ws1/ws3/ws4 real subcalls, ws5 FUN_1402126e0 real (guarded by handler!=NULL for +0xdd0 array),
  ws2/ws6: direct RegisterSink trampolines (_ZN13f4m_14043588013FUN_140469db0E..., _ZN13f4m_140dfc9c013FUN_140e0e060E...)
  into private static 0x58-byte sources initialized exactly like real getters (FUN_141b10fd0/d00 per array at +8/+0x20/+0x38).
- Eden inittes_s2c_wsfix: TBD

## Step2c (ws2/ws6 init-fix) - PASS
- Eden inittes_s2c_wsfix (60s): PASS 13/13. ws1-ws6 all returned, no spinlock log in ws segment.
  NRO 1d94005d...

## Step3 FUN_140d111e0 RegisterDatabase - REAL with init-fix
- Diagnostic guarded run (inittes_s3b_regdb, refreshed farm after live sfrend/formload drift):
  PASS 13/13 (skipped), pre log: mgr=213bf6e440 (IOManager from TES ctor, non-null Eden),
  db_nonnull=10/14 firstnull=4.
- Init-fix run (inittes_s3c_regdbinit): PASS 13/13, nullmask=0x1230 (idx 4 DAT_1458d08a8
  CombinedCellGeometryDB, 5 DAT_1458cd0a0 BSModelDB, 9 DAT_145a545b8 TerrainVisibilityDB,
  12 DAT_1438ccfd0 HkxDB). Assigned static zeroed 0x400 storage per null DB, then real call returned.
- Live drift note: during s3, live build.sh/ui_swap_guard/InitTES gained sfrend+formload integrations
  (build.sh e4e63694...), breaking the old variant farm link (undefined f4_sfrend_*). Variant farm
  refreshed to current live build.sh (build.sh.real2) preserving our InitTES object; s3b/s3c built OK.
  Later live InitTES src reverted to 2d4a1806... (formload InitTES hunks gone) - our hunks are in
  untouched regions (RegisterDatabase onward), rebase is clean.

## Step4 FUN_140d3e620 PlayerCharacter - BLOCKED (ctor hang, Eden)
- Bare real: FAIL hang (inittes_s4_player 90s, app_hung, 0 exceptions), log ends "Player pre: mgr=8ac271c0 tes=8bde3080 player=0".
- Split diagnostic (steps/src_step4b_playerdiag.cpp): pl1 new (0xe10) OK, pl2 ctor enter -> hang.
- Deeper diagnostic (src_step4c_pldiag2.cpp): before ctor formcnt=670 formtab set lock31c0=0,0 rw4130=79,0
  handler_nextid=2048; pre-call FUN_140154b80 (InitializeFormDataStructures) returned (no-op, table exists);
  hang remains inside PlayerCharacter ctor.
- Static suspects in ctor chain: Actor::ConstructorInitialize (AIProcess new+ctor, CreateActorMover,
  QInstance<ActorValue>), PlayerCharacter tail sink-registers (FUN_140436010 TESHit real getter verified,
  FUN_140eff9d0, FUN_140dc24e0, FUN_14047f540, menu/input registers - targets real, args are member sources).
  Pinpointing needs ctor-level interposition (rename PlayerCharacterC1 / AIProcess ctor via objcopy wrapper,
  like other guards) - out of InitTES.cpp scope; documented as follow-up.
- Final variant treatment: precondition log retained, guarded skip (player stays NULL as in live;
  downstream NULL-player guards already exist, e.g. vegetation replacement in data_work9).

## Step5 FUN_140116c20 CompileFiles - TBD (bare test pending live renderer fix)

## Step5 FUN_140116c20 CompileFiles - BLOCKED (SetID crash, Eden PC=0)
- Bare real (inittes_s5_compilefiles 90s): FAIL, 1 exception
  "Cannot execute instruction at unmapped address 0x0", app_hung, boot log ends
  "CompileFiles pre: handler=8af441c0 tes=8c100080 player=0 form14=0" + "[pal-core] stub __RTDynamicCast".
  Crash registers: R01=0x1f5, R02=1, PC=4/LR=0x80ed2300 -> first GenerateDefaultObjects SetID(0x1f5).
- Root cause (verified): BGSExplosion vtable _ZTVN13f4m_1402ed14012BGSExplosionE is UND in its
  ctor object (f4blk_1402e0000_d_f4.o) and linked as an 8-byte WEAK zero BSS stub; ctor sets
  vptr=be0c148 (variant ELF) but SetID dispatch slot at vptr+0x200 is 0 -> blr 0.
  Same missing-vtable disease likely affects most default-form classes created by
  InitializeDefaultForms (FUN_14010f010). Latent second blocker: InitAllForms
  (f4blk_140110000_b_o2 FUN_14011b070 +0xa00: ldr x0,[x0] with x0=GetFormByNumericID(0x14),
  no null guard in disasm) and form14=0 at runtime above (no ESM form construction in this
  build: GetChecked/FUN_140130540 are weak return-0 stubs, so CompileFiles' file loops and
  ForEachCompiledFile are no-ops here).
- Final treatment: guarded skip conditioned on handler/tes/form14 null (all logged), with
  SetID+InitAllForms evidence in code comment. Unblocks only when real vtables for default
  forms land AND form14 exists; document both in patch.

## Final variant (steps 1-3 real/guarded-init, 4-5 guarded)
- NRO sha256 43e73fc803f5042cad35d814dbb3b6135c8ec05ecc34adf2c11817c1117e6c1e
  (variant_build/f4boot.nro, built with refreshed live build.sh e4e63694... + variant-only
  renderer workaround: live f4_vk_renderer.cpp had a nested extern "C" compile error at
  23:57; variant copied it to f4_vk_renderer_work.cpp with the weak decl moved to file
  scope and build.sh [2e] pointed at the copy. Live renderer was fixed by its owner
  afterwards (8374f35c...); workaround is NOT part of integration diff.)
- Eden inittes_final (90s, full-init+all-ctors): PASS 13/13, ok=true, exceptions=0,
  app_clean_exit, M6 rc=0. Boot log sequence (abridged):
  RegisterDatabase pre mgr=213bb6e440 db_nonnull=10/14 nullmask=0x1230 -> init-fix assigned 4 -> real returned;
  Player pre -> guarded; CompileFiles pre form14=0 -> guarded;
  ws1..ws6 all returned (ws2/ws6 via init sources); FUN_14019bf90 real returned; EXIT.

## Per-step verdicts
| step | function | verdict | Eden evidence |
|---|---|---|---|
| 1 | FUN_14019bf90 Furniture | REAL | s1 PASS, after-log |
| 2 | FUN_1401ef280 Workshop | REAL (split; ws2/ws6 init-fix sources) | s2 monolith FAIL hang, s2b ws6 hang pinpoint, s2c PASS |
| 3 | FUN_140d111e0 RegisterDatabase | REAL with init-fix (mgr guard + 4 null DB static storage) | s3b PASS guarded diag (10/14), s3c PASS real |
| 4 | FUN_140d3e620 PlayerCharacter | GUARDED/BLOCKED (ctor hang) | s4 FAIL hang, s4b alloc OK ctor hang, s4c formtable sane still hang |
| 5 | FUN_140116c20 CompileFiles | GUARDED/BLOCKED (SetID PC0 + form14 null) | s5 FAIL ExceptionRaised PC=0 R01=0x1f5 |

## EXACT INTEGRATION DIFF
Single file, no build.sh change (all symbols already linked: callsite trampolines,
plain DAT symbols, _ZTV/plain form14 getter). Patch (verified applies -p1 to current
live InitTES src 2d4a1806... and reproduces src_final byte-identical):
  build-local/inittes_work/inittes_integration.patch   (173 lines)

Per-step patches: build-local/inittes_work/steps/step1_furniture.patch,
step2_workshop.patch (+ step2c_wsfix = final ws block in integration patch),
step3_regdb.patch (+ step3b init-fix in integration patch), src_step4*.cpp diagnostics
(not integrated), src_step5_compilefiles_bare.cpp (not integrated; final guard integrated).

After applying the patch, recompile only the InitTES object (command in
build-local/inittes_work/compile_inittes.sh, mirrors build_all.sh igdt_init) into
build-local/boot/link/data_work9/obj/f4blk_140d30000_7_o2.o, then rebuild live via
build-local/boot/link/build.sh and Eden-verify that exact live NRO once
(expect the [IGDT] lines quoted in Final above + PASS 13/13), then HW stepwise:
(1) furniture+ws+regdb hunks together are Eden-proven together; if HW regresses,
bisect by reverting regdb init-fix first (zero DB storage is the newest semantics),
then ws2/ws6 private sources (fall back to skipping those two subcalls), keeping
furniture. Player/CompileFiles stay guarded on HW until ctor/vtable follow-ups land.

## Limitations / follow-ups
- Player: needs ctor-level split (interpose PlayerCharacterC1 / Actor::ConstructorInitialize
  / AIProcess ctor via objcopy rename + wrapper, like other guards) to pinpoint hang.
  Diagnostic split in steps/src_step4b_playerdiag.cpp + src_step4c_pldiag2.cpp reuses
  trampoline symbols and can be adapted into that wrapper.
- CompileFiles: needs real vtables for default-form classes (BGSExplosion first) or a
  GenerateDefaultObjects wrapper that null-checks vtable slot before SetID per form;
  plus form 0x14 present for InitAllForms. Until then guard stands.
- ws2/ws6 sinks are registered into private InitTES sources; if the real lazy-static
  getters (FUN_140442690/FUN_140e07b30 objects) are ever linked, registrations should
  move to those original sources (DAT_1459d7c00 / DAT_145ac7050 statics).
- RegisterDatabase null DBs (idx4 CombinedCellGeometry, idx5 ModelDB, idx9 TerrainVis,
  idx12 HkxDB) get zeroed 0x400 storage (empty DB semantics); their real singleton ctors
  are missing from the link - supplying them would remove the init-fix need.
- Live tree moved during this task (sfrend/formload integrations, renderer fix); variant
  farm was refreshed once (build.sh.real2). Integration patch verified against live
  InitTES at report time (2d4a18065af53155...). HW NOT tested (Eden-first, no Switch contact).
- Incident transparently: early setup wrote variant build.sh through a symlink into live
  build.sh; restored immediately from build.sh.real, hash re-verified c301adbb... at that
  time (live build.sh has since been legitimately updated by other agents to 55cc1314...).
  No other live file was modified by this task (f4_decomp/, megaton/ untouched).
