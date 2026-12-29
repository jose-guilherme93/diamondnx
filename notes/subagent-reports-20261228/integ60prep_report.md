# integ60prep — integ60 HW candidate prepared from verified live snapshot, Eden PASS 13/13 exc=0, NSP packed

Date: 2026-12-29 (local, -03). Workdir: `build-local/integ60prep_work/` (symlink ->
`/home/joseti/HDBACKUP/diamondnx-storage/work/integ60prep_work`; variant is a REAL dereferenced
copy in `link_copy/`, 0 symlinks inside, 1.8G excl. elf/nro outputs).
Eden-first, NO Switch contact, NO edits to live `build-local/boot/link/**`, `f4_decomp/`, `megaton/`.
Heavy commands via `flock /tmp/opencode/eden_heavy.lock` + `systemd-run --user --scope`
(MemoryHigh=11G/MemoryMax=13G/MemorySwapMax=4G/CPUQuota=600%, unique unit names integ60prep-*).

## Result summary

- **Packed NSP: `/home/joseti/HDBACKUP/diamondnx-storage/nsp/fo4_integ60.nsp`**
  (59,001,560 bytes; integ59 was 58,994,904)
  - sha256 `1a058c6c6d72295112c7da0fb60bcd9e2a144030c9f26f62e0312c309c447d42`
  - md5 `e786cbb8bd1fe7588e900ff6f5f8acf0`
- **Variant = verbatim rebuild of snapshot live `build.sh` md5 `762510c5bb441d260ea8a96ec3aac583`** —
  NO squad diff from the audited list was missing from live (see audit). Nothing was added.
- Build rc=0 (`link rc=0 elapsed=66s`), ELF BuildID `8c5244d82dad42d017f42f66e33098d286932a31`,
  ELF sha256 `d696e84df92f2fb54bce6b27d527255b0e2b0296e872f43afa92e44962a52a10`,
  NRO sha256 `093a7993118650fd5597c1656e58d84e8c9d06fa850f871fdf9697bc7dc300c1`
  (md5 `c18cbaa714fae2e4cff3138f3c5d5540`). ELF/NRO deleted after packing (hashes here + evidence/).
- **Eden gate PASS 13/13, exc=0** (`integ60prep1`, isolated copy, 90s full-init=1 all-ctors=1):
  `ok=true missing=[] app_clean_exit=true`, last `M6 canonical return 0`.
  Boot.log evidence: `[sf2]` ×25 (System::Init -> HeapRoot chain), `[audio-voice] probe PASS`,
  `[menu-input] pad init synth=0` + poll#1–6, `[tesrefrg]` ×11, cfpc guard lines ×2.
- ExeFS contains only `main` (elf2nso of variant ELF, 58,829,507 B) + `main.npdm`
  (md5 `75d481669ced36e0fe955a99bd778444`, same as integ59 pack). Title `0100000000ff4000`,
  hacbrewpack `--noromfs`: `Program NCA RomFS Section: No` (same format as integ59).

## Audit: which squad diffs were already live (evidence per item)

Snapshot = live at copy time 02:18–02:19 (`evidence/live_before.sha256`, 16 files; final re-check
`evidence/live_final.sha256` — see "live moved mid-task" below). Full notes: `evidence/audit_notes.txt`.

| Item | Status vs snapshot live | Evidence |
|---|---|---|
| cfpc early-return guard (integ59 baseline) | Live, in integ59 NSP | `build.sh` [2h5/4] lines 475–478; `cfpc_initallforms_guard.cpp` md5 `f59afa0c…`; integ59 Eden `cfpclive4_check` PASS 01:21 |
| sfheap5 core | **Already live before integ59** (applied 2026-12-28 19:30–19:31) | All 10 sources md5 == `sfheap5-integrate_work/src` patched (pristine bases differ); destination objects in `boot/obj` + `link/scaleform_glue.o` + `data_work9/obj/*.sfheapabi.o` recompiled 19:31 with `[sf2]` strings (4/6/5/3/3/4/6/7/3 vs pristine 0); `renderer_defsyms.txt:318` `FUN_1421229e0…=f4_sf_heap_init_real`; integ59 ELF nm `f4_sf_heap_init_real T == FUN_1421229e0` @0xcb740 |
| tesrefr guards | **Already live before integ59** (applied 2026-12-28 ~20:44) | `build.sh` [2h5/4] tesrefr block lines 499–536, repl 614–626, LINK 731–742; `tesrefr_guards.cpp b556803e…` == tesrefr-apply/integrate copies; `casimpl32_fix.S d89052ec…`, `hkref_guard.S 4c48a0d4…`, `patch_tesrefr_bytes.py fe83f376…` == integrate variant; `cf2_guards.cpp:103` HandleMgrLock ZERO; InitTES RETURNED logs in `data_work9/src/f4blk_140d30000_7_o2.cpp:319-321`; integ59 ELF `tesrefrg_log_capped` + tesrefr strings ×7 |
| doblasync-integrate CORE | **Already live before integ59** (applied 2026-12-28 21:00) | `build.sh` [2c-dobla/4] lines 193–195, LINK 694–695, defsym 768–772; 3 files md5 == `doblasync2_work/src` (`605659bd…/b0ef062c…/940d1c30…`); integ59 ELF `doblasync_fake_player/probe_active` B symbols. `boot_entry` probe hook intentionally NOT in live (`grep doblasync_probe boot_entry.cpp` = 0; doblasync2 REPORT §2/§5 variant-only, "not recommended for HW") — **not added** |
| audio-voices apply2 | Live **after** integ59 pack (2026-12-29 01:23:49); already in current live | `audio_shim.cpp` md5 `810651d2…` == `audio-voices_work/src/audio_shim.cpp`; pre-apply backup `8ca687f3…` differs; integ59 ELF probe-PASS strings = 0 vs live/variant = 1; `build.sh` [2c3e2-audio/4] lines 215–216; Eden `audio-voices-apply2` PASS 01:30 with probe PASS lines. **First NSP containing it = integ60** |
| menu-input-live-wire | Live **after** integ59 pack (2026-12-29 01:31:54–01:32:25); already in current live | `menu_input_poll.cpp f33c5a3b…` == variant except synth default 0 (live, HW-safe) vs 1 (variant); `isvc_steps_bridge.cpp 5db32d8d…` == variant (poll hook); `build.sh` [2c-menuinput/4] lines 198–200 + repl `f2.msgloop.o` + LINK `menu_input_poll.o` == `menuinput_live_wire/live_apply.diff`; integ59 ELF menu strings = 0 vs variant `f4_menu_input_poll T`; Eden `menuinput_live1` PASS 01:36 synth=0. **First NSP containing it = integ60** (synth=1 variant default NOT used) |

**Added to variant: nothing.** Variant-only items deliberately excluded: doblasync `boot_entry` probe
hook, menu synth default=1, sfheap5 forcing chain (unreviewed, per sfheap5-integrate REPORT).

### Live moved mid-task (warning for coordinator)

- 02:19:38 live `build.sh` changed `762510c5… -> 6434d5f5…` adding a `getmoviefilename_guard`
  compile/LINK/`-Wl,--wrap=FUN_1421110a0` — but `getmoviefilename_guard.cpp` did not exist in live
  link dir (temporarily unbuildable). By final check it was reverted: live `build.sh` md5 is again
  `762510c5…` == integ60 snapshot (all other audited sources likewise unchanged,
  `evidence/live_final.sha256`). Integ60 is therefore also verbatim current live at finish time.
- Live `link/f4boot.nro` was overwritten 02:15 by a concurrent variant build following a symlink
  in that agent's workdir (its log is in live `link/link.log`). Integ60 ignored live outputs and
  was built from snapshot sources/objects only. Coordinator may want to rebuild live outputs.

## Build (isolated real copy)

- Copy: `rsync -aL build-local/boot/link/ -> link_copy/` excluding `f4boot.elf/.nro/link.log/log`
  (regenerated; also avoids the overwritten live NRO above). `find link_copy -type l` = 0.
  Copied `build.sh/audio_shim.cpp/menu_input_poll.cpp` md5 == live snapshot (verified pre-build).
- Command: `flock … systemd-run … --unit=integ60prep-build1-<ts> … -- bash
  build-local/integ60prep_work/link_copy/build.sh --link-only` -> rc=0, `BUILD OK`, NRO0 `20 00 00 14`.
  Log: `evidence/build_integ60_1.log` (+ copy-internal `link_copy/link.log`).
- nm wiring (`evidence/nm_integ60_wiring.txt`): `f4_sf_heap_init_real T 0xccc60 == FUN_1421229e0`,
  `f4_menu_input_poll T 0xd20b8` (+`padUpdate`, `f4_menu_input_held64` B),
  `doblasync_fake_player/probe_active` B, `tesrefrg_log_capped t`,
  audio probe-PASS string ×1, cfpc strings ×11.

## Eden evidence (`integ60prep1`)

`flock … bash tools-local/eden_preflight.sh --name integ60prep1 --secs 90 --full-init 1
--all-ctors 1 build-local/integ60prep_work/out_integ60/f4boot_integ60prep1.nro` (isolated copy).

- Result (`evidence/integ60prep1.result.json`, runs dir `/tmp/opencode/eden_preflight/runs/integ60prep1.*`):
  `ok=true`, 13/13 markers (M1, M2, M3, M3a–M3g, M4, M5, M6 rc=0), `exception_count=0`, `missing=[]`,
  `app_clean_exit=true`, `eden_rc=124` (timeout kill after clean return, as usual).
- Boot lines (`evidence/integ60prep1_boot_lines.txt`): `[sf2] System::Init: real path enter` …
  `SysAllocWrapper ctor: GetInfo returned` … HeapRoot chain; `[audio-voice] probe PASS
  create->submit(q=1)->start->consume(cbEnd=1,played=480)->stop/flush(q=0)->destroy`;
  `[menu-input] pad init (libnx hid, No1+Handheld) synth=0` + poll#1–6 (held/down/up=0 in Eden,
  `pad` connected flag as in menuinput_live1); tesrefr ×11 lines; doblasync 0 runtime lines
  (expected: CORE guards linked, probe hook not shipped, body not reached headless).

## Pack

- `elf2nso` (devkitPro tools) from variant ELF -> stage `exefs/main` (58,829,507 B);
  `exefs/main.npdm` copied from integ59 stage (md5 `75d48166…`); unique stage dirs under
  `/tmp/opencode/integ60_nsp_stage/`. ExeFS listing = `main`, `main.npdm` only.
- Control: variant-generated `f4boot.nacp` (`Fallout 4 Boot`/`diamondnx` per build.sh nacptool;
  integ59 stage nacp said `Fallout 4 Switch Port` — cosmetic only) + integ59 icon
  (`icon_AmericanEnglish.dat` md5 `d7131d06…`).
- hacbrewpack (v3.05, `local/tools/hacbrewpack/hacbrewpack -k local/prod_sanitized.keys
  --titleid 0x0100000000ff4000 --keygeneration 1 --nologo --noromfs …`):
  attempt1 (no romfs arg) rc=1 Section-1 crash; attempt2 (empty `--romfsdir`) rc=0 but
  `RomFS Section: Yes`; **attempt3 `--noromfs` rc=0, `RomFS Section: No`** = final
  (log `evidence/nsp60_pack3.txt`). Installed to `…/nsp/fo4_integ60.nsp`, sha256 above
  (`evidence/nsp60.sha256`).

## HW steps (owner, when Switch returns)

1. Install `fo4_integ60.nsp` (title `0100000000ff4000`) as with integ59.
2. Expect M6 rc=0 as integ59, plus on HW: `[menu-input] pad init … synth=0` and poll lines on the
   menu advance path (real pad now polled; A=Enter/B=Esc/etc. mapping logged — note poll snapshot
   is not yet consumed by AdvanceMovie/GFx queue, see menu-input REPORT), `[audio-voice] probe PASS`,
   `[sf2]` HeapRoot chain, tesrefr InitTES RETURNED, cfpc guard behavior as integ59.
3. Menu synth stays OFF on HW by default (SD flag `sdmc:/switch/f4data/f4boot_menu_input_synth_a`
   enables one synthetic A/Enter down/up in Eden-style testing only).
4. If HW regresses vs integ59, delta vs integ59 NSP is exactly: audio-voices apply2 + menu-input
   live-wire (both Eden PASS individually on live lineage: `audio-voices-apply2` 01:30,
   `menuinput_live1` 01:36, and jointly here `integ60prep1`).

## Artifacts / cleanup

- `evidence/`: `live_before.sha256`, `live_after.sha256`, `live_final.sha256`, `audit_notes.txt`,
  `build_integ60_1.log/.sha256`, `nm_integ60_wiring.txt`, `eden_integ60prep1.log`,
  `integ60prep1.result.json`, `integ60prep1_boot_lines.txt`, `nsp60_pack.txt` (fail),
  `nsp60_pack2.txt` (empty-romfs), `nsp60_pack3.txt` (final), `nsp60.sha256`.
- `link_copy/` real copy (build outputs `f4boot.elf/.nro` deleted after packing per rules;
  `find -name '*.elf' -o -name '*.nro'` in workdir = 0). Eden copy NRO also deleted.
- NSP stage remains at `/tmp/opencode/integ60_nsp_stage/` (exe `main` = NSO of variant ELF).
- This report: `build-local/integ60prep_work/REPORT.md` + `/tmp/opencode/integ60prep_report.md`.
