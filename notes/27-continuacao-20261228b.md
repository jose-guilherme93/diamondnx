# 27 — continuação 28/12 (tarde): integ31 live = swf3 + InitTES real + formload2 + ControlMap guard

## Estado live atual (build-local/boot/link/, Eden PASS 13/13)
NSP integ31: `/tmp/opencode/f4nsp_out/0100000000ff4000.nsp` (53MB) sha256 `12eaec8a…059`;
cópia persistente `local/nsp/fo4_integ31.nsp`. Switch inalcançável (ping/USB) — **HW pendente**.

Integrado e validado no Eden nesta sessão:
1. **menu_swf3** (diff `build-local/menu_integ_work/live_build_sh.patch`): fontes em
   `link/swf3/` (25 arquivos copiados), CreateMovie não-null, PASS com `[SWF3] SUCCESS`.
2. **InitTES real** (inittes2, `_7_o2` recompilado receita srcdiv exata, sha256 obj `cb14ef98…`):
   Furniture `FUN_14019bf90` REAL, Workshop `FUN_1401ef280` split REAL (ws2/ws6 via init
   sources), RegisterDatabase REAL + init-fix (static storage p/ 4 DBs null, mask 0x1230).
   PlayerCharacter/CompileFiles seguem GUARDADOS (hang / vtable fraca BGSExplosion).
   ⚠ HW stepwise: Furniture → Workshop → RegisterDatabase; bisect reverso.
3. **controlmap_guard** (veio do subagente mainmenu_c1 via symlink p/ live — reconciliado):
   `ControlMap::PushInputContext` com guard de `this` inválido (svcQueryMemory). Previsto
   crash HW #1 pós-integ30 (StartMenuBase C2: singleton ControlMap null/garbage).
   Correções feitas: `${OBJCOPY:-objcopy}`→cross; repl entry adicionada no build.sh.
4. **formload2**: wrappers objcopy FAI (`_6_o2.formloadwrap.o`) + BuildFileList
   (`_5_f4.formloadwrap.o`) + queue-scan no bridge. Eden: pending=7 (Fallout4 + 6 DLC),
   PROCESS-DEFERRED ok=7/7. No HW, se pending=1 de novo, o scan confirma ESMs ausentes
   no DATA path (não é hook miss).

## Correção importante de processo
- build.sh gera `link/f4boot.nro|elf`; preflight usa symlink `boot/f4boot.nro` →
  HDBACKUP. **Copiar `link/f4boot.nro`→HDBACKUP/boot/ e `link/f4boot.elf`→`boot/` a cada
  link**, senão o Eden testa o artefato velho (aconteceu com inittes2b: PASS espúrio).
- Subagentes: variant_build por symlink farm **escreve na live** — proibido editar
  `build-local/boot/link/`; só cópias em `*_work/`.

## Pendentes
- **exec_work (LoadProcess tag handling)**: realocar handler real (slot2 datablob →
  FUN_142203a10 errado), layout +0x40 ctor vs +0x50 reader, remover bypass LastFrameLoaded.
- **sfheap3 rh0 core**: NÃO integrado ainda. 10 arquivos + 1 defsym (renderer_defsyms.txt:318
  FUN_1421229e0→f4_sf_heap_init_real). Agent provou core PASS (live-equivalente, Init não
  exercitado) e forcing ISVC **crasha pós-System::Init** no contexto swf3 (null PC em
  BSScaleformManager ctor, M3e→M3f). Integrar core com fontes copiadas p/ build-local
  (NUNCA editar f4_decomp/); forcing fica variant-only.
- **HW (quando acordar)**: instalar integ31 (storage5), flags `vk_init_eager`+
  `job_threads_coop` NO SD; ler boot.log (InitTES EXIT, PROCESS-DEFERRED ok=N/N,
  [SWF3] SUCCESS, crashes MainMenu C1 → próximo guard). NÃO setar `f4boot_loop_n` alto.
- mainmenu_c1 predições HW pós-C1: 1) ControlMap (guardado) 2) FUN_140bbd520
  InitializeMovie 3) DAT_1436d4b40 vídeo 4) BSTextureDB 5) FUN_14003b0a0.

## Evidências Eden (sessão)
- inittes2d_check: RegisterDatabase pre/init-fix, após FUN_1401ef280 (real, split),
  após FUN_14019bf90 (real), InitTES EXIT, frame=1 OK, M6 return 0 — PASS.
- formload2live_check: DEFER 7 plugins pending=7 — PASS.

## Update: exec_work integrado (integ32, Eden PASS com handler real)
- Handler Execute real = `FUN_1422038a0` (slot2 datablob estava mapeado p/ FUN_142203a10).
- Integração mínima na live: TU `link/swf3/exec_loadprocess_0_f4.cpp` (ctor PDB:
  pLoadStates+0x18, LogBaseVptr+0x20, pBindProcess+0x30, pLoadData+0x38, ProcessInfo+0x50;
  vtable copiada com slot2→wrapper→1422038a0) linkada explicitamente;
  ctor antigo renomeado via objcopy em `f4blk_142200000_0_f4.oldctor.o` (repl);
  bypass BeginSWFLoading em 2_o2 com offsets PDB (+0x50/+0x40/+0x362/+0x2e0).
  ⚠ objcopy source deve ser caminho relativo `build-local/boot/obj/...` —
  `$here/../obj` resolve pelo symlink físico p/ HDBACKUP e falha.
- Eden exechandler_check PASS 13/13 COM: `[EXEC_WORK] LoadProcess::Execute ENTER/EXIT`,
  `[SWF3] SUCCESS non-null`, RegisterDatabase init-fix, PROCESS-DEFERRED pending=7.
  (O PC=0 11/13 da variante exec era staleness da base menu_swf3_work, não o fix.)
- NSP integ32: `local/nsp/fo4_integ32.nsp` sha256 `a69436b2…bbe8` (53MB). Switch ainda dormindo.
- BeginSWFLoading real segue bypass (wiring StateBag/zlib stubado); Execute/Read é o caminho real.

## Update: beginswf integrado (integ33)
- `link/swf3/f4blk_142200000_2_o2.cpp`: caminho NORMAL (BeginSWFLoading genuíno:
  pLog/pParse/pZlib do LoadStates real + passthrough) é o default; shortcut antigo só
  com flag SD `f4swf3_begin_bypass`. Wrapper inflate->swf3_libz_inflate_dup no TU.
- Eden beginswflive_check PASS: `BeginSWF3 NORMAL seq`, Execute ENTER/EXIT, SUCCESS,
  init-fix, PROCESS-DEFERRED pending=7. NSP integ33 = local/nsp/fo4_integ33.nsp.
- movieview: gap mapeado — CreateInstance (1421f8190) é stub ret, StateBagImpl
  GetState/SetState datablob stubs, sem Movie::Advance/HAL. Precisa portar/wire.
- sfheap4 (parcial): core rh0 PASS em cópia; forcing crash diagnosticado =
  vtable MemoryHeapPT fake (isvc_stubs) slot5 CreateHeap NULL via
  ResourceWeakLibC2 após System::Init; fix de layout em teste.
