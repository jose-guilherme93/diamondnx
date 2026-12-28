# havok_work — Havok activation path map (Eden-first, NO Switch contact)

Date: 2026-12-28
Work dir: `build-local/havok_work/` (COPY-only artifacts: this report + probe wrapper/obj; **no live build artifacts modified**, no f4_decomp edits).

## Scope / constraints
- Read-only on `f4_decomp/` and live build artifacts; only `nm`/`objdump`/source reads used against live ELF/objs.
- No Switch contact. Eden evidence from existing preflight logs (no new heavy link/run performed for this report).
- Probe objects built locally in this work dir (`havok_probe.o`, renamed `f4blk_140630000_3_f4.probe.o`) as a ready-to-wire instrumentation; not linked into live.

## 1) ELF / symbol inventory (live `build-local/boot/f4boot.elf`)

High-level: Havok code is heavily linked (real). `nm -g ... | grep -i hk` => **113033** hk-related symbols. Many are real `T/W` Havok SDK / game bhk/hknp symbols.

Key init/activation symbols (from `nm -g build-local/boot/f4boot.elf`):

| Symbol (demangled/meaning) | ELF addr | bind | Status / note |
|---|---:|:---:|---|
| `hkBaseSystem::init(hkMemoryRouter*, errCb, void*)` `_ZN12hkBaseSystem4initEP14hkMemoryRouterPFvPKcPvES4_` | `0x4125484` | T | **REAL** (strong). Core Havok base init. |
| `bhkWorld::InitSystem()` (decomp `f4g_141d6fe50.cpp`, raw FUN_141d6fe50) `_ZN8bhkWorld10InitSystemEv` | `0x3fb7bf4` | T | **REAL**. Defined by `build-local/boot/obj/f4g_141d6fe50.o` (nm confirmed). |
| `f4m_141dbacf0::InitializeHavokSystem()` (calls InitSystem + creates HavokThreadMemorySink) `_ZN13f4m_141dbacf021InitializeHavokSystemEv` | `0x2a2b990` | T | **REAL** (also a second copy at `0x414d374` in 140633270 ns). |
| `HavokSystem::Init()` (f4m_140633270) `_ZN13f4m_14063327011HavokSystem4InitEv` | `0x09c117c` | T | **REAL**. Defined in `build-local/boot/obj/f4blk_140630000_3_f4.o`. |
| `bhkThreadMemoryRouter::SetMainInit()` | `0x421f8ac` | T | **REAL**. |
| `bhkVisualDebugger::AddThread()` | `0x421ef4c` / `0x41d027c` | T | **REAL**. |
| `bhkCharacterController::InitSDM()` | `0x421f9e8` | T | **REAL**. |
| `bhkCollisionQuery::InitSDM()` | `0x4660620` | W | weak (present; no separate strong needed). |
| `BSConnectPoint::RegisterLoaders()` | `0x421e078` | T | **REAL**. |
| `bhkWorld::GarbageCollectHavokMemory()` | `0x414d378` / `0x417ac04` | T | **REAL** (two copies). |
| `hkMemoryRouter::getInstance()` family | many | T/W | mixed weak/strong copies (normal). |
| `FUN_141a7ead0(hkMemorySystem*)` (MemorySystem init helper, defsym'd to 141a7ead0) | `0x412370c` / `0x258a2bc` | T | **REAL/aliased**. |
| `InitHavokForPlaceableWater` `_Z26InitHavokForPlaceableWaterP13TESObjectREFR` | `0x3c9f66c` | T | **REAL** (not a boot init; gameplay/placeable-water path). |
| `BipedAnim::InitHavok` (defsym alias to FUN_1401c3240) | defsym only | — | alias present in `callsite_aliases.defsym`; target is a FUN_ symbol (not audited as boot-path init). |
| `bhkNPCollisionObject`/`bhkWorld` query helpers (e.g. `FUN_1401ff360` bhkWorld ray helper, `FUN_1404023f0`, `FUN_1407d8950`, `bhkPickData` ctor, `DecalCaster::GetPenetrations`, `CameraCaster::*`) | various | T in ELF but **weak stubs in `boot_stubs.s`** | **STUBBED** (auto-stub weak bodies; no strong real impl linked). |
| `hknpWorld` query funcs (`FUN_14151f470/14151fd40/14151ff30` AABB/shapeCast/closestPoints) | `0x4123470+` | weak-stub in `boot_stubs.s` | **STUBBED**. |
| defsym hk/bhk aliases | `build-local/boot/link/callsite_aliases.defsym` | — | many hk/bhk aliases present (e.g. `bhkWorld::InitSystem` alias `_ZN13f4m_141dbacf013FUN_141d6fe50Ev=_ZN8bhkWorld10InitSystemEv`, `LoadHavokData`, `GetHavokWorld`, `InitModHavok`, etc.). |

Stub evidence (sample): `boot_stubs.s` contains weak defs for bhkWorld/hknpWorld query funcs (`_Z13FUN_1401ff360...bhkWorld...`, `_Z13FUN_14151f470...hknpWorld...`, `bhkPickData` ctor, `CameraCaster::Pick/CastRay`, etc.). These are **not** the init path; they are gameplay/query paths.

## 2) Call graph / activation path (boot -> Havok)

### A. Main boot/startup path (REACHED in current Eden boot)
1. `boot_entry.cpp` (`f4_bridge_init`) logs `"M3 init enter (FUN_140d360a0)..."` and calls `f4_real_init()` = `FUN_140d360a0`.
2. `FUN_140d360a0` (decomp `f4blk_140d30000_6_o2.cpp`, "Game start-up") — called by `FUN_140d35930` (`f4blk_140d30000_5_o2.cpp`).
3. Inside `FUN_140d360a0` (after window/setup/early managers, before INI loads finish / later startup): calls **`FUN_140633270()` = `HavokSystem::Init()`** (`f4blk_140630000_3_f4.cpp` / f4m_140633270).
4. `HavokSystem::Init()` (REAL, f4blk_140630000_3_f4.o):
   - `ScopedMemoryContext(0x32)`
   - `InitializeHavokSystem()` (REAL)
   - installs `HavokError` / `HavokStreambufFactory` into globals (refcounted)
   - `bhkUtilFunctions::SetCallbackIsStairs(BGSMaterialType::GetIsStairs)`
   - constructs `RagdollFurnitureModifier` singleton
   - `bhkWorld::GarbageCollectHavokMemory()`
5. `InitializeHavokSystem()` (`f4g_141dbacf0`/decomp f4blk_141db0000_a_o2): `MemoryContextScope(0x32)` -> **`bhkWorld::InitSystem()`** (`FUN_141d6fe50`, REAL, `f4g_141d6fe50.o`) -> creates `HavokThreadMemorySink` singleton once.
6. `bhkWorld::InitSystem()` (`f4g_141d6fe50.cpp`, REAL) does:
   - guards on `DAT_145b07278` (one-time)
   - sets MXCSR bit (`_mm_setcsr(_mm_getcsr()|0x8000)`)
   - `new (DAT_146542d00) bhkMemorySystem()`; `FUN_141a7ead0(DAT_146542c48)`
   - `hkMemoryRouter* pRouter = DAT_146542c48->mainInit(frameInfo, FLAG_ALL)`
   - `bhkThreadMemoryRouter::SetMainInit()`
   - **`hkBaseSystem::init(pRouter, BSprintf, 0)`**  <-- core Havok SDK init
   - `bhkVisualDebugger::AddThread()`
   - `NiStream::RegisterLoader` for bhkNPCollisionObject/bhknpCollisionObject/bhkPhysicsSystem/bhkRagdollSystem/BSClothExtraData
   - creates singletons: bhkMultithreadedSystem, bhkBipedOrientationController, bhkCollisionFilter
   - `bhkCharacterController::InitSDM(); bhkCollisionQuery::InitSDM(); BSConnectPoint::RegisterLoaders();`
   - creates hknpBSShapeCodec, hknpBackfaceCollisionModifier
   - allocates 2x `bhkBlockStreamAllocator<2048>`
   - wires collision filter, calls memory system `Unk_70()`, sizes cloth wind-action array (`DAT_146542cb8.SetSize(DAT_146542bec=10)`) and builds wind actions.

### B. Boot sequence position (relative to InitTES/InitGameData)
- `FUN_140d360a0` calls `HavokSystem::Init` at ~line 419 (decomp) then much later starts InitGameDataThread via `FUN_140d53350()` (~line 673 in same function).
- InitGameDataThread runs InitGameData; InitTES is `FUN_140d379e0` (block 140d30000_7, real/integrated per notes) and is invoked from that thread (`[IGDT] GD before FUN_140d379e0 InitTES` / `InitTES ENTER`).
- Therefore **HavokSystem::Init is earlier than InitTES/InitGameDataThread work** (main startup, M3). InitTES itself contains no direct bhk/hknp/Havok symbols in the decomp source (grep over `f4blk_140d30000_7_o2.cpp` = none).

### C. Other Havok-touching paths (not boot-init, but activation-relevant)
- `InitHavokForPlaceableWater` (REAL) — gameplay/PlaceableWater, not boot.
- `BipedAnim::InitHavok` (defsym alias) — animation/ragdoll path.
- `TESObjectREFR::InitModHavok` / `LoadHavokData` / `GetHavokWorld` / collision-object add-to-world paths exist as defsym/real/stub mix; many bhkWorld/hknpWorld *query* funcs they would rely on are **weak boot_stubs**.
- Physics world stepping/simulation (`hknpWorld`/`bhkWorld` step/cast/pick) — query entry points mostly stubbed (boot_stubs.s weak).

## 3) "How far Havok init got" — Eden evidence (static + log)

**Evidence (existing Eden preflight log, no new run):** `/tmp/opencode/eden_preflight/runs/streamlayoutlive_check.boot.log`
- line 314: `M3 init enter (FUN_140d360a0), hInstance=0x140000000`
- line 1393: `M3 init body reached return true`
- line 1394: `M4 init returned 0x01 (OK)`

Interpretation: `FUN_140d360a0` completed successfully in Eden. Since `HavokSystem::Init()` is on the straight-line path inside FUN_140d360a0 (before return), **`HavokSystem::Init()` was reached and returned in Eden**. By code, that means `InitializeHavokSystem()` -> `bhkWorld::InitSystem()` -> `hkBaseSystem::init(...)` executed and returned (no crash/hang blocking M4).

This also coexists with the known-good InitTES evidence in later runs (InitTES ENTER/EXIT/RegisterDatabase/init-fix/PROCESS-DEFERRED) and PASS 13/13 baselines noted in `notes/27-continuacao-20261228b.md`.

Caveat: "returned without crash" does not prove every Havok subsystem is functionally correct; some callees may be weak stubs that return harmlessly, or global state may be only partially valid for later physics stepping.

## 4) What the link currently provides (real vs stub vs defsym) — assessment

- **Real/linked:** `hkBaseSystem::init`, `bhkWorld::InitSystem`, `HavokSystem::Init`, `InitializeHavokSystem`, thread-memory router, visual debugger addThread, character controller/collision query SDM, memory/router helpers, large mass of hk/hknp/hkcd/hcl SDK symbols (the 113k hk-symbol footprint).
- **Weak stubs (boot_stubs.s):** gameplay/query bhkWorld/hknpWorld functions (pick/raycast/shapeCast/closestPoints, some collision-object world ops) — safe as "not reached" no-ops, but will null out/skip real physics queries if exercised.
- **defsym aliases:** many FUN_->named hk/bhk aliases (including InitSystem alias and LoadHavokData/GetHavokWorld/InitModHavok) resolving to compiled/aliased targets.
- **No `hkMain*` standalone symbol; no `bhkInitialize` named symbol.** The effective system init is `bhkWorld::InitSystem()` + `hkBaseSystem::init()`.

## 5) First-exercise crash risks (for real physics use / HW)

1. **Memory allocator / heap routing:** `bhkWorld::InitSystem` constructs `bhkMemorySystem` and calls `mainInit`/`hkBaseSystem::init` with router. If bhkMemorySystem mainInit expects Switch/Windows-specific backing not wired, later hk allocations may fault. (M3 currently survives in Eden.)
2. **Scaleform/fake-heap callbacks / MemoryManager coupling:** Havok allocations may route through the game's MemoryManager/scrap heap; if that crosses into faked renderer/Scaleform heap state, corruption is possible (classically dangerous once jobs/physics tick).
3. **Null world / no hknpWorld/bhkWorld instance:** InitSystem sets up *system* globals, not a gameplay `bhkWorld`/`hknpWorld` per cell. Any early query (`GetHavokWorld` returns null) must be guarded; current stubbed query funcs reduce crash but also hide missing world.
4. **Uninitialized BroadPhase / simulation:** world creation/step paths (hknpWorld step, broadphase, collision dispatch) not evidenced as exercised; query funcs stubbed.
5. **Threading:** InitSystem creates multithreaded system + block stream allocators and registers thread memory sink; our `job_threads_coop` / headless thread model may diverge from Havok multithread expectations (worker threads, TLS memory router setup).
6. **Static init order / globals:** one-time guard `DAT_145b07278`, singleton storage (`DAT_146542d00` etc.) must be valid BSS/storage. Placement-new relies on those addresses being reserved.
7. **MXCSR/FPU mode:** InitSystem sets MXCSR `|=0x8000` (FTZ/DAZ-like). Safe on AArch64? Implemented via decomp intrinsic mapping - verify semantics on Switch.
8. **Stubbed query/dispatch functions:** once physics is exercised, weak-stubbed bhkWorld/hknpWorld queries return 0/null and can cause logic errors or null deref in callers expecting real results.
9. **Loader/SDM side effects:** `NiStream::RegisterLoader` + `InitSDM` touch global registries; missing/partial NiRTTI/static init could bite later.

## 6) Ready-to-wire Eden probe (COPY, not linked)

Created in this work dir (no live edits):
- `build-local/havok_work/havok_probe.cpp` — wraps `_ZN13f4m_14063327011HavokSystem4InitEv` to log `[HAVOK] HavokSystem::Init ENTER/EXIT` around call to renamed real symbol.
- `build-local/havok_work/f4blk_140630000_3_f4.orig.o` — copy of live obj.
- `build-local/havok_work/f4blk_140630000_3_f4.probe.o` — real symbol renamed to `...HavokSystem4InitEv_real` (objcopy).
- `build-local/havok_work/havok_probe.o` — compiled aarch64 probe (U f4_boot_log, defines wrapper).

To use (variant only, under flock): make a symlink-farm `variant_build/` of `build-local/boot/link/` as in inittes2, copy/adjust build.sh to link the renamed obj + `havok_probe.o` instead of the original `build-local/boot/obj/f4blk_140630000_3_f4.o`, then `--link-only` and run eden_preflight. Expected markers: `[HAVOK] HavokSystem::Init ENTER/EXIT` bracketing M3 (should PASS 13/13 since M4 already returns).

## 7) HW steps (when Switch reachable; no HW contact performed)

1. Install a known-good PASS NSP (e.g. integ33/integ34+ as per notes) — do NOT combine with Havok-forcing experiments.
2. Flags: keep `vk_init_eager` + `job_threads_coop` as known-good; keep `f4boot_loop_n` low.
3. Confirm baseline `M3 init enter ... M4 init returned 0x01` and InitTES/PROCESS-DEFERRED markers in boot.log.
4. (Optional probe build) ship probe NSP to confirm `[HAVOK] HavokSystem::Init ENTER/EXIT` on HW (should match Eden since M4 already returns).
5. Only after baseline: advance to first *physics world/step* exercise (cell/world creation) behind a narrow SD flag; watch for hkMemoryRouter/assert callbacks, null bhkWorld, allocator faults, and job-thread TLS issues.
6. If crash: bisect by guarding world creation / hknpWorld stepping / collision queries (many already stubbed) — collect boot.log + last marker.

## Bottom line
- Havok *system init* (`HavokSystem::Init` -> `bhkWorld::InitSystem` -> `hkBaseSystem::init`) is **real, linked, and already on the live boot path**; Eden log proves FUN_140d360a0 (M3) returns OK (M4), so init completed.
- World/query/step gameplay surfaces are partly **stubbed** (boot_stubs weak) — first real physics *exercise* (world creation/queries/stepping) remains the real risk, especially on HW (memory/thread/world-null).
