# as3work report (Eden-first, no Switch)

Workdir: `build-local/as3work/` (COPY of live `build-local/boot/link`; no edits to `build-local/boot/link/`, no `f4_decomp/`, no `megaton/`). Base = current live with sb3 integrated.

## Changes (as3work/link, exact live diff)

1. **`swf3/f4g_1420f7630_safe_ctor.cpp` (new)** — strong definition of `f4m_1422ee910::FUN_1420f7630(void*, Component*)` (overrides weak stub). Safe ctor: `memset(0x3140)`, RefCount=1, StateBag subobject vptr (GetStateBagImpl/dtor/SetState/GetStateAddRef safe), primary vptr with GetMovieDef (slot2,+0x10) returning `*(self+0x28)` and REAL `MovieImpl::Advance` (slot25,+0xc8) = `_ZN13f4m_1420fc2509Scaleform3GFx9MovieImpl7AdvanceEfjb` (T). Stores heap at +0x20; pASMovieRoot/AdvanceStats/pRTCommandQueue zero. Skips RenderContext/CreateEntry/Capture (the PC=0 ctor-chain site). Logs `[AS3-CTOR] enter/done`.
2. **`swf3/f4blk_1421f0000_8_f4.cpp` (8270)** — replaced `sb3_fabricate_movie()` stub with real `createMovieFn(scriptSupport, memContext)` (MSVC slot1 from AS3Support vptr). Added debug log of heapcomp vptr/slot10 before call. Kept sb3 fabricated memContext + AS3Support fabrication (no AS state in bags).
3. **`build.sh`** — compile/link `f4g_1420f7630_safe_ctor.o`.

## Evidence (Eden)

Build (flock+systemd-run heavy): `cd build-local/as3work/link && bash build.sh` => BUILD OK. `link/f4boot.elf` 398M, `link/f4boot.nro` 208M.

Symbols (v4 ELF): `00000000000e0420 T _ZN13f4m_1422ee91013FUN_1420f7630...` (our ctor, strong), `0000000003116dd4 T _ZN13f4m_1422ee91013FUN_1422ee910...` (real CreateMovie). FUN_1422ee910 disasm: loads holder+0x10 (heap component), allocs 0x3140 via vtbl+0x50 (slot10), `bl #0xe0540` (our ctor), allocs 0x4a8, `bl FUN_142060e60`, `bl FUN_14210ec90`, returns.

Runs (`tools-local/eden_preflight.sh --nro build-local/as3work/link/f4boot.nro --name as3work_vN --secs 45`):
- v1 (ctor with ctor_log): PC=0; last meaningful `[SB3-CI] 8270 ASSupport vptr/slot1(CreateMovie)=0x895ec190/0x8351ff04`; no AS3-CTOR (ctor_log issue). 
- v2 (no-log ctor): PC=0; same stop (slot1 0x89311190/0x83244d84).
- v3 (heapcomp debug): PC=0; `8270 ASSupport vptr/slot1(CreateMovie)=0x89537190/0x8346adb4` then `8270 heapcomp vptr/slot10=0x89256e60/0x80433a10` (slot10 non-null) — no return.
- v4 (ctor enter/done log): PC=0 but confirms ctor executed: log shows `[AS3-CTOR] enter` + `[AS3-CTOR] done`, then crash. Eden exception: `Cannot execute instruction at unmapped address 0x0` @ PC=0x4, LR=0x83044E00, R0=0 R3=0. LR maps (slide 0x800fd000, v4 ELF) to FUN_1422ee910-side call chain returning into `FUN_1421aba80` (ELF 0x2f47dcc, `_ZN13f4m_1421aba8013FUN_1421aba80EPNS_15Owner_1421aba80E`): `ldr x0,[this+0x18]; ldr x0,[x0]; ldr x3,[x0+0x50]; blr x3` with `this->+0x18 == 0` (heap null) => blr 0.

## Diagnosis

- Real FUN_1422ee910 is reached and calls our safe FUN_1420f7630 successfully (v4 proves ctor enter/done). The reported RenderContext/CreateEntry/Capture PC=0 in MovieImpl ctor is bypassed by the safe ctor.
- Crash moved to post-ctor: FUN_1422ee910 allocs root (slot10 ok) then calls real FUN_142060e60 (AS root wiring). FUN_142060e60 -> ... -> FUN_1421aba80 expects `arg->+0x18` to be a heap/allocator with Alloc at +0x50, but it is null (our fabricated memContext/heap is too minimal for this real root-construction chain; sb3 never exercised it because CreateMovie was stubbed).
- Therefore the blocker is not MovieImpl ctor anymore but the fabricated MemoryContext/heap shape required by real FUN_142060e60/FUN_1421aba80.

## What is / isn't achieved

- Achieved: real FUN_1422ee910 path invoked; real FUN_1420f7630 strong symbol provided and executed; Advance slot wired to real `MovieImpl::Advance` (1420fc250 T). PC=0 ctor-chain (RenderContext/CreateEntry) diagnosed and bypassed narrowly.
- Not achieved (blocked): real Advance(0) tag processing / 2-3 frames / HAL display — CreateMovie does not return because real FUN_142060e60 crashes on null heap field from fabricated memContext.

## Narrow next fix (recommended)

1. In 8190, replace fabricated memContext with a real CreateMemoryContext result (resolve by address / real vfunc) OR extend fabricated memContext so `holder->component` (+0x10) and any nested heap pointers it exposes satisfy FUN_142060e60/FUN_1421aba80 (give component a valid +0x18 heap object / self-referential heap with slot10). Instrument FUN_1421aba80's "this" origin (caller in FUN_142060e60) to identify the exact field.
2. Alternatively stub/wrap FUN_1421aba80 narrowly to use the fake heap when `this->+0x18==0` (single guard) — but verify it doesn't hide required initialization.
3. Once CreateMovie returns, 8270 already drives Init (root slot18, real) and Advance(0) with real vtable; then extend `menu_swf_probe3.cpp` to call Advance(1/30,0,true) x2-3 more and log frame/time.
4. HAL: real `Scaleform::Render::HAL::BeginDisplay` (0x3173738), `EndFrame` (0x31751b8), `Draw` (0x3175d50), `DrawBundleEntries` (0x3175e14) exist; sfrend fake HAL glue `f4_sfrend_probe_once/ensure_tail` at 0x00cd868/0x00cdc08. No `MovieImpl::Display` symbol — render path is Render::HAL/Renderer2D; wire after CreateMovie/Advance stable.

## HW steps (not run; Eden-first)

Promote as3work/link diff into live (add `swf3/f4g_1420f7630_safe_ctor.cpp`, patch 8270 in `swf3/f4blk_1421f0000_8_f4.cpp`, add build.sh compile/link line), rebuild live, deploy NRO+ELF to HDBACKUP/boot. Keep vk_init_eager/job_threads_coop/f4boot_loop_n constraints. Do not contact Switch from this session.

## CONTAMINATION NOTE (urgent)
- `build-local/as3work/link` was a symlink to `/home/joseti/HDBACKUP/diamondnx-storage/boot/link` (discovered after build). Build outputs (f4boot.elf/nro and compiled objs/sources) were written through that symlink target, and may have overwritten live/HDBACKUP files. No further writes will be made. Main session is relinking live.
