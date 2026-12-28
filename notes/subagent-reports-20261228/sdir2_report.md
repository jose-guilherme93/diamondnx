# sdir2 / SDirectory2 singleton init report (Eden-first, no Switch contact)

## Goal
Enable real SDirectory2 root init so `BSResource::SDirectory2::ReplicateDirTo` takes the real path (not the skip guard) without M5 hang / null exception.

## Root cause (confirmed)
`archive_event_guard.cpp` calls `f4_sdirectory_singletons_ensure()` (weak) when singletons look bad, then allows real `ReplicateDirTo` only if pointers become valid.

The old `sdirectory_root_init.cpp` assumed both singleton buffers were already constructed in-place and only the singleton pointer was ABI-trashed (AArch64 GCC void-ctor return stored as garbage x0). It therefore **forced the pointer to the buffer without running InitSDM/ctor**.

That is wrong for a singleton that was **never constructed** (pointer NULL). Forcing the pointer to an unconstructed (zero) buffer makes ReplicateDirTo run on invalid state:
- `ThreadCursor` ctor (`FUN_141b74db0`, decomp `f4blk_141b70000_4_f4.cpp`) initializes vtable, lock, cursor array and TLS slot and registers the sink (`FUN_141b1d060`). Skipping it leaves lock/array/TLS garbage.
- `GetCursor()` (`FUN_141b78800`) then allocates/uses cursor structures based on that state; ReplicateDirTo also dereferences `cursor->pIndex->Lock/Tr` and does CursorNext/Release/Goto/Insert.
- Result: M5 hang / null exception in Eden on sdir_fix2c/d/e variants (as reported).

`RegisterResourceArchives` (`data_work9/src/register_archives.cpp`) calls Archive2 Manager InitSDM (`FUN_141b70360`) but **never calls ThreadCursor InitSDM** (`FUN_141b716a0`), so ThreadCursor can legitimately be NULL/unconstructed when ReplicateDirTo is first reached.

## Fix (variant)
File: `build-local/sdir2_work/sdirectory_root_init.cpp` (copied from live, fixed). Live source unchanged.

- Distinguish cases per singleton:
  - `== NULL` (never constructed): call real InitSDM (`FUN_141b70360` / `FUN_141b716a0`) so the real ctor constructs the buffer in-place, then force pointer to buffer (InitSDM may store garbage x0 return on AArch64).
  - non-null but not pointer-ok (low/garbage): ABI trash after ctor already ran -> force pointer to buffer, do **not** re-run InitSDM (avoids double-construction).
  - non-null valid but not expected buffer: log + force to buffer (conservative).
- Keep TlsAlloc wiring (`DAT_142c17528 -> TlsAlloc`) before ThreadCursor InitSDM.
- Added `<stddef.h>` for NULL.

## Eden proof (variant build, sdirectory_root_init.o enabled)
- Build: `build-local/sdir2_work/build.sh --link-only` (based on live build.sh; only adds sdirectory_root_init.o and compiles it from variant source). Output: `build-local/sdir2_work/f4boot.{nro,elf}` (also copied to `build-local/boot/f4boot.nro` by script).
- Command (per constraints): `flock /tmp/opencode/eden_heavy.lock bash -lc 'tools/eden_preflight.sh --nro build-local/sdir2_work/f4boot.nro --name sdir2_real --secs 60 --profile baseline'`
- Result: **PASS** (baseline, 13/13 markers, M5 loop done (100), 0 exceptions/fatal/unhandled, app_clean_exit=True, eden_rc=124 timeout)
- Artifacts:
  - `/tmp/opencode/eden_preflight/runs/sdir2_real.result.json`
  - `/tmp/opencode/eden_preflight/runs/sdir2_real.boot.log`
  - `/tmp/opencode/eden_preflight/runs/sdir2_real.log`

### sdir markers observed (boot.log)
```
[sdir] Archive2 Manager NULL -> InitSDM
[sdir] Archive2 Manager -> 000000008b2db6b0
[sdir] singletons ready root=000000008b2db6b0
[sdir] singletons ready cursor=000000008b2dd510
[sdir] ReplicateDirTo real path (singletons ready)
```
Notes:
- Manager was NULL at first ensure() call in this run, so InitSDM was invoked (real ctor ran) and pointer then forced to buffer.
- ThreadCursor was already the expected buffer (no ThreadCursor init/force log emitted) so it was left untouched.
- Real ReplicateDirTo path executed (logged) and boot continued to M5 100 iters + clean exit; no hang/null exception.

## Integration diff (exact, for live files) — NOT applied to live files
Live `build.sh` was NOT edited. Apply these when ready:

### 1) `build-local/boot/link/sdirectory_root_init.cpp`
(see diff below; same as `build-local/sdir2_work/sdirectory_root_init.cpp`)

```diff
--- build-local/boot/link/sdirectory_root_init.cpp
+++ build-local/boot/link/sdirectory_root_init.cpp (fixed)
@@
-#include <stdint.h>
+#include <stdint.h>
+#include <stddef.h>
@@
-    if (DAT_145c05fe8 != root_buf) {
-        if (!f4_ptr_ok(DAT_145c05fe8)) {
-            f4_boot_log("[sdir] Archive2 Manager null/bad (ABI trash, ctor already ran) ...");
-        } else {
-            f4_log_ptr("[sdir] Archive2 Manager bad-nonnull (ABI trash) ptr=", DAT_145c05fe8);
-        }
-        // Do NOT call InitSDM: RegisterResourceArchives already ran it and the
-        // ctor initialized the buffer in-place. InitSDM only stored a garbage
-        // x0 return; re-running it would double-construct and corrupt state.
-        DAT_145c05fe8 = root_buf;
-        f4_boot_log("[sdir] Archive2 Manager forced -> buffer");
-    }
+    if (DAT_145c05fe8 != root_buf) {
+        if (DAT_145c05fe8 == NULL) {
+            // Never constructed. Run InitSDM so the real ctor initializes the buffer.
+            f4_boot_log("[sdir] Archive2 Manager NULL -> InitSDM");
+            _ZN13f4m_141b7036013FUN_141b70360Ev();
+        } else if (!f4_ptr_ok(DAT_145c05fe8)) {
+            f4_boot_log("[sdir] Archive2 Manager bad (ABI trash, ctor already ran)");
+        } else {
+            f4_log_ptr("[sdir] Archive2 Manager bad-nonnull ptr=", DAT_145c05fe8);
+        }
+        // Force to known buffer: InitSDM/ctor may have stored garbage x0 return
+        // (AArch64 GCC void-ctor ABI), or we just constructed via InitSDM above.
+        DAT_145c05fe8 = root_buf;
+        f4_log_ptr("[sdir] Archive2 Manager -> ", DAT_145c05fe8);
+    }
@@
-    if (DAT_145c05ff0 != cur_buf) {
-        if (!f4_ptr_ok(DAT_145c05ff0)) {
-            f4_boot_log("[sdir] ThreadCursor null/bad (ABI trash, ctor already ran) ...");
-        } else {
-            f4_log_ptr("[sdir] ThreadCursor bad-nonnull (ABI trash) ptr=", DAT_145c05ff0);
-        }
-        // Do NOT call InitSDM: ctor likely already ran in-place; InitSDM only
-        // stored a garbage return. Re-running would double-construct.
-        DAT_145c05ff0 = cur_buf;
-        f4_boot_log("[sdir] ThreadCursor forced -> buffer");
-    }
+    if (DAT_145c05ff0 != cur_buf) {
+        if (DAT_145c05ff0 == NULL) {
+            // Never constructed (RegisterResourceArchives does not init ThreadCursor).
+            // Run InitSDM so the real ctor initializes the buffer, then fix pointer.
+            f4_boot_log("[sdir] ThreadCursor NULL (never constructed) -> InitSDM");
+            _ZN13f4m_141b716a013FUN_141b716a0Ev();
+        } else if (!f4_ptr_ok(DAT_145c05ff0)) {
+            f4_boot_log("[sdir] ThreadCursor bad (ABI trash, ctor already ran)");
+        } else {
+            f4_log_ptr("[sdir] ThreadCursor bad-nonnull ptr=", DAT_145c05ff0);
+        }
+        // Force to known buffer: InitSDM stores garbage x0 return on AArch64.
+        DAT_145c05ff0 = cur_buf;
+        f4_log_ptr("[sdir] ThreadCursor -> ", DAT_145c05ff0);
+    }
```

### 2) `build-local/boot/link/build.sh` (LINK_OBJS)
```diff
-  "$here/archive_event_guard.o"
-  # sdirectory_root_init.o disabled: real ReplicateDirTo path causes M5 hang (sdir_fix2b-e);
-  # singleton ABI-fix code is ready but needs a safe ReplicateDirTo/root-init point.
-  # "$here/sdirectory_root_init.o"
+  "$here/archive_event_guard.o"
+  "$here/sdirectory_root_init.o"
```

## Blockers / risks
- **No hang observed** in this Eden preflight with real ReplicateDirTo path enabled.
- Residual risk: InitSDM calls real ctors (`FUN_141b74900` Manager ctor, `FUN_141b74db0` ThreadCursor ctor) which invoke real game functions (array/lock init, TLS alloc, event sink registration). This is the correct real initialization, but it assumes those linked functions are safe at the point archive_event_guard triggers (first bad ReplicateDirTo). The guard only triggers on demand; it remains as a safety net if ensure() fails.
- The observed state was "Manager NULL, ThreadCursor already == buffer" (not the earlier "both ABI-trash non-null" assumption). The fix handles both cases.
- `build-local/sdir2_work/build.sh` is a variant convenience script (copies link build.sh with the two integration changes and workdir paths); it recompiles some link-dir .o artifacts as a side effect but does not edit any live source/build.sh.
