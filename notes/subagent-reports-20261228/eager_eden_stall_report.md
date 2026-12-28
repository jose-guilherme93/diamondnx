# Eden eager stall on CURRENT live build — reproduction + pinpoint

Date: 2026-12-27 · Workdir: `/home/joseti/Projects/diamondnx` · Eden-only, no Switch contact.
Live tree: **not edited** (`f4_decomp/`/`megaton/` untouched; live
`tools/eden_preflight.sh` md5 `674c014f…` unchanged). Candidate patch delivered
unapplied: `/tmp/opencode/eager_stall_work/swap_copypending_guard.patch`.

## Verdict

- **Reproduced on the current live build** (`build-local/boot/f4boot.nro`,
  md5 `1384241122cd058f8e0a7c6a372e6d4b`, integrated imm_pool): with
  `vk_init_eager` seeded, Eden preflight = **FAIL 11/13**, `frame=1 OK`, then
  stall in M5 iter1 `OnIdle`→`Swap` after the AppearanceManager skip log.
  Identical signature to the nvkframe2 eager attempt — not fixed by the
  imm_pool/sdir2/RenderFunc/sfabi integration, and not a swapchain `r=-3`.
- Stall window narrowed (static, ELF-linked disassembly) to the **silent
  calls inside `Main::Swap` between the AppearanceManager log (Swap+0x160)
  and `FUN_1420437b0` (ui_swap_guard)**. Top candidate: first silent call
  `FUN_14289cb60` = `CopyPendingTexturesToArray` (pending-count loops whose
  callees are all ret-0 stubs). Runner-ups: `FUN_141d318b0`
  SetCurrentRenderTarget→Renderer::SetRenderTarget virtual call, and a
  Swap TRUE-branch flip into DrawWorld_PreRender/And_UI. Excluded: lock
  helpers (noop stubs), `FUN_141b63170` stage events (null-group quick
  return), ui_swap_guard itself (its skip log would have appeared).
- **HW prediction: NO for the hang location, MAYBE for the next blocker.**
  HW eager8–11 hang *inside* the first frame (drain/fence/acquire/cmdbuf
  reset), before `frame=1 OK`; Eden passes all of that and stalls later in
  guest Swap logic. Same trigger (eager init), different code/layer. If the
  root cause is guest state accumulated during eager IGDT (pending
  counts/renderer binding), the same Swap stall is likely HW's *next*
  blocker once the first frame passes there — untested, since the imm_pool
  live build has not had an HW eager run yet (notes/25).

## 1. Reproduction (current live build)

Seeding mechanism (live harness untouched): `tools/eden_preflight.sh`
isolates sdmc per run and symlinks real-SD `f4data` entries except
`boot.log*`/`f4boot_full_init`/`f4boot_all_ctors`; it has no eager option.
A **copy** at `/tmp/opencode/eager_stall_work/eden_preflight_eager.sh`
adds 8 lines in `make_isolated_home()`: if `F4_SEED_EAGER=1`, create empty
`vk_init_eager` in the *isolated* sdmc only (stderr note; stdout of that
function is captured). Real PC Eden SD verified untouched
(`~/.local/share/eden/sdmc/switch/f4data/vk_init_eager` absent before/after).

Run (task limits; preflight adds its own inner scope with same limits):

```
flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet \
  --unit=eagerstall1-$$ -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G \
  -p CPUQuota=150% -- env F4_SEED_EAGER=1 bash \
  /tmp/opencode/eager_stall_work/eden_preflight_eager.sh \
  --name eagerstall_live1 --nro build-local/boot/f4boot.nro --secs 60 \
  --profile baseline --keep-home --outdir /tmp/opencode/eager_stall_work/runs
# PF_RC=1 (expected FAIL)
```

Result (`runs/eagerstall_live1.result.json`: ok=false, eden_rc=124 timeout,
app_hung=true, exceptions=0):
- Present 11/13: M1, M2, M3 init enter, M3a–M3g, M4. Missing: M5 loop done, M6 rc=0.
- Eager ordering engaged: `M3 consoleExit early (vk_init_eager present)`
  (boot.log:265), `[vk] swapchain 1280x720 images=3 fmt=37`,
  `[vk] imm command pool ok`, `[pal-d3d11] d3d11::f4vk_init EAGER done`
  (M3d), `M5 Vulkan NVK init rc=0` (idempotent second call). No `r=-3`,
  no `f4vk_reset_failed` recovery needed.
- Frame path OK: drain → fence wait2s=0 → acquire idx=0 → descriptors
  skipped any=0 → renderpass → exec draws=2 → submit/present →
  `[vk] frame=1 OK idx=0 draws=2 ok=2 skip=0 pkts=17`.
- Then OnIdle hardened guards (TES/Player NULL, stage events NULL,
  MultiBoundCulling, UpdateHighActors) and Swap logs:
  `EngineGlobals/ScaleformRenderer root NULL (Initialize skipped)`,
  **`[fix] M5 Swap: AppearanceManager update skipped (manager arrays
  uninitialized)` — last boot.log line**. Eden log shows guest activity
  ending ~6.8s (service-call timestamps), then silence until the 60s
  timeout kill — a guest spin/block, not slow logging or shader compile.
- Artifacts: `/tmp/opencode/eager_stall_work/runs/eagerstall_live1.{boot.log(57K),log,eden_log.txt,result.json,meta.json}`,
  stdout at `/tmp/opencode/eager_stall_work/eagerstall_live1.stdout.log`.
  Kept isolated home was removed after inspection (272K, symlinks only).
- Cross-check: a direct 20s `eden-cli -g` run into the same kept isolated
  home (same seeded flag) reproduced the identical last line. (That sanity
  run was launched without the flock/systemd wrapper — noted for honesty;
  all preflight verdict runs above used the full limits.)

Control (non-eager, same NRO, same harness copy with `F4_SEED_EAGER=0`,
secs=45): **PASS 13/13** (`eagerstall_control1`, ok=true, exceptions=0,
`app_clean_exit=true`; artifacts in `runs/eagerstall_control1.*`).
No `consoleExit early`/EAGER lines; iter1 continues past AppearanceManager
with the four ui_swap_guard logs → SetCameraScene → `[m5] OnIdle: after
Swap` → M5x100 → M6 rc=0. So the flag alone flips PASS↔stall on this NRO.

## 2. Pinpoint: iter1 OnIdle stall is inside Main::Swap

Call chain (hardened objects in current ELF):
`Main::FUN_140d36d50` iter1 → `f4vk_frame(1)` OK → `Run_WindowsMessageLoop`
→ `Main::OnIdle` (f4m_140d38e60) → `FUN_140d3a9c0` →
`FUN_140d38700` = **`f4m_140d38700::Main::Swap`** →
(next log if it returned: `[m5] OnIdle: after Swap`).

Swap's own logs prove entry past `FUN_140d3a9c0`. In the non-eager iter1,
the lines after AppearanceManager are (nvkframe2_preflight.boot.log:1120+):

```
[fix] Swap UI renderer entry skipped (renderer chain invalid headless)   <- ui_swap_guard in FUN_1420437b0
[fix] Swap AdvanceMenusRender skipped (partial MainMenu headless)        <- ui_swap_guard
[fix] Swap FUN_142043a80 dispatcher skipped (partial menu headless)      <- ui_swap_guard
[fix] Swap FUN_142043af0 tail skipped (partial menu headless)           <- ui_swap_guard
[sg] SetCameraScene(fix2) enter/done ...                                 <- FUN_141cde720 tail of Swap
[m5] OnIdle: after Swap
```

Linked-ELF disassembly of Swap (from `build-local/boot/obj/f4blk_140d30000_8_o2.o`,
full dump `/tmp/opencode/eager_stall_work/8_o2_dis.txt`) gives the exact
silent window. AppearanceManager log is at Swap+0x160 (guarded
`DAT_1458d0880` block unconditionally skipped in hardened build). After it:

| # | Call (Swap offset) | Resolved body in current ELF | Verdict |
|---|---|---|---|
| 1 | `FUN_14289cb60()` +0x164 | `CopyPendingTexturesToArray` (callsite-aliased); callees CreateTextureArrayEmpty/AddTextureToArray/IncRef/DecRef = ret-0 stubs; loops bounded by counts `*(singl+0x7a8)`, `*(DAT_1438ca590+0x440)` | **Top candidate**: first silent call; hang only if a count is huge/garbage (accumulated during eager IGDT?) → effective infinite spin |
| 2 | `FUN_141d11da0(&DAT_1461e0900)` +0x170 | `m5_noop_ret0` | Excluded |
| 3 | `FUN_141d318b0(…,0,-1,3)` +0x188, `FUN_141d31940(…,0,3,0,0)` +0x1b8 | SetCurrentRenderTarget → Renderer::SetRenderTarget → `FUN_141d34e50` **virtual call** via `DAT_146a8c920` chain; 31940 = field writes only | Runner-up (318b0 virtcall target could block on PAL/Vulkan submit/wait; eager changes device binding captured at IGDT) |
| 4 | `FUN_1412a7bf0(DAT_1458d0ad8)` +0x1e8 | 0x60-byte flag getter | Excluded |
| 5 | Branch: `DAT_145aa425c && ptr_ok(DAT_145aa4388) && vtbl[140](…)!=0` +0x204–0x2bc | TRUE → `FUN_141b14720`, `FUN_140ae2790(cam)`, `FUN_14124e7f0`, DrawWorld_PreRender/And_UI (real bodies; WaitOnThreadStage inside is a hardened counting stub). FALSE → ELSE below | Possible only if eager flips branch inputs; no static proof. Note `DAT_145aa4358 NULL` once-log (+0x360, TRUE path) also absent |
| 6 | ELSE: `FUN_141d0b3b0` +0x574, `FUN_141b63170(3,4,5)` +0x57c…, `FUN_141d0b390` +0x598, `FUN_141d0b770` +0x5c0, `FUN_141d318b0(0,0,0)` +0x5d8, `FUN_141d31b20` +0x5e4, `FUN_141d0b760` +0x5f0 | 0b3b0/0b390/0b770/0b760 = noop stub (Enter/LeaveCriticalSection are stubs — no lock hang); 141b63170 = hardened guard, null-group path already logged pre-Swap → quick return; 31b20 = field writes | Mostly excluded; 318b0 again the only real-work call |
| 7 | `FUN_1420437b0` (ui_swap_guard) +0x620 | Logs skip iff renderer chain invalid. Chain root = `DAT_1458de410+24` = same root logged NULL in both modes ⇒ would log if reached | **Not reached** — stall is strictly before +0x620 |

So: `CopyPendingTexturesToArray` pending-count spin (candidate 1) vs
`SetRenderTarget` virtual-call block (candidate 3/6) vs TRUE-branch flip
(candidate 5). A guest stack sample would settle it in one shot; Eden's
GDB stub (`eden-cli -d PORT`, config `use_gdbstub=false` by default) was
attempted twice via the kept isolated home, but both probes died waiting
on `flock eden_heavy.lock` (concurrent sessions queued since 18:41:
dispatch/menu_swf3/jobthr) — boot.log stayed 0 bytes because Eden never
started. Retry recipe when the lock is free: direct `eden-cli -d 6543 -g
build-local/boot/f4boot.nro` with the preflight isolated HOME (seeded
`vk_init_eager` already present), wait ~25s, attach
`aarch64-none-elf-gdb target remote :6543`, `add-symbol-file
build-local/boot/f4boot.elf 0x7100000000` (verify base against PC),
`thread apply all bt`. Scripts kept: `gdb_probe.sh`, `gdb_probe2.sh`.

## 3. HW comparison (eager8/9/10/11 last segments)

Each HW log is a cumulative serial dump (~170k lines, ~114 boot cycles);
the **last** `M0 entry` segment (~1000 lines) is the eager attempt:

| Log | Last boot.log line (hang point) | Reached `frame=1 OK`? |
|---|---|---|
| eager8 | `[vk] frame drain done, waiting fence` | No |
| eager9 | `[vk] frame acquire r=0 idx=0` | No |
| eager10 | `[vk] frame fence reset done` | No |
| eager11 | `[vk] SET_SHADER stage=VS id=101 prev=101` (2nd draw setup, mid-drain) | No |
| **Eden eager (now)** | `[fix] M5 Swap: AppearanceManager…` (post-frame, in OnIdle) | **Yes** |

All four HW attempts (plus eager5 `swapchain r=-3`, eager6/7 mid-drain)
die **inside `f4vk_frame` iter1** — drain/fence/acquire processing on
Horizon NVK. Eden (host Mesa NVK) completes drain, fence wait, acquire,
cmdbuf reset, submit and present. The guest Swap code path is
platform-identical, but the Vulkan layer beneath it is not: Eden passing
the frame says nothing about Horizon queue/fence behaviour, and the HW
frame hang says nothing about Swap. **The Eden stall does not predict the
HW first-frame hang point.** Shared trigger is eager-init ordering itself
(device+swapchain created at M3d, before IGDT, with `consoleExit` moved
early); both disappear without the flag. Practical consequence: after the
HW first frame is fixed (imm_pool live build still needs its HW eager
run), expect to re-hit this Swap window on HW if candidate 1/3 is
guest-state-driven — test order in §5 handles both.

## 4. Candidate patch (delivered, NOT applied)

`/tmp/opencode/eager_stall_work/swap_copypending_guard.patch` — new
`build-local/boot/link/swap_copypending_guard.cpp` overriding
`FUN_14289cb60` (Swap namespace) with a once-logging skip, plus build.sh
compile/link hunks following the `ui_swap_guard.o` precedent
(guards precede `obj_list.txt`, `--allow-multiple-definition`).
Rationale: CopyPending's callees are ret-0 stubs in this build, so
skipping changes no observable rendering state in headless triage; only
the count loops (and their zeroing side-effects) are bypassed.

Bisect order if the guard doesn't move the stall (each is a one-line
guard in the same style):
1. Skip `FUN_141d318b0`+`FUN_141d31940` early Swap calls (SetRenderTarget).
2. Log-and-force ELSE branch (stub the `DAT_145aa4388` vtbl[140] check
   result to 0) to rule the TRUE-branch flip in/out.
3. GDB stack sample (recipe §2) — definitive, do this first if lock allows.

## 5. Retest steps (main session)

1. Apply patch (copy guard into `build-local/boot/link/`, patch build.sh),
   rebuild live NRO with normal build.
2. Eden eager preflight exactly as §1 (seeded copy harness, 60s):
   PASS signal = AppearanceManager log followed by `Swap UI renderer
   entry skipped` → SetCameraScene → `after Swap` → iter2… → M5 done/M6.
   If stall persists at same line, culprit is #2/#3 above — do GDB sample.
3. Eden non-eager preflight must stay 13/13.
4. Only then HW: deploy with `vk_init_eager`, expect first
   `[vk] frame=1 OK`, then watch for the Swap guard log / SetCameraScene.
   If HW still hangs pre-frame, the HW NVK frame issue is independent —
   keep imm_pool bisect (`skip_desc_update`) separate from this Swap work.

## 6. Cleanup / scope compliance

- No live-tree edits; `f4_decomp/`/`megaton/` untouched (git status: only
  pre-existing untracked `.openchamber/`, `tools/__pycache__/`).
- Real Eden config byte-identical to snapshot (sha256 `dc90f5ab…`);
  real PC Eden SD has no `vk_init_eager` (seeded only in isolated copies).
- My runs: no log >50MB (largest 98K capture). Deleted finished >50MB
  Eden logs found in the shared runs dir (no holders, small
  boot.log/result.json kept): `dispatch1_m5.{log,eden_log.txt,log.raw}`,
  `sfheap2.{log,eden_log.txt}` (~380MB freed). Kept isolated home removed.
- Work dir: `/tmp/opencode/eager_stall_work/` (patched harness copy,
  disassemblies, probe scripts, patch file, run artifacts).

## 7. Control run (non-eager, current live NRO) — PASS

Background run `eagerstall_control1` (same patched harness copy,
`F4_SEED_EAGER=0`, secs=45, full flock/systemd limits) completed after
queueing behind concurrent sessions: **PF_RC=0, PASS 13/13**,
`ok=true`, `exception_count=0`, `app_clean_exit=true`, `app_hung=false`,
last marker `M6 canonical return 0`. Artifacts:
`/tmp/opencode/eager_stall_work/runs/eagerstall_control1.{boot.log(77K),log,eden_log.txt,result.json,meta.json}`.
Iter1 sequence after AppearanceManager matches the non-eager expectation
exactly (ui_swap_guard ×4 → SetCameraScene → after Swap). Paired with §1,
the A/B on this exact NRO md5 is clean: eager flag = stall, no flag = PASS.
