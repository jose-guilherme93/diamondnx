# advance2: definitive RenderFunc-guard + AdvanceMenus-every-call variant (Eden PASS)

## Scope / constraints honored
- Eden-first, no Switch contact. Did NOT edit `f4_decomp/` or `megaton/`.
- Did NOT touch live `build-local/boot/link/build.sh`, `ui_real_bridge.cpp`, `ui_swap_guard.cpp`
  (sha256-verified unchanged by advance2; one concurrent main-session build.sh edit at 18:04:40
  detected and documented below). All work in COPY
  `build-local/advance2_work/variant_build/` (symlink farm to live link dir; real files for
  compiler/objcopy outputs and the 4 modified/new sources; real `data_work9/obj/` dir).
- Heavy commands run under:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
- Eden logs >50MB: none produced by these runs (all artifacts <1MB); nothing to delete.

## Variant produced (definitive)
- NRO: `build-local/advance2_work/variant_build/f4boot.advance2_definitive.nro`
  (183M, sha256 `63ad22a931530de67cbe709eaa5526c0f1e1a4c3786b6c0102a44800623057c0`;
  also symlinked as `build-local/advance2_work/f4boot.advance2_definitive.nro`)
- ELF: `build-local/advance2_work/variant_build/f4boot.elf` (372M, BuildID sha1=8d64b7d1...)
- Build: `bash build-local/advance2_work/variant_build/build.sh --link-only` under flock/systemd-run → **rc=0, link 31s, BUILD OK** (`/tmp/opencode/advance2_build.out`, copy link.log in variant dir).
- Contents: RenderFunc guard (4 functional build.sh hunks, below) + real `UI::AdvanceMenus`
  called **every call** (ui_real_bridge every-call + ui_swap_guard AdvanceMenus no-op removed).
  Dispatcher/tail `FUN_142043a80` / `FUN_142043af0` remain no-op (verified in source and symbols).

Symbol sanity (aarch64-none-elf-nm):
- `ui_renderfunc_guard.o`: `T _ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE`, `U f4_real_ui_renderfunc_142045cc0`
- `data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o`: `T f4_real_ui_renderfunc_142045cc0`
- `ui_real_bridge.o`: `T _ZN13f4m_1420435302UI12AdvanceMenusEv` (wrapper), `U f4_real_ui_advancemenus_142043530`
- `ui_swap_guard.o`: **no** AdvanceMenus symbol; still `T _ZN13f4m_142043a8013FUN_142043a80EPNS_11MenuManagerE`, `T _ZN13f4m_142043af013FUN_142043af0Em`
- ELF: all four symbols present (guard @0xc7130, wrapper @0xc681c, real renderfunc, real advancemenus).

## Eden preflight — primary (90s): PASS 13/13, M5x100, clean
- Cmd: flock/systemd-run limits above, `bash tools/eden_preflight.sh --nro build-local/advance2_work/variant_build/f4boot.advance2_definitive.nro --name advance2_definitive_m5 --secs 90 --full-init 1 --all-ctors 1 --profile baseline`
- Result: `/tmp/opencode/eden_preflight/runs/advance2_definitive_m5.result.json` → **`ok=true`, STATUS: PASS**
  - `present_markers`: 13/13 (M1, M2, M3, M3a–M3g, M4, M5, M6), `missing_markers: []`, `m3c_present=true`
  - `M5 loop done (100 iterations)`, `last_marker: M6 canonical return 0 (single fsdev mount)`
  - `app_clean_exit=True`, `app_hung=False`, `eden_rc=124` (harness timeout after clean app exit), **`exception_count=0`** (cleaner than prior runs' dynarmic spam)
- Boot evidence (`advance2_definitive_m5.boot.log`): `[ui] UI::AdvanceMenus real active (C1 UI)` +
  `[ui] UI::AdvanceMenus real first-call returned` (once-logged; code calls real body every call);
  **no** `[fix] UI AdvanceMenus skipped`, **no** `[ui] FUN_142045cc0 guard: ... skip` line (guard passed menus through);
  dispatcher/tail still skipped once each: `[fix] Swap FUN_142043a80 dispatcher skipped (partial menu headless)`,
  `[fix] Swap FUN_142043af0 tail skipped (partial menu headless)`; also `Swap AdvanceMenusRender skipped`.

## Eden preflight — constrained run (40s): PASS, stable
- Same command/limits, `--name advance2_constrained40 --secs 40` → **STATUS: PASS** (`ok=true`, 13/13, M5x100, M6 clean, `exception_count=0`, `app_clean_exit=True`, `app_hung=False`, eden_rc=124).
- Result: `/tmp/opencode/eden_preflight/runs/advance2_constrained40.result.json`; boot-log evidence identical to primary.
- Stability note: two consecutive full PASS runs at 90s and 40s (app reaches M6 well within 40s; eden is timeout-killed after app clean exit in both). No hang/crash difference. Feasible and stable under shorter timeout.

## Live files — not touched by advance2 (one concurrent main-session edit detected)
- Snapshot at farm creation: `build.sh` `2fffe4d12203aaa4a82f61370ac38e734a061ee163d31c816d507e1caabfc7c4`,
  `ui_real_bridge.cpp` `8fc000ddb40fdf391d8625a259988f05b23c084e87d8f152204df010a4aa507b`,
  `ui_swap_guard.cpp` `938d1df4327bb4b729482c6b5c2e3e26eec879e462891de46de768005d835323`.
  Verified **unchanged immediately after my build** (18:03 symbol check). `ui_real_bridge.cpp` /
  `ui_swap_guard.cpp` still unchanged at final check; live still has no `ui_renderfunc_guard.cpp`
  (only a stray prebuilt `.o`) — integration must copy it (below).
- **CORRECTION / concurrent edit:** current live `build.sh` changed at **2026-12-27 18:04:40 -03:00**
  (during Eden run 1; new sha256 `4d4ac03ace5f9f5d3aa7c9d2b6c065da2aebcdabbe7eaffe0f349d0b90d0ebb0`).
  Diff vs my snapshot: only the `sdirectory_root_init.o` LINK_OBJS entry uncommented/enabled
  (plus no renderfunc hunks). This was **not** done by advance2 (farm used a real copy; my build
  finished 18:03 with hash still unchanged) — it is a concurrent main-session live edit.
  Impact: (a) all 4 functional hunks below still apply cleanly to current live `build.sh`
  (verified by exact-string application to a preview copy, `/tmp/opencode/advance2_live_buildsh_preview.sh`);
  (b) the Eden-PASS NRO was built with `sdirectory_root_init.o` **disabled** (as in snapshot-live
  and variant LINK_OBJS). If main integrates onto current live (sdirectory enabled), the resulting
  live NRO differs from the proven variant — **re-run Eden preflight on that exact live build** before HW.
  Regenerated `buildsh_full_vs_live.patch` therefore also shows the sdirectory delta — ignore that hunk.

---

## EXACT LIVE DIFF for one-shot application by main session

Apply in this order: (0) copy new guard source, (1) 4 functional build.sh hunks,
(2) ui_real_bridge hunk, (3) ui_swap_guard hunk. Do NOT apply the variant-only
`$here/f4boot.{elf,nro}` output-path tail hunks (full raw diff saved at
`build-local/advance2_work/buildsh_full_vs_live.patch` for reference only).

### (0) New file (copy verbatim, do not hand-edit)
```
cp build-local/advance2_work/variant_build/ui_renderfunc_guard.cpp build-local/boot/link/ui_renderfunc_guard.cpp
# sha256: 1502c56a36a8ceac946ae2f3d7c1bec51f425bcdd5c9a6cab304f9e210b127fb
```

### (1) build.sh — 4 functional hunks (verbatim as built/tested; `$root` exists in live build.sh line 7)
```diff
--- a/build-local/boot/link/build.sh
+++ b/build-local/boot/link/build.sh
@@ after "real UI::AdvanceMenus rename" objcopy (live lines 93-97) @@
   build-local/boot/obj/f4blk_142040000_3_f4_mbstarray.o \
   "$here/data_work9/obj/f4blk_142040000_3_f4_mbstarray.uiadv.o" || exit $?
+
+echo "== [2c3e/4] f4blk_142040000_5_f4 renderfunc guard objcopy =="
+${OBJCOPY:-aarch64-none-elf-objcopy} \
+  --redefine-sym _ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE=f4_real_ui_renderfunc_142045cc0 \
+  "$root/build-local/boot/obj/f4blk_142040000_5_f4.o" \
+  "$here/data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o" || exit $?
@@ after ui_real_bridge compile (live lines 139-142) @@
   -c "$here/ui_real_bridge.cpp" -o "$here/ui_real_bridge.o" || exit $?
+
+echo "== [2f2/4] ui_renderfunc_guard.o =="
+$CXX -std=c++17 -fexceptions -frtti -D__SWITCH__ \
+  -march=armv8-a+crc+crypto -mtune=cortex-a57 \
+  -I "$DEVKITPRO/libnx/include" \
+  -c "$here/ui_renderfunc_guard.cpp" -o "$here/ui_renderfunc_guard.o" || exit $?
@@ obj_list repl dict (live line 166) @@
     'f4blk_142040000_3_f4_mbstarray.o': obj + '/f4blk_142040000_3_f4_mbstarray.uiadv.o', # real AdvanceMenus renamed for wrapper
+    'f4blk_142040000_5_f4.o': obj + '/f4blk_142040000_5_f4.renderfunc_guard.o', # FUN_142045cc0 RenderFunc null-PC guard (renamed real)
 }
@@ LINK_OBJS (live line 212, after ui_swap_guard.o) @@
   "$here/ui_swap_guard.o"
+  "$here/ui_renderfunc_guard.o"
   "$here/f4blk_140d30000_c_o2.isvc.o"
```

### (2) ui_real_bridge.cpp — AdvanceMenus every call (verbatim; also saved as build-local/advance2_work/ui_real_bridge.patch)
```diff
--- a/build-local/boot/link/ui_real_bridge.cpp
+++ b/build-local/boot/link/ui_real_bridge.cpp
@@ -80,14 +80,11 @@
     ++calls;
     if (calls == 1) {
         f4_boot_log("[ui] UI::AdvanceMenus real active (C1 UI)");
-        f4_real_ui_advancemenus_142043530(self);
+    }
+    f4_real_ui_advancemenus_142043530(self);
+    if (calls == 1) {
         f4_boot_log("[ui] UI::AdvanceMenus real first-call returned");
-        return;
     }
-    // First call proves real AdvanceMenus is active and survives on C1 UI.
-    // Second+ calls are currently skipped (silent) because repeated real calls
-    // crash at PC=0 in iter2; root cause still under investigation.
-    (void)self;
 }
```

### (3) ui_swap_guard.cpp — remove AdvanceMenus no-op ONLY (dispatcher/tail no-ops unchanged; also saved as build-local/advance2_work/ui_swap_guard.patch)
```diff
--- a/build-local/boot/link/ui_swap_guard.cpp
+++ b/build-local/boot/link/ui_swap_guard.cpp
@@ -78,18 +78,9 @@
 // is linked. _ZN2UI12AdvanceMenusEv is aliased via ui_real_bridge.defsym.
 // Keep renderer-entry guards above; only AdvanceMenus is unguarded.
 
-// UI::AdvanceMenus: real implementation crashes at M5 iter2 in
-// FUN_142045cc0 RenderFunc (null menu render callback) on the partially
-// created MainMenu. No-op until menu creation is complete (see notes 25).
-extern "C" void f4_ui_advance_noop(void* self) asm("_ZN2UI12AdvanceMenusEv");
-extern "C" void f4_ui_advance_noop(void* self)
-{
-    (void)self;
-    static int logged = 0;
-    if (!logged) { logged = 1; f4_boot_log("[fix] UI AdvanceMenus skipped (real C1 UI, guard pending M5 proof)"); }
-}
-extern "C" void f4_ui_advance_noop2(void* self) asm("_ZN13f4m_1420435302UI12AdvanceMenusEv");
-extern "C" void f4_ui_advance_noop2(void* self) { f4_ui_advance_noop(self); }
+// UI::AdvanceMenus: no-op removed for advmenus-every-call variant test.
+// Real symbol provided by ui_real_bridge.cpp wrapper (calls real body).
+// RenderFunc guard (ui_renderfunc_guard.cpp) protects FUN_142045cc0.
 
 // FUN_142043a80(MenuManager*/UI) dispatcher in Swap: with a partially-created
 // MainMenu (real C1 UI), Dispatcher FUN_142045c00 -> FUN_1420452d0 calls a
```

## Recommendation
- Ready to integrate live in one shot: copy guard .cpp + hunks (1)–(3), rebuild live
  `build.sh`, Eden-verify the live NRO once, then HW cycle. Keep dispatcher/tail no-ops.
  Note the concurrent live `sdirectory_root_init.o` enable (18:04:40, above): Eden PASS here
  covers the variant as built (sdirectory disabled); verify the integrated live build in Eden.
- If HW regresses on AdvanceMenus-every-call, revert (2)+(3) only (first-call-only wrapper +
  restore no-op) while keeping the RenderFunc guard (1).
