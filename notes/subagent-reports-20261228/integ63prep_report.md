# integ63prep — HW candidate prepared from current live (Eden PASS 13/13 exc=0, NSP packed)

Date: 2026-12-29 (local -03). Workdir: `build-local/integ63prep_work/` (symlink -> `/home/joseti/HDBACKUP/diamondnx-storage/work/integ63prep_work`).
Variant: REAL dereferenced copy of current live link (`rsync -aL build-local/boot/link/ -> link_copy/`, **0 symlinks inside**, 1.8G excl. outputs). No live edits. Eden-first, NO Switch contact.

## Result

- **Packed NSP (HW candidate): `/home/joseti/HDBACKUP/diamondnx-storage/nsp/fo4_integ63.nsp`** (57M, 2026-12-29 04:24)
  - sha256: `73342604747bb917494513f013f0f1f84ae99092e828b75027c9d068ca872c94`
  - md5: `5113ee46e8cb0db4b3788bbad8327b93`
  - exefs: `main` (elf2nso from variant ELF, 58,833,335 B) + `main.npdm` only (md5 `75d481669ced36e0fe955a99bd778444`, same as integ60/62)
  - control: `control.nacp` + `icon_AmericanEnglish.dat` (same as local/nsp/fo4/control)
  - title `0100000000ff4000`, `--noromfs`, hacbrewpack v3.05, keygen 1 (prod_sanitized.keys). `Program NCA RomFS Section: No`.
- **Build:** PASS (`build.sh --link-only`, rc=0) under `flock /tmp/opencode/eden_heavy.lock` + `systemd-run --user --scope` (MemoryHigh=11G/MemoryMax=13G/MemorySwapMax=4G/CPUQuota=600%, unit `integ63prep_build_1798528502`).
  - ELF BuildID: `7aaeb1726ae4c721f90c8cb36badbc1b9f826161`
  - ELF sha256: `2f4625399c23ef069c54fc665a96834f50f8f1b200c32ff390115b046da94554` (md5 `a0b4a1e431e694ed8ade3f16ee51dec4`)
  - NRO sha256: `bbf31ee974fecc8e4a3f49381f14b2198f80b4ecfc38fd166a0834894e6c2181` (md5 `af740a582103c4c76832b1d786228809`)
  - `*.elf/*.nro` deleted from workdir after packing (hashes recorded in `evidence/variant_hashes.sha256`).
- **Eden gate:** PASS **13/13, exc=0** (`integ63prep1`, isolated copy, `--secs 90 --full-init 1 --all-ctors 1`, baseline profile, eden_rc=124 timeout, `app_clean_exit=true`, `app_hung=false`). Result: `evidence/integ63prep1.result.json`.
  - missing_markers: none. present: M1 CRT initterm done, M2 WinMain, M3 init enter, M3a, M3b, M3c, M3d, M3e, M3f, M3g, M4 init returned 0x01 (OK), M5 loop done (100), M6 WinMain returned rc=0.
  - last_marker: `M6 canonical return 0 (single fsdev mount)`. exceptions/fatal/unhandled: none.

## Audit (current live build.sh/sources vs integ62/integ60 baseline)

Snapshot taken before copy (2026-12-29T07:12:24Z): live `build.sh` md5 `7a421a6520b6bc1637d3b33ed5de194d` (sha256 `9aaec2ddaef4d915a6db460321acc14b98dd1ec8bb0d31a3ce9a06f1e3dd3f78`). Copy md5 matches. No missing source files referenced by build.sh (`-c`/python/asm inputs checked) => **not mid-edit broken**.

integ62 NSP reference (not rebuilt): `fo4_integ62.nsp` sha256 `f85bb7393a4b35b3d31180cd76068f682088d57a107bef4ffab79c92b4f4fc98` (2026-12-29 04:09). No integ62 workdir/snapshot preserved in build-local/storage; audit is factual against current live state + integ60prep snapshot (`build.sh` md5 `762510c5bb441d260ea8a96ec3aac583`).

| Item (per prompt) | Status in current live / this variant | Evidence |
|---|---|---|
| cfpc early-return guard (integ59 baseline; integ62 = cfpc/hW54-era + PAD fix) | Present | `build.sh` [2h5/4] cfpc objcopy/compile/repl 474-480,614-617; `cfpc_initallforms_guard.cpp` md5 `0d436445bc523065420bdb7ff6a59482` contains cfpc initallforms guard + lazy InitSDM ensure + LR-gated 129c30/129f30 + validated 1f220/1f520 dispatch guards |
| PAD fix / menu-input-live-wire | Present (HW-safe synth=0) | `build.sh` [2c-menuinput/4] 198-200, msgloop rename 599, link 701; `menu_input_poll.cpp` md5 `f33c5a3b81e3a23bd1ab2765cf8b6a4d`; `isvc_steps_bridge.cpp` md5 `5db32d8d541fa530718df6b20fcdd702` |
| audio-voices (md5 verified) | Present | `build.sh` [2c3e2-audio/4] 215-216; `audio_shim.cpp` md5 `810651d2b20dbf373a9cb03619c5a832` (matches integ60 report) |
| tesrefr guards via tesrefr-live-apply | Present | `build.sh` [2h5/4] tesrefr block 501-536 + repl/link entries; `tesrefr_guards.cpp` md5 `b556803ed5d8e4f7861836b25b592387`; `patch_tesrefr_bytes.py` md5 `fe83f376684b99e33c85adfa13ddbb20`; `casimpl32_fix.S`/`hkref_guard.S` present |
| initallforms-real-live-apply (prompt: "in flight by another worker") | **Already consistent in live** (no mid-edit break) | `build.sh` already contains the 2 objcopy renames + 2 repl entries for `f4blk_140120000_9_o2.cfpcguard.o` and `f4blk_140d10000_f_o2.cfpcguard.o` (the only diff vs integ60prep build.sh). `cfpc_initallforms_guard.cpp` already contains the matching LR-gated/validated guards. No `initallforms_real.*` files referenced/required by live build.sh. Did NOT edit live. |
| pixelsnow integrated (integ61+) | Present | `ui_sfrend_guard.cpp` defines `g_pixelsnow_active` / SD-flag `f4boot_pixelsnow` stub path; build.sh compiles+links `ui_sfrend_guard.o` (169,372,692) |

**Delta vs integ60prep build.sh:** only the initallforms-real cfpc guard wiring (2 objcopy + 2 repl lines). No other build.sh delta. No items removed.

## HW steps (owner, when Switch returns)

1. Copy `/home/joseti/HDBACKUP/diamondnx-storage/nsp/fo4_integ63.nsp` (sha256 `7334260...72c94`) to SD and install/replace title `0100000000ff4000` (Fallout 4, same slot as integ62).
2. Ensure normal SD data is present (`sdmc:/switch/f4data/` as usual). No special flags required; pixelsnow remains SD-flag gated (`f4boot_pixelsnow`) as before.
3. Launch from homebrew menu. Capture `sdmc:/switch/f4data/boot.log` (and any crash report) after run.
4. Expected Eden-parity markers: M1..M4, M3f+ present, M5 loop done (100), M6 clean exit (`M6 canonical return 0 (single fsdev mount)`). Also expect `[cfpc] InitAllForms EXIT (real, completed)` (initallforms-real already in this build) and existing `[audio-voice]`/`[menu-input]`/`[tesrefrg]` lines per integ60/62 behavior.
5. If abnormal: keep boot.log + NSP sha256 + photo/serial; do NOT reflash blindly. Compare against integ62 (`f85bb73...fc98`).

## Notes / risks

- No Switch contact; HW validation pending owner.
- Integ62 snapshot workdir was not found; audit is evidence-based from live copy + integ60prep report + prompt context.
- `eden_preflight_home` for this run cleaned (`/tmp/opencode/eden_preflight_home/integ63prep1.*` removed). ELF/NRO duplicates removed after packing.
- Build used `--link-only` (skips data-blob asm regen that would touch live boot data) — same safe mode as integ60prep.
