# RenderFunc guard integration (variant) + Eden preflight

## Scope / constraints
- Eden-first, no Switch contact. Did NOT edit `f4_decomp/` or `megaton/`.
- Did NOT touch live `build-local/boot/link/build.sh` or live `build-local/boot/link/ui_swap_guard.cpp`.
- Work done in a COPY: `build-local/advance_work/variant_build/` (symlinks to original link dir for inputs; real local files for outputs/modified files).

## Variant build
- Source guard: `build-local/advance_work/ui_renderfunc_guard.cpp` (already present).
- Renamed real object produced by variant build: `build-local/advance_work/variant_build/data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o` (objcopy redefine `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE -> f4_real_ui_renderfunc_142045cc0`).
- Guard object compiled into variant: `build-local/advance_work/variant_build/ui_renderfunc_guard.o`.
- Link result: **PASS** (`rc=0`).
- Baseline NRO: `build-local/advance_work/variant_build/f4boot.renderfunc_guard_baseline.nro`.
- AdvMenus-every-call test NRO: `build-local/advance_work/variant_build/f4boot.renderfunc_guard_advmenus_real.nro`.

Symbol sanity:
- `ui_renderfunc_guard.o`: defines `_ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE` (T), undef `f4_real_ui_renderfunc_142045cc0`.
- `f4blk_142040000_5_f4.renderfunc_guard.o`: defines `f4_real_ui_renderfunc_142045cc0` (T).

## Exact diff vs live build.sh
Variant also changes output paths to `$here/...` so it does not clobber live `build-local/boot/f4boot.{elf,nro}`; **only the 4 functional hunks should be applied live** (same as `build-local/advance_work/renderfunc_guard.buildsh.patch`).

```diff
--- build-local/boot/link/build.sh
+++ build-local/advance_work/variant_build/build.sh (functional hunks)
@@
 echo "== [2c3e/4] real UI::AdvanceMenus rename (wrapper in ui_real_bridge) =="
 ${OBJCOPY:-aarch64-none-elf-objcopy} \
   --redefine-sym _ZN13f4m_1420435302UI12AdvanceMenusEv=f4_real_ui_advancemenus_142043530 \
   build-local/boot/obj/f4blk_142040000_3_f4_mbstarray.o \
   "$here/data_work9/obj/f4blk_142040000_3_f4_mbstarray.uiadv.o" || exit $?
+
+echo "== [2c3e/4] f4blk_142040000_5_f4 renderfunc guard objcopy =="
+${OBJCOPY:-aarch64-none-elf-objcopy} \
+  --redefine-sym _ZN13f4m_142045cc02UI13FUN_142045cc0ERKNS_10RenderFuncE=f4_real_ui_renderfunc_142045cc0 \
+  "$root/build-local/boot/obj/f4blk_142040000_5_f4.o" \
+  "$here/data_work9/obj/f4blk_142040000_5_f4.renderfunc_guard.o" || exit $?
@@
   -c "$here/ui_real_bridge.cpp" -o "$here/ui_real_bridge.o" || exit $?
+
+echo "== [2f2/4] ui_renderfunc_guard.o =="
+$CXX -std=c++17 -fexceptions -frtti -D__SWITCH__ \
+  -march=armv8-a+crc+crypto -mtune=cortex-a57 \
+  -I "$DEVKITPRO/libnx/include" \
+  -c "$here/ui_renderfunc_guard.cpp" -o "$here/ui_renderfunc_guard.o" || exit $?
@@ repl = {
     'f4blk_142040000_3_f4_mbstarray.o': obj + '/f4blk_142040000_3_f4_mbstarray.uiadv.o', # real AdvanceMenus renamed for wrapper
+    'f4blk_142040000_5_f4.o': obj + '/f4blk_142040000_5_f4.renderfunc_guard.o', # FUN_142045cc0 RenderFunc null-PC guard (renamed real)
 }
@@ LINK_OBJS
   "$here/ui_swap_guard.o"
+  "$here/ui_renderfunc_guard.o"
   "$here/f4blk_140d30000_c_o2.isvc.o"
```

Full diff (including variant-only `$here` output-path changes) is in `build-local/advance_work/variant_build/build.sh` vs `build-local/boot/link/build.sh`.

## Eden preflight A (baseline: guard linked, current AdvanceMenus behavior)
- Command: `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=f4renderguard_<ts> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash tools/eden_preflight.sh --nro build-local/advance_work/variant_build/f4boot.renderfunc_guard_baseline.nro --name renderfunc_guard_m5 --secs 90 --full-init 1 --all-ctors 1 --profile baseline` (run used the same NRO path before rename; result files preserved)
- Result: `/tmp/opencode/eden_preflight/runs/renderfunc_guard_m5.result.json`
- Boot log: `/tmp/opencode/eden_preflight/runs/renderfunc_guard_m5.boot.log` (kept). Large eden logs deleted (>50MB rule).
- **Functional: PASS for requested criteria** (13 markers present, M5 100 iters, M6 clean exit).
  - `missing_markers: none (13 present)`
  - `M5 loop done (100 iterations)`
  - `M6 canonical return 0 (single fsdev mount)`, `app_clean_exit=True`, `app_hung=False`, `eden_rc=124 (timeout)`
- Harness `STATUS: FAIL` only due to Eden dynarmic exception spam: 37549x `ExceptionRaised(exception=0, pc=8589178C, code=00000000)` repeating (same count as other recent clean-exit 13-marker runs `eager2_check` pc=84CF84AC, `eagermain_check` pc=855FE4AC). App still completed M5/M6 cleanly.
- Boot evidence: `Swap AdvanceMenusRender skipped (partial MainMenu headless)`, `Swap FUN_142043a80 dispatcher skipped (partial menu headless)`, `Swap FUN_142043af0 tail skipped (partial menu headless)`, `[ui] UI::AdvanceMenus real active (C1 UI)`, `[ui] UI::AdvanceMenus real first-call returned`; **no** `[ui] FUN_142045cc0 guard: ...` line (guard linked, did not need to skip).

## Eden preflight B (AdvanceMenus every call, RenderFunc guard linked) — safety assessment
- Variant-only code changes (NOT applied live):
  - `ui_real_bridge.cpp`: wrapper calls `f4_real_ui_advancemenus_142043530(self)` on every call (not first-call-only skip).
  - `ui_swap_guard.cpp`: removed the AdvanceMenus no-op symbols for `_ZN2UI12AdvanceMenusEv` / `_ZN13f4m_1420435302UI12AdvanceMenusEv` (kept renderer/dispatcher/tail guards).
  - RenderFunc guard remained integrated.
- Command: same flock/systemd-run limits; `--name renderfunc_guard_advmenus_real --secs 90 --full-init 1 --all-ctors 1 --profile baseline`.
- Result: `/tmp/opencode/eden_preflight/runs/renderfunc_guard_advmenus_real.result.json`
- Boot log: `/tmp/opencode/eden_preflight/runs/renderfunc_guard_advmenus_real.boot.log` (kept). Large eden logs deleted.
- **Functional: PASS for requested criteria** (13 markers present, M5 100 iters, M6 clean exit). No crash/hang.
  - `missing_markers: none (13 present)`
  - `M5 loop done (100 iterations)`
  - `M6 canonical return 0 (single fsdev mount)`, `app_clean_exit=True`, `app_hung=False`
- Harness `STATUS: FAIL` only due same dynarmic exception-spam pattern (37549x, pc=85B5078C).
- Boot evidence: same guard/skip lines as baseline; `[ui] UI::AdvanceMenus real active (C1 UI)` + first-call returned logged once (wrapper logs only on first call by design) but wrapper code calls real body every call; **no** AdvanceMenus-skip line, **no** RenderFunc-guard skip line.

## Recommendation
- **Integrate RenderFunc guard into live build.sh now/after HW cycle (safe per Eden evidence):** apply only the 4 functional hunks (objcopy rename of `f4blk_142040000_5_f4.o`, obj_list replacement, compile `ui_renderfunc_guard.o`, add to `LINK_OBJS`). Do not copy variant-only `$here` output-path changes.
- **Real AdvanceMenus every call: safe in Eden with guard + current guards (evidence above, 100 M5 iters clean exit).** Still keep it conservative for live/HW: re-enable only as a controlled follow-up (remove first-call-only skip in `ui_real_bridge.cpp` and remove conflicting no-op in `ui_swap_guard.cpp`) after HW vk path advances; do not bundle with unrelated changes. If HW shows regression, revert to first-call-only wrapper.
- **Keep dispatcher/tail no-ops** (`FUN_142043a80` / `FUN_142043af0`) for now; RenderFunc guard covers FUN_142045cc0 null-vfunc path but not the dispatcher/tail null-call chain on partially-created menus.
- **Cleanup done:** deleted Eden logs >50MB for both runs; kept small boot logs + result JSONs.
