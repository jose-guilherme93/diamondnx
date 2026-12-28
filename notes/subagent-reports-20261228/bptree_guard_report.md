# BPTree CursorNext/CursorRelease guard (Eden-first, no Switch test)

## Problem (hardware / Atmosphere report)
- Crash PC: `BPTree::CursorNext` (0x26c2b94, real impl `_ZNK13f4m_141b780c0...CursorNext...`) fault at `0x1c5c`.
- Caller: `SDirectory2::ReplicateDirTo` (0x26b7a58, `_ZN13f4m_141b721a010BSResource11SDirectory214ReplicateDirTo...`).
- Cause: Archive2 index/pager not initialized; `pager = *(this+368)` is NULL on hardware, so CursorNext dereferences NULL+0x1c5c. Eden passes because low memory is mapped there.
- Log tail context: `BA2 Register OK (Interface 904, Startup 72, MainMenu.swf found)`, then crash in `BGSGrassManager` ctor -> `ReplicateDirTo`.

## What was changed (minimal, Eden-first)
1. **New guard:** `build-local/boot/link/bptree_cursor_guard.cpp`
   - `f4_bptree_bad(self)`: returns true if `self < 0x10000` OR `*(self+368) < 0x10000` (NULL/low pager). The `+368` pager-null check is required for this exact crash (fault 0x1c5c with a valid BPTree `this` but NULL internal pager).
   - Guards (strong symbols, early in link):
     - `_ZNK13f4m_141b780c011BSBTreeFile6BPTreeINS_10BSResource8Archive25Index5PagerENS0_7PGFSEDLINS4_5EntryENS2_2IDELi4096EEELi16EE10CursorNextERNSA_6CursorERS7_` (actual crash site / real impl) -> returns `false` on bad tree, else calls renamed real body.
     - `_ZNK13f4m_141b721a011BSBTreeFile6BPTreeINS_10BSResource8Archive25Index5PagerENS0_7PGFSEDLINS4_5EntryENS2_2IDELj4096EEELj16EE10CursorNextERNSA_6CursorERS7_` (requested mangling) -> same guard, delegates to real 141b780c0 impl.
     - `_ZNK13f4m_141b71f6011BSBTreeFile6BPTreeINS_10BSResource8Archive25Index5PagerENS0_7PGFSEDLINS4_5EntryENS2_2IDELi4096EEELi16EE10CursorNextERNSA_6CursorERS7_` (same template alias target) -> same guard.
     - `_ZNK13f4m_141b721a011BSBTreeFile6BPTreeINS_10BSResource8Archive25Index5PagerENS0_7PGFSEDLINS4_5EntryENS2_2IDELj4096EEELj16EE13CursorReleaseERNSA_6CursorE` (requested) -> `void`, returns on bad tree, else calls renamed real body.
   - Logs once per guard via `f4_boot_log` (`[fix] BPTree CursorNext... skipped (bad tree/pager)`).

2. **`build-local/boot/link/build.sh`** (early, before link):
   - Added `[2c3/4] bptree_cursor_guard.o` step: objcopy-renames real bodies so guards can delegate, then compiles the guard.
     - `f4blk_141b70000_8_o2.o`: `_ZNK13f4m_141b780c0...CursorNext...` -> `f4_real_bptree_cursornext_141b780c0` (patched copy `data_work9/obj/f4blk_141b70000_8_o2.bptreeguard.o`).
     - `f4blk_141b70000_2_f4_mbsfixedstring.o`: `_ZNK13f4m_141b721a0...CursorRelease...` -> `f4_real_bptree_cursorrelease_141b721a0` (patched copy `data_work9/obj/f4blk_141b70000_2_f4_mbsfixedstring.bptreeguard.o`).
   - Added `bptree_cursor_guard.o` to `LINK_OBJS` immediately after `archive_event_guard.o` (early, before obj_list/trampolines/boot_stubs).
   - Added obj_list replacements for the two patched .o files.

## Not done / known gaps
- **Did NOT wire real `Main_RegisterResourceArchives` / ArchiveManager init.** `Main_RegisterResourceArchives` remains the weak stub in main (per context). That is the proper production fix so the SDirectory2/Archive2 index tree exists; this change is only the safety net that prevents the NULL-pager fault.
- **Did NOT guard `SDirectory2::ReplicateDirTo` itself** (global/module) because the CursorNext/CursorRelease guards catch the actual faulting deref; ReplicateDirTo also touches `Lock` on the index before CursorNext in source, but the reported crash was inside CursorNext, and a ReplicateDirTo-level guard would need careful struct/state checks. Can be added if hardware still faults earlier in ReplicateDirTo.
- No changes to `f4_decomp/` or `megaton/`.

## Build
- Command (heavy lock): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=f4boot-bptree-build-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash build-local/boot/link/build.sh --link-only`
- Result: **BUILD OK (rc=0)**, link rc=0 elapsed=29s, NRO produced.

## Symbol sanity (linked ELF)
- Guard symbols (strong T, early): `0x00c579c _ZNK13f4m_141b780c0...CursorNext...`, `0x00c5820 _ZNK13f4m_141b721a0...CursorNext...`, `0x00c5928 _ZNK13f4m_141b721a0...CursorRelease...`
- Renamed real bodies: `0x26c344c T f4_real_bptree_cursornext_141b780c0`, `0x26b8928 W f4_real_bptree_cursorrelease_141b721a0`
- Confirms guards own the crash-site manglings and delegate to the real body.

## Validation (Eden only, NO Switch test)
- Command (heavy lock): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=f4boot-bptree-preflight-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- bash tools-local/eden_preflight.sh --secs 90 --full-init 1 --all-ctors 1`
- Result: **PASS** (baseline, 13 markers present)
  - `eden_rc=124 timeout=True app_clean_exit=True app_hung=False`
  - `last_marker: M6 canonical return 0 (single fsdev mount)`
  - `missing_markers: none (13 present)`
  - `exceptions/fatal/unhandled: none`
  - run: `f4boot_20261227-120130_289016` (`/tmp/opencode/eden_preflight/runs/f4boot_20261227-120130_289016.*`)

## Risk / expectation on hardware
- This should prevent the reported `CursorNext` NULL-pager fault (and matching `CursorRelease`) by returning safely when the BPTree/pager is invalid. It does **not** make Archive2 indexing/resource replication work; if startup depends on ReplicateDirTo results, behavior will degrade (missing replicated entries) but should not crash at this PC.
- If hardware still crashes earlier/later in the same path (e.g. `cursor->pIndex->Lock...` or other tree ops), the next step is a `ReplicateDirTo` guard and/or wiring real ArchiveManager/RegisterResourceArchives init.
