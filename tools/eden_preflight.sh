#!/usr/bin/env bash
# Deterministic Eden preflight/regression harness for f4boot NROs.
# - isolates sdmc state per run (HOME/XDG redirect + per-run sdmc/log)
# - runs under systemd-run memory/CPU limits
# - parses boot.log + eden_log for strict marker/exception assertions
# - can build/run unskip variants via /tmp/opencode/eden_full_triage/build_variant.sh
#
# Does NOT modify build-local/boot/, build.sh, f4_decomp/, megaton/.
set -euo pipefail

ROOT="/home/joseti/Projects/diamondnx"
REAL_EDEN_HOME="${REAL_EDEN_HOME:-$HOME/.local/share/eden}"
REAL_EDEN_CONFIG="${REAL_EDEN_CONFIG:-$HOME/.config/eden}"
EDEN_CLI="$ROOT/tools-local/emulators/eden/nightly/AppDir/bin/eden-cli"
TRIAGE_BUILD="/tmp/opencode/eden_full_triage/build_variant.sh"

usage() {
  cat <<'USAGE'
Usage: eden_preflight.sh [options] [NRO]

Options:
  --nro PATH             NRO to run (default: build-local/boot/f4boot.nro)
  --name NAME            Run name (default: auto timestamp)
  --secs N               Timeout seconds (default: 25)
  --full-init 0|1        Set f4boot_full_init flag (default: 1)
  --all-ctors 0|1        Set f4boot_all_ctors flag (default: 1)
  --unskip CSV           Build variant with these skips disabled (uses build_variant.sh)
  --full-init-force 0|1  Build variant with FULL_INIT_FORCE (default: 0)
  --variant NAME         Variant name when building
  --profile baseline|strict  Marker assertion profile (default: baseline)
  --no-isolate           Use real sdmc with flock+snapshot/restore (not concurrent-safe across non-harness runs)
  --keep-home            Keep isolated HOME after run (printed in output)
  --outdir DIR           Output dir (default: /tmp/opencode/eden_preflight/runs)
  --matrix               Run default regression matrix (baseline + selected variants)
  --list-variants        List available built triage variants
  -h, --help             Show this help

Env:
  REAL_EDEN_HOME   Real Eden data dir (default: ~/.local/share/eden)
  REAL_EDEN_CONFIG Real Eden config dir (default: ~/.config/eden)

Examples:
  tools-local/eden_preflight.sh
  tools-local/eden_preflight.sh --name myrun --secs 30 build-local/boot/f4boot.nro
  tools-local/eden_preflight.sh --unskip scene_graph --name sg_variant
  tools-local/eden_preflight.sh --matrix
USAGE
}

die() { echo "ERROR: $*" >&2; exit 2; }
log() { echo "[preflight] $*"; }

NRO="$ROOT/build-local/boot/f4boot.nro"
NAME=""
SECS=25
FULL_INIT=1
ALL_CTORS=1
UNSKIP=""
FULL_INIT_FORCE=0
VARIANT=""
PROFILE="baseline"
ISOLATE=1
KEEP_HOME=0
OUTDIR="/tmp/opencode/eden_preflight/runs"
MATRIX=0
LIST_VARIANTS=0

while [ $# -gt 0 ]; do
  case "$1" in
    --nro) NRO="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --secs) SECS="$2"; shift 2 ;;
    --full-init) FULL_INIT="$2"; shift 2 ;;
    --all-ctors) ALL_CTORS="$2"; shift 2 ;;
    --unskip) UNSKIP="$2"; shift 2 ;;
    --full-init-force) FULL_INIT_FORCE="$2"; shift 2 ;;
    --variant) VARIANT="$2"; shift 2 ;;
    --profile) PROFILE="$2"; shift 2 ;;
    --no-isolate) ISOLATE=0; shift ;;
    --keep-home) KEEP_HOME=1; shift ;;
    --outdir) OUTDIR="$2"; shift 2 ;;
    --matrix) MATRIX=1; shift ;;
    --list-variants) LIST_VARIANTS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) die "unknown option: $1" ;;
    *) NRO="$1"; shift ;;
  esac
done

if [ "$LIST_VARIANTS" -eq 1 ]; then
  echo "=== built triage variants ==="
  find /tmp/opencode/eden_full_triage/out -maxdepth 2 -name f4boot.nro -type f 2>/dev/null | sort || true
  exit 0
fi

[ -x "$EDEN_CLI" ] || die "eden-cli not found: $EDEN_CLI"
mkdir -p "$OUTDIR" /tmp/opencode

timestamp() { date +%Y%m%d-%H%M%S; }

# ---------- isolation ----------
make_isolated_home() {
  local tag="$1"
  local ihome="/tmp/opencode/eden_preflight_home/${tag}"
  rm -rf "$ihome"
  mkdir -p "$ihome/.config" "$ihome/.local/share/eden/log" "$ihome/.local/share/eden/sdmc/switch/f4data"

  # config: COPY real config (not symlink) and patch absolute paths so eden
  # uses our isolated sdmc/log/load. Symlinking would let eden rewrite the real
  # config and would not isolate sdmc_directory (which is stored as absolute path).
  if [ -d "$REAL_EDEN_CONFIG" ]; then
    cp -a "$REAL_EDEN_CONFIG" "$ihome/.config/eden"
    # Patch known absolute-path keys in sdl2-config.ini / qt-config.ini
    for cfg in "$ihome/.config/eden/sdl2-config.ini" "$ihome/.config/eden/qt-config.ini"; do
      [ -f "$cfg" ] || continue
      python3 - "$cfg" "$ihome/.local/share/eden" "$REAL_EDEN_HOME" <<'PYCFG' >&2
import sys, re, os
cfg, iso_eden, real_eden = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(cfg, errors='ignore').read()
# Replace any absolute path that points into the real eden home with the isolated one.
# This covers sdmc_directory, nand_directory, load_directory, dump_directory, etc.
s2 = s.replace(real_eden, iso_eden)
# Also handle paths without trailing content differences (already covered).
if s2 != s:
    open(cfg, 'w').write(s2)
    print(f'[preflight] patched config paths: {cfg}')
else:
    print(f'[preflight] config had no real-eden paths to patch: {cfg}')
PYCFG
    done
  fi

  # eden data: symlink everything except sdmc and log
  for x in "$REAL_EDEN_HOME"/* "$REAL_EDEN_HOME"/.[!.]* "$REAL_EDEN_HOME"/..?*; do
    [ -e "$x" ] || continue
    local base
    base="$(basename "$x")"
    case "$base" in
      sdmc|log) continue ;;
    esac
    ln -s "$x" "$ihome/.local/share/eden/$base"
  done

  # sdmc: isolate f4data boot.log/flags but preserve Data symlink and other files.
  # Symlink other sdmc top-level entries (Nintendo, .mesa etc.) so eden sees expected structure.
  local real_sdmc="$REAL_EDEN_HOME/sdmc"
  local iso_sdmc="$ihome/.local/share/eden/sdmc"
  if [ -d "$real_sdmc" ]; then
    for x in "$real_sdmc"/* "$real_sdmc"/.[!.]* "$real_sdmc"/..?*; do
      [ -e "$x" ] || continue
      local base
      base="$(basename "$x")"
      case "$base" in
        switch|FsAccessLog.txt) continue ;;
      esac
      ln -s "$x" "$iso_sdmc/$base"
    done
  fi
  mkdir -p "$iso_sdmc/switch"
  # Symlink other switch subdirs except f4data
  if [ -d "$real_sdmc/switch" ]; then
    for x in "$real_sdmc/switch"/* "$real_sdmc/switch"/.[!.]* "$real_sdmc/switch"/..?*; do
      [ -e "$x" ] || continue
      local base
      base="$(basename "$x")"
      [ "$base" = "f4data" ] && continue
      ln -s "$x" "$iso_sdmc/switch/$base"
    done
  fi

  local real_f4="$real_sdmc/switch/f4data"
  local iso_f4="$iso_sdmc/switch/f4data"
  mkdir -p "$iso_f4"
  if [ -d "$real_f4" ]; then
    for x in "$real_f4"/* "$real_f4"/.[!.]* "$real_f4"/..?*; do
      [ -e "$x" ] || continue
      local base
      base="$(basename "$x")"
      case "$base" in
        boot.log|boot.log.*|f4boot_full_init|f4boot_all_ctors|FsAccessLog.txt) continue ;;
      esac
      # preserve symlinks as symlinks (ln -s copies the link target path)
      ln -s "$x" "$iso_f4/$base"
    done
  fi

  echo "$ihome"
}

cleanup_isolated_home() {
  local ihome="$1"
  if [ "$KEEP_HOME" -eq 1 ]; then
    log "keeping isolated HOME: $ihome"
  else
    rm -rf "$ihome"
  fi
}

# ---------- no-isolate (fallback) lock+snapshot ----------
LOCKFILE="/tmp/opencode/eden_preflight.lock"
acquire_lock() {
  exec 9>"$LOCKFILE"
  flock -w 120 9 || die "could not acquire lock $LOCKFILE"
}
release_lock() { flock -u 9 2>/dev/null || true; }

snapshot_flags() {
  local sdmc="$1" snap="$2"
  mkdir -p "$snap"
  if [ -f "$sdmc/f4boot_full_init" ]; then echo 1 > "$snap/full_init"; else echo 0 > "$snap/full_init"; fi
  if [ -f "$sdmc/f4boot_all_ctors" ]; then echo 1 > "$snap/all_ctors"; else echo 0 > "$snap/all_ctors"; fi
  if [ -f "$sdmc/boot.log" ]; then cp -f "$sdmc/boot.log" "$snap/boot.log.bak"; fi
}
restore_flags() {
  local sdmc="$1" snap="$2"
  [ -d "$snap" ] || return 0
  if [ -f "$snap/full_init" ]; then
    if [ "$(cat "$snap/full_init")" = "1" ]; then echo -n > "$sdmc/f4boot_full_init"; else rm -f "$sdmc/f4boot_full_init"; fi
  fi
  if [ -f "$snap/all_ctors" ]; then
    if [ "$(cat "$snap/all_ctors")" = "1" ]; then echo -n > "$sdmc/f4boot_all_ctors"; else rm -f "$sdmc/f4boot_all_ctors"; fi
  fi
  # do NOT restore boot.log content (would destroy evidence); the snapshot is just a backup.
}

apply_flag() {
  local want="$1" file="$2"
  case "$want" in
    1) mkdir -p "$(dirname "$file")"; echo -n > "$file" ;;
    0) rm -f "$file" ;;
    keep) ;;
    *) die "bad flag value: $want (expected 0|1|keep)" ;;
  esac
}

# ---------- build variant ----------
maybe_build_variant() {
  if [ -z "$UNSKIP" ] && [ "$FULL_INIT_FORCE" = "0" ]; then
    return 0
  fi
  [ -x "$TRIAGE_BUILD" ] || die "build_variant.sh not found: $TRIAGE_BUILD"
  if [ -z "$VARIANT" ]; then
    VARIANT="unskip_$(echo "$UNSKIP" | tr ',' '_' | tr -cd 'a-zA-Z0-9_')"
    [ -z "$UNSKIP" ] && VARIANT="baseline_copy"
    [ "$FULL_INIT_FORCE" = "1" ] && VARIANT="${VARIANT}_fullinitforce"
  fi
  log "building variant '$VARIANT' (UNSKIP=$UNSKIP FULL_INIT_FORCE=$FULL_INIT_FORCE)"
  local blog="$OUTDIR/${VARIANT}.build.log"
  mkdir -p "$(dirname "$blog")"
  set +e
  env UNSKIP="$UNSKIP" FULL_INIT_FORCE="$FULL_INIT_FORCE" VARIANT="$VARIANT" \
    flock /tmp/opencode/eden_internal.lock systemd-run --user --scope --quiet --unit="f4pf-build-$$-$(date +%s)" \
    -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- \
    bash "$TRIAGE_BUILD" "$VARIANT" >"$blog" 2>&1
  local brc=$?
  set -e
  if [ $brc -ne 0 ]; then
    echo "BUILD FAILED (rc=$brc). See $blog" >&2
    tail -60 "$blog" >&2 || true
    return $brc
  fi
  NRO="/tmp/opencode/eden_full_triage/out/$VARIANT/f4boot.nro"
  [ -f "$NRO" ] || die "built NRO missing: $NRO"
  log "built variant NRO: $NRO"
}

# ---------- parse/assert ----------
parse_and_assert() {
  local capture="$1" bootlog="$2" edenlog="$3" name="$4" profile="$5" meta="$6"
  python3 - "$capture" "$bootlog" "$edenlog" "$name" "$profile" "$meta" <<'PY'
import sys, os, re, json

capture_path, bootlog_path, edenlog_path, name, profile, meta_path = sys.argv[1:7]

def read(path):
    try:
        with open(path, errors='ignore') as f:
            return f.read().replace('\x00', '')
    except Exception:
        return ''

def clean_ansi(s):
    return re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', s)

capture = clean_ansi(read(capture_path))
bootlog = clean_ansi(read(bootlog_path))
edenlog = clean_ansi(read(edenlog_path))

# Prefer the app boot.log (most authoritative for markers); fall back to capture.
# The capture also contains the boot.log section.
marker_source = bootlog if bootlog.strip() else capture
# Also search in capture for eden_log exceptions (capture includes eden_log tail).
combined = capture + "\n" + edenlog

def has(pattern, text=None):
    if text is None: text = marker_source
    return re.search(pattern, text, re.MULTILINE) is not None

def find_line(pattern, text=None):
    if text is None: text = marker_source
    m = re.search(pattern, text, re.MULTILINE)
    if not m: return None
    # return the full line
    start = text.rfind('\n', 0, m.start()) + 1
    end = text.find('\n', m.end())
    if end == -1: end = len(text)
    return text[start:end].strip()

# Required markers per profile
baseline_required = [
    ("M1 CRT initterm done", r"M1 CRT initterm done"),
    ("M2 WinMain",           r"M2 WinMain enter"),
    ("M3 init enter",        r"M3 init enter"),
    ("M3a",                  r"\[M3a"),
    ("M3b",                  r"\[M3b"),
    ("M3c",                  r"\[M3c"),
    ("M3d",                  r"\[M3d"),
    ("M3e",                  r"\[M3e"),
    ("M3f",                  r"\[M3f"),
    ("M3g",                  r"\[M3g"),
    ("M4 init returned 0x01 (OK)", r"M4 init returned 0x01 \(OK\)"),
    ("M5 loop done (100)",   r"M5 loop done \(100"),
    ("M6 WinMain returned rc=0", r"M6 WinMain returned rc=0"),
]
strict_extra = []  # M3c is now in baseline (observed present on current good run)

required = list(baseline_required)
if profile == 'strict':
    # insert M3c after M3b
    required = baseline_required[:5] + strict_extra + baseline_required[5:]
elif profile == 'baseline+m3c':
    required = baseline_required[:5] + strict_extra + baseline_required[5:]

missing = []
present = []
for label, pat in required:
    if has(pat):
        present.append(label)
    else:
        missing.append(label)

# also report M3c status when not required
m3c_present = has(r"\[M3c")

# exception checks (scan eden_log + capture; exclude known harmless lines if any)
exc_patterns = [
    (r"ExceptionRaised", "ExceptionRaised"),
    (r"\bFatal\b", "Fatal"),
    (r"\bunhandled\b", "unhandled"),
]
# lines to ignore (none known, but keep hook)
ignore_exc_re = re.compile(r'(?!)') # matches nothing
exceptions = []
for line in combined.splitlines():
    line_s = line.strip()
    if not line_s: continue
    if ignore_exc_re.search(line_s): continue
    for pat, label in exc_patterns:
        if re.search(pat, line_s, re.IGNORECASE):
            # filter common false positives: "unhandled" in some debug contexts? be conservative
            # but keep it - better to flag than miss
            exceptions.append(line_s[:500])
            break
# dedupe while preserving order
seen=set(); exc_uniq=[]
for e in exceptions:
    k=e[:200]
    if k not in seen:
        seen.add(k); exc_uniq.append(e)
exceptions = exc_uniq

# last marker
m_lines = [l.strip() for l in marker_source.splitlines() if re.search(r'(^M[0-9])|(^\[M3)', l.strip())]
last_marker = m_lines[-1] if m_lines else '(none)'

# eden rc
rc_m = re.search(r'eden_cli_rc:\s*(-?\d+)', capture)
eden_rc = int(rc_m.group(1)) if rc_m else None

# app clean exit
app_clean_exit = has(r"M6 WinMain returned rc=0")
# hang = timeout but no clean exit
eden_timeout = eden_rc in (124, 137)
app_hung = eden_timeout and not app_clean_exit

ok = (len(missing) == 0) and (len(exceptions) == 0)

result = {
    'name': name,
    'profile': profile,
    'ok': ok,
    'missing_markers': missing,
    'present_markers': present,
    'm3c_present': m3c_present,
    'exceptions': exceptions[:30],
    'exception_count': len(exceptions),
    'last_marker': last_marker,
    'eden_rc': eden_rc,
    'eden_timeout': eden_timeout,
    'app_clean_exit': app_clean_exit,
    'app_hung': app_hung,
    'bootlog_path': bootlog_path,
    'capture_path': capture_path,
    'edenlog_path': edenlog_path,
}
# merge meta
try:
    meta = json.load(open(meta_path))
    result.update(meta)
except Exception:
    pass

# print human report
print(f"=== PREFLIGHT RESULT: {name} ===")
print(f"STATUS: {'PASS' if ok else 'FAIL'}")
print(f"profile: {profile}")
print(f"eden_rc: {eden_rc}  timeout={eden_timeout}  app_clean_exit={app_clean_exit}  app_hung={app_hung}")
print(f"last_marker: {last_marker}")
print(f"m3c_present: {m3c_present}")
if missing:
    print(f"MISSING MARKERS ({len(missing)}):")
    for m in missing:
        print(f"  - {m}")
else:
    print(f"missing_markers: none ({len(present)} present)")
if exceptions:
    print(f"EXCEPTIONS/FAIL SIGNALS ({len(exceptions)}, showing up to 10):")
    for e in exceptions[:10]:
        print(f"  ! {e}")
else:
    print("exceptions/fatal/unhandled: none")
print(f"bootlog: {bootlog_path}")
print(f"capture: {capture_path}")
print(f"edenlog: {edenlog_path}")

# write json
json_path = os.path.splitext(capture_path)[0] + '.result.json'
with open(json_path, 'w') as f:
    json.dump(result, f, indent=2, ensure_ascii=False)
print(f"result_json: {json_path}")

# Also a clear diff on failure
if not ok:
    print("--- DIAGNOSIS ---")
    if missing:
        print(f"  first_missing: {missing[0]}")
        # show context around last marker
        print(f"  last_marker_seen: {last_marker}")
        # show tail of bootlog
        tail = [l for l in marker_source.splitlines() if l.strip()][-20:]
        print("  boot_log_tail:")
        for l in tail:
            print(f"    {l}")
    if exceptions:
        print("  first_exception:")
        print(f"    {exceptions[0]}")
    sys.exit(1)
else:
    sys.exit(0)
PY
}

run_one() {
  local name="$1" nro="$2" secs="$3" full_init="$4" all_ctors="$5" profile="$6"
  local outdir="$OUTDIR"
  mkdir -p "$outdir"

  [ -f "$nro" ] || die "NRO not found: $nro"

  local capture="$outdir/${name}.log"
  local meta="$outdir/${name}.meta.json"
  local unit="f4pf-$(date +%s)-$$-$RANDOM"
  local real_sdmc="$REAL_EDEN_HOME/sdmc/switch/f4data"

  log "=== RUN: $name ==="
  log "nro=$nro"
  log "secs=$secs full_init=$full_init all_ctors=$all_ctors profile=$profile isolate=$ISOLATE"
  log "out=$capture"

  local ihome="" eden_home="" sdmc_dir="" eden_log=""
  local snap=""
  local used_isolate=0

  if [ "$ISOLATE" -eq 1 ]; then
    ihome="$(make_isolated_home "$name.$$.$RANDOM")"
    used_isolate=1
    eden_home="$ihome/.local/share/eden"
    sdmc_dir="$eden_home/sdmc/switch/f4data"
    eden_log="$eden_home/log/eden_log.txt"
    log "isolated HOME=$ihome"
    log "isolated sdmc=$sdmc_dir"
    # sanity: confirm Data symlink preserved
    if [ -L "$sdmc_dir/Data" ]; then
      log "Data symlink preserved -> $(readlink -f "$sdmc_dir/Data")"
    else
      log "WARNING: Data symlink missing in isolated sdmc (was: $(readlink -f "$real_sdmc/Data" 2>/dev/null || echo '?'))"
    fi
  else
    acquire_lock
    snap="$outdir/${name}.flagsnap"
    eden_home="$REAL_EDEN_HOME"
    sdmc_dir="$real_sdmc"
    eden_log="$REAL_EDEN_HOME/log/eden_log.txt"
    snapshot_flags "$sdmc_dir" "$snap"
    log "NO-ISOLATE mode: using real sdmc with flock+snapshot ($snap)"
  fi

  # apply flags
  apply_flag "$full_init" "$sdmc_dir/f4boot_full_init"
  apply_flag "$all_ctors" "$sdmc_dir/f4boot_all_ctors"

  # clear boot.log for this run so markers are unambiguous
  : > "$sdmc_dir/boot.log"

  # metadata
  cat > "$meta" <<META
{
  "name": "$(echo "$name" | sed 's/"/\\"/g')",
  "nro": "$(echo "$nro" | sed 's/"/\\"/g')",
  "secs": $secs,
  "full_init": "$full_init",
  "all_ctors": "$all_ctors",
  "isolate": $ISOLATE,
  "isolated_home": "$(echo "$ihome" | sed 's/"/\\"/g')",
  "eden_home": "$(echo "$eden_home" | sed 's/"/\\"/g')",
  "sdmc_dir": "$(echo "$sdmc_dir" | sed 's/"/\\"/g')",
  "unit": "$unit",
  "started_at": "$(date -Iseconds)"
}
META

  # run
  local rc=0
  set +e
  if [ "$used_isolate" -eq 1 ]; then
    flock /tmp/opencode/eden_internal.lock systemd-run --user --scope --quiet --unit="$unit" \
      -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- \
      env F4_EDEN_ISOLATED=1 \
          HOME="$ihome" \
          XDG_CONFIG_HOME="$ihome/.config" \
          XDG_DATA_HOME="$ihome/.local/share" \
          EDEN_HOME="$eden_home" \
          DISPLAY="${DISPLAY:-:0}" \
          SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}" \
      bash "$ROOT/tools-local/run_eden_headless.sh" "$nro" "$secs" "$capture"
    rc=$?
  else
    flock /tmp/opencode/eden_internal.lock systemd-run --user --scope --quiet --unit="$unit" \
      -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- \
      env F4_EDEN_ISOLATED=1 \
          EDEN_HOME="$eden_home" \
          DISPLAY="${DISPLAY:-:0}" \
          SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}" \
      bash "$ROOT/tools-local/run_eden_headless.sh" "$nro" "$secs" "$capture"
    rc=$?
  fi
  set -e

  log "runner exit rc=$rc (124/137 = timeout; harness checks markers/exceptions)"

  # snapshot artifacts
  local bootlog="$outdir/${name}.boot.log"
  local edenlog_copy="$outdir/${name}.eden_log.txt"
  cp -f "$sdmc_dir/boot.log" "$bootlog" 2>/dev/null || echo "(no boot.log)" > "$bootlog"
  cp -f "$eden_log" "$edenlog_copy" 2>/dev/null || echo "(no eden_log)" > "$edenlog_copy"

  # restore if no-isolate
  if [ "$used_isolate" -eq 0 ]; then
    restore_flags "$sdmc_dir" "$snap"
    release_lock
  fi

  # parse + assert
  local prc=0
  set +e
  parse_and_assert "$capture" "$bootlog" "$edenlog_copy" "$name" "$profile" "$meta"
  prc=$?
  set -e

  # cleanup isolated home
  if [ "$used_isolate" -eq 1 ]; then
    cleanup_isolated_home "$ihome"
  fi

  return $prc
}

run_matrix() {
  local overall=0
  local results=()

  # 1) Baseline: current boot NRO, hardware-matching flags
  local base_name="baseline_fullinit1_ctors1"
  log "MATRIX: baseline run"
  if run_one "$base_name" "$ROOT/build-local/boot/f4boot.nro" "$SECS" 1 1 "$PROFILE"; then
    results+=("PASS $base_name")
  else
    results+=("FAIL $base_name")
    overall=1
  fi

  # 2) Any already-built triage variants
  local v
  while IFS= read -r v; do
    [ -n "$v" ] || continue
    local vname
    vname="$(basename "$(dirname "$v")")"
    local rname="variant_${vname}"
    log "MATRIX: variant $vname ($v)"
    if run_one "$rname" "$v" "$SECS" 1 1 "$PROFILE"; then
      results+=("PASS $rname")
    else
      results+=("FAIL $rname")
      overall=1
    fi
  done < <(find /tmp/opencode/eden_full_triage/out -maxdepth 2 -name f4boot.nro -type f 2>/dev/null | sort)

  echo ""
  echo "=== MATRIX SUMMARY ==="
  for r in "${results[@]}"; do
    echo "  $r"
  done
  if [ $overall -eq 0 ]; then
    echo "MATRIX: ALL PASS"
  else
    echo "MATRIX: FAILURES DETECTED"
  fi
  return $overall
}

main() {
  if [ "$MATRIX" -eq 1 ]; then
    run_matrix
    exit $?
  fi

  maybe_build_variant

  if [ -z "$NAME" ]; then
    local base
    base="$(basename "$NRO" .nro)"
    NAME="${base}_$(timestamp)_$$"
  fi

  run_one "$NAME" "$NRO" "$SECS" "$FULL_INIT" "$ALL_CTORS" "$PROFILE"
}

main "$@"
