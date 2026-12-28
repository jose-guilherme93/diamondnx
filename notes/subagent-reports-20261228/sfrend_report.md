# sfrend_work: real Scaleform renderer chain + Swap tail FUN_142043af0 re-enabled (variant PASS)

## Scope / constraints honored
- Eden-first, **no Switch contact**. Did NOT edit `f4_decomp/` or `megaton/`.
- Did NOT touch live `build-local/boot/link/` (sha256 verified before/after:
  build.sh c301adbb..., ui_swap_guard.cpp 902cc5af..., renderer_init_bridge.cpp
  044b75c8..., f4blk_140d30000_c_o2.isvc.cpp 64eab23f... — all OK at delivery).
- All work in COPY `build-local/sfrend_work/variant_build/` (symlink farm to live
  link dir; real files: build.sh, ui_swap_guard.cpp, new ui_sfrend_guard.cpp,
  f4boot.nacp, data_work9/ copy; outputs real in variant dir).
- Heavy commands under:
  `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
  (preflight script additionally self-wraps with eden_internal.lock + same limits).
- Eden logs >50MB: none produced by sfrend runs (all <200KB; checked).

## Result
**Preflight PASS 13/13, exceptions=0, M5x100, M6 clean — with the real tail
FUN_142043af0 running every Swap** (`[sfrend] real tail FUN_142043af0 returned`,
zero `tail skipped` lines, zero `renderer entry2 skipped` lines), plus a
one-time direct probe: real `BeginScene(renderer)` and `EndScene(renderer)`
both returned. Variant NRO sha256
e0df3977fd0aedf4dd9fec27999b39579e386ed9f7485871c40c0a330d5a94a2.

## Root-cause chain (static ELF disasm + runtime probes; addresses = live ELF VAs)

### 1. Manager singleton is NULL (head of chain — new finding vs dispatch report)
Iter1 probe in Eden: `DAT_1458de410 = 0x0` at first tail entry, while UI exists
(`UI=0x8c...` canonical stack empty). `InitializeStaticServices` (isvc step2,
`DAT_1458de410 = FUN_142110430(&DAT_145aa5010)`) never runs in this boot path:
no `[isvc]` lines in boot log; UI is constructed lazily by the RegisterMenu
guard instead. So the tail's `DAT_1458de410->renderer` derefs a null manager,
not merely a null renderer.

### 2. Per-unit manager layout: renderer @+0x10 (ctor) vs @+0x18 (tail units)
Real manager ctor `_ZN18BSScaleformManagerC2Ev` @0x404e970 stores the renderer
at `mgr+0x10` (after `_Znwm(920)` + renderer C1 trampoline @0x421cdb4 ->
real C1 @0x2cff620; then `str x20,[x19,#0x10]`), and zeroes +0x18/+0x20/+0x28.
Tail/dispatch units (FUN_1420461d0, FUN_142043af0, FUN_14204d890 reasoned
structs) read renderer at `mgr+0x18` (`mgr[3]` in guards). Fix in variant:
mirror +0x10 -> +0x18 (or set both when constructing stepwise).

### 3. Per-unit UI stack layout: tail units' count@+0x1a0 is garbage
Real FUN_1420461d0 @0x2cf5d70 iterates MenuStack@UI+0x190 (entries@+0x190,
count@+0x1a0). Canonical C1/PM stack is data@+0x188, size@+0x198. Runtime
probe: `tail-view data+190=0x0 count+1a0=0x8be99940` — calling the real tail
blindly would iterate ~2.3B entries from a null array. Fix in variant
(AdvanceMenus precedent): snapshot tail-view (+0x190/+0x1a0), install
canonical data/size, call real tail, restore.

### 4. Scaleform global heap DAT_146577eb0 is never created in this link
`GFx::System::Init` real body @0x2ceceb0 (142040c90 unit) is a stub: loads a
GOT slot, if `*slot==0` stores only the SysAllocBase* arg (0 from manager
ctor) and returns. Runtime probe (iter3): after System::Init, heap still
0x0. Defsyms also no-op key helpers (`FUN_1421229e0=f4_sf_noop2`). Every
Scaleform-heap Alloc therefore faults on a null heap:
`RefCountVImpl::operator new` (14204d440) -> `MemoryHeap::Alloc` vtbl[10]
with this=NULL. This killed iter2 (full manager C2) and iter3 (real
renderer C1) at PC=0 (Eden backtrace reports only PC=4).

### 5. Real Initialize() faults in the TextureManager ctor chain (residual)
With a plain-allocation fake heap installed (below), iter5 got through:
real D3D1x HAL ctor on a plain-new 232368B buffer (zero heap allocs logged),
manual R2D assembly, strong `GetScaleformRendererParameters` override
feeding bridge PAL globals (probe: `GfxObj+58/60 == devGlob88/ctxGlob98 ==
pData+72/80`, all 0x87f6c070/68 — the real body at 0x141d139f0 copies
self+0x58/+0x60; linked symbol was a weak stub writing nothing).
`Initialize` @0x2cff890 then allocated TextureManager 552B + 32B + 64B via
the fake heap and faulted PC=0 inside the ctor chain, before returning:
`BSScaleformTextureManager C2` -> `D3D1x::TextureManager C2` @0x4051608 ->
base `Render::TextureManager C2` @0x2ea67c4 (its 112B TextureManagerLocks
templated new @0x2ea74e0 and/or the device-vtbl+0xb8 format loop after the
`initTextureFormats` weak stub @0x4671678). Exact faulting instruction is
not recoverable from Eden logs (only PC=0 / backtrace PC=4). The following
Initialize steps were never reached: HAL slot+0x308 callsite (target in
this link's HAL vtable is FUN_1421523f0 @0x2eca940, whose head gates on
HAL+0x10&1 then calls vtbl+0x18 = ShaderHAL::shutdownHAL — the _d_f4
stand-in's InitHAL slot layout disagrees with the linked vtable),
GetDefaultRenderTarget (slot+0xa8 @0x2ec2160), Notify.

### 6. HAL constructed-but-not-InitHAL'd proceeds deep unless gated off
Base HAL ctor @0x316b778 sets HAL+0x10=3, HAL+0xc=0. Gates (disasm):
- BeginFrame (HAL slot+0x48 @0x2ec1ccc) -> HAL::BeginScene @0x316dc10:
  needs (+0x10&2)!=0 — passes at 3, then calls vtbl+0x1e8 (slot61 =
  f4_fn_unresolved bare-ret @0x4111f48, x0=this preserved) and deeper
  null-member paths. **Unsafe.**
- EndFrame (slot+0x30 @0x316f3dc, called by FUN_14204d8e0): needs
  (+0x10&3)==3 — passes at 3, then GetMeshCache()->slot+0x28 unchecked,
  TextureManager::EndFrame, etc. **Unsafe.** Cleanup-only return is at
  +0x12c when the gate fails.
- EndScene (slot+0x50 @0x2ec4c4c) -> base HAL::EndScene @0x316f66c: needs
  (+0xc&6)==6 — fails at ctor 0. **Safe as-is.**
Fix in variant: when HAL+0x38690 (device subobject, InitHAL marker) is null,
clear HAL+0x10 to 0 so Begin/EndFrame return at their gates. Probes in
iter7 confirm BeginScene/EndScene then run clean.

## Variant contents (sfrend_work/variant_build)
- `ui_sfrend_guard.cpp` (new): fake Scaleform heap (vtable slots used by
  linked callers: +0x48/+0x50 alloc(self,size,info), +0x60 free, +0x70
  alloc(self,odd,size,&info) for Renderer2DImpl::operator new; others
  ret-0; allocs plain-new zeroed, capped logging); stepwise construction:
  manager storage zeroed (0x30) -> real D3D1x HAL C1
  (_ZN13f4m_14204d440...3HALC1E...) on plain-new 232368B with real
  MeshCacheParams C2 -> manual Renderer2D (real vptr via datablob delta
  g_142eba7e0+0xd80) + manual impl 3688B (real vptr via
  DAT_142eea5f0+0x900, impl+0x50=HAL) -> manual renderer 920B
  (+0x58 R2D, +0x60 HAL, +0x68 null, bInit 0) -> mgr+0x10=+0x18=renderer,
  DAT_1458de410=mgr_storage. Minimal finalize: bInitialized=1 directly
  (Initialize skipped per §5; this also keeps Main::Swap's own
  `if (!root->initialized) root->Initialize()` @140d38700 dormant).
  HAL+0x10 cleared if devSub null. Validate chain; one-time Begin/EndScene
  probes under the gates. Strong GetScaleformRendererParameters override
  (bridge globals -> self+0x58/60 -> pData+72/80).
- `ui_swap_guard.cpp`: tail wrapper now probes + ensures, then (SFRTAIL_ENABLE)
  snapshot/installs canonical stack view, calls renamed real tail
  `f4_real_tail_142043af0`, restores. Entry890 + ScreenSpace predicates
  additionally require bInitialized && HAL+0x38690 sane (stay dormant until
  a real InitHAL exists). Entry2 guard (FUN_14204d8e0) additionally requires
  renderer+0x58 (Renderer2D) sane (its step1 derefs it).
- `build.sh`: objcopy rename of real tail in f4blk_142040000_3_o2.o ->
  f4_real_tail_142043af0 (obj_list repl), compile ui_sfrend_guard.o,
  -DSFRTAIL_ENABLE=${SFRTAIL_ENABLE:-1} on ui_swap_guard compile, LINK_OBJS.
  (Variant-only $here output-path hunks excluded below.)

## Iteration history (Eden preflight, 90s each)
- iter1 PASS (probe-only): mgr=NULL, tail-view count garbage, PAL dev/ctx sane.
- iter2 FAIL: full manager C2 (FUN_142110430) PC=0 inside ctor.
- iter3 FAIL: System::Init returned, heap still NULL; renderer C1 faulted.
- iter4 FAIL: real renderer C1 faulted even with fake heap (R2DImpl/sub-ctor
  path inside C1; HAL ctor itself proven fine in iter5).
- iter5 FAIL: HAL C1 OK on plain buffer, manual R2D OK, Initialize faulted
  PC=0 in TextureManager ctor after allocs 552/32/64.
- iter6 PASS 13/13: minimal finalize + tail enabled; real tail returned.
- iter7 PASS 13/13 (final): + BeginScene/EndScene probes returned;
  tail-skip lines 0; entry2-skip absent; exceptions=0.

## Residuals (precise, by design of this variant)
1. **Per-menu tail work never fires**: canonical menuStack size@+0x198==0
   (MainMenu still never created — dispatch_work residuals: PM Find capacity
   corruption + queue capacity word). Real FUN_1420461d0/62d0 loops run but
   are empty; ShouldRender(5/6)/DisplayMenu/Render and the Begin/EndScene
   around DisplayMenu are unexercised. The always-executed final step
   FUN_14204d8e0 (renderer+0x58 -> GetContextNotify -> weak stub
   FUN_14213f610; HAL slot+0x30 EndFrame gated) DID run via the real tail.
2. **InitHAL never ran**: HAL+0x38690==0 by probe; slot+0x308 target
   FUN_1421523f0 is shutdown-gated in this link (§5). Consequences kept
   dormant by predicate tightening: Swap entry890 (FUN_14204d890, HAL
   slot+0x28 @0x316da00) and ScreenSpace (FUN_142043980 ->
   SetCurrentRenderTarget, gated by bInitialized which we forced to 1 —
   hence the devSub predicate is load-bearing). Log lines
   `Swap UI renderer entry skipped` / `ScreenSpace skipped` remain.
3. **Real Initialize() blocked** at TextureManager ctor (§5 addresses);
   bInitialized forced 1 in the assembled renderer. spTextureManager
   (+0x68) stays null; pRenderTargets stay zeroed.
4. **Manual R2D impl** has only vptr + impl+0x50(HAL) set; impl
   sub-objects (MeshGenerator, PrimitiveFillManager, MatrixPool,
   ContextImpl::RenderNotify fields at impl+0xdd8...) are zeroed, not
   constructed (real impl C1 @0x3158a9c calls GetHeapByAddress-based
   sub-ctors that were part of the iter4 C1 fault surface). DisplayMovie /
   Render paths would need those.
5. **Fake heap** covers slots 9/10/12/14 only; other Scaleform-heap
   consumers get ret-0 (leak-safe). HAL C1 made zero heap allocs; the fake
   heap's only exercised use was the iter5 Initialize attempt.

## EXACT LIVE DIFF for one-shot application by main session
Apply in order: (0) new file ui_sfrend_guard.cpp, (1) build.sh functional
hunks, (2) ui_swap_guard.cpp. Full patches:
build-local/sfrend_work/{buildsh_full_vs_live,ui_swap_guard}.patch
(buildsh patch includes variant-only $here output-path hunks — skip those).

### (0) New file
```
cp build-local/sfrend_work/variant_build/ui_sfrend_guard.cpp build-local/boot/link/ui_sfrend_guard.cpp
# sha256 5a218586e48b744014d980ef7e41e27edd5fce24aaecd9675e758b2c8c830be7
# NOTE: keep the strong GetScaleformRendererParameters override + fake heap;
# f4_renderer_initialize / f4_mgr_construct decls are retained for provenance
# but the Initialize call itself is replaced by minimal finalize (see file).
```

### (1) build.sh functional hunks
- After PM dispatchguard objcopy: sfrend tail rename block
  (FUN_142043af0Em -> f4_real_tail_142043af0 in f4blk_142040000_3_o2.o ->
  $here/data_work9/obj/f4blk_142040000_3_o2.sfrendguard.o). Verbatim in patch.
- ui_swap_guard compile: add -DSFRTAIL_ENABLE=${SFRTAIL_ENABLE:-1}.
- Add ui_sfrend_guard.o compile right after ui_swap_guard.o compile.
- obj_list repl: add 'f4blk_142040000_3_o2.o' -> sfrendguard copy
  (also drops a stray `"` at end of the PM repl comment — cosmetic, keep or revert).
- LINK_OBJS: add "$here/ui_sfrend_guard.o" after "$here/ui_swap_guard.o".

### (2) ui_swap_guard.cpp (patch: ui_swap_guard.patch)
- Swap entry + ScreenSpace predicates: additionally require
  renderer+0x390 bInitialized && HAL+0x38690 sane.
- Entry2 guard (FUN_14204d8e0Em): additionally require renderer+0x58 sane.
- Tail FUN_142043af0Em: probe + ensure (ui_sfrend_guard), snapshot/restore
  canonical stack view around renamed real tail call (SFRTAIL_ENABLE).

## Verification (final variant, iter7)
- Build: flock/systemd-run limits, SFRTAIL_ENABLE=1
  `bash variant_build/build.sh --link-only` rc=0 BUILD OK;
  NRO sha256 e0df3977fd0aedf4dd9fec27999b39579e386ed9f7485871c40c0a330d5a94a2.
- Eden7: PASS 13/13 (all markers present), exceptions=0, M5x100, M6 clean
  (eden_rc=124 timeout with app_clean_exit=true, as in all dispatch runs).
- Runtime chain (iter7): mgr=0x8a73f6d0 (storage), renderer=0x210cfab150,
  R2D=0x210cfaa280 (vptr 0x87b55c20), impl=0x210cfaa2c0 (vptr 0x87b855b0,
  +0x50=HAL), HAL=0x210cf716b0 (vptr 0x87b56630, +c=0, +10 cleared 3->0,
  devSub=0), slots +0x28/+0x30/+0x48/+0x50 all sane; bInit=1;
  BeginScene/EndScene probes returned; real tail returned; 99
  post-ProcessMessages probes.
- Symbols (variant ELF): f4_real_tail_142043af0 T, f4_sfrend_ensure_tail T,
  GetScaleformRendererParameters T @0xc92b8 (strong override, formerly weak
  stub @0x4549c98 in live), tail wrapper still provides FUN_142043af0Em.
- Live untouched (hashes above re-verified with sha256sum -c at delivery).
