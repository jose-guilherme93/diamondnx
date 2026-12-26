#!/usr/bin/env python3
"""Stage a Fallout 4 Data subset to Switch sdmc:/switch/f4data/Data.

Targets:
  - local SD / mounted path: --target /media/$USER/SDCARD   (writes to <target>/switch/f4data/Data)
  - explicit Data dir:       --data-target /path/to/Data   (writes directly there)
  - DBI MTP mount:           --mtp-root /run/user/1000/gvfs/mtp:host=...  (uses <mtp-root>/5: SD Card/switch/f4data/Data)

Safety:
  - dry-run by default (prints plan + sizes); pass --copy to actually copy.
  - never copies the full 36GB unless --mode full AND --copy AND --confirm-full.
  - case-collision checks (exFAT/FAT32 are case-insensitive).
  - size/exists verification after copy.

Examples:
  python3 stage_fo4_sd.py --list
  python3 stage_fo4_sd.py --mode minimal --source /home/joseti/HDBACKUP/Fallout4_Linux/game_info/data/Data
  python3 stage_fo4_sd.py --mode minimal --source ... --data-target /mnt/sd/switch/f4data/Data --copy
  python3 stage_fo4_sd.py --mode ui-crash --source ... --target /run/media/joseti/SWITCHSD --copy
"""
from __future__ import annotations

import argparse
import fnmatch
import os
import shutil
import sys
from pathlib import Path

DEFAULT_SOURCE = Path("/home/joseti/HDBACKUP/Fallout4_Linux/game_info/data/Data")
EDEN_SYMLINK = Path.home() / ".local/share/eden/sdmc/switch/f4data/Data"

# Modes are ordered file lists (relative to Data root). Names are case-sensitive as on source.
MINIMAL = [
    "Fallout4.esm",
    "Fallout4 - Startup.ba2",
    "Fallout4 - Interface.ba2",
    "Fallout4 - Shaders.ba2",
    "Fallout4 - Misc.ba2",
]

# Minimal set aimed at reaching InitGameDataThread / Scaleform GFx UI crash.
UI_CRASH = MINIMAL + [
    "Fallout4 - Animations.ba2",
    "Fallout4 - Materials.ba2",
    "Fallout4 - Nvflex.ba2",
]

# Broader boot (still excludes 2.5G Voices, 1.5G Sounds, 11G+ Textures, 5G Video, DLCs).
BOOT_NO_TEXTURES = UI_CRASH + [
    "Fallout4 - Meshes.ba2",
    "Fallout4 - MeshesExtra.ba2",
    "Fallout4 - Geometry.csg",
]

MODES = {
    "minimal": MINIMAL,
    "ui-crash": UI_CRASH,
    "boot-no-textures": BOOT_NO_TEXTURES,
    "full": None,  # sentinel: all files/dirs
}

EXPLICIT_GROUPS = {
    "esm": ["*.esm", "*.esl"],
    "startup": ["Fallout4 - Startup.ba2"],
    "interface": ["Fallout4 - Interface.ba2", "Interface/*"],
    "shaders": ["Fallout4 - Shaders.ba2"],
    "base-ba2": ["Fallout4 - *.ba2"],
    "dlc": ["DLCCoast*", "DLCNukaWorld*", "DLCRobot*", "DLCworkshop*", "DLCUltraHighResolution*"],
    "cc": ["cc*.ba2", "cc*.esl", "cc*.esm"],
    "video": ["Video/*"],
}


def human(n: int) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024 or unit == "TB":
            return f"{n:.1f} {unit}" if unit != "B" else f"{n} B"
        n /= 1024  # type: ignore[assignment]
    return f"{n:.1f} TB"


def gather_source(source: Path) -> list[Path]:
    files: list[Path] = []
    for root, dirs, filenames in os.walk(source):
        dirs.sort()
        filenames.sort()
        for fn in filenames:
            files.append(Path(root) / fn)
    return files


def rel(p: Path, source: Path) -> str:
    return str(p.relative_to(source))


def resolve_mode(mode: str, source: Path, includes: list[str]) -> list[Path]:
    if includes:
        all_files = gather_source(source)
        selected: list[Path] = []
        seen: set[Path] = set()
        for pat in includes:
            # allow bare filename or glob relative to source
            matches = [p for p in all_files if fnmatch.fnmatch(rel(p, source), pat) or fnmatch.fnmatch(p.name, pat)]
            if not matches:
                # try direct path
                direct = source / pat
                if direct.exists() and direct.is_file():
                    matches = [direct]
                elif direct.exists() and direct.is_dir():
                    matches = [p for p in all_files if str(p).startswith(str(direct) + os.sep)]
            for m in matches:
                if m not in seen:
                    seen.add(m)
                    selected.append(m)
        return selected

    spec = MODES[mode]
    all_files = gather_source(source)
    if spec is None:
        return all_files
    out: list[Path] = []
    missing: list[str] = []
    for name in spec:
        p = source / name
        if p.is_file():
            out.append(p)
        elif p.is_dir():
            for f in gather_source(p):
                out.append(f)
        else:
            missing.append(name)
    if missing:
        print(f"WARN: missing from source: {missing}", file=sys.stderr)
    return out


def case_collisions(files: list[Path], source: Path) -> list[tuple[str, str]]:
    seen: dict[str, str] = {}
    bad: list[tuple[str, str]] = []
    for p in files:
        r = rel(p, source)
        k = r.lower()
        if k in seen and seen[k] != r:
            bad.append((seen[k], r))
        else:
            seen[k] = r
    return bad


def detect_mtp_root() -> Path | None:
    uid = os.getuid()
    gvfs = Path(f"/run/user/{uid}/gvfs")
    if gvfs.exists():
        for p in sorted(gvfs.iterdir()):
            if p.name.startswith("mtp:"):
                # DBI usually exposes "5: SD Card" / "1: External SD Card"
                for child in p.iterdir():
                    name = child.name.lower()
                    if "sd" in name:
                        return child
                return p
    # common manual mount
    for cand in [Path("/mnt/mtp"), Path("/media/mtp")]:
        if cand.exists():
            return cand
    return None


def resolve_data_target(args: argparse.Namespace) -> Path | None:
    if args.data_target:
        return Path(args.data_target)
    if args.target:
        return Path(args.target) / "switch" / "f4data" / "Data"
    if args.mtp_root:
        root = Path(args.mtp_root)
        # if user passed the gvfs mtp root, try to find SD card inside
        if root.name.startswith("mtp:") or any("sd" in c.name.lower() for c in root.iterdir() if c.is_dir()):
            for child in root.iterdir():
                if child.is_dir() and "sd" in child.name.lower():
                    return child / "switch" / "f4data" / "Data"
        return root / "switch" / "f4data" / "Data"
    if args.mtp:
        root = detect_mtp_root()
        if root is None:
            print("ERROR: --mtp requested but no MTP mount found. Mount DBI MTP first or pass --mtp-root.", file=sys.stderr)
            return None
        print(f"Detected MTP root: {root}")
        return root / "switch" / "f4data" / "Data"
    return None

def print_plan(files: list[Path], source: Path, data_target: Path | None, mode: str) -> int:
    total = 0
    print(f"Mode: {mode}")
    print(f"Source: {source}")
    print(f"Target Data dir: {data_target or '(dry-run / no target)'}")
    print(f"Files: {len(files)}")
    print()
    # group by top-level name
    rows = []
    for p in files:
        s = p.stat().st_size
        total += s
        rows.append((s, rel(p, source)))
    rows.sort(key=lambda x: (-x[0], x[1]))
    for s, name in rows[:60]:
        print(f"  {human(s):>10}  {name}")
    if len(rows) > 60:
        rest = sum(s for s, _ in rows[60:])
        print(f"  ... {len(rows)-60} more files ({human(rest)})")
    print()
    print(f"TOTAL: {human(total)} ({total} bytes)")
    return total


def do_copy(files: list[Path], source: Path, data_target: Path, *, verify: bool = True) -> tuple[int, int]:
    copied = 0
    skipped = 0
    for p in files:
        r = rel(p, source)
        dst = data_target / r
        dst.parent.mkdir(parents=True, exist_ok=True)
        src_size = p.stat().st_size
        if dst.exists() and dst.stat().st_size == src_size:
            skipped += 1
            print(f"SKIP (same size): {r}")
            continue
        tmp = dst.with_suffix(dst.suffix + ".tmp")
        print(f"COPY {human(src_size):>10}  {r}")
        shutil.copy2(p, tmp)
        os.replace(tmp, dst)
        if verify:
            ds = dst.stat().st_size
            if ds != src_size:
                raise RuntimeError(f"size mismatch after copy: {r}: src={src_size} dst={ds}")
        copied += 1
    return copied, skipped


def list_modes(source: Path) -> None:
    print(f"Source: {source}")
    exists = source.exists()
    print(f"Exists: {exists}")
    if exists and source.is_symlink():
        print(f"Symlink -> {os.readlink(source)}")
    print()
    if not exists:
        return
    all_files = gather_source(source)
    total = sum(p.stat().st_size for p in all_files)
    print(f"All Data files: {len(all_files)}  total={human(total)}")
    # key archives
    print("\nKey archives:")
    keys = [
        "Fallout4.esm",
        "Fallout4 - Startup.ba2",
        "Fallout4 - Interface.ba2",
        "Fallout4 - Shaders.ba2",
        "Fallout4 - Misc.ba2",
        "Fallout4 - Animations.ba2",
        "Fallout4 - Materials.ba2",
        "Fallout4 - Nvflex.ba2",
        "Fallout4 - Meshes.ba2",
        "Fallout4 - MeshesExtra.ba2",
        "Fallout4 - Geometry.csg",
        "Fallout4 - Sounds.ba2",
        "Fallout4 - Voices.ba2",
    ]
    for k in keys:
        p = source / k
        if p.exists():
            print(f"  {human(p.stat().st_size):>10}  {k}")
        else:
            print(f"  {'MISSING':>10}  {k}")
    # textures
    tex = sorted(source.glob("Fallout4 - Textures*.ba2"))
    if tex:
        ttotal = sum(p.stat().st_size for p in tex)
        print(f"  {human(ttotal):>10}  Fallout4 - Textures*.ba2 ({len(tex)} files)")
    for d in ["Video", "Interface", "Strings"]:
        dp = source / d
        if dp.exists():
            if dp.is_dir():
                sz = sum(p.stat().st_size for p in gather_source(dp))
                print(f"  {human(sz):>10}  {d}/ (dir)")
            else:
                print(f"  {human(dp.stat().st_size()):>10}  {d}")
    print("\nModes:")
    for name, spec in MODES.items():
        if spec is None:
            print(f"  {name:20s}  ALL files ({human(total)})")
        else:
            files = resolve_mode(name, source, [])
            sz = sum(p.stat().st_size for p in files)
            miss = [n for n in spec if not (source / n).exists()]
            miss_s = f"  MISSING={miss}" if miss else ""
            print(f"  {name:20s}  {len(files)} files  {human(sz)}{miss_s}")
    print("\nRecommended minimal test subset (ui-crash / InitGameDataThread+Scaleform):")
    print("  Fallout4.esm + Startup + Interface + Shaders + Misc + Animations + Materials + Nvflex")
    print("  Rationale: covers master ESM, startup archives, Scaleform/UI, shaders/materials;")
    print("  excludes Voices/Sounds/Textures/Meshes/Video/DLC (saves ~29GB).")
    print("  If crash needs mesh/material data, use boot-no-textures (+Meshes +MeshesExtra +Geometry.csg).")


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--source", type=Path, default=DEFAULT_SOURCE, help="Source Data dir")
    ap.add_argument("--mode", choices=sorted(MODES.keys()), default="minimal", help="Subset mode")
    ap.add_argument("--include", action="append", default=[], help="Extra glob/name relative to Data (repeatable); overrides mode when used alone with --mode custom? Use --mode minimal --include ... to add")
    ap.add_argument("--list", action="store_true", help="List sizes/modes and exit")
    ap.add_argument("--target", type=Path, help="SD card root/mount (writes to <target>/switch/f4data/Data)")
    ap.add_argument("--data-target", type=Path, help="Exact destination Data dir")
    ap.add_argument("--mtp-root", type=Path, help="DBI MTP mount root (auto-picks SD card child)")
    ap.add_argument("--mtp", action="store_true", help="Auto-detect DBI MTP mount under /run/user/$UID/gvfs")
    ap.add_argument("--copy", action="store_true", help="Actually copy (default is dry-run/plan only)")
    ap.add_argument("--confirm-full", action="store_true", help="Required with --mode full --copy")
    ap.add_argument("--verify", action="store_true", default=True, help="Verify size after copy (default on)")
    ap.add_argument("--no-verify", dest="verify", action="store_false")
    args = ap.parse_args(argv)

    source = args.source
    if args.list:
        list_modes(source)
        return 0

    if not source.exists():
        print(f"ERROR: source Data dir not found: {source}", file=sys.stderr)
        print(f"  Also checked Eden symlink: {EDEN_SYMLINK} -> {os.readlink(EDEN_SYMLINK) if EDEN_SYMLINK.is_symlink() else 'n/a'}", file=sys.stderr)
        return 2

    files = resolve_mode(args.mode, source, args.include)
    if not files:
        print("ERROR: no files selected", file=sys.stderr)
        return 2

    bad = case_collisions(files, source)
    if bad:
        print("ERROR: case collisions (unsafe on exFAT/FAT32):", file=sys.stderr)
        for a, b in bad:
            print(f"  {a}  <->  {b}", file=sys.stderr)
        return 2

    data_target = resolve_data_target(args)
    total = print_plan(files, source, data_target, args.mode)

    if args.mode == "full" and args.copy and not args.confirm_full:
        print("\nREFUSED: --mode full --copy requires --confirm-full (huge transfer).", file=sys.stderr)
        return 2

    if not args.copy:
        print("\nDry-run only. Pass --copy with --target/--data-target/--mtp to copy.")
        return 0

    if data_target is None:
        print("ERROR: --copy requires --target, --data-target, --mtp-root, or --mtp.", file=sys.stderr)
        return 2

    # Safety: warn on very large copies
    if total > 8 * 1024**3:
        print(f"\nWARNING: planned copy is {human(total)} (>8GB).", file=sys.stderr)
        if not args.confirm_full:
            print("REFUSED: pass --confirm-full for copies > 8GB.", file=sys.stderr)
            return 2

    print(f"\nCopying to: {data_target}")
    data_target.mkdir(parents=True, exist_ok=True)
    copied, skipped = do_copy(files, source, data_target, verify=args.verify)
    print(f"\nDone. copied={copied} skipped={skipped} total_planned={len(files)} bytes={total}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
