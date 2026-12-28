# inittes2_work — InitTES integration (Eden-first, NO Switch contact)

Date: 2026-12-28
Work dir: `build-local/inittes2_work/` (COPY only; live tree / f4_decomp / megaton untouched)

## Goal
Integrate inittes_work changes (Furniture REAL, FUN_1401ef280 split REAL, RegisterDatabase REAL with static-storage init-fix; PlayerCharacter/CompileFiles stay guarded) into a COPY, applying `build-local/inittes_work/inittes_integration.patch` onto the current live gen-C `f4blk_140d30000_7_o2.cpp`, recompiling ONLY `_7_o2.o` with exact build_variant flags, linking a variant, and proving Eden PASS 13/13 with inittes evidence lines.

## Inputs / constraints honored
- Read: `notes/subagent-reports-20261228/inittes_report.md`, `build-local/srcdiv_work/REPORT.md` (key: recompiling _6/_7 from gen-C boot/link sources with EXACT build_variant.sh flags = byte-identical objects; danger was wrong flag family/sources).
- Base source: live gen-C `build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp` (sha256 `2d4a18065af53155625ba657bc241f75854a2b90c25fb21cf4a3407eaceafb9d`), unchanged from inittes report time.
- Live object before: `build-local/boot/link/data_work9/obj/f4blk_140d30000_7_o2.o` (sha256 `2151e0baa5353300fd55a34622c4536fa742e7b9beba265555d5bfc6f42578d7`, 14608 bytes) — NOT modified.
- Patch applied: `build-local/inittes_work/inittes_integration.patch` (173 lines) — `patch -p6 --dry-run` OK, then applied cleanly to the copied live source.
- Patched source: `build-local/inittes2_work/src/f4blk_140d30000_7_o2.cpp` (sha256 `fcfa14542eda0d260050a17abe42337d490114ef6dc302046d24bff671b37f73`), byte-identical to `build-local/inittes_work/variant_build/data_work9/src/f4blk_140d30000_7_o2.cpp`.
- No edits to `f4_decomp/`, `megaton/`, or live tree.

## Exact recompile (ONLY _7_o2.o)
Flags (exact, per build_variant/compile_inittes; NO -O/-g/-fPIE/-ffunction-sections):
```
aarch64-none-elf-g++ -I build-local/arm64-port/norm/inc -std=c++17 -fpermissive -fext-numeric-literals -w   -march=armv8-a+crc+crypto -mtune=cortex-a57 -I build-local/arm64-port/shims   -include build-local/arm64-port/shims/intrin.h   -c build-local/inittes2_work/src/f4blk_140d30000_7_o2.cpp   -o build-local/inittes2_work/obj/f4blk_140d30000_7_o2.o
```
Under: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=inittes2-cc-* -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% ...`

Result: `build-local/inittes2_work/obj/f4blk_140d30000_7_o2.o` sha256 `cb14ef983003cc687a29c9bd6457d5b212412deb8ab8754280b9c0cab6592a2f`, 22144 bytes.

## Variant link (COPY)
- Variant: `build-local/inittes2_work/variant_build/` = symlink farm to live `build-local/boot/link/` (read-only), real `data_work9/obj` dir with symlinks to live objs + our real `_7_o2.o` replacing only that unit; `data_work9/src` symlinks to live sources + our patched `_7` source copy.
- `build.sh` = real copy of current live build.sh (sha256 `96a4e13c343fa63c4a3a78cc0d42e673756407289fdb46c30ac71e8d8b91631c`), output paths rewritten to `$here`; symlink removed before copy (no symlink-follow write-through). Generated objcopy-output symlinks removed so build.sh writes real files.
- Link: `bash variant_build/build.sh --link-only` under flock+systemd-run limits. RC=0.
- NRO: `build-local/inittes2_work/variant_build/f4boot.nro` sha256 `da3c1354def17a7239396ff66188d590fbaa011356337abe9220979b6ec975d2`, 191729720 bytes.

## Eden proof (PASS 13/13, inittes evidence)
Command (under flock+systemd-run limits):
```
bash tools-local/eden_preflight.sh --name inittes2_final --secs 90 --full-init 1 --all-ctors 1   build-local/inittes2_work/variant_build/f4boot.nro
```
Result: **STATUS: PASS** (profile baseline, eden_rc=124 timeout=True expected, app_clean_exit=True, app_hung=False, missing_markers none (13 present), exceptions/fatal/unhandled none, last_marker `M6 canonical return 0 (single fsdev mount)`).

Evidence lines (from `/tmp/opencode/eden_preflight/runs/inittes2_final.boot.log`, also saved to `build-local/inittes2_work/eden/inittes_evidence_lines.txt`):
```
1066:[IGDT] GD before FUN_140d379e0 InitTES
1067:[IGDT] InitTES ENTER
1267:[IGDT] InitTES TES constructed
1268:[IGDT] InitTES SKIP FUN_1400f5370 InitializeWater (crash guard work8)
1269:[IGDT] InitTES after InitializeWater (skipped)
1270:[IGDT] InitTES before FUN_140180690 BGSDecalManager
1271:[IGDT] InitTES SKIP FUN_140180690 (hang guard work9)
1272:[IGDT] InitTES before FUN_1402ada70 Dismemberment
1273:[IGDT] InitTES SKIP FUN_1402ada70 (hang guard work9)
1274:[IGDT] InitTES before tree manager
1275:[IGDT] InitTES after FUN_140694ff0
1276:[IGDT] InitTES after FUN_14018b890
1277:[IGDT] InitTES after FUN_14037a0d0
1279:[IGDT] InitTES SKIP FUN_141ba3be0 gather (scene graph crash guard work8)
1280:[IGDT] InitTES before plugin scan loop
1281:[IGDT] InitTES after plugin scan / before FUN_140d111e0
1282:[IGDT] InitTES RegisterDatabase pre: mgr=213b9dbef0 db_nonnull=10/14 firstnull=4 nullmask=0x1230
1283:[IGDT] InitTES RegisterDatabase init-fix: assigned static storage to 4 null DB(s) mask=0x1230
1284:[IGDT] InitTES after FUN_140d111e0 (real)
1285:[IGDT] InitTES after FUN_140d111e0 / before FUN_140d3e620
1286:[IGDT] InitTES Player pre: mgr=8aba2210 tes=8bd5e0d0 player=0
1287:[IGDT] InitTES FUN_140d3e620 guarded: ctor hangs in Eden (see report), skipped
1288:[IGDT] InitTES after FUN_140d3e620 / before FUN_140116c20
1289:[IGDT] InitTES CompileFiles pre: handler=8aba2210 tes=8bd5e0d0 player=0 form14=0
1290:[IGDT] InitTES FUN_140116c20 guarded: form14/handler/tes null (SetID+InitAllForms crash evidence), skipped
1291:[IGDT] InitTES after FUN_140116c20 / before FUN_141caee50
1293:[IGDT] InitTES after FUN_141caee50 / before FUN_1414813f0
1294:[IGDT] InitTES before FUN_1401ef280
1295:[IGDT] ws1 FUN_140436ad0 enter
1296:[IGDT] ws1 returned
1297:[IGDT] ws2 register (getter NULL stub) enter
1298:[IGDT] ws2 returned
1299:[IGDT] ws3 FUN_140161f20 enter
1300:[IGDT] ws3 returned
1301:[IGDT] ws4 FUN_14037d500 enter
1302:[IGDT] ws4 returned
1303:[IGDT] ws5 FUN_1402126e0 enter
1304:[IGDT] ws5 returned
1305:[IGDT] ws6 register (getter NULL stub) enter
1306:[IGDT] ws6 returned
1307:[IGDT] InitTES after FUN_1401ef280 (real, split; ws2/ws6 via init sources)
1308:[IGDT] InitTES before FUN_14019bf90
1309:[IGDT] InitTES after FUN_14019bf90 (real)
1310:[IGDT] InitTES EXIT
1311:[IGDT] GD after FUN_140d379e0 InitTES / before FUN_140d3e910 PostInitTES
1312:[IGDT] GD after FUN_140d3e910 PostInitTES
```

## What the integrated changes do (per inittes report)
| step | function | verdict | integration behavior |
|---|---|---|---|
| 1 | `FUN_14019bf90` Furniture | REAL | calls real function (cosf(uValue)+5x BSFixedString assign); no singleton deref. Eden: before/after real. |
| 2 | `FUN_1401ef280` Workshop/event sinks | REAL (split) | split into ws1-5 real subcalls + ws6 direct RegisterSink; ws2/ws6 register into private zero-init static 0x58 sources initialized like real lazy getters (FUN_141b10fd0/d00 per array) because linked getters are weak NULL stubs (`FUN_140442690`/`FUN_140e07b30` -> `mov w0,#0; ret`). Handler-null guarded. Eden: ws1-ws6 all returned. |
| 3 | `FUN_140d111e0` RegisterDatabase | REAL with init-fix | logs mgr/db_nonnull/firstnull/nullmask; if mgr null skips; else assigns zeroed static 0x400 storage to each null DB singleton (mask 0x1230 = idx4 CombinedCellGeometryDB, idx5 BSModelDB, idx9 TerrainVisibilityDB, idx12 HkxDB), then calls real FUN_140d111e0. Eden: 10/14 non-null, 4 assigned, real returned. |
| 4 | `FUN_140d3e620` PlayerCharacter | GUARDED/BLOCKED | precondition log kept; ctor hangs in Eden (alloc OK, formtable sane, hang inside PlayerCharacter ctor/AIProcess/sink chain) — skipped. |
| 5 | `FUN_140116c20` CompileFiles | GUARDED/BLOCKED | precondition log (handler/tes/player/form14); guarded when form14/handler/tes null. Bare call crashed Eden PC=0 (BGSExplosion vtable weak-zero stub -> SetID dispatch slot 0) and form14 is null (no ESM form construction). Skipped. |

## Exact live diff delivered
- Canonical patch: `build-local/inittes2_work/inittes_integration.patch` (identical to `build-local/inittes_work/inittes_integration.patch`, applies to live gen-C source).
- Generated diff: `build-local/inittes2_work/live_source.diff` (same change against live source path).
- Object: `build-local/inittes2_work/obj/f4blk_140d30000_7_o2.o` (sha256 `cb14ef983003cc687a29c9bd6457d5b212412deb8ab8754280b9c0cab6592a2f`).

## HW stepwise test steps (bisect order, per inittes report) — NOT RUN (Eden-first, no Switch contact)
1. **Baseline safety (before any HW apply):** use this exact variant NRO/object only after confirming it is the intended build (do not touch live tree). The integrated hunks are Eden-proven together (13/13, evidence above).
2. **Apply on HW stepwise (one integration unit per boot, smallest-first):**
   - H1 (safest, smallest): Step 1 only — `FUN_14019bf90` Furniture REAL.
   - H2: add Step 2 Workshop split but keep ws2/ws6 as private init-source registrations (as in patch) — this is the real Eden-proven form.
   - H3: add Step 3 RegisterDatabase REAL with init-fix (mgr guard + 4 null DB static 0x400 storage).
   - Keep Step 4 PlayerCharacter and Step 5 CompileFiles GUARDED (do not enable on HW yet).
3. **If HW regresses, bisect in this order (per inittes report):**
   - B1: revert **RegisterDatabase init-fix** first (the zeroed static DB storage is the newest semantics) — fall back to guarded skip/log-only for null-DB case.
   - B2: revert **ws2/ws6 private-source registrations** (fall back to skipping ws2/ws6 subcalls only), keep ws1/ws3/ws4/ws5 real and keep furniture.
   - B3: if still bad, revert ws split to full guarded skip, keep furniture only.
   - Furniture (Step 1) is the lowest-risk hunk; keep last.
4. **What to capture per HW step:** boot.log with `[IGDT]` lines, whether it reaches InitTES EXIT / M6, and any crash address/symbol. Compare to the Eden evidence sequence above.
5. **Blocked follow-ups (do NOT enable on HW without their own fix):**
   - PlayerCharacter (`FUN_140d3e620`): needs ctor-level split (interpose PlayerCharacterC1 / Actor::ConstructorInitialize / AIProcess ctor via objcopy+wrapper) to pinpoint hang.
   - CompileFiles (`FUN_140116c20`): needs real vtables for default-form classes (BGSExplosion first shows weak-zero vtable -> SetID PC=0) and form 0x14 present for InitAllForms.
   - ws2/ws6: when real lazy-static getters (`FUN_140442690`/`FUN_140e07b30`) are linked, move registrations back to original sources (`DAT_1459d7c00` / `DAT_145ac7050` statics).
   - RegisterDatabase null DBs (idx 4/5/9/12): supply real singleton ctors/objects to remove the 0x400 zero-storage init-fix.

## Notes / caveats
- Eden PASS does not prove HW safety (Eden tolerates null/low-address faults that abort on HW; srcdiv report danger #2 class).
- Live tree drift since original inittes_work: build.sh/link farm has evolved (sfrend/formload/renderer etc.); this variant was built against the **current** live build.sh (`96a4e13c343fa63c4a3a78cc0d42e673756407289fdb46c30ac71e8d8b91631c`) and current live prebuilt objs except our `_7`.
- No Switch contact, no live/f4_decomp/megaton edits. Eden logs >50MB pruned (none found; boot log 115K).
