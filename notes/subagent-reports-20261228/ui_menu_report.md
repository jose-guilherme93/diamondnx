# UI / MainMenu bring-up (Eden, headless proof)

## Goal
Get real MainMenu path alive in Eden (headless proof), Eden-first, no Switch fighting.

## What was done

### 1) FUN_1420419c0 wrapper (UI singleton)
- Added `build-local/saved_work/scaleform/ui_menu_shim.cpp`.
- Exports `FUN_1420419c0(void* pool)` and `f4_ui_ensure_constructed(void*)`.
- Allocates static UI storage (`g_ui_storage[0x2000]`, 16-byte aligned), idempotent.
- Mirrors real `UI::UI()` observable effects (safe/manual, avoids pulling unresolved vtable/BSTArray deps from real C1 in this link):
  - publishes `DAT_1458d0898 = &g_ui_storage` (UISingleton effect)
  - creates/attaches `UIMessageQueue` as real ctor does: if `!DAT_1458d0ac8` then `DAT_1458d0ac8 = FUN_14204cb10(&DAT_1465774d0)`
- Logs proof: UI constructed pointer, UIMessageQueue pointer, DAT_1458d0898.
- Defsyms added (`build-local/saved_work/scaleform/defsyms_ui.txt`) for caller mangled names:
  - `_ZN13f4m_140b0248013FUN_1420419c0EPh`
  - `_ZN13f4m_140b03b6013FUN_1420419c0EPNS_15SingletonSourceE`
  - `_ZN13f4m_140b03b9013FUN_1420419c0EPNS_15SingletonSourceE`
  - `_ZN13f4m_140b072b013FUN_1420419c0EPNS_6UIPoolE`

Real UI ctor symbol exists (not called directly due link deps): `_ZN13f4m_1420419c02UIC1Ev` in `build-local/boot/obj/f4blk_142040000_1_o2.o`.

### 2) Wired UI creation after Scaleform step 2 (isvc)
- Patched `build-local/saved_work/scaleform/promote/sources/f4blk_140d30000_c_o2.isvc.cpp` (isolated scaleform variant, returns after step 8).
- After `BSScaleformManager` construction (`DAT_1458de410 = FUN_142110430(&DAT_145aa5010)`), added step 2b:
  - calls `f4_ui_ensure_constructed(0)`
  - logs `[isvc] step 2b constructing UI` / `[isvc] step 2b UI=...` / `[isvc] step 2b UI done`

### 3) M3g exercise (OpenMainMenu path)
- Patched `build-local/saved_work/scaleform/f4blk_140d30000_6_o2_ui.cpp` (based on `build-local/saved_work/data_work9/patches/src/f4blk_140d30000_6_o2.cpp`).
- In M3g/startGame path: ensures UI (`f4_ui_ensure_constructed(0)`), logs pointer, then when `ready` logs `[M3g] before OpenMainMenu`, calls `FUN_1412a1cb0(true)` (MainMenu::OpenMainMenu), logs `[M3g] after OpenMainMenu (message queued)`.
- Existing call site was already present; now UI singleton is non-null before it.

### 4) Build wiring (Eden/main link)
- `build-local/boot/link/build.sh` patched to include `$here/ui_menu_shim.o` and `build-local/saved_work/scaleform/defsyms_ui.txt` (harmless if present).
- `build-local/boot/link/ui_menu_shim.o` compiled and placed.
- For validation build, used promoted isolated isvc object (step 2b + return after step 8) and patched 6_o2 object; restored original `build-local/boot/link/f4blk_140d30000_c_o2.isvc.o` and `build-local/boot/link/data_work9/obj/f4blk_140d30000_6_o2.o` backups after final build.
- Final variant artifact: `build-local/saved_work/scaleform/out_ui_menu/f4boot.elf` (built via main link script; NRO also emitted through normal link flow).

## Eden preflight validation (headless)

Command (heavy, flock+systemd-run):
`tools-local/eden_preflight.sh --name ui_menu_eden2 --secs 90 --full-init 1 --all-ctors 1`

Result: `ui_menu_eden2` = **FAIL** (not due to UI/OpenMainMenu; see below)
- eden_rc=124 timeout=True app_clean_exit=False app_hung=True
- last_marker: `M5 FUN_140d36d50 iter=1/100`
- missing markers: `M5 loop done (100)`, `M6 WinMain returned rc=0`
- exception: `Cannot execute instruction at unmapped address 0x00000000000000` (PC=0, LR=`0x83358128`)

### Proof logs (present in ui_menu_eden2.boot.log)
- `231:[ui] constructing UI (manual shim; mirrors real UI C1 effects)`
- `232:[ui] creating UIMessageQueue`
- `233:[ui] UIMessageQueue=0x000000008b5dab80`
- `234:[ui] UI constructed at=0x000000008c260840`
- `235:[ui] DAT_1458d0898=0x000000008c260840`
- `1013:[ui] UI already constructed=0x000000008c260840`
- `1014:[M3g] UI ensure ui=0x8c260840`
- `1015:[M3g] before OpenMainMenu`
- `1018:[M3g] after OpenMainMenu (message queued)`

Also present: `[isvc] step 2 constructing BSScaleformManager` / `[isvc] step 2 done` and step 2b UI logs; M3f markers present; M5 entered.

### Crash diagnosis (not UI/OpenMainMenu)
- Backtrace symbolication (ELF vaddr = original-0x80000000):
  - `0x83358128` -> `_ZN13f4m_1424d6c2014DynamicNavmesh19AddNavmeshForObjectE...` (DynamicNavmesh::AddNavmeshForObject)
  - `0x8334A1E4` -> `_ZN13f4m_1424cadd012PlacedRecord13FUN_1424cadd0E...` (PlacedRecord)
- Same null-PC crash also reproduced in control run `ui_menu_eden3` with OpenMainMenu call disabled (`OpenMainMenu SKIPPED ...`) but UI still constructed; confirms crash is a separate M5/navmesh blocker, not caused by OpenMainMenu/UI wrapper.

### Notes
- Eden only; no Switch runtime fighting.
- "Movie created" via Scaleform Loader::CreateMovie("Interface/MainMenu.swf") was **not** attempted: loader instance lives inside BSScaleformManager and no safe/known loader-pointer offset was used; OpenMainMenu/AddMessage path was exercised instead (returned successfully).
- Real UI C1 exists but was not directly linked/called due unresolved namespaced vtable/BSTArray/UIMessageQueue deps in this link; shim reproduces ctor's required singleton+queue side effects.
