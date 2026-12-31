# DiamondNX — Fallout 4 (1.10.163) for Nintendo Switch 1

**Language:** **English** | [Português (Brasil)](README.pt.md)

[![Status: Work in Progress](https://img.shields.io/badge/status-work%20in%20progress-yellow)](https://github.com/jose-guilherme93/diamondnx)
[![Platform: Nintendo Switch 1](https://img.shields.io/badge/platform-Nintendo%20Switch%201-red)](https://github.com/jose-guilherme93/diamondnx)
[![Releases: none yet](https://img.shields.io/badge/releases-none%20yet-lightgrey)](https://github.com/jose-guilherme93/diamondnx)

Native port of **Fallout 4 PC 1.10.163 (x64)** to **Nintendo Switch 1 (AArch64/libnx)**.
The executable is recompiled from community-decompiled C++ source, Direct3D 11 is translated
to Vulkan (Mesa NVK), and game data is read from the SD card.

> **This project is a work in progress and does NOT boot the game yet.**
> There are no releases. No NSP will be published until the game reaches the **main menu and
> the beginning of gameplay**. This repository ships no game files (no original executable,
> no `Data/`), and the decompiled game source is not versioned here.

---

## Current status

Static port wave (2026-12-30, integ80, no Eden/Switch testing yet): eight parallel
translation fronts integrated and linked clean — real Havok task schedule + inline
job executor, Scaleform `Loader::CreateMovie`/`Movie::Advance`/`StateBag` real bodies,
game-flow fixes (vcall off-by-one, primary Swap predicate, LoadCell tail), real
`BeginScene`/`EndScene` + PAL draw fixes, real Win32 threading (SRWLock/condvars/jobs),
real PAL query/texture-3D ops with the real `InitOcclusionQueries`/`InitEventQueries`/
`InitImagespaceLUT`, 10 census-generated real vtables, and 66 verified data-path
defsym aliases. All generated code passed a mandatory three-stage critic chain
(each batch audited/corrected twice — see `AGENTS.md`). Hardware testing resumes
only after the static port is complete. Latest NSP from this wave was not yet
hardware-tested.

Latest hardware test (real Switch 1, 2026-12-27): the cleanly packed NSP (53 MB) loads,
real `Main_InitGameData` parses Fallout4.esm + DLC ESMs and registers BA2 archives
(Interface 904 files incl. `MainMenu.swf`, Startup 72), constructs TES and reaches
`InitTES`/M5 `Swap` on hardware. It still crashes or spins at successive hardware-only
null-pointer points inside InitTES/M5 (Eden tolerates low addresses; hardware does not);
each is fixed iteratively with narrow guards validated in Eden first (Eden: full PASS).

| Stage | Progress | What exists today |
| --- | :-: | --- |
| M0 - Harness boot | 100% | Custom entry, mapped data blob, 2 GiB heap, `BSStringPool` fix |
| M1 - Static constructors (CRT `__xc`) | 100% | 24.636 / 24.636 executed on hardware; 6.473 intentionally skipped by the harness |
| M2 - `WinMain` | 100% | Real `WinMain` (`FUN_140d35930`) runs on hardware |
| M3a/M3b - Game init (`FUN_140d360a0`) | 80-85% | COM, paths, `SHGetFolderPathA`, SDM/Archive2, SDirectory2, TexDB (null hardening); FileFinder + `_AddPath("DATA")`; `db30/da70` active; real Main ctor, real scene graph direct, real Show/HideLoadingMenu with narrow guards; input/ControlMap and headless Havok allocators real; still skips real job threads, `BSSystemUtility`, FileStreamer, SaveLoadManager, `InitGameDataThread` |
| M3c-M3g / M4 / main loop | 82-85% | `InitializeStaticServices` steps 1-31 run with safe bridges (Scaleform Manager real, InputDeviceManager real, UI3DSceneManager real); real `UI` C1 constructed with `UIMessageQueue`, `OpenMainMenu` queues `QMainMenu`; Eden full PASS M0-M6 (100 frames). On hardware the boot now reaches InitTES/M5 Swap, then hangs/crashes at successive null-pointer points (NVK framebuffer creation after heavy TES load; OnIdle with real TES) that are being guarded one by one |
| Real `Renderer::Init` (BSGraphics) | 90% | Real `Renderer::Init` + PAL D3D11 device/swapchain run on hardware and Eden; per-frame `Renderer::Begin/End` emits PAL ring packets (`draws=101 pkts=404` in Eden; real minimal pipeline draw succeeded once before an Eden GPU-emulation wedge); `InitOcclusionQueries`/`InitImagespaceLUT` remain shims and real game draw calls are not wired yet |
| D3D11 PAL + Vulkan shaders | 91% (integ81: fence/query recovery hardened, static; HW revalidation pending) | NVK device + 1280x720 swapchain (`images=3 fmt=37`) presents 100 frames on real Switch hardware; PAL ring, DXBC to SPIR-V, shader/pipeline/descriptor packets work; real minimal pipeline draw needs hardware validation and real render-target/depth formats are still missing |
| Game data (`Data/`, BA2, ESM) | 55% | Real `BSFile`/`TESFile::OpenTES` parses Fallout4.esm + 7 DLC ESMs (TES4/HEDR/GRUP/records) on Eden and hardware; production-equivalent `RegisterResourceArchives` registers Interface/Startup/Shaders/Misc/Materials/Animations/Meshes/Sounds/Textures BA2s via real `Archive2::Register` (Interface: 904 files, `MainMenu.swf` CWS found); `InitTES` runs with narrow guards (form loading deferred on hardware); full Data subset only on SD |
| UI / Scaleform / loading menu | 60-65% (integ81: real `MapFont` linked incl. ported HashSetBase templates; `Movie::Advance`, `StateBag`, HAL Begin/EndScene real; pixels still need HW) | `BSScaleformManager`/`Loader`/`FontLib`/`FontMap` real constructed; real `UI` C1 constructed (`DAT_1458d0898` published, `UIMessageQueue` created); `OpenMainMenu` queues `QMainMenu`. Still missing: `Loader::CreateMovie` returning a non-null MovieDef for `MainMenu.swf` (needs real FileOpener/Zlib/ResourceLib binding — hardest open task), and menu creation completing (RenderFunc/dispatcher guards still active) |
| Input / audio / Havok / save / start cell | 40% (integ81: corrected cooperative Havok worker + strong `OnTaskFinish`, real Win32 window/message PAL feeding the game loop; save-queue body missing in decomp, G1 input vtable and start cell still pending) | InputDeviceManager (step 6) and UI3DSceneManager (step 9, `CreateUICamera`) real; MenuCursor real via bridges; audio, save and start cell remain stubs |
| **Total toward boot-to-menu** | **82-86%** (integ81 static estimate; hardware revalidation pending) | Eden boots M0-M6 clean with real ESM/BA2/UI/Scaleform construction; hardware reaches InitTES/M5 Swap then hangs/crashes at successive null points (NVK init after TES load, OnIdle with real TES); main menu still blocked by CreateMovie and menu creation completion |
| **Total toward playable** | **28-31%** (integ81 static estimate) | Main menu, start cell, physics, audio, save and ABI/lore bug hunting remain |

---

## What has been done

| Area | Work completed |
| --- | --- |
| **Switch port** | Homebrew app shell (`fo4shell`: NPDM, NACP, icon, Makefile), NSP packaging with `hacbrewpack` (title ID `0100000000ff4000`), DBI MTP install flow |
| **AArch64 linker** | `.rodata` moved to RW segment (`switch_f4.ld` / `switch_f4.specs`) — hardware `__nx_dynamic` faulted writing relocations in a read-only segment |
| **Boot harness** | Custom entry with M0–M6 markers, PE `__xi`/`__xc` array execution, `f4_xc_skip.inc`, `0xCD` fill diagnostics, hardware log at `/switch/f4data/boot.log` |
| **Heap / memory** | `memalign` fixed; `__nx_heap_size` = 2 GiB; `BSStringPool` fixed (24 B lock vs 16 B struct; pool cleared at boot) |
| **Vulkan NVK** | `nvInitialize` + `appletInitialize`, 100 clear-color frames, validated in Eden with zero exceptions |
| **D3D11 PAL + shaders** | Real D3D11 PAL slice (`d3d11_vk_pal.cpp`), command ring with auto-init, DXBC → SPIR-V translator (`shader_dxbc.cpp`), `libvkd3d-shader.a` built for AArch64, Vulkan consumer creating `VkShaderModule` and tracking `PAL_OP_SET_SHADER` |
| **Renderer closure** | **1.664 / 1.834** units of `BSGraphics::Renderer::Init` dependencies compiled (283 → 170 failures), all rebuilt with `-fPIE`; conservative test link down to 149 unique undefined symbols; shims for Win32/HID/COM and decomp artifacts |
| **Constructor stability** | Guard/fix series for decompiled code on AArch64/GCC/libstdc++: `ActorValueInfo`, `BSSpinLock`, `RegistrationLists`, `CombatBlackboardManager`, `UI::RegisterMenu`, `BSTScatterTable`, `FactoryInstance` / `FactoryManager` / `MovementFactoryManager` / `BSTFactoryManager` singletons, `SingletonArray` timers, `FUN_142b45a60` (MSVC `std::string` ABI vs libstdc++) |
| **M1 hardware progress** | 188 → 2.614 → 9.750 → 13.505 → 14.550 → 23.273 → 23.316 → 23.459 → 23.988 → **24.636 / 24.636** |
| **M3a/M3b init** | Real `SHGetFolderPathA`, TLS-free single-thread `pal_core`, FileFinder singleton + `_AddPath("DATA")`, `Archive2` list registration, guards for NULL physics world/collision and invalid read-write lock pointers, vptr-safe Main ctor, 24-slot fake Window, minimal Show/HideLoadingMenu, quiet buffered logging (`f4boot_verbose` flag restores verbose logs) |
| **Data path** | PAL file/path shims (`GetFullPathNameA`, `GetFileType`, `GetDiskFreeSpace*`, `GetTempPath*`, `GetLogicalDrives`, `PathFileExists*`, `MoveFileEx*`, `CopyFileW`), SD path mapping `Data\*` → `sdmc:/switch/f4data/Data/*` |
| **Validation tooling** | Isolated Eden headless runner via `systemd-run` (memory/CPU limits), full-M3 Eden triage harness, build variants, crash-report + boot-log collection via MTP |

---

## What is still missing

| Priority | Stage | Details |
| :-: | --- | --- |
| 1 | **M3 real** | Continue M3a/M3b and remove skips: real `Main` ctor (safe vptr stub today; real deps compiled), job lists/threads (cooperative prototype staged), scene graph (`FUN_140d37db0` loop under bisect), real loading menu/Scaleform, FileStreamer, SaveLoadManager, `InitGameDataThread`, `BSSystemUtility` virtual-vptr crash |
| 2 | **Integrate real `Renderer::Init`** | Resolve remaining 149 undefined symbols in conservative test link, promote 1.249 closure-only objects + defsyms into boot link, audit 415 overlapping units |
| 3 | **Real Vulkan drawing** | PAL packets for `SET_SHADER`, input layouts, vertex/index buffers, render targets, draws; renderer `VkPipeline` cache, bind and `vkCmdDraw*`; textures/descriptors/swapchain |
| 4 | **Game data** | Put `Data/` (~36 GB) on SD; finish BA2/ESM/BSA loading, load `Fallout4.esm` and assets |
| 5 | **Game subsystems** | UI/Scaleform stubs, input, audio, Havok/physics, save/load, start cell |
| 6 | **End-to-end real boot** | Real main loop → main menu → start of gameplay |
| 7 | **Release** | Only after main menu and gameplay start work on hardware |

---

## Milestones toward the first release

| Milestone | Criterion |
| --- | --- |
| **M1 complete**  | All 24.636 constructors execute without crash on hardware |
| **M3 real** | Game init without critical skips, with real window, threads and scene |
| **First real frame** | `Renderer::Init` + D3D11 PAL + SPIR-V shaders presenting an image to the swapchain |
| **Data loaded** | `Data/` on SD, `Fallout4.esm` and BA2 archives accessible |
| **Boot to menu** | Reach the game's main menu on Switch |
| **Gameplay start** | New game / initial cell loads and renders |
| **WIP release** | NSP published only after the two criteria above |

---

## Repository layout

| Path | Contents |
| --- | --- |
| `README.md` | English README (this file) |
| `README.pt.md` | Portuguese (Brazil) README |
| `CREDITS.md` | Named contributors of the Fallout 4 decompilation project |
| `LICENSE` | CC0 1.0 Universal text |
| `NOTICE.md` | What is CC0 vs. what belongs to Bethesda/ZeniMax and third parties |
| `CONTRIBUTING.md` | How to build, test in Eden/on hardware, and the hardest open tasks (good first issues, including for AI-assisted contributors) |
| `tools/` | Helper tools (e.g. `stage_fo4_sd.py` to copy game `Data/` to the SD card) |
| `notes/` | Technical engineering notes (Portuguese): inventory, memory budget, threading, PAL, headless boot, renderer reports |
| `port/switch/fo4shell/` | Switch homebrew shell: source, `Makefile`, NPDM/NACP, icon |
| *(not versioned)* `f4_decomp/` | Decompiled Fallout 4 C++ source (kept local only) |
| *(not versioned)* `megaton/` | Fallout 3 Switch port reference base (kept local only) |
| *(not versioned)* `local/`, `tools-local/`, `build-local/`, `dist/` | Keys, toolchains, build artifacts, NSPs and local logs |

---

## Credits and source of the decompiled code

This port is built on the **Fallout 4 PC 1.10.163 C++ decompilation** produced by the
**f4decomp.com** community (the same project behind `f4_decomp_exe`). The decompilation
contributors dedicate their own work to the public domain under **CC0 1.0**; the list of
contributors who chose to be named is in [`CREDITS.md`](CREDITS.md).

- Decompilation project: <https://f4decomp.com> (contributors in `CREDITS.md`)
- Reference tool: <https://github.com/momusdigital/f4_decomp_exe>
- The decompiled code is **not redistributed** in this repository (kept locally in
  `f4_decomp/` for copyright reasons and because it requires a legal game copy); only this
  port's patches, shims, notes and tools are published here.
- The Switch port also uses concepts and references from `megaton` / `fo3Ounce`
  (Fallout 3 on Switch), kept locally as a technical reference only.
- Direct3D 11 → Vulkan: Mesa NVK, `vkd3d-shader` (DXBC → SPIR-V), libnx/devkitPro.

See [`NOTICE.md`](NOTICE.md) for the full separation between CC0 porting work and third-party
or game rights.

---

## Legal notice

This is a fan project, not affiliated with or endorsed by Bethesda Softworks or Nintendo.
No Fallout 4 files are distributed in this repository. Using the port requires a legally
owned PC copy of the game (version 1.10.163). The decompiled source is the f4decomp.com
contributors' work under CC0 1.0; Fallout 4, its trademarks, original code, data and assets
belong to Bethesda Softworks/ZeniMax. All trademarks and rights belong to their owners.
