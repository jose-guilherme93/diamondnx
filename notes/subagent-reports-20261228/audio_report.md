# audio_work — audio boot path map + null-sink shim variant (Eden-first, no Switch)

Date: 2026-12-28. Live = `build-local/boot/link/f4boot.elf` (integ40-era, Eden PASS 13/13
per notes/27). All work copy-only under `build-local/audio_work/`; `f4_decomp/` and live
link dir read-only. Full symbol dump: `nm_audio_elf.txt` (587 boot-path rows),
`inventory_audio_elf.tsv` (1543 Audio-containing symbols), `inventory_curated.md`.

## 1. What the game does first with audio (real PC sequence)

Audio init is **not** an InitializeStaticServices step (live ISVC steps 1–31 in
`link/f4blk_140d30000_c_o2.isvc.cpp` contain no audio). The real first audio call is:

1. `Main::Main_AudioInit()` @0x140d37830 (`f4_decomp/.../f4blk_140d30000_7_f4.cpp`),
   called from the `Main` ctor. Builds `BSAudioInit` from INI settings
   (`sAudioAPI` string, `bEnableAudio`, cache sizes, `uiAudioHWThread`, master volume),
   calls `BSAudioManager::InitSDM()`, then `BSAudioManager::Initialize(audioInit)`,
   then `SetMasterVolume()`.
2. `BSAudioManager::InitSDM()` @0x141ac9ab0: constructs the manager singleton
   (`DAT_145b0d208`), sets platform `DAT_145b0d210 = &BSNullImplAudio` (default null
   platform), and via `FUN_141aee540()` registers the XAudio2 factory
   (`BSXAudio2Audio::InitSDM` @0x141af1e60 → `AutoRegisterCreator<BSXAudio2Audio>`).
3. `BSAudioManager::Initialize()` @0x141ac9c60 (`f4g_141ac9c60.cpp`): if not null-impl
   and SystemName ≠ null-name, `GetFactory(name)->Create()` → `BSXAudio2Audio`;
   preallocates 256 `BSSoundMessage`s; `new BSAudioManagerThread`; `StartAudioThread()`;
   posts `InitializePlatform` (type 1) with a stack `BSSemaphore*` payload and
   **blocks in `Wait()`** until the audio thread dispatches it (platform `Init()`).
4. `BSXAudio2Audio::Init()` @0x141af14d0: `CoInitializeEx(MULTITHREADED)`,
   `LoadLibraryA("XAudio2_7.dll")`, then `FUN_141af1fe0()`:
   `new BSXAudio2Graph(0x138)` via `FUN_141af2610` (ctor: `XAudio2Create(&engine,0,0)`,
   `FUN_141af4b90` SetupMasteringVoice — `GetDeviceCount/GetDeviceDetails` (pick
   `Role & 8` device, else device 0), `CreateMasteringVoice(&mv, channels, 48000, 0,
   deviceIndex, NULL)`; `FUN_141af4d20` SetupReverb — `CoCreateInstance` reverb effect
   ×2, `CreateSubmixVoice(&v, 2, 48000, 0, ~0, NULL, &chain)`, `RegisterForCallbacks`),
   stores to `DAT_145b0d6c0`, checks `ready` (+0x131). On success:
   `X3DAudioInitialize(channelMask@+0x128, 24041.564f, audio3D[20])`, new listener,
   `SetupDefaultOutputMatrices()`.
5. Per-sound: `X3DAudioCalculate(handle, listener, emitter, flags, &dsp)` fills the
   speaker-gain matrices; source voices stream via `IXAudio2VoiceCallback`
   (`OnBufferEnd`) — a null sink never fires these (streams stall, boot unaffected).

## 2. Symbol inventory (live provider + first-call behavior)

See `inventory_curated.md` for the 24-row curated table. Headlines:

| Symbol | Live provider | First-call behavior if reached |
|---|---|---|
| `Main::Main_AudioInit` (140d35c10 mangling, called by Main ctor) | `main_ctor_real_dropin.o` empty stub @0xbedb4 (0x14 B) | **Silent no-op — audio never initializes. This is the gate.** |
| Real `Main_AudioInit` body (140d37830 mangling, `f4blk_140d30000_7_f4.o`) | absent from live elf (gc-sections; unreferenced mangling) | Orphaned; callees exist as trampolines |
| `BSAudioManager::InitSDM` 141ac9ab0 | REAL @0x25ed088 | Never called |
| `FUN_141af1e60` (BSXAudio2Audio factory register) | WEAK ret0 stub @0x44fe3ec | Factory never registered → null-impl fallback even if init ran |
| `BSAudioManager::Initialize` 141ac9c60 | REAL (f4g) @0x3f8295c size 0x4b0 | Never called; would block on semaphore (below) |
| `BSAudioManager::StartAudioThread` | WEAK ret0 @0x465c438 | **Thread never starts → Initialize hangs at Wait()** |
| `BSXAudio2Audio::Init` 141af14d0 / ctor | `f4_fn_unresolved` ret @0x41143d8; no ctor in elf (TUs 1_f4/2_o2 unlinked) | Factory `Create()` impossible in live |
| `FUN_141af1fe0` graph create | REAL @0x2620afc (MemoryManager new) | Never called |
| `FUN_141af2610` graph ctor | WEAK ret0 @0x44fe770 | Returns NULL → `FUN_141af1fe0` fails gracefully (false) |
| `FUN_141af4b90` / `FUN_141af4d20` | **not compiled/linked** (f4g sources exist) | — |
| `XAudio2Create` | pal_core neutral stub @0xa7114: **returns 0/S_OK, `*pp` NOT written** | Engine stays NULL → next virtual call = null deref. Safe today only because graph ctor is stubbed |
| `X3DAudioInitialize` | pal_core stub @0xa70f4: returns 0, instance untouched | Zero/garbage handle (harmless while Calculate stubbed) |
| `X3DAudioCalculate` | pal_core stub @0xa70d4: returns 0, DSP not written | Zero matrices → silent 3D (distance divides guarded by game) |
| `CoCreateInstance` | pal_core stub @0xa5c94: returns 0/S_OK, `*ppv` NOT written | Dangerous if reached (real XAudio2Create impl 141af4e90 is in unlinked 4_o2 TU; reverb effect would be NULL) |
| `CoInitializeEx` / `LoadLibraryA` | pal_core real trivial: S_OK / NULL+log | Safe; `Init` ignores both results |
| `timeGetTime` etc (winmm) | pal_core real monotonic | Safe |
| Bink sound (`BinkOpenDirectSound`…) | pal_core neutral stubs return 0 | Intro-video sound silent; not boot-critical |

No WASAPI/MMDevAPI symbols exist anywhere: FO4 PC uses XAudio2 2.7 COM only
(`CoCreateInstance` CLSIDs in unlinked TU 141af4e90). `shims/xaudio2.h`,
`x3daudio.h`, `xapo.h` are empty `#pragma once` stand-ins.

## 3. Variant shim (this work)

`src/audio_shim.cpp`, linked **first** (`build_variant.sh` extracts live LINK_OBJS
verbatim, prepends shim, --allow-multiple-definition ⇒ shim wins):

- `XAudio2Create`: malloc'd fake IXAudio2 (2.7 vtable slots 0–10 + pad):
  GetDeviceCount=1; GetDeviceDetails fills Role=8, 2ch/48kHz, mask 0x3;
  Create{Source,Submix,Mastering}Voice malloc voices (40-slot voice vtable:
  GetVoiceDetails/GetVolume=1.0/GetChannelVolumes=1.0/DestroyVoice=free, rest no-op).
- `X3DAudioInitialize`: zero+stamp 20-byte instance, S_OK.
  `X3DAudioCalculate`: unity front L/R gains, delay 0.
- `FUN_141af2610` (strong): faithful graph-ctor logic against the fake engine
  (mastering 48kHz, 2 reverb submixes with NULL effect — no CoCreateInstance,
  RegisterForCallbacks, ready@+0x131, mask@+0x128, channels@+0x12c).
  `FUN_141af2d80` strong teardown (DestroyVoice/Unregister/Release).
- `Main_AudioInit` (140d35c10 symbol): real chain — `BSAudioManager::InitSDM` →
  `FUN_141ac9a70` → `BSAudioManager::Initialize` with null-name + `bUseNullImpl=1`
  (byte 0x49 cache-sounds = 1: skips `ClearCache()`, a documented deviation from
  the PC-default 0) → `SetMasterVolume` → real `FUN_141af1fe0()` (exercises the
  shim graph ctor) → `X3DAudioInitialize`. Static once-guard.
- `StartAudioThread` (strong, added after static analysis proved the hang):
  spawns `/dev/null`-style minimal pump thread (pal CreateThread): pops
  `pMessages[iMessageListIndex]` head (CAS), on type 1 InitializePlatform calls
  `ReleaseSemaphore(handle,1)` — **platform Init() deliberately not called**
  (null platform; deviation documented), other types discarded+logged once.

Deviations from PC-faithful: (a) no BSXAudio2Audio factory/ctor (TUs
`f4blk_141af0000_1_f4.cpp` + `_2_o2.cpp` not linked; registering them is the
next step — see §5); (b) pump skips platform Init + all non-init dispatch;
(c) reverb effects NULL; (d) voice callbacks never fire.

## 4. Eden result — PASS 13/13 (build2 with pump)

- Build: `build_variant.sh` rc=0 (link 21s), nro sha256
  `61274c01…6dfecdc` (`out/f4boot.nro`, 183MB; build1-no-pump kept as
  `f4boot_build1_nopump.nro` sha `1e741446…` for bisect).
- Run: `eden_preflight.sh --nro audio_work/out/f4boot.nro --name audio1 --secs 60`
  under flock+systemd (11G/13G/4G/600%). **STATUS: PASS, 13/13 markers, 0 exceptions**,
  M6 clean exit. Log: `/tmp/opencode/eden_preflight/runs/audio1.boot.log`.
- Audio sequence in boot.log (lines 590–611, inside M3 init, before M4):
  `InitSDM done` → mgr=0x212fad6aa0, platform=0x8b2ab930 (BSNullImplAudio) →
  `Initialize ENTER` → pump thread entered → `InitializePlatform ->
  ReleaseSemaphore` → `Initialize EXIT` → `SetMasterVolume done` (pump discarded
  one type-0x11 message, harmless) → `XAudio2Create -> null-sink (S_OK)` →
  `BSXAudio2Graph ctor done mask=0x3 ch=2` → real `FUN_141af1fe0 = 1` →
  `graph ready=1 mask=0x3 channels=2` → `X3DAudioInitialize hr=0` → EXIT.
  Boot then completes M4/M5 (100 iters)/M6 normally — enabling real audio init
  does not regress the live Eden gate.

## 5. Live diff if proven (exact, minimal) — PROVEN in Eden (§4)

1. Copy `src/audio_shim.cpp` → `build-local/boot/link/audio_shim.cpp`; add compile
   step + prepend `audio_shim.o` in LINK_OBJS (before pal_core.o) in
   `build-local/boot/link/build.sh`. No other live changes.
   (Variant proof used exactly this: live LINK_OBJS extracted verbatim +
   shim prepended; see `build_variant.sh`.)
2. Stepwise HW rollout per house rules: first diff WITHOUT the Main_AudioInit
   enablement (shim XAudio2/graph only — inert live), then enable Main_AudioInit.
   Bisect reverse if HW regresses. HW watchpoints: pump thread (libnx prio
   0x2C) vs game threads; `BSAudioManager::Initialize` sema wait (log lines
   above give the exact attach points in boot.log); type-0x11 discarded msgs
   (if any later audio state depends on them, implement that dispatch case).
3. Next fidelity step (not in this variant): compile-copy
   `f4blk_141af0000_1_f4.cpp` (BSXAudio2Audio::Init + factory) +
   `_2_o2.cpp` (real graph ctor) + `f4g_141af4b90/4d20.cpp`, provide strong
   `FUN_141af1e60`, drop the `useNullImpl=1` forcing and the direct
   `FUN_141af1fe0()` call — that turns the graph exercise into the true
   factory path. Needs SystemName "XAudio2" match against `DAT_145b0d6b0`.

## 6. HW steps / risks (audren)

- pal CreateThread thread = libnx thread at prio 0x2C; pump spins CAS+Sleep(1) —
  fine on HW, but real audren impl must replace pump: audren needs one
  `audrenStartAudioRenderer` + output device (`auddev`); sample format must be
  s16le interleaved (Switch audren native 48kHz s16) — XAudio2 voices deliver
  float32 (WAVE_FORMAT_IEEE_FLOAT from Bink/media files?) or PCM16 depending on
  `WAVEFORMATEX` at CreateSourceVoice; conversion + resample per-voice needed.
  Boot-path files are XMA2/WMA via media-foundation decode in `BSXAudio2DataSrc`
  (also stubbed) — audren only becomes audible once that lands.
- Thread-priority/core: game expects audio thread on its own (uiAudioHWThread
  INI); libnx default core -2 (any) in pal trampoline; audren owns a system
  thread — do NOT call audren from multiple threads.
- Eden ≠ HW for audio: Eden SDL dummy driver accepts anything; HW audren
  initializes lazily on first `audrenOpenAudioOut` — failures there are
  HW-only. Keep null-sink as fallback flag (`bEnableAudio=0` ⇒ null impl path
  already exists in game).
- Known HW crash class in this codebase is null/garbage pointers Eden tolerates
  (notes/27 integ34-40): shim returns non-null engine/voices everywhere, which
  is precisely the hardening HW needs; still test stepwise.
