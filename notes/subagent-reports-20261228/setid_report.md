# TESForm::SetID null-safe patch (Eden-first, no Switch contact)

## Scope / safety
- Work dir: `build-local/setid_work/` (copies only). **No edits to `build-local/boot/link/` live, no edits to `f4_decomp/` or `megaton/`.**
- Heavy cmds run via `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> ...` (later runs used updated limits: `-p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600%`).
- Eden logs >50MB: none found (cleaned before runs).
- **Accidental live overwrite (restored):** the variant_build symlink-farm included `f4boot.nro -> ../../boot/link/f4boot.nro`; `build.sh`'s `elf2nro` followed the symlink and overwrote `build-local/boot/link/f4boot.nro` (live). I immediately saved the built NRO as `build-local/setid_work/variant_build/f4boot.setid*.nro`, restored the symlink, and regenerated `build-local/boot/link/f4boot.nro` from the existing live `build-local/boot/link/f4boot.elf` via `elf2nro`. No live ELF was touched. **Variant recipe must NOT symlink `f4boot.nro` (or must delete it before build).**

## 1) Disassembly / root cause (confirmed)

Defining symbol (only definition): `_ZN13f4m_14010f0107TESForm5SetIDEj` (weak COMDAT, `W`) in `build-local/boot/obj/f4blk_140100000_f_f4.o` (section `.text._ZN13f4m_14010f0107TESForm5SetIDEj`).

`objdump -dr --disassemble=_ZN13f4m_14010f0107TESForm5SetIDEj` (original):
```
  stp  x29, x30, [sp, #-32]!
  mov  x29, sp
  str  x0, [sp, #24]          ; this
  str  w1, [sp, #20]          ; formID
  ldr  x0, [sp, #24]
  bl   TESForm::dispatch()    ; returns *this (vptr)  [R_AARCH64_CALL26]
  ldr  x3, [x0, #520]         ; vtable slot +0x208
  mov  w2, #0x1
  ldr  w1, [sp, #20]
  ldr  x0, [sp, #24]
  blr  x3                     ; <-- PC=0 when slot is null
  nop
  ldp  x29, x30, [sp], #32
  ret
```
`TESForm::dispatch()` (`_ZN13f4m_14010f0107TESForm8dispatchEv`, same object) just returns `*this` (loads `[x0]`, ret). So the vcall base is the object vptr; null slot => PC=0.

This confirms the compilefiles_work finding: crash at SetID was a null vtable slot read, not a missing relocation in this function. The previous `compilefiles_work/setid_nullsafe.s` was ineffective because callsites use direct `bl` to the COMDAT body (and its shape was also not the same as the real dispatch pattern).

## 2) Binary patch (copy of defining object)

Files:
- Original copy: `build-local/setid_work/f4blk_140100000_f_f4.orig.o` (byte-copy of `build-local/boot/obj/f4blk_140100000_f_f4.o`)
- Patched: `build-local/setid_work/f4blk_140100000_f_f4.setidnull.o`
- Script (reproducible): `build-local/setid_work/patch_setid_nullsafe.py`

Patch rule (per site): for the exact tail pattern `blr xN; nop; ldp x29,x30,[sp],#32; ret` in that object, replace with `cbz xN, .+8; blr xN; ldp; ret` (2 insns, net 0 size, position-independent, no relocation/size change). Effect: early return when the vcall target/slot is null (skips the vcall semantics for broken/stubbed default-form objects).

Sites patched (5, by script):
- `0x3a14 reg=x3` — `TESForm::SetID` slot `+0x208` (`ldr x3,[x0,#520]`), the reported ACTI 0x1B crash.
- `0x3a48 reg=x2` — `TESForm::SetEditorID` slot `+0x1d8` (`ldr x2,[x0,#472]`).
- `0x3a78 reg=x2` — `TESForm::Initialize`-shape slot `+0x148` (`ldr x2,[x0,#328]`, w1=0).
- `0x3ad4 reg=x2` — same-shape slot `+0x240` (`ldr x2,[x0,#576]`, direct vptr load).
- `0x3bbc reg=x1` — `Initializer::Initialize` (`ldr x1,...; cbz x1` guard) same null-call risk.

Verified (`objdump -dr --disassemble=...` on patched .o): SetID shows `cbz x3, 30 <...+0x30>; blr x3; ldp; ret` (correct). SetEditorID/Initialize similarly guarded.

Rationale for extending beyond SetID only: after SetID was null-safed, Eden progressed to the *next* method in the same object (`SetEditorID`) with the identical null-slot PC=0 (see below). Patching the same tail pattern in the same defining object is narrow/systematic and avoids whack-a-mole inside one object (no form-wide chasing).

## 3) Variant wiring (copy, based on CURRENT live)

Built in `build-local/setid_work/variant_build/` (symlink-farm from CURRENT `build-local/boot/link/`, then overlays; no live edits).

Overlays / wiring:
- `build.sh` = copy of current live `build-local/boot/link/build.sh` plus:
  - assemble/link `bgs_explosion_vtable.o` (compilefiles_work) before `boot_stubs.o`
  - obj_list replacement: `f4blk_140100000_f_f4.o` -> `build-local/setid_work/variant_build/f4blk_140100000_f_f4.setidnull.o` (this patch)
  - obj_list replacement: `f4blk_140110000_b_o2.o` -> `build-local/setid_work/variant_build/f4blk_140110000_b_o2.form14guard.o` (compilefiles_work form14 null guard)
- `boot_stubs.o` = symlink to `build-local/compilefiles_work/boot_stubs.cfpatch.o` (expanded vtables, as in compilefiles_work)
- `bgs_explosion_vtable.s/.o` = from compilefiles_work
- `data_work9/obj/f4blk_140d30000_7_o2.o` = compilefiles_work InitTES patched obj (real CompileFiles call, no `!form14` gate)
- `data_work9/obj/f4blk_140110000_b_o2.o` = form14guard copy

Build command (heavy): `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=setid-build8-* -p MemoryHigh=11G -p MemoryMax=13G -p MemorySwapMax=4G -p CPUQuota=600% bash -lc '... bash build-local/setid_work/variant_build/build.sh --link-only ...'` (link rc=0).

Artifacts:
- ELF: `build-local/setid_work/variant_build/f4boot.elf` (398M)
- NRO (saved): `build-local/setid_work/variant_build/f4boot.setid2.nro` (208M) — used for Eden run below.

## 4) Eden evidence

### 4a) cf_setid_real (after SetID-only patch, 5 sites not yet extended) — progressed past SetID, crashed in SetEditorID
- Run: `/tmp/opencode/eden_preflight/runs/cf_setid_real.*` (result.json: ok=false, `eden_timeout`? no — it crashed; exception_count=1)
- Boot log tail evidence:
  - `[IGDT] InitTES CompileFiles pre: handler=8bf8c210 tes=8d1480d0 player=0 form14=0`
  - `[IGDT] InitTES FUN_140116c20 calling (real, form14 may be null)`
  - `[pal-core] stub __RTDynamicCast`
- Exception: `Cannot execute instruction at unmapped address 0x00000000000000` (PC=0). Backtrace: `R00=000000213CE4AFF0 R01=000000008852C5C8 R02=0000000000000000 R03=0000000000000000 ... R30=0000000080641D74` / module offset `0x27AD74`.
- Mapping: `0x27AD74` is inside `TESForm::SetEditorID` (ELF VA 0x27ad4c) at the `nop` after `blr x2` for slot `+0x1d8` (`ldr x2,[x0,#472]; blr x2`). This is the same null-vtable-slot disease, next method after SetID.

### 4b) cf_setid_real2 (all 5 same-object vcall sites patched) — NO PC=0, CompileFiles entered real, but HUNG (no return)
- Run: `/tmp/opencode/eden_preflight/runs/cf_setid_real2.*`
- result.json: `ok=false`, `missing_markers=["M3f","M3g","M4 init returned 0x01 (OK)","M5 loop done (100)","M6 WinMain returned rc=0"]`, `present_markers` through M3e, `exception_count=0`, `exceptions=[]`, `last_marker=[M3e]...`, `eden_timeout=true`, `eden_rc=124`, `app_clean_exit=false`, `app_hung=true`.
- Boot log (tail, lines 1304-1326): same InitTES/CompileFiles preamble as before, then:
  - `[IGDT] InitTES FUN_140116c20 calling (real, form14 may be null)`
  - `[pal-core] stub __RTDynamicCast`
  - (log ends there; no `FUN_140116c20 (real, returned)`, no `InitTES EXIT`)
- Interpretation: the TESForm null-slot PC=0 crashes (SetID/SetEditorID/...) are fixed; `FUN_140116c20` (CompileFiles) is entered for real but does not return within 120s (hang). No Eden exceptions/fatal. **PASS 13/13 NOT achieved; "returned real" NOT achieved.**

## 5) Exact live diff (to apply to live; I did NOT apply)

1. **Defobj patch (required):** apply `build-local/setid_work/patch_setid_nullsafe.py` to `build-local/boot/obj/f4blk_140100000_f_f4.o` (or to a copy used by link). Safer to copy to work/link override and point obj_list at it:
   - `python3 build-local/setid_work/patch_setid_nullsafe.py build-local/boot/obj/f4blk_140100000_f_f4.o <dest>/f4blk_140100000_f_f4.setidnull.o`
   - in `build-local/boot/link/build.sh` obj_list repl add: `'f4blk_140100000_f_f4.o': '<dest>/f4blk_140100000_f_f4.setidnull.o'`.
2. **CompileFiles wiring (from compilefiles_work, already proven to enter real):**
   - `boot_stubs.o` -> expanded-vtable version (`build-local/compilefiles_work/boot_stubs.cfpatch.o`) (or regenerate).
   - add `build-local/compilefiles_work/bgs_explosion_vtable.s` (assemble+link before boot_stubs).
   - InitTES: apply `build-local/compilefiles_work/inittes_compilefiles.patch` to `build-local/boot/link/data_work9/src/f4blk_140d30000_7_o2.cpp` and recompile to `data_work9/obj/f4blk_140d30000_7_o2.o`.
   - form14 guard: use `build-local/compilefiles_work/f4blk_140110000_b_o2.form14guard.o` for `f4blk_140110000_b_o2.o` (obj_list repl).
3. **Do NOT** symlink `f4boot.nro` inside a variant build dir pointing at live; `elf2nro` follows it and overwrites live.

## 6) HW steps (after Eden confirms on exact live NRO)

- Build live link with the above diff; confirm `link rc=0`.
- Copy `build-local/boot/link/f4boot.nro` -> `local/.../HDBACKUP/boot/f4boot.nro` and `link/f4boot.elf` -> `boot/f4boot.elf` per note 27 (preflight follows HDBACKUP symlink). **No Switch contact in this task; install NSP only after Eden confirms on exact live NRO.**
- HW verify: boot.log contains `FUN_140116c20 calling (real, form14 may be null)` and eventually `(real, returned)` / `InitTES EXIT`; no PC=0 / no unmapped 0x0.
- Keep flags `vk_init_eager`+`job_threads_coop` NO SD; do NOT set `f4boot_loop_n` high.

## 7) Rollback

- Restore original `build-local/boot/obj/f4blk_140100000_f_f4.o` reference in obj_list (remove repl) and/or remove patched defobj.
- Restore original `boot_stubs.o`, remove `bgs_explosion_vtable.o` link line.
- Revert InitTES source hunk and recompile InitTES obj.
- Restore original `f4blk_140110000_b_o2.o` mapping.
- Rebuild. (All originals untouched; only copies/overlays were used.)

## 8) Files in this workdir

- `patch_setid_nullsafe.py` — binary patcher (the deliverable script)
- `f4blk_140100000_f_f4.orig.o` — original defobj copy
- `f4blk_140100000_f_f4.setidnull.o` — patched defobj copy
- `variant_build/` — symlink-farm variant build (based on current live) + overlays
- `variant_build/f4boot.setid2.nro` — built NRO used for Eden cf_setid_real2
- `variant_build/build.sh` — modified copy of live build.sh (obj_list repl + bgs_explosion_vtable)
- `build7.log`, `build8.log` — build logs

## Status summary

- **SetID/SetEditorID null-vcall PC=0 crash: FIXED** (Eden-confirmed progression).
- **CompileFiles entered real: CONFIRMED** (`FUN_140116c20 calling (real, form14 may be null)` in boot log).
- **CompileFiles returned real / InitTES EXIT / PASS 13/13: NOT achieved.** Current blocker is a hang inside CompileFiles after `__RTDynamicCast` (no exception, eden timeout 120s, app_hung=true).
