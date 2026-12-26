# 24 — Switch testing paths and quick workflow

Switch IP: `192.168.100.55` (sys-botbase 2.5 port 6000; ftpsrv port 5000 user `switch` pass `aC4OTNMWijnfYZu2`; Sphaira NXLink 28280).

## Known working paths
- Home screen (standard): when DBI is most recent, DBI tile is column 1, Fallout 4 tile column 2; `HOME` returns to DBI-selected home, `RIGHT` + `A` selects Fallout, then `A` confirms "Fechar software suspenso?" and launches.
- When Fallout is most recent, Fallout is column 1 and DBI column 2: `RIGHT, A` launches DBI (`--mtp` takes ~15-20 s to open MTP; wait until `lsusb` shows `057e:201d` and `busctl --user tree org.kde.kmtpd5` lists `storage5`).
- Install NSP via DBI MTP storage5:
  `python3 -c "import sys; sys.path.insert(0,'tools-local'); import o2n_upload as up; print(up.send_raw('dist/fo4_boot.nsp','/0100000000ff4000.nsp',5))"`
  Wait for install complete on DBI screen; press `B` to stop MTP, then `HOME`, wait, `RIGHT`/`A`/`A` to relaunch Fallout (when DBI is most recent).
- NSP packaging from current ELF:
  `tools-local/devkitpro/tools/bin/elf2nso build-local/boot/f4boot.elf /tmp/opencode/f4nsp_stage/exefs/main`
  then `local/tools/hacbrewpack/hacbrewpack -k local/prod_sanitized.keys --titleid 0x0100000000ff4000 --keygeneration 1 --nologo --noromfs --exefsdir /tmp/opencode/f4nsp_stage/exefs --controldir /tmp/opencode/f4nsp_stage/control --nspdir /tmp/opencode/f4nsp_out --tempdir /tmp/opencode/f4nsp_temp --ncadir /tmp/opencode/f4nsp_nca`.
- SD paths: boot log `/switch/f4data/boot.log` (FTP `RETR` sometimes returns 550 busy while app is writing; retry after a few seconds); crash reports `/atmosphere/crash_reports/<id>_0100000000ff4000.log`; Data subset `/switch/f4data/Data/`.
- `switch_ctl.py` helpers: `status`, `shot <jpg>`, `seq '[["click","A"],["w",1.0]]'`, `get <sd> <local>`, `launch <nro> /switch/x.nro` (Sphaira/NXLink), `cmd <botbase>`.
- Keep awake: `/tmp/opencode/switch_keepalive.sh` (screenOn + neutral `setStick L 1 0` / `0 0` every 20 s); `screenOn` alone does NOT prevent full sleep. From full sleep (Wi-Fi/USB drop) only physical Power/Home wakes.
- Using Switch Remote MCP (`tools["switch-remote"].switch_*`): status/screenshot/press/screenshot are convenient; if its sys-botbase socket desyncs while Python/FTP still works, use `tools/switch_ctl.py` / ftplib directly.
- Safe screenshot discipline: one screenshot only when UI navigation position is unknown; prefer known paths above.
