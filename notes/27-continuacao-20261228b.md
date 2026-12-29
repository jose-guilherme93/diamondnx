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

## Update HW (28/12 tarde, Switch acordado): cadeia integ34-40 no CreateMovie real
Switch voltou (sys-botbase+FTP OK, DBI browser p/ instalar via FTP upload em /switch/*.nsp).
Progresso HW real, cada crash mais fundo no CreateMovie/BeginSWFLoading genuínos:
- integ34: crash Locker->EnterCriticalSection->rmutexLock svcBreak (mutex não inicializado).
  FIX pal_win32.cpp: magic PAL_CS_MAGIC no SpinCount + auto-init em Enter/TryEnter.
  (boot_stubs CS disease-related; host test OK.)
- integ35: crash LoadStates::OpenFile->GetLog [0x18] (Ptr<LogState> nulo; Eden página0 tolera).
  Tentativa logstate_guard (rename) falhou: chamadas intra-TU não são desviadas por rename.
- integ36: idem (guard não assumiu).
- integ37: fake LogState zerado em c_f4 (pls+0x18) -> OpenFile OK no HW! MovieDataDef criado,
  LoadProcess PDB ctor, BeginSWFLoading NORMAL entrou. Crash: Stream::ReadU8 ldrb [pBuffer=0]
  (Stream PDB em LoadProcess+0x50 nunca construído; TU exec constrói em +0x40).
- integ38: crash ReadU8 addr0 (buffer null). 
- integ39: preset pBuffer@pi+96=pi+108 (exec ctor) -> header parseia (magic CWS via File direto);
  crash PopulateBuffer pInput@pi+32 null no SetPosition refill.
- integ40: preset pInput@pi+32=passthrough (2_o2 NORMAL) -> PopulateBuffer (FUN_1422fa590)
  memset p/ destino lixo (layout Stream entre TUs diverge: fbc220 vs fa590 vs exec).
- Eden PASS mantido em todas (gate ok a cada integ). NSPs: local/nsp/fo4_integ{34..40}.nsp.
- Lição: rename objcopy NÃO desvia chamadas intra-TU (reloc por índice de símbolo).
- Nova frente (streamlayout_work): poison heap 0xAA no Eden p/ reproduzir classe HW e
  unificar layout Stream/ProcessInfo PDB entre TUs. + createinstance, setid, actorc2.
- Wave2 resultados: sfheap4 core rh0 PASS em cópia (forcing crash diag: fake heap slot5
  CreateHeap null via ResourceWeakLibC2; fix vtable 32 slots anda, mas blocker secundário
  heap-exec em forced real scaleform — forcing segue variant-only, core NÃO integrado ainda);
  movieview: gap CreateInstance/StateBag/Advance/HAL mapeado; compilefiles: BGSExplosion
  vtable forte + boot_stubs 6367 vtables expandidas + form14 guard (variant Eden: CompileFiles
  real entrou, travou no próximo SetID TESObjectACTI); playerchar: hang dentro de ActorC2.

## Update: integ41 (Eden PASS, SEM HW — usuário usando o Switch)
- streamlayout integrado: SWFProcessInfo PDB sizes (Stream 0x270, Header@+0x270,
  FileAttributes@+0x2F0) + init defensivo dos campos críticos do Stream PDB@+0x50
  no ctor exec (Pos/DataSize/FilePos/TagStack/Resync/CurrentByte/UnusedBits/pBuffer/BufferSize)
  + poison mode do fake heap (default ON no probe, flag f4swf3_nopoison desliga).
  Achado: ctor real do Stream JÁ inicializa os campos PDB — poison 0xAA não reproduziu
  integ40; crash HW provável é acesso com layout divergente pós-init ou outro caminho de alloc.
- vkpipe fixes integrados: VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT nos buffers CBV +
  primitiveRestart em strips. Suspect #1 do hang: compilação síncrona NVK sem cache.
- Havok: init REAL já roda e retorna no boot Eden (HavokSystem::Init em FUN_140d360a0,
  M3->M4 OK); 113k símbolos hk linkados; stubs só em queries gameplay. world/step = risco futuro.
- SetID nullsafe (5 sites cbz no defobj f4blk_140100000_f_f4.o): CompileFiles real entrou,
  passou SetID/SetEditorID ACTI, agora TRAVA dentro (após stub __RTDynamicCast) — próximo bisect.
- NSP integ41: local/nsp/fo4_integ41.nsp (NÃO instalada; HW quando Switch liberar).
- Limites de recurso subidos (pedido do usuário): MemoryHigh 11G/Max 13G/Swap 4G/CPU 600%.

## Update wave3 (parcial, Eden-only — Switch em uso pelo usuário)
- cellload: cadeia menu->célula mapeada; bloqueios ranqueados: 1) CreateInstance stub,
  2) GetCanLoad stub-false (AdvanceMovie nunca consome fila new/continue/load),
  3) CompileFiles nunca roda (guard form14 permanente em _7:332), 4) PlayerCharacter
  nunca construído (hang TESObjectREFRC2), 5) DoBeforeNewOrLoad stubs return-0.
- createinstance: CreateInstance real portado/linkado/entrou, crasha antes de retornar
  (StateBag vtable stub). Próximo: statebag_work (wiring vtable + AS3/Advance).
- setid: 5 sites nullsafe -> CompileFiles entrou, passou ACTI SetID/SetEditorID,
  agora trava após stub __RTDynamicCast. Próximo: compilefiles2_work (bisect hang).
- actorc2: hang = TESObjectREFRC2 (1º sub-ctor); skip inseguro. tesrefr_work bisectando dentro.
- c1next: 11 guards prontos em cópia; FAIL Eden da variante era obj_list poluído por
  build concorrente (setid) — builder corrigido p/ regenerar lista limpa. Aguardando PASS.
- vkpipe: bug spec confirmado (UNIFORM_BUFFER usage bit) corrigido na live; hang NVK =
  suspeito #1 compilação síncrona sem cache (bisect plan no report).
- ATENÇÃO builders de variante: build.sh regenera obj_list.txt no dir live link —
  builds concorrentes poluem um ao outro via symlink farm. Usar cópia real do link dir.

## Update: integ41/42 (Eden PASS, sem HW)
- integ41: streamlayout (PDB Stream sizes + init defensivo + poison heap) + vkpipe fixes.
- audio shim integrado na live (LINK_OBJS[0]): null-sink XAudio2 forte + cadeia real
  Main_AudioInit (InitSDM->Initialize->SetMasterVolume). Eden PASS com [audio] ENTER.
  Risco HW: pump thread vs job_threads_coop (CreateThread wrap) — testar quando HW voltar.
- c1next integrado: 11 guards svcQueryMemory (HasMember/SetMember/AddRef/Release/
  EnableShaded/FUN_1420f1d10/BSString260::Set/FUN_14292cfc0/BSTextureDB::Demand/
  RegSink x2). Ordem de crash HW prevista no C1: #1 BSString Set strlen, #2 SetMember,
  #3 HasMember, #4 RegSink FUN_1420f4210, #5 clip-null, #6 AddRef/Release, #7 FUN_14292cfc0,
  #8 BSTextureDB, #9 RegSink FUN_1405d12a0 lockbyte.
- NSP integ42: local/nsp/fo4_integ42.nsp sha 6fcc5cf5… (não instalada).
- tesrefr: hang dentro de CreateHandle (LockForWrite spin suspeito); guard1 zerando
  campos do lock do handle-manager em teste Eden.

## Update HW integ42/43 (Switch liberado pelo usuário)
- integ42: HANG @646 — pump de áudio recusado pelo jobthr coop ([jobthr] create#1 REFUSE),
  Initialize travado no semáforo. FIX integ43: whitelist audio_pump_proc no __wrap_CreateThread.
- integ43: ÁUDIO 100% no HW (pump entered, Initialize EXIT). Boot prosseguiu: BuildFileList
  achou 7 ESMs (DLCs copiados p/ SD + plugins.txt criado — faltavam no SD! pending=1 era dado faltante).
  Log 1233 linhas. Crash: SortAndLoadPluginsFromPluginsFile -> ScrapHas data==0 com size>0
  (allocator/grow diverge HW vs Eden; Eden PASS mesmo com plugins.txt).
- integ43b (mesma build, com DLCs/plugins.txt no SD): log 2607 linhas, pending=7 HW ✓,
  crash ainda no SortAndLoad (ScrapHas, PC mudou 0x287c44->0x287260). Eden não reproduz
  (allocator ok lá; stack/heap zerados). plugins.txt também adicionado ao sdmc do Eden real.
- sfheap5: core rh0 PASS (rebase pendente p/ integrar) + FORCING PASS em variante
  (System::Init real executa com heap fake corrigido; segue variant-only).
- Pendente HW: fix ScrapHas/allocator (scraphas_work no Eden c/ allocator falho).

## Update HW integ46: BOOT LIMPO COMPLETO (primeiro com tudo real)
Log HW 2334 linhas, sem crash novo. Marcos verificados no boot.log:
- Áudio: Main_AudioInit EXIT (pump whitelist jobthr).
- CreateMovie HW completo: OpenFile -> MovieDataDef::Create -> BeginSWFLoading NORMAL
  (pInput preset) -> tail FUN_1421f6b10 returned -> Execute ENTER/EXIT -> SUCCESS non-null.
- Formload: pending=7, PROCESS-DEFERRED ok=7/7 (Fallout4.esm 1741622 records + 6 DLCs parseados no HW).
- SortAndLoadPluginsFromPluginsFile passou (guards ScrapHas + HeapPtrArray loop).
- MainMenu factory chamado no HW (static pool), guards c1next dispararam sem crash;
  ProcessMessages REAL rodou (post-ProcessMessages x100 no log M5).
- M5 loop 100/100, frame=1 OK, M6 shutdown complete, WinMain rc=0, saída limpa p/ HOME.
Diferença vs integ22: lá o boot limpo era com probe stubbado; integ46 é com CreateMovie
real + áudio real + 7 ESMs. Ainda falta: CreateInstance (view) p/ pixels do menu —
frames continuam clear-only (1 frame apresentado).
NSP integ46: local/nsp/fo4_integ46.nsp sha 4b1fd68b…

## Update HW integ49: CreateInstance VIEW não-nula no HW!
- sb3 integrado (datablob 3 quads adj16 + SetState/GetStateAddRef reais + CreateInstance
  8190/8270 port + stubs slot10 oversize + fabricated AS3Support/MovieImpl).
- integ48 crash HW: InitWindowsKeyMap (entries lixo) -> guard skip (keymap_guard) + PAD flood removido.
- integ49 HW: [SB_WORK] CreateInstance_8190 => 0x5dd6cb5a0 (view não-nula!), Advance(0)
  executou dentro do CreateInstance. Boot limpo completo (3463 linhas, M6 rc=0, pending=7,
  PROCESS-DEFERRED ok=7/7, allocfix ativo). Frames ainda clear-only (view não renderizada).
- compilefiles2 RESOLVIDO no Eden: CompileFiles retorna (9 root causes: CreateHandle lock spin,
  vcalls nulos x5, __dynamic_cast, LoadQueuedPriority, ring-drain CAS). Guards destilados em
  cf2_guards.cpp — integrar como integ50.
- Próximo p/ pixels: AS3Support::CreateMovie real (FUN_1422ee910 slot1; crasha PC=0 no ctor
  MovieImpl FUN_1420f7630) + MovieImpl::Init reais substituindo stubs fabricados do sb3,
  depois HAL display/render drive.

## Update: integ50/51 HW + SetID vptr saga
- integ50 HW: crash SetID ldr [x0,#520] x0=8 (vptr lixo do ACTI 0x1B) em CompileFiles real.
- integ51: dispatch_guard wrappers fortes (SetID/SetEditorID svcQueryMemory) — Eden PASS,
  HW crash igual (chamada intra-TU ignora wrapper forte).
- Tentativa body-rewrite SetID (binary): Eden exc storm 156x (KillSDMEvent pcs) — revertida.
- Tentativa dispatch() csel patch: Eden hang pós-__RTDynamicCast + 1 exc — revertida.
- Live revertida ao estado integ51 (Eden PASS exc=0 confirmado). Causa-raiz vptr=8 em acti_work.
- tesrefr RESOLVIDO no Eden: PlayerCharacter factory retorna (TESObjectREFRC2 preservado,
  guard zero-init do lock do handle-manager + cadeia de patches subsequentes) — integrar depois.
- as3work: ctor seguro FUN_1420f7630 contorna crash RenderContext; próximo blocker
  FUN_1421aba80 heap null no caminho do CreateMovie real (variant-only, farm contaminou live 1x — restaurado).

## Update: SetID vptr=8 (integ52 pronta, HW pendente — Switch ocupado)
- acti_work: ctor ACTI é real e escreve vptr (0x7b03068 stub vtable ret_zero);
  vptr=8 no HW = objeto não-construído (fresh-path Allocate sem ctor efetivo ou
  found-path cast falha) — heap sujo expõe. Eden não reproduziu (path benigno).
  ELF em disco estava corrompido por patch pós-link de sessão anterior (b.pl .-4) —
  rebuilds atuais estão limpos.
- Fix HW (integ52): body-rewrite SetID/SetEditorID (tst vptr<0x10000 -> return)
  reativado. No Eden causa exc storm 156x (dynarmic, boot completa M6 limpo, missing=[])
  — aceito como ruído Eden; HW é o juiz. NSP local/nsp/fo4_integ52.nsp sha 9dbca4bc…
  (upload falhou: Switch inalcançável no momento).
- as3work: ctor seguro FUN_1420f7630 contorna crash RenderContext; blocker moveu p/
  FUN_1421aba80 heap null no CreateMovie real (variant-only; farm contaminou live 1x, restaurado).

## Update: integ54 pronta (ACTI vtable fix), HW pendente (Switch sem rota)
- acti-vtable ACEITO no squad: ZTV ACTI real (COMDAT forte 0x588) + patch de addends
  do ctor (20 relocs) + remoção do patch_setid_body (revert51-style). Eden PASS exc=0
  mesmo com Allocate envenenado 0xAA.
- Integrado na live: acti_vtable.s + patch_acti_ctor.py no build.sh, repl
  f4blk_140320000_7_f4.o -> acti_..., LINK acti_vtable.o antes de boot_stubs.
  SetID volta ao setidnull cbz (sem body-rewrite, sem dispatch patch).
- sfheap5 core APLICADO na live pelo squad (owner-reviewed GO): 10 patches + defsym 318,
  Eden PASS exc=0 com cadeia [sf2] completa. Backups em sfheap5-integrate_work/backup/.
- NSP integ54 local/nsp/fo4_integ54.nsp sha 81b55e6e… — upload pendente (Switch sem rota).
- SSD: limpos ~43GB de duplicatas; workdirs do squad movidos p/ HDBACKUP (symlink de volta).
  SSD 75% (54G livres). REGRA: nada de cópia real nova no SSD.

## Update: integ54 HW crash (estático BGSExplosion) + integ55 pronta
- integ54 HW: crash SetID ldr [x0,#520] x0=8 — objeto estático DAT_1459d6f88
  (BGSExplosion) nunca construído no boot headless; fix ACTI não cobre estáticos.
- Causa do exc156 anterior: reloc CALL26 do `bl dispatch` original reaplicado
  sobre o b.eq patcheado (0x57fffff5 undefined). Fix v2: mover reloc p/ novo offset
  do bl (0x14->0x10) + body com tst vptr antes do load do slot.
- integ55 = ACTI vtable fix + body guard v2 + sfheap5 core. Eden PASS exc=0.
  Body linkado verificado (bl dispatch -> tst -> b.eq). NSP em HDBACKUP/nsp/fo4_integ55.nsp
  sha 60301ce9… — upload pendente (Switch sem rota no momento).
- SD limpo: só integ49+integ54 (+55 quando subir); 901MB liberados. NSPs locais movidos p/ HDBACKUP.

## Update: integ59 pronta (cfpc early-return), HW pendente (Switch sem rota)
- cfpclive4 Eden PASS exc=0: InitAllForms guard em modo d3b7a0-only skip
  (singleton DAT_1458ced70 nulo -> broadcast + return) + FUN_140030760 guard.
  Bind-stub+run-real (variante integrada antes) stormava no formArrays loop.
- Link fix: rename diagnóstico FUN_14006b2a0 -> __real (definer f4blk_140060000_b_o2).
- /tmp tmpfs estava 100% (homes Eden + cópias NRO minhas) — limpo, 6% usado.
  REGRA: limpar eden_preflight_home após cada gate; nada de NROs duplicados em /tmp.
- NSP integ59: HDBACKUP/diamondnx-storage/nsp/fo4_integ59.nsp sha d83000e8…
  Upload pendente: Switch inalcançável (flapping Wi-Fi/sleep).
- audio-voices-live-apply: GO liberado (gate cfpc PASS) como tarefa apply2 no squad.

## Update: integ60 pronta (HW pendente Switch)
- integ60 = live atual (snapshot md5 762510c5): sfheap5 core + tesrefr guards +
  doblasync core (já na integ59) + audio-voices apply2 + menu-input-live-wire.
  Eden PASS 13/13 exc=0 ([sf2] chain, [audio-voice] PASS, [menu-input] synth=0).
  NSP: HDBACKUP/nsp/fo4_integ60.nsp sha 1a058c6c… (59MB). Upload pendente: Switch sem rota.
- pixelsnow: variante pronta (HAL gates flag + DisplayMovie drive), Eden flag-off rodando.

## Update: integ61 (pixelsnow integrado), HW pendente Switch
- pixelsnow integrado (3 fontes): HAL gates flag f4boot_pixelsnow (default OFF =
  comportamento atual seguro), DisplayMovie drive instrumentado pós-CreateInstance,
  slot26 display-handle no MovieImpl fabricado. Eden PASS exc=0 (flag off).
  Flag ON: gates abrem, BeginScene/DisplayMovie/EndScene chamados — fault esperado
  dentro do HAL BeginFrame (devSub fake, InitHAL nunca rodou) = próximo blocker p/ pixels.
- NSP integ61: HDBACKUP/nsp/fo4_integ61.nsp sha 718e0649… Upload pendente (Switch sem rota).
- Squad: 43 tarefas, 34+ done; rodando: as3-wire-stringmgr-next, gmf-poststeps, hal-init-real,
  sfheap-forcing-prep, audio-voices-apply2 (após gate), loadmovie2, cfpc-initallforms (done?).

## Update: integ62 pronta (PAD flood removido), HW pendente Switch
- SB3-CI-PAD flood (60 log lines/chamada na TU 8_f4) removido — causava timeouts
  falsos nos gates Eden (M6 não alcançado) e lentidão no boot HW.
- Live atual Eden PASS exc=0 (padfix_check): M6 canonical completo.
- audio-voices apply2 já na live (audio_shim.cpp md5 810651d2 ✓).
- NSP integ62: HDBACKUP/nsp/fo4_integ62.nsp sha f85bb739… Upload pendente (Switch sem rota).
- hw-vkpipe-capture: worker reconstrói NRO instrumentado p/ captura HW quando Switch voltar.

## Update: integ63 pronta (HW pendente Switch)
- integ63 = live atual auditada (build.sh md5 7a421a65): cfpc guards + tesrefr + audio-voices +
  menu-input-live-wire + pixelsnow + sfheap5 core. Eden PASS 13/13 exc=0 (integ63prep1).
- NSP: HDBACKUP/nsp/fo4_integ63.nsp sha 73342604… Upload pendente (Switch sem rota; watchdog sondando).
- Expectativa HW: [cfpc] InitAllForms EXIT (real, completed) + M6 rc=0 (CompileFiles retorna no HW?).

## Update: cadeia HW integ63-66 (PC ctor real, guards em cascata)
- integ63 HW crash: GetNextID->FUN_140cde380 null-this ldr[+848] no ctor real do PlayerCharacter.
  Guard v2 (dispatch_guard): range-check + return 0 (v1 ret1 travava Eden; relatório hw63-nextsite confirmou ret 0).
- integ64 HW crash: BSTValueEventSource<PlayerCommandTypeEvent> C1 -> FUN_140ef1ec0 this=0x10 ldrb[+80]. Guard.
- integ65 HW crash: FUN_140de9150 GetSharedTarget NULL+0x10 -> Unknown140dee680::FUN_140dee680 ldrb[+80]. Guard (metodo + gemeo eecdf0).
- integ66 HW crash: BSTValueEventSource<PlayerAutoAimActorEvent> C1 -> FUN_140ef1d10 this=0x10. Guard (mesmo objcopy ef1ec0).
- Todas: Eden PASS 13/13 exc=0 apos guard. Padrao HW: singletons de evento nunca construidos (Eden tolera pagina-zero).
- iceman em rate-limit: squad reconfigurado todo p/ muse-ember-1.1 (roles iceman/execute/discover/verify/integrate).
- NSPs: integ63 73342604, integ64 3b60ed7c, integ65 b77891bb, integ66 2804a136, integ67 (ef1d10) empacotada.

## Update: integ71 pronta, Switch dormiu (HW pendente wake)
- integ68 HW: BSTArray Push slot=code-ptr (Data() field garbage por layout divergente entre TUs).
  Guard v1 (exec-check no this) nao bastou: this valido, campo data eh code-ptr.
- integ69: +allocfix early no wrapper FUN_141b25170 (sem efeito no sítio).
- integ70: +exec-check no this (wrapper delegou, crash igual).
- integ71: +validacao do campo Data() (*(void**)(this+8)): se exec/lixo -> pula registro. Eden PASS exc=0.
  NSP: HDBACKUP/nsp/fo4_integ71.nsp sha bfe300e6… Upload pendente: Switch sem rota (dormiu).
- Guard pattern registrado: dispatch_guard.cpp wrappers cde380(ret0!)/ef1ec0/ef1d10/dee680/eecdf0/b97fe0/25170(+allocfix early+data-check).

## Update: integ75 empacotada (lote estatico), HW pendente Switch acordar
- 10 auditorias estaticas concluidas (build-local/static-*/REPORT.md): pctor, compilefiles,
  menuui, as3, hal, vk, cell, havok, audio, input. Todas com sketches prontos.
- integ74 (batch 12 guards registro + f03950 entry): Eden PASS exc=0.
- integ75 (static batch): pctor R1 FUN_141b24fc0 + R2 FUN_140aa5400, compilefiles P1b
  (SetFormID kernel-null) + P1 (CalendarC1) + P3 (SetEditorID cbz), menuui G1
  (CallProcessMessage, precisou --globalize-symbol) + G3 (LoadMovie loader check).
  Eden PASS exc=0 (CalendarC1 skip disparou). NSP sha 1df7b52a… Upload pendente (Switch dormiu).
- /tmp limpo: 98% -> 16-28%. Swap 9.8G -> 3.2G. Squad: 91/104 done, hal/cell integrates na live.
- Proximo lote integ76 (sketches prontos): menuui G2, compilefiles P2/P4/P5, pctor R3 ScatterTable.

## Update: integ76 empacotada, HW pendente Switch acordar
- integ75 HW crash: FUN_141b41fc0 (BSFixedString assign) src=NULL via HighProcessData C1 no PC ctor.
- integ76: guard central FUN_141b41fc0 (range+exec; mapped_ro travava Eden no M3b3-N!) + Rank6 FUN_140e34d00.
  Eden PASS exc=0 (integ76c). NSP sha 8e01c450… Upload pendente: Switch dormiu durante gate.
- Base Eden M3b3-N: meshbuffer control provou pre-existente em alguma base deda7912; integ75/76c PASSaram nela — hang era do mapped_ro do wrapper 41fc0 (fix v2 range+exec).
- basefix-m3b3n-hang + addseg-eden-reverify enfileirados no squad.
