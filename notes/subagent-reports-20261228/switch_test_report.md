# Switch test report (fo4_data9.nsp)

## Target (corrected by user)
- Game: **Fallout 4** (our port, diamondnx / "Fallout 4 Boot")
- Title ID: `0100000000FF4000` (NOT Fallout 3)
- Icon: Vault Boy (2nd tile per note 25). Do not launch Fallout 3 / Power Armor.
- NSP to install: `/tmp/opencode/fo4_data9.nsp` (236M, sha256 `b3905eced974aeab78abce53effdff39d1edc02c3d2aa4a1a0f0d180043aa22b`)

## Environment / connection
- Switch reachable: `192.168.100.55`
- sys-botbase: `2.5` on port 6000 — **OK** (responding)
- USB: `057e:2000 Nintendo Co., Ltd Switch` (sys-botbase/normal mode) — **NOT** `057e:201d` (DBI MTP responder)
- FTP (ftpsrv, port 5000): **DOWN** (`ECONNREFUSED`)
- DBI MTP responder: **not active** (no 057e:201d device)
- MCP `switch-remote` available; file ops (`switch_read_file/write_file/list_files/move/wait_for_file/download_folder`) all depend on FTP, so unusable while FTP is down.

## What was tried (to get DBI MTP responder / install)

1. **Status/screenshot baseline** (sys-botbase pixelPeek via `tools/switch_ctl.py`).
   - Screenshot saved: `/tmp/opencode/switch_screen_1.jpg` (dark screen, mean RGB ~[36,41,46]).
   - Running title at that moment: `0100000000FF3000`.

2. **HOME navigation to known state**.
   - Pressed HOME; confirmed home screen (brighter, mean RGB ~[56,55,54]). Screenshot: `/tmp/opencode/switch_screen_home.jpg` / `/tmp/opencode/switch_screen_home2.jpg`.

3. **Attempt to open Album/hbmenu via top-row navigation (blind)**.
   - HOME -> UP -> LEFTx10 -> RIGHTx4 -> A. Opened a reddish screen (not Album). Recovered with HOME. Screenshot: `/tmp/opencode/switch_screen_after_a.jpg`.
   - HOME -> UP -> LEFTx10 -> RIGHTx5 -> A. Screen went almost fully black (mean ~[1,1,1]). sys-botbase stopped responding and Switch stopped pinging for ~30s, then recovered on its own.
   - After recovery, HOME brought back the home screen. Screenshot: `/tmp/opencode/switch_screen_recovered2.jpg`.

4. **Attempt to open hbmenu via title takeover (R+A on selected game tile)** per MCP example (`HOME, W1500, +R, A, W300, -R`).
   - Did not enter hbmenu netloader. Title remained `0100000000FF3000`; screen looked like a launched app/game, not hbmenu. `switch_launch_nro` failed with: `ECONNREFUSED` / "homebrew menu netloader is not listening (Open the homebrew menu and press Y, then try again)". Screenshot: `/tmp/opencode/switch_screen_after_launch.jpg`.
   - Recovered with HOME.

5. **DBI.nro obtained on PC (for netloader path)**.
   - Downloaded `https://github.com/rashevskyv/dbi/releases/latest/download/DBI.nro` to `/tmp/opencode/DBI.nro` (16M) and copied to `/home/joseti/switch-remote-work/DBI.nro`.
   - Could not be launched because hbmenu netloader was never reachable.

6. **MTP activation attempt**.
   - Could not safely reach DBI UI blindly. No 057e:201d device ever appeared (`lsusb` confirmed only 057e:2000 throughout).

## Result / blockers
- **MTP not activated.** Could not confirm `057e:201d`.
- **NSP NOT installed.** `/tmp/opencode/fo4_data9.nsp` was NOT uploaded to SD/installed.
- **No available upload method succeeded:**
  - FTP (port 5000) down -> MCP `switch_write_file`/`switch_download_folder` unavailable.
  - MTP not active -> `o2n_upload.send_raw(...)` cannot be used (needs kmtpd/DBI MTP responder).
  - sys-botbase has no file-transfer capability.
- **Did not launch Fallout 4 (0100000000FF4000).** No install happened, and I avoided launching unknown tiles after the correction; the R+A attempt launched the currently-selected tile (title stayed `0100000000FF3000`, not FF4000) and was exited.
- **No boot log captured.** (`/switch/f4data/boot.log` not readable because FTP/MTP unavailable; no SD mount path available.)

## Boot/log markers
- M0-M6 markers: **N/A** (app not launched; no log captured).
- Crash: **none observed in the target app**. The Switch itself briefly became unresponsive (black screen, network drop ~30s) after a blind top-row A press; it recovered to HOME on its own. No crash report pulled (FTP down).

## What screen shows now (from saved screenshot)
- Current screenshot: `/tmp/opencode/switch_screen_recovered2.jpg` (1280x720, captured via pixelPeek).
- Pixel summary: mean RGB ~[56,54,54], dark% ~18%, bright% ~4% — consistent with the Switch HOME menu (game-row/top-bar layout), not in-game. Title ID reported empty after recovery, then HOME restored normal home screen.

## Suggested next manual/safe steps (on-console)
1. Open **DBI** manually (known location on home screen/hbmenu) and start **MTP responder**.
2. Confirm `lsusb` shows `057e:201d`.
3. Run the requested install command on the PC:
   `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus XDG_RUNTIME_DIR=/run/user/1000 python3 -c "import sys; sys.path.insert(0,'tools-local'); import o2n_upload as up; print(up.send_raw('/tmp/opencode/fo4_data9.nsp','/0100000000ff4000.nsp',5))"`
4. After install, from HOME navigate to the **Vault Boy / "Fallout 4 Boot"** tile (2nd tile) and launch (A,A). Confirm title ID `0100000000FF4000`.
5. Capture `/switch/f4data/boot.log` (via MTP/FTP once available) and check for M0-M6 markers.
