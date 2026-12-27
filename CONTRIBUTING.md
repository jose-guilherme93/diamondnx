# Contributing to DiamondNX

**[English](#english) | [Português (Brasil)](#português-brasil)**

<a name="english"></a>
## English

DiamondNX is a native port of Fallout 4 PC 1.10.163 (x64) to Nintendo Switch 1,
recompiled from the community CC0 decompilation (see `NOTICE.md`). The decompiled
game source (`f4_decomp/`, `megaton/`) and game data are **not** in this repo and
must never be edited or redistributed. Contributions here are: port patches/shims,
tools, notes, and documentation.

### Step-by-step: build and validate (Eden first)

1. Clone the repo. You additionally need (locally, not versioned): the decompiled
   source tree in `f4_decomp/`, devkitPro/devkitA64 under `tools-local/devkitpro/`
   (see `notes/env.sh`), and a legal PC copy of Fallout 4 1.10.163 for `Data/`.
2. Source the environment: `source notes/env.sh`.
3. Build the boot NRO (link only uses prebuilt objects in `build-local/boot/obj/`):
   `bash build-local/boot/link/build.sh --link-only`
   Heavy commands MUST be serialized and capped so they cannot starve the host or
   fill the `/tmp` tmpfs (Eden exception storms can write gigabytes of logs):
   `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope --quiet --unit=<unique> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G -p CPUQuota=150% -- ...`
4. Validate in Eden before any hardware test:
   `bash tools-local/eden_preflight.sh --name <name> --secs 90 --full-init 1 --all-ctors 1 --profile baseline build-local/boot/f4boot.nro`
   PASS = 13/13 markers (M0-M6), `app_clean_exit=True`, 0 exceptions.
   Delete Eden logs/captures >50 MB right after each run; `/tmp` is tmpfs (RAM).
5. Hardware test (only after Eden PASS): pack a **clean** NSP — the exefs dir must
   contain only `main` (NSO from `elf2nso`) + `main.npdm` (a stray `main.nro` in
   exefs corrupts the NCA and the loader rejects the title):
   `elf2nso build-local/boot/f4boot.elf <stage>/exefs/main` then the `hacbrewpack`
   invocation in `notes/24-switch-testing.md`. Install via DBI MTP storage 5
   (`tools-local/o2n_upload.py`), launch the **Fallout 4 Boot** tile
   (title ID `0100000000FF4000`, Vault Boy icon — not Fallout 3/Skyrim/Zelda),
   and pull `/switch/f4data/boot.log` + `/atmosphere/crash_reports/` via MTP
   storage 0 to see the exact fault. Never publish an NSP until main menu and
   gameplay start are verified on hardware.
6. Crash-fix pattern that works here: read the Atmosphere crash report
   (PC/LR/ReturnAddresses → `addr2line` on `build-local/boot/f4boot.elf`), find the
   null/invalid pointer in the decompiled source, and add a **narrow strong guard**
   in a bridge file under `build-local/boot/link/` (see `archive_event_guard.cpp`,
   `bptree_cursor_guard.cpp`, `ui_swap_guard.cpp`) placed early in the link list, or
   a narrow skip in the patched data9 objects. Eden tolerates low addresses;
   hardware does not — a guard must check `ptr < 0x10000` chains, not just NULL.

### Hardest open tasks (contributions welcome, including AI-assisted)

1. **NVK hang on hardware after TES load (current blocker).** After real
   `InitTES`, `f4vk_init` hangs inside NVK (`vkCreateRenderPass` /
   `vkCreateImageView` / `vkCreateFramebuffer`, varying by run) spinning one core
   at 100%, black screen, no crash. The older `vkclean2` build (no InitGameData)
   inits Vulkan fine on hardware. Investigate: heap pressure after TES/ESM load,
   NVK channel-bind wrap (`__wrap_nvGpuChannelCreate/AppendEntry` in
   `f4_vk_renderer.cpp`), Mesa cache locks on SD, thread limits. Evidence:
   `notes/25-continuacao-20261227.md`.
2. **Main menu creation completion.** Real `UI` C1 is constructed and
   `OpenMainMenu` queues `QMainMenu`, but menu creation leaves the MainMenu
   partially constructed: `FUN_142045cc0` RenderFunc and the
   `FUN_142043a80` dispatcher call null vfuncs (guards currently skip them).
   Root-fix the menu creator/registration so a real menu object with valid
   vtable/render slots exists, then re-enable real `AdvanceMenus`.
3. **`Loader::CreateMovie` returning null.** BA2 bytes for
   `Interface/MainMenu.swf` are proven readable (CWS, 58905 bytes packed),
   `BSScaleformFileOpener` ctor + `InitSDM()` work, but `CreateMovie` still
   returns null without a real FileOpener/Zlib/ResourceLib binding in the
   `Loader`. Wire a real FileOpener (or BSResource-backed stream) + ZlibSupport
   and prove a non-null MovieDef in Eden. See `notes/23` sections 39-41.
4. **SDirectory2 root initialization.** `DAT_145c05fe8`/`DAT_145c05ff0` start
   NULL; forcing buffers works but the real `ReplicateDirTo` path then hangs in
   M5. Finish the real singleton init (previous strong-wrapper attempt broke
   `Archive2::Register`; the wrapper was removed, buffer forcing kept).
5. **Hardware null-chain sweep in InitTES/M5 with real TES.** Eden passes;
   hardware faults one-by-one (event sources, RegistrationLists, settings
   singletons, CombatManager...). Each needs a narrow guard or proper object
   init, validated Eden-first.
6. **Real Scaleform heap (`System::Init`/HeapPT).** Currently a fake
   `MemoryHeap` is retained because decompiled forwarding functions drop the
   `GetInfo` argument (`FUN_142112ef0` in `f4blk_141b70000_2_o2.cpp` family).
   Fixing the ABI wrappers would enable real GFx heap/FontConfig/translation.

Good first issues: pick one item above, reproduce with the Eden preflight,
post the boot log + crash report, and open a PR touching only
`build-local/boot/link/` bridges/shims, `tools/`, or `notes/` — never
`f4_decomp/` or `megaton/`.

---

<a name="português-brasil"></a>
## Português (Brasil)

O DiamondNX é um port nativo de Fallout 4 PC 1.10.163 (x64) para Nintendo
Switch 1, recompilado a partir da descompilação comunitária CC0 (ver
`NOTICE.md`). O código-fonte descompilado (`f4_decomp/`, `megaton/`) e os dados
do jogo **não** estão neste repositório e nunca devem ser editados ou
redistribuídos. Contribuições aqui são: patches/shims do port, ferramentas,
notas e documentação.

### Passo a passo: build e validação (Eden primeiro)

1. Clone o repositório. Você também precisa (localmente, não versionado): a
   árvore-fonte descompilada em `f4_decomp/`, devkitPro/devkitA64 em
   `tools-local/devkitpro/` (ver `notes/env.sh`) e uma cópia legal de Fallout 4
   PC 1.10.163 para o `Data/`.
2. Carregue o ambiente: `source notes/env.sh`.
3. Builde o NRO de boot: `bash build-local/boot/link/build.sh --link-only`.
   Comandos pesados DEVEM ser serializados e limitados para não travar o host
   nem encher o `/tmp` tmpfs (tempestades de exceção do Eden escrevem gigabytes
   de log): use `flock /tmp/opencode/eden_heavy.lock systemd-run --user --scope
   --quiet --unit=<único> -p MemoryHigh=4G -p MemoryMax=6G -p MemorySwapMax=1G
   -p CPUQuota=150% -- ...`.
4. Valide no Eden antes de qualquer teste em hardware:
   `bash tools-local/eden_preflight.sh --name <nome> --secs 90 --full-init 1
   --all-ctors 1 --profile baseline build-local/boot/f4boot.nro`.
   PASS = 13/13 marcadores (M0-M6), `app_clean_exit=True`, 0 exceções.
   Apague logs/capturas do Eden >50 MB logo após cada execução; `/tmp` é tmpfs (RAM).
5. Teste em hardware (só após PASS no Eden): empacote um NSP **limpo** — o
   diretório exefs deve conter só `main` (NSO do `elf2nso`) + `main.npdm` (um
   `main.nro` perdido no exefs corrompe a NCA e o loader rejeita o título):
   `elf2nso build-local/boot/f4boot.elf <stage>/exefs/main` e a invocação do
   `hacbrewpack` em `notes/24-switch-testing.md`. Instale via DBI MTP storage 5
   (`tools-local/o2n_upload.py`), inicie o tile **Fallout 4 Boot**
   (title ID `0100000000FF4000`, ícone Vault Boy — não Fallout 3/Skyrim/Zelda)
   e puxe `/switch/f4data/boot.log` + `/atmosphere/crash_reports/` via MTP
   storage 0 para ver a falha exata. Nunca publique um NSP antes de menu
   principal e início de gameplay verificados no hardware.
6. Padrão de correção de crash que funciona aqui: leia o relatório do
   Atmosphere (PC/LR/ReturnAddresses → `addr2line` no
   `build-local/boot/f4boot.elf`), ache o ponteiro null/inválido na fonte
   descompilada e adicione uma **guarda forte e estreita** num arquivo-bridge
   em `build-local/boot/link/` (ver `archive_event_guard.cpp`,
   `bptree_cursor_guard.cpp`, `ui_swap_guard.cpp`), cedo na lista de link, ou
   um skip estreito nos objetos patchados do data9. O Eden tolera endereços
   baixos; o hardware não — a guarda deve checar cadeias `ptr < 0x10000`, não só NULL.

### Trabalhos abertos mais difíceis (contribuições bem-vindas, inclusive com IA)

1. **Hang do NVK no hardware após o load do TES (bloqueio atual).** Depois do
   `InitTES` real, `f4vk_init` trava dentro do NVK
   (`vkCreateRenderPass`/`vkCreateImageView`/`vkCreateFramebuffer`, varia por
   execução) girando um core a 100%, tela preta, sem crash. O build antigo
   `vkclean2` (sem InitGameData) inicializa o Vulkan bem no hardware. Investigar:
   pressão de heap após o load do TES, wrap de canal do NVK
   (`__wrap_nvGpuChannelCreate/AppendEntry`), locks de cache do Mesa no SD,
   limites de threads. Evidência: `notes/25-continuacao-20261227.md`.
2. **Conclusão da criação do menu principal.** O `UI` C1 real é construído e
   `OpenMainMenu` enfileira `QMainMenu`, mas a criação do menu deixa o MainMenu
   parcial: `FUN_142045cc0` RenderFunc e o dispatcher `FUN_142043a80` chamam
   vfuncs null (guardas atualmente os pulam). Corrigir na raiz o
   creator/registro do menu para existir um objeto de menu real com
   vtable/slots de render válidos e religar o `AdvanceMenus` real.
3. **`Loader::CreateMovie` retornando null.** Os bytes do BA2 para
   `Interface/MainMenu.swf` estão provados legíveis (CWS, 58905 bytes packed),
   ctor + `InitSDM()` do `BSScaleformFileOpener` real funcionam, mas
   `CreateMovie` ainda retorna null sem binding real de
   FileOpener/Zlib/ResourceLib no `Loader`. Ligar um FileOpener real (ou stream
   via BSResource) + ZlibSupport e provar um MovieDef não-null no Eden.
   Ver `notes/23` seções 39-41.
4. **Inicialização raiz do SDirectory2.** `DAT_145c05fe8`/`DAT_145c05ff0`
   começam NULL; forçar os buffers funciona, mas o caminho real do
   `ReplicateDirTo` trava no M5. Terminar a inicialização real dos singletons
   (a tentativa anterior com wrapper forte quebrou o `Archive2::Register`; o
   wrapper foi removido, forçamento de buffer mantido).
5. **Varredura de cadeias null no hardware** no InitTES/M5 com TES real. O Eden
   passa; o hardware falha um a um (event sources, RegistrationLists,
   singletons de settings, CombatManager...). Cada um pede uma guarda estreita
   ou a inicialização correta do objeto, validada antes no Eden.
6. **Heap real do Scaleform (`System::Init`/HeapPT).** Hoje um `MemoryHeap`
   falso é mantido porque funções de forwarding descompiladas perdem o
   argumento `GetInfo` (`FUN_142112ef0` na família `f4blk_141b70000_2_o2.cpp`).
   Corrigir os wrappers de ABI habilitar ia heap GFx real/FontConfig/tradução.

Boas primeiras issues: escolha um item acima, reproduza com o preflight do
Eden, poste o boot log + crash report e abra um PR tocando só bridges/shims
em `build-local/boot/link/`, `tools/` ou `notes/` — nunca `f4_decomp/` ou
`megaton/`.
