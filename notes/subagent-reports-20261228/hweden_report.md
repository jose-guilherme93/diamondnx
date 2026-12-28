# HW-like Eden profile — f4boot HW-only failure hunt (Eden-only, no Switch contact)

Date: 2026-12-27 · Eden: `tools-local/emulators/eden/nightly/AppDir/bin/eden-cli`
(master 8aeb5cdd3d-master) · Guest: current main build snapshot
`build-local/hweden_work/f4boot_snapshot.nro`
(sha256 `2db68a69…916d`, 191676472 bytes, = `build-local/boot/f4boot.nro` built
2026-12-27 18:01 -0300; **no rebuild needed** — no `.o`/`.cpp` newer than the NRO).
Limits honored: every run under
`flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150%`
(preflight adds its own inner scope with the same limits). No Eden log exceeded
50 MB (largest artifact 120 KB); nothing needed deletion. `f4_decomp/`/`megaton/` untouched.

## TL;DR

- **Baseline Eden: PASS. HW-like Eden: PASS. Paranoid-CPU probe: PASS (§5).**
- The HW-like profile (16 patched keys, §2) exposed **no new failure** on the
  current build through M6: identical 13/13 markers, 0 `ExceptionRaised`, boot.log
  execution-equivalent (1646 lines both, diffs only in bare-hex addresses).
- Several task-listed knobs were **already HW-like in baseline** (4Gb layout,
  multicore=4 cores, docked, FIFO vsync, 1x res, async shaders already OFF) and
  several patches were **inert for this headless path** (shader caches, fence/DMA
  accuracy — the app compiles ~no shaders and presents only at shutdown).
  The patches that *could* matter for HW-only faults (unsafe-CPU group off,
  `cpu_accuracy=Accurate`) were verified accepted by Eden (post-run config
  rewrite preserved all 27 checked values) yet changed nothing observable:
  the executed path apparently never dereferences low/unmapped addresses,
  never OOMs the 2 GiB guest heap, and has no timing race that sync-GPU /
  accurate-fences expose within M0–M6.
- Correction to task premise: the guest heap fake is **2 GiB**
  (`__nx_heap_size=0x80000000`, `build-local/boot/link/boot_entry.cpp:32`; its
  "3 GiB" comment is wrong), and **Eden has no knob to cap it** — it is granted
  by Eden's HLE kernel from the Switch-1 app memory pool, identically in both
  profiles. `memory_layout_mode=0` (4Gb board) is already the Switch-1 layout;
  1–4 (6/8/10/12Gb) are devkit/Switch-2 and *less* HW-like.

## 1. Eden CLI/config investigation

`eden-cli --help` exposes only `-c/-f/-g/-h/-m/-p/-u/-d/-v`: **no `--headless`,
no memory/core/clock flags**. All fidelity control is via
`~/.config/eden/sdl2-config.ini` (preflight copies it per-run via
`REAL_EDEN_CONFIG` and patches sdmc/nand/load/dump absolute paths to the
isolated HOME). Enum semantics verified against Eden source
(`settings_enums.h`, `shared_translation.cpp`, EdenConfigSpec) + binary labels
(`Memory_4Gb…Memory_12Gb`, `Res1_4X…Res8X` in `eden-cli` strings):

| Task axis | Eden knob(s) | HW(Switch 1) value | Baseline? |
|---|---|---|---|
| Memory size/limit | `[Core] memory_layout_mode` 0=4Gb,1=6Gb,2=8Gb,3=10Gb,4=12Gb | **0** (board total; kernel partitions app pool ~3.2GiB docked/handheld variants) | already 0 |
| Guest heap cap | *none* (guest `svcSetHeapSize` via libnx `__nx_heap_size`) | app requests 2GiB | n/a |
| CPU cores | `[Core] use_multi_core` bool (1 vs 4 guest cores; no numeric count) | **true** (4× Cortex-A57) | already true |
| Docked/clocks | `[System] use_docked_mode` 0 Handheld/1 Docked; `fast_cpu_time` 0 Normal/1 Boost×1.7/2 Fast×2; `fast_gpu_time` 0 Normal/1 Boost(/256)/2 Overclock(/512); `[Renderer] force_max_clock` | docked=1, fast_cpu=0, fast_gpu=0, force_max=true (docked CPU 1785MHz/GPU 768MHz) | docked ✓, fast_cpu ✓, fast_gpu ✗(1), force_max ✗ |
| Async shader compile | `[Renderer] use_asynchronous_shaders` | **false** | already false |
| Shader cache | `[Renderer] use_disk_shader_cache`, `use_vulkan_driver_pipeline_cache` | **false/false** (cold) | ✗ true/true |
| Vsync/present | `[Renderer] use_vsync` 0 Immediate/1 Mailbox/2 FIFO/3 FIFO Relaxed; `async_presentation`; `frame_pacing_mode` 0 Auto… | **2 FIFO** (60Hz docked VI), async_pres=false, pacing=0 | already ✓ |
| Accuracy | `[Cpu] cpu_accuracy` 0 Auto/1 Accurate/2 Unsafe/3 Paranoid/4 Debugging + `cpuopt_unsafe_*` group; `[Renderer] gpu_accuracy` 0 Low/1 High(=Accurate, max here); `dma_accuracy` 0 Default/1 Unsafe/2 Safe; `gpu_fence_behavior` 0 Default/1 Immediate/2 Balanced/3 Accurate/4 Strict; `use_asynchronous_gpu_emulation` | Accurate + all unsafe=false; gpu=1; dma=2 Safe; fence=3 Accurate; async_gpu=false | mostly ✗ (see §2) |

Not exposed at all: numeric core count, per-core/GPU clock values, DRAM
bandwidth throttle, guest-heap cap. `sync_core_speed=false` + `speed_limit=100`
+ `use_speed_limit=true` already give an honest counter at 100% pacing.

## 2. HW profile (diff vs baseline) — files in `build-local/hweden_work/`

`config_baseline/sdl2-config.ini` (byte-copy of live config, sha256 `dc90f5ab…`)
→ `config_hw/sdl2-config.ini` with exactly these 16 value changes (each also
flips `key\default=false`):

- `[Cpu] cpu_accuracy 0→1`; `cpuopt_ignore_memory_aborts`, `cpuopt_unsafe_host_mmu`,
  `cpuopt_unsafe_unfuse_fma`, `cpuopt_unsafe_reduce_fp_error`,
  `cpuopt_unsafe_ignore_standard_fpcr`, `cpuopt_unsafe_inaccurate_nan`,
  `cpuopt_unsafe_fastmem_check`, `cpuopt_unsafe_ignore_global_monitor`:
  `true→false` (the fault-masking group; `ignore_memory_aborts` +
  `unsafe_fastmem_check` are the low-address null-deref tolerators).
- `[Renderer] use_asynchronous_gpu_emulation true→false`;
  `use_disk_shader_cache true→false`; `use_vulkan_driver_pipeline_cache true→false`;
  `dma_accuracy 0→2`; `gpu_fence_behavior 0→3`; `force_max_clock false→true`.
- `[System] fast_gpu_time 1→0`.

Deliberately unchanged (already HW, §1): `memory_layout_mode=0`,
`use_multi_core=true`, `use_docked_mode=1`, `fast_cpu_time=0`, `cpu_backend=0`
(Dynarmic), `use_asynchronous_shaders=false`, `use_vsync=2`,
`resolution_setup=3` (=1x native in this build — *not* 1.5x), `gpu_accuracy=1`,
`async_presentation=false`, `frame_pacing_mode=0`, `speed_limit=100`.

Exact reuse commands:

```bash
build-local/hweden_work/run_hweden_preflight.sh baseline 90 hweden_baseline --keep-home
build-local/hweden_work/run_hweden_preflight.sh hw       90 hweden_hw       --keep-home
# wrapper = flock eden_heavy.lock + systemd-run (MemoryHigh=4G MemoryMax=6G
# MemorySwapMax=1G CPUQuota=150%) + REAL_EDEN_CONFIG=<cfg> eden_preflight.sh
#   --name … --secs 90 --full-init 1 --all-ctors 1 f4boot_snapshot.nro
```

Caveat filed in `hw-profile.md`: Eden only *applies* the `cpuopt_unsafe_*`
group when accuracy resolves to Unsafe, so with `cpu_accuracy=Auto` on a
title-id-0 homebrew the group was probably already inert in baseline. The
HW run pins `Accurate` + group-off so the intent holds regardless; §5 probes
Paranoid to close the fastmem caveat.

## 3. Results (90s each, full_init=1, all_ctors=1, isolated sdmc)

| run | result | markers | exceptions | last marker | eden_rc |
|---|---|---|---|---|---|
| `hweden_baseline` | **PASS** | 13/13 (M1,M2,M3init,M3a–g,M4,M5,M6; M3c ✓) | 0 (`ExceptionRaised`×0 in eden_log) | `M6 canonical return 0` | 124 (harness timeout after clean guest exit) |
| `hweden_hw` | **PASS** | 13/13 | 0 | `M6 canonical return 0` | 124 |

- Acceptance proof: HW isolated-HOME post-run `sdl2-config.ini` (Eden rewrites
  it on exit) retains **all 16 patched + 11 verified-kept values** (0 mismatches),
  including numeric `dma_accuracy=2`, `gpu_fence_behavior=3`, `cpu_accuracy=1` —
  valid ordinals in this build, not clamped.
- boot.log equivalence: 1646 lines each; normalized diff = only bare-hex
  address/load-base variation (heap alias base moves per run, e.g.
  `0x210c800000` vs `0x210cc00000`), same `[Havok]`/`[is2]` sequence, same
  `[vk] shutdown frames=1`, same M5 100 iters → M6 rc=0.
- eden_log equivalence: identical benign Error set both runs
  (BSD-not-initialized ×3, missing `load`/`tas` dirs, missing `playtime.bin` —
  isolated-HOME artifacts), 0 Critical, no new Warning classes (known
  `nvmap UnpinHandle`/STUBBED lines unchanged in kind).
- No guest OOM, no host cgroup kill (both runs reached M6 and exited via the
  harness timeout path, rc=124 with `app_clean_exit=True, app_hung=False`).
- Cache knobs inert here: both homes contain only
  `.cache/eden/shader/vulkan_static_pipelines.bin` (128K, identical) +
  `launched.json`. That file is written regardless of
  `use_vulkan_driver_pipeline_cache`; with `use_disk_shader_cache` on *or* off
  the isolated HOME starts cold anyway (preflight never copies `~/.cache`),
  and this guest compiles ~no shaders before shutdown.

Archived: `build-local/hweden_work/runs/{hweden_baseline,hweden_hw}.{result.json,boot.log,eden_log.txt}`
(+ full captures in `/tmp/opencode/eden_preflight/runs/hweden_*`).

## 4. Which knobs mattered (attribution)

None of the 16 patches changed any observable outcome on the current build
through M6 — the honest attribution is per-knob risk, not measured effect:

- **Would matter if the path exercised them:** `cpuopt_ignore_memory_aborts`
  + `cpuopt_unsafe_fastmem_check` + `cpu_accuracy` (null/low-address faults —
  channel proven live: an earlier variant run, `menu_swf2_hook`, raised
  `ExceptionRaised: Cannot execute instruction at unmapped address 0x0` under
  baseline config, so Eden *can* surface these; current NRO simply never
  derefs null on executed paths). `use_asynchronous_gpu_emulation=false` +
  `gpu_fence_behavior=3` + `dma_accuracy=2` (GPU/fence/DMA timing — only one
  shutdown frame is submitted headless, so barely exercised).
  `fast_gpu_time=0` + `force_max_clock=true` (guest-visible GPU-clock lies
  removed; no guest code in M0–M6 measures GPU timestamps observably).
- **Inert for this run:** both shader-cache toggles (cold anyway, ~no compile),
  `cpuopt_unsafe_*` FP group (no FP-sensitive divergence in boot path),
  `cpuopt_unsafe_ignore_global_monitor` (no contended exclusives observed).
- **Already correct, so zero-diff by construction:** memory layout, multicore,
  docked, FIFO vsync, 1x resolution, async-shaders-off, GPU accuracy High.

Residual HW-divergence Eden config cannot fix: host `CPUQuota=150%` throttles
guest thread timing regardless of profile (HW has 4 dedicated 1.78 GHz cores);
fastmem remains ON under Accurate (Paranoid probe in §5 also clean); real present/queue
timing beyond the single shutdown frame is not exercised headless.

## 5. Paranoid-CPU follow-up probe

`config_hw_paranoid/` = HW profile + `cpu_accuracy=3` (Paranoid: most JIT opts
incl. fastmem disabled — strictest CPU fidelity Eden offers).
Command (same heavy-limit pattern): `REAL_EDEN_CONFIG=…/config_hw_paranoid
eden_preflight.sh --name hweden_paranoid --secs 90 … f4boot_snapshot.nro`.

**Result (2026-12-27): PASS** — 13/13 markers, last marker
`M6 canonical return 0`, 0 `ExceptionRaised`/Fatal/unhandled, boot.log again
exactly 1646 lines, reached M6 well inside the 90s cap (Paranoid slowdown did
not even threaten the timeout on this path). Artifacts:
`build-local/hweden_work/runs/hweden_paranoid.{result.json,boot.log,eden_log.txt}`.
Caveat: this run did not `--keep-home`, so `cpu_accuracy=3` acceptance is not
post-run-rewrite-verified (unlike the HW run's 27 values), and eden_log emits
no accuracy-mode echo. Even taken at face value, it closes the fastmem caveat
for the M0–M6 path: strictest available CPU mode exposes no null deref, no
abort, no timing hang. Remaining unprobed stricter knobs (expected inert on
this path, listed in `hw-profile.md`): `gpu_fence_behavior=4` Strict,
`sync_memory_operations=true`, Debugging accuracy with `cpuopt_fastmem=false`.

Cleanup done: kept isolated HOMEs removed after archiving their post-run
configs (`config_hw_postrun.ini`, `config_baseline_postrun.ini` in
`build-local/hweden_work/`); no log exceeded 50 MB at any point (max 120 KB),
so the >50MB deletion rule deleted nothing. Real `~/.config/eden/sdl2-config.ini`
is byte-identical to the baseline snapshot (sha256 `dc90f5ab…`) — all runs used
isolated copies.
