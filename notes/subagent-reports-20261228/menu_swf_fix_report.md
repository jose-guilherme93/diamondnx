# Menu SWF CreateMovie fix attempt (menu_swf2_work)

Date: 2026-12-27
Workdir (COPY, no live build.sh edits): `build-local/menu_swf2_work/`
Build: `build-local/menu_swf2_work/build_menu_swf.sh` (based on `build-local/saved_work/scaleform/build_ui_menu.sh`)
NRO: `build-local/menu_swf2_work/out/f4boot.nro`
Eden preflight (isolated, flock+systemd-run MemoryMax=6G): `menu_swf2_zlib` (PASS markers not relevant; probe evidence captured)
Evidence: `build-local/menu_swf2_work/evidence/menu_swf2_zlib_probe.txt` (copied from boot log)

## What was proven (Eden, real NRO)

Boot log (`/tmp/opencode/eden_preflight/runs/menu_swf2_zlib.boot.log`, lines 624-652):

- `[SWFPROBE] === begin v2 ===` / fake Scaleform heap init done.
- BA2 read OK: `Interface.ba2 count=904 strtab=0x1c2ac797`, `MainMenu.swf idx=24 off=0x4bbb33 packed=0 unpacked=58905 sz=58905`, bytes read 58905 magic `CWS` ver 15. (BA2 bytes proven.)
- CWS->FWS `uncompress()` failed in this probe (`rc=-2 destLen=144095313920 want=127836`) — probe bug/ABI issue in the local uncompress path; probe fell back to embedded `MainMenu_fws.swf` (127844 bytes, `FWS` ver 15) which was already present in `menu_swf_work/MainMenu_fws.swf` (and is the known-good loose FWS).
- Loose FWS written to SD: `Data\Interface\MainMenu_loose.swf` bytes=127844 (CreateFileA/WriteFile path OK). (`Interface\MainMenu_loose.swf` without Data prefix failed with errno=2, expected.)
- Real `BSScaleformFileOpener` ctor (`FUN_142114650`) OK: `ret=self=0x2137c59d50`.
- `BSScaleformFileOpener::InitSDM` (`_ZN13f4m_142114aa021BSScaleformFileOpener7InitSDMEv`) returned.
- Real ZlibSupport object constructed manually: `zlib=0x2137c59e70 vptr=0x8ca3ef20` (`_ZTVN9Scaleform3GFx11ZlibSupportE`).
- **Loader ctor with real FileOpener + ZlibSupport DID NOT CRASH**:
  `Loader constructed (real opener+zlib) self=0x2137c87c20 ret=0x2137c87c20 opener=0x2137c59d50 zlib=0x2137c59e70`
  (This disproves "real FileOpener wiring crashed loader ctor" for the real+zlib case; see blocker below for the null+null case.)
- `CreateMovie` (real `Scaleform::GFx::Loader::CreateMovie`, `_ZN9Scaleform3GFx6Loader11CreateMovieEPKcjm`) returned **NULL** for all tried names:
  - `Interface\MainMenu_loose.swf` => 0x0
  - `Data\Interface\MainMenu_loose.swf` => 0x0
  - `Interface/MainMenu.swf` => 0x0
  - `Interface\MainMenu.swf` => 0x0
  - `MainMenu_loose.swf` => 0x0
- A second Loader ctor with (null opener, null zlib) was attempted after; the log ends at `calling Loader2 ctor (null,null)...` and the app hung (preflight timeout, no unmapped exception). So null+null Loader construction is unsafe/hangs in this context (do not use as control in main path).

## Why CreateMovie is still null (blocker, precise)

1. **BSResource/archive path not mounted at probe time.** The probe ran via a GetAsyncKeyState hook during early M5/boot; `Main_InitGameData` / `RegisterResourceArchives` (`FUN_140d3f290`) had NOT run in this variant. Therefore `Interface/MainMenu.swf` cannot be resolved from `Fallout4 - Interface.ba2` by the BSResource-backed FileOpener. The loose FWS was written to `sdmc:/switch/f4data/Data/Interface/MainMenu_loose.swf`, but the BSScaleformFileOpener resolves through BSResource/Scaleform DB (InitSDM registered the DB), not plain Win32 paths the same way — path resolution likely fails without BSResource locations mounted.
2. **SWF tag loaders / full GFx parse path not wired (known, per scaleform report).** `build-local/saved_work/scaleform/REPORT.md` states: "CreateMovie end-to-end not exercised/validated... actual SWF/MovieDef loading pulls LoaderImpl::CreateMovie_LoadState, TagLoaders (`f4g_14212edd0.cpp`, `f4g_1421320f0.cpp`, etc., uncompiled) and BSResource/file path; not exercised/validated here." Also "vtable/data entries ... contain many `f4_fn_unresolved` ... GetStateAddRef/state retrieval and real resource binding need compiling those units and regenerating data-blob aliases". Without tag loaders/LoadState path, CreateMovie can fail to build a MovieDef even if the file is opened.
3. **ZlibSupport is a minimal manual object (vptr+refcount only).** Sufficient to survive Loader construction and for FWS (uncompressed) files, but NOT a real `Scaleform::GFx::ZlibSupport` instance (no real InflateWrapper/CreateZlibFile behavior beyond vtable slots). For CWS-from-BA2, a real ZlibSupport is required.
4. **LoaderImpl/StateBag real binding still incomplete.** The scaleform glue overrides only 6 Loader/StateBag vtable slots and ParseControl; ResourceLib is left stubbed (report: "ResourceLib::ResourceLib(bool) left stubbed; fake heap calloc zeroes object..."). Full CreateMovie needs ResourceLib/State/Font/AMF/AS support wiring beyond construction.

## What this variant changes (for integration)

Files in `build-local/menu_swf2_work/`:
- `menu_swf_probe2.cpp` — probe (reads MainMenu.swf from BA2, falls back to embedded FWS, writes loose FWS, constructs real BSScaleformFileOpener+InitSDM, constructs Loader with real opener + ZlibSupport vptr, tries CreateMovie names; also has `menu_swf_probe_with_loader(void*)` hook for BSScaleformManager). Includes a `GetAsyncKeyState` one-shot hook to force-run probe during early loop (diagnostic only; remove for integration).
- `f4g_142110430_probe.cpp` — BSScaleformManager ctor copy with a call to `menu_swf_probe_with_loader(pLoader)` after Loader construction (diagnostic hook; remove for integration). Shows the intended "main path" probe point.
- `build_menu_swf.sh` — build script (compiles probe2, embeds MainMenu_fws.swf, compiles patched e_o2/6_o2/c_o2 and patched BSScaleformManager, links with scaleform glue/defsyms).

Integration steps for main session (minimal, evidence-based):
1. **Use the real 1-arg Loader ctor path** (default ZlibSupport) as in real BSScaleformManager: `pLoader = new Scaleform::GFx::Loader(spfileOpenerBase);` (this is what the decomp ctor already does; ensure the compiled 142110430 uses this). Do NOT pass null ZlibSupport.
2. **Ensure real ZlibSupport exists**: link a real `Scaleform::GFx::ZlibSupport` ctor/vtable implementation (or at least a correct ZlibSupport object) rather than a null Ptr. The vtable symbol `_ZTVN9Scaleform3GFx11ZlibSupportE` is present in the ELF but the ctor may be implicit/defaulted; verify the ZlibSupport object is fully constructed as `State(State_ZlibSupport)` (State base sets type).
3. **Make FileOpener able to resolve files**: either (a) run probe after `RegisterResourceArchives` so Interface.ba2 is mounted and BSResource DB can resolve `Interface/MainMenu.swf`, or (b) install a plain-file-backed FileOpener/BSResource location for `Data/Interface/`. Current InitSDM registers Scaleform DB but archive/stream plumbing is not proven.
4. **Compile/fix missing GFx load path units** (per scaleform report): `f4g_14212edd0.cpp` (5 errors), `f4g_1421320f0.cpp` (13 errors) tag loaders, and any LoaderImpl::CreateMovie_LoadState/BSResource stream deps; regenerate datablob/vtable aliases for unresolved State/ResourceLib/FileOpener slots.
5. **Prove in Eden after (3)/(4)**: run preflight-style test; expect `[SWFPROBE] CreateMovie('Interface/MainMenu.swf') => <non-null>` and log MovieDef ptr. Use the `menu_swf_probe_with_loader(pLoader)` hook inside BSScaleformManager ctor (or equivalent) so it runs on the real main-path Loader after archives are registered.

## Closest variant / what is ready now

- Ready: real FileOpener ctor + InitSDM + Loader ctor with real opener+zlib (constructs OK in Eden). BA2 bytes/FWS loose write proven.
- Not ready: non-null CreateMovie result (blocked by BSResource mount + missing tag-loader/LoadState wiring + stubbed ZlibSupport/ResourceLib semantics).
- Diagnostic artifacts kept small: `build-local/menu_swf2_work/evidence/menu_swf2_zlib_probe.txt`, this report. Large Eden logs deleted (>50MB).

## Commands (repro)

Build:
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=menu_swf2_build -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% bash -lc 'cd /home/joseti/Projects/diamondnx && bash build-local/menu_swf2_work/build_menu_swf.sh'`

Preflight:
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=menu_swf2_pre -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% bash -lc 'cd /home/joseti/Projects/diamondnx && tools-local/eden_preflight.sh --nro build-local/menu_swf2_work/out/f4boot.nro --name menu_swf2_zlib --secs 60 --outdir /tmp/opencode/eden_preflight/runs'`
