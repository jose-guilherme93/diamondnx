# UI real C1 bridge (headless)

## Goal
Replace manual UI shim (zeroed storage) with real UI construction via
`_ZN13f4m_1420419c02UIC1Ev` (from `build-local/boot/obj/f4blk_142040000_1_o2.o`)
so `UI::ProcessMessages` / `AdvanceMenus` operate on a real object (real vtable,
`menuStack`/`menuMap` initialized by C1).

## Changes
- `build-local/boot/link/ui_menu_shim.cpp`
  - `f4_ui_ensure_constructed` now placement-calls real `f4_real_UI_C1` (`_ZN13f4m_1420419c02UIC1Ev`) into the aligned static storage.
  - Validates by side effects (singleton == storage and vptr != null). AArch64 Itanium C1 returns void / x0 unspecified; the first attempt incorrectly required `ret == storage` and falsely fell back.
  - Keeps manual shim fallback path only for obviously-wrong side effects (cannot catch CPU faults).
- `build-local/boot/link/ui_real_bridge.cpp` (new)
  - Provides safe UI vtable `_ZTVN13f4m_1420419c02UIE` (no-op `PerformInputProcessing`, D1/D0 no-op; D0 does not delete static storage).
  - Provides per-unit UITimer init stub `_ZN13f4m_1420419c013FUN_141b1a0f0EPNS_7UITimerEb` (zeroes 72 bytes).
  - Provides MenuMap end sentinel `_ZN13f4m_1420419c013DAT_143865e28E`.
  - Wraps BSTArray helpers to real implementations (keeps them linked under gc-sections):
    - `_ZN13f4m_1420419c013FUN_141b10fd0EP21BSTArrayHeapAllocator` -> real `_ZN13f4m_141b10fd0013FUN_141b10fd0EPPv`
    - `_ZN13f4m_1420419c013FUN_141b10d00EP12BSTArrayBase` -> real `_ZN13f4m_141b10d0013FUN_141b10d00EPNS_7IntegerE`
- `build-local/boot/link/ui_real_bridge.defsym` (new)
  - Per-unit data/func aliases needed by C1:
    - `DAT_1458d0898/0ac8/146a8c9c0` plain datablob symbols
    - `DAT_1465774d0` -> `_ZN13f4m_142048c2013DAT_1465774d0E`
    - `FUN_14204cb10` (UIMessageQueue) -> `_ZN13f4m_14204cb1013FUN_14204cb10EPNS_13TrackedObjectE`
- `build-local/boot/link/build.sh`
  - Compiles `ui_menu_shim.cpp`, `ui_swap_guard.cpp`, `ui_real_bridge.cpp`.
  - Links `ui_real_bridge.o`.
  - Loads `ui_real_bridge.defsym`.
- `build-local/boot/link/ui_swap_guard.cpp`
  - Restored `UI::AdvanceMenus` no-op guard (both `_ZN2UI12AdvanceMenusEv` and `_ZN13f4m_1420435302UI12AdvanceMenusEv`) pending Eden M5 100-iters proof. Real C1 now constructs UI, but M5 survival was not confirmed in this session (see validation).

## Real C1 deps identified (from f4blk_142040000_1_o2.o / disasm)
- vtable: `_ZTVN13f4m_1420419c02UIE` (was undefined; provided by bridge)
- BSTArray init: `FUN_141b10fd0` (heap allocator), `FUN_141b10d00` (base) (wrapped to real impls)
- UITimer init: `FUN_141b1a0f0` (stubbed)
- UIMessageQueue: `FUN_14204cb10` + `DAT_1465774d0` (aliased to existing symbols)
- data: `DAT_1458d0898`, `DAT_1458d0ac8`, `DAT_146a8c9c0` (TLS/context global), `DAT_143865e28` (MenuMap end sentinel)
- BSInputEventReceiver vtable already defined in same object (`_ZTVN13f4m_1420419c020BSInputEventReceiverE`)

## Build
- `flock /tmp/opencode/eden_heavy.lock systemd-run ... -- bash build-local/boot/link/build.sh --link-only` (and a later direct link due lock contention) => **BUILD OK (rc=0)**.
- ELF confirms symbols present:
  - `_ZN13f4m_1420419c02UIC1Ev` T 0x2cea920
  - `_ZTVN13f4m_1420419c02UIE` D 0x6788068
  - `f4_ui_ensure_constructed` T 0x000c6738

## Validation (Eden preflight)
- Command requested: `tools-local/eden_preflight.sh --secs 90 --full-init 1 --all-ctors 1` (under flock/systemd-run limits).
- **Environment-limited:** /tmp (tmpfs) was 100% full from large eden logs (other session `pushsdir2_check` ~3.4GB plus this run's raw logs). Eden/preflight produced 0-byte boot.log/summary or failed to write summary (`No space left on device`), so no clean `PASS (13 markers, 0 exceptions)` artifact was produced.
- **Evidence captured before disk exhaustion (run f4boot_20261227-131812_386412, boot.log):**
  - `[ui] constructing UI via real C1 (_ZN13f4m_1420419c02UIC1Ev)`
  - `real C1 ret=0x000000008bd19b80` (UIMessageQueue ptr; AArch64 C1 void return)
  - `real C1 vptr=0x0000000087523078` (real vtable installed)
  - `real C1 singleton=0x000000008c99f850` (singleton set to storage)
  - then fell back only because of the bad `ret==storage` check (now fixed).
- Subsequent runs (after fix) reached the same boot point in stdout tail (RegisterResourceArchives / Startup.ba2) but could not persist boot.log/summary due /tmp full; no crash signature observed in captured tail.
- **AdvanceMenus:** not proven on M5 100-iters in this session; no-op guard restored (per instruction). Removing it is a one-line follow-up once a clean Eden PASS is obtained.

## Files not touched
- No edits under `f4_decomp/` or `megaton/`.

## Suggested next validation (when /tmp has space)
Run the requested preflight to confirm PASS (13 markers, 0 exceptions) and, if desired, remove the AdvanceMenus no-op guard and revalidate M5 100-iters.
