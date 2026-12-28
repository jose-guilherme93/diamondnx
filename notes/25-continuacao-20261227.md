# 25 — Continuação do boot (27/12 manhã): step 11/12..31 does serviço

## Estado do main
- `build-local/boot/link/isvc_blur_bridge.cpp` (obj `isvc_blur_bridge.o`): overrides fortes de `FUN_1412b8890` (EventSource safe init zero 0x70 bytes em `DAT_145adc520`), `FUN_1412b8e80` (RegisterSink no-op) e `FUN_1412b8240`/`UIBlurManager` ctor (chama ctor real e retorna storage). Resolve o hang do passo 11 (`UIBlurManager`).
- `build-local/boot/link/isvc_steps_bridge.cpp` (obj `isvc_steps_bridge.o`): copiado do subagente `/tmp/opencode/isvc_next_work/src/isvc_next_bridge.cpp` (stubs seguros passos 12 Screen, 13 FlatScreenModel, 14 HUDScreenModel, 15 FavoritesManager, 17 DataManager, 23 PlayerControls, 25, 29; passo 21 GameUIModel ainda chama ctor real e trava). Fonte `f4blk_140d30000_c_o2.isvc.cpp` recompilada do snapshot do subagente com logs `12 start/ok`.
- Adicionado `isvc_steps_bridge.o` ao `build.sh` após `isvc_blur_bridge.o`.
- ELF main 10:20 passou passos 1–20; subagente isvc_next (`isvc_next_2`) travou no passo 21 GameUIModel ctor (e gerou log Eden gigante 2GB; /tmp chegou a 90%, raw truncado). Próximo: stub seguro do passo 21 e seguir 22–31.

## Subagentes ativos
- isvc_next: `/tmp/opencode/isvc_next_work` — passos 12–31, já chegou ao 21; relatório final pendente.
- ui_menu: `/tmp/opencode/ui_menu_work` — UI::UI/MainMenu/UIMessageQueue; baseline travava no 12 antes do bridge, avisado para incluir `isvc_steps_bridge.o`.
- data_work10: `/tmp/opencode/data_work10` — ESM/BA2/BSFile/Main_InitGameData; variante IGDT chegou M5 iter1 mas crash PC=0 em `OnIdle` após Swap (1 exceção).

## Switch MCP
- sys-botbase OK em 192.168.100.55:6000; HOME do Switch com títulos: 1º Power Armor (Fallout?), 2º Vault Boy (nosso NSP), 3º DB Installer, 4º Donkey Kong; FTP 5000 e netloader 28280 fechados. Sempre usar MCP `switch_*`/`tools/switch_ctl.py`.
- NSO staging: `tools-local/devkitpro/tools/bin/elf2nso build-local/boot/f4boot.elf .../exefs/main` gera ~53MB a partir do ELF atual.

## Hardware 27/12 11:4x — crashes iterativos (Eden PASS, HW quebra)
- NSP 236MB falhava no loader ("Não foi possível iniciar"): exefs continha main.nro extra (183MB) junto de main/main.npdm. Repack LIMPO (só main+main.npdm) = 53MB.
- NSP limpo b1e8a551: carrega, mas crasha em runtime. boot.log HW (via DBI MTP storage0 /switch/f4data/boot.log): M3f forçado roda, BA2 Register Interface (904) OK até evento; crash Data Abort 0x1cb8 em FUN_141b79d80 via Archive2::Register (event source = manager+0x1c68, manager NULL no HW; Eden tolera endereço baixo).
- Fix: build-local/boot/link/archive_event_guard.cpp (override callsite Archive2 FUN_141b79d80, pula se this<0x10000). Eden archguard_check PASS. NSP fo4_guard.nsp 45a33a86 instalado.
- Novo crash HW (fo4_guard): boot.log avanca: Startup.ba2 72 entries, MainMenu.swf CWS OK, GD after FUN_141caee50, va allocs, "[fix] ResourceTree::FUN_141b77a90 this invalido: miss", crash 0x1c5c em BPTree::CursorNext chamdo de SDirectory2::ReplicateDirTo (tree=[this+368]+0x1c38, field+368 NULL). Causa raiz: FUN_140d3f290 RegisterResourceArchives ainda weak stub no main (data9 usou probe). Eden-first: subagentes gratuitos (iceman) em 3 frentes: guard BPTree, UI singleton+MainMenu SWF, wiring real RegisterResourceArchives.
- UI ctor real simples: UISingleton publica DAT_1458d0898=this; UI::UI cria UIMessageQueue via FUN_14204cb10(&DAT_1465774d0) se null. Wrapper FUN_1420419c0 pode usar buffer estatico + C1 _ZN13f4m_1420419c02UIC1Ev.
- ATENCAO navegacao Switch: ordem HOME muda por ultimo jogado (Skyrim/Zelda foram abertos por engano em testes cegos). Sempre screenshot antes de A e confirmar tile Vault Boy/Fallout 4 Boot (FF4000).

## 27/12 tarde — hardware: InitTES alcancado, hang NVK apos TES load
- NSPs limpos (53MB, sem main.nro no exefs) carregam no loader. Fixes HW em sequencia (todos Eden PASS antes): Archive2 event-source guard, BPTree CursorNext/CursorRelease guards, ReplicateDirTo guard (singletons NULL), PointerArray PushBack replica + Entry copy guard, BSTEventSource RegisterSink guard (objcopy rename), FUN_141b7aef0 RegistrationLists guard, settings storage p/ BSTreeManager ctor (DAT_146721b70), FUN_1410ae180 scalar guard, skip RegisterDatabase (FUN_140d111e0), deferred ESM form load no plugin scan.
- Hardware avanca: TES ctor EXIT -> InitTES ate apos plugin scan -> M5 Swap (com skip_vk). Com Vulkan ligado: hang NVK apos "swapchain images=3"/renderpass/imageview (varia), CPU core do jogo 100%, tela preta, sem crash report. vkclean2 (sem InitGameData) continua OK no HW -> regressao por estado pos-TES (heap/locks/threads). Mesa cache desabilitado nao resolveu. Subagentes gratuitos: NVK hang (analise/variante), RenderFunc/AdvanceMenus (guarda pronta em build-local/advance_work/), sdir root (wrapper removido, .o desligado), menu_swf (FileOpener real OK, CreateMovie ainda null por falta de binding).
- Captura Eden limitada a 64MB em run_eden_headless.sh (tmpfs/swap). Limites 4G/6G/1G em todos os heavies.
- Proximo: isolar hang NVK (init Vulkan antes do IGDT pesado vs apos), CreateMovie com FileOpener/Zlib real, concluir criacao do MainMenu (creator/registro) p/ religar AdvanceMenus real.

## 27/12 tarde2 — NVK A/B hardware (bind wrap)
- Subagente NVK entregou variantes em build-local/nvk_hang_work/: eager (init antes do IGDT) REPROVADO no Eden (hang M3f Loader2 ctor, swapchain r=-3 cedo) — nao instalar.
- Portado p/ main (build-local/arm64-port/renderer/f4_vk_renderer.cpp): toggle runtime fopen sdmc:/switch/f4data/disable_nvk_bind_wrap (log "bind wrap DISABLED/enabled" no f4vk_init) + vlog_mem svcGetInfo (enter/after_device/after_swapchain; valores constantes no HOS, pouco uteis). Eden PASS.
- HW run 1 (NSP 9a9cec69, toggle via stat nao disparou): hang dentro de vkCreateDevice.
- HW run 2 (NSP def258ea71, flag presente, log DISABLED confirmado linha 167356): device r=0, swapchain images=3 OK, hang apos swapchain -> hipotese (b) bind-wrap ENFRAQUECIDA (nao e a causa). Resta hipotese (a) estado pos-TES/heap/locks ou (d) threads; hang point varia (CreateDevice..Framebuffer).
- Proximo: isolar o que o IGDT/TES deixa mudado (threads de jobs? heap fragmentation? locks de arquivo Mesa?) — testar init Vulkan em thread limpa dedicada, ou reduzir IGDT (pular InitTES forms ja deferido) e religar por etapas no HW.

## 27/12 noite — breakthrough eager vk_init no HW + 5 subagentes (Muse Ember 1.1)
- MUDANCA PRINCIPAL (build-local, nao versionado): flag sdmc:/switch/f4data/vk_init_eager -> boot_entry faz consoleExit cedo (libera nwindow) e PAL D3D11CreateDeviceAndSwapChain chama f4vk_init EAGER (antes do IGDT). Sem a flag: comportamento padrao (defer M5), Eden PASS preservado. f4vk_reset_failed permite retry no M5 se eager falhar (Eden: swapchain r=-3 cedo, retry M5 rc=0).
- HW (NSP eager6 99360665): eager init OK completo (device/swapchain/renderpass/imageview/framebuffer/cmdbuf) ANTES do IGDT; InitTES EXIT; M5 rc=0; loop iter1 executa Begin/End+drain com 2 draws. Ou seja: a hipotese (a) estava certa — init pos-TES que travava; eager destrava o boot ate o primeiro frame.
- Fixes empilhados apos: remocao do vlog float em SET_VIEWPORT (drain travava ali no HW); fence wait com timeout 2s + status; acquire timeout 2s; vkResetCommandPool travava no 1o frame (eager10) -> trocado por vkResetCommandBuffer (eager11, Eden PASS). Hang restante varia por run no 1o frame (drain/pool) — suspeita: churn de cmdbufs imediatos do IGDT no mesmo pool (variante imm_pool dedicado pronta em build-local/nvkframe_work/, integracao em andamento) e possivelmente threads de jobs.
- Ultimo teste HW feito e flag vk_init_eager removida do SD (Switch liberado p/ usuario). Proximos testes HW quando ele liberar: NSP com imm_pool + logs de frame, com vk_init_eager.
- Subagentes concluidos: RenderFunc guard integrado em variante com Eden PASS (advance_work/variant_build; recomendacao: aplicar 4 hunks em build.sh + real AdvanceMenus como follow-up controlado); menu_swf2 (Loader ctor OK com opener+zlib reais, CreateMovie ainda null — probe pre-registro BA2 + unidades tag-loader faltantes); nvkframe (imm_pool dedicado + cmdbuf reset, Eden smoke OK).
- Lancados 5 subagentes Muse Ember 1.1 (27/12 noite): nvkframe2 (port imm_pool p/ renderer atual + Eden), hweden (perfil Eden proximo ao HW: memoria/cores/async off), advance2 (variante definitiva RenderFunc+AdvanceMenus real), menu_swf3 (CreateMovie pos-registro + tag loaders), jobthr (auditoria threads IGDT + toggle cooperativo). Aleem dos ja rodando sdir2/sfheap.

## 27/12 noite2 — integracoes live validadas no Eden (sem HW: usuario com o Switch)
- SDirectory2: fix integrado (singleton NULL -> InitSDM real; bad -> forca buffer) + sdirectory_root_init.o religado no build.sh. Eden PASS, ReplicateDirTo real executa 1x sem hang.
- RenderFunc DEFINITIVO integrado: ui_renderfunc_guard.cpp (novo) + objcopy FUN_142045cc0 + repl obj_list + LINK_OBJS; ui_real_bridge AdvanceMenus TODA chamada; ui_swap_guard sem no-op AdvanceMenus (dispatcher/tail seguem no-op). Eden PASS 13/13 exc=0 (integ_check).
- NVK imm_pool integrado no renderer live: pool TRANSIENT dedicado p/ immediate submits (uploads IGDT) + toggle skip_desc_update. Eden PASS (imm command pool ok, frame=1 OK draws=2 ok=2).
- NSP pronta p/ proximo ciclo HW: /tmp/opencode/fo4_integ.nsp sha256 6dda6753c43cdff20aca2fed5515cdb3b1428368a8e770ffab704bd13b8dd8a5 (54MB limpo). Teste HW: instalar via DBI storage5, recolocar flag vk_init_eager no SD, lancar Fallout, observar 1o frame apresentado / menu.
- HW-like Eden profile (subagente): 16 chaves (accurate CPU, unsafe opts off, async off, caches off, safe DMA, accurate fence, force clocks) — baseline/HW/paranoid todos PASS identicos; nenhum knob expos falha HW-only no caminho M0-M6 atual. Perfil reutilizavel em build-local/hweden_work/run_hweden_preflight.sh.
- Pendentes rodando: menu_swf3 (CreateMovie pos-BA2 + tag loaders), sfheap (ABI GetInfo fix provado, vf1 ainda trava na cadeia HeapPT), jobthr (auditoria threads IGDT).

## 27/12 noite3 — Eden eager PASS + ABI sfheap integrado
- Stall Eden com vk_init_eager reproduzido e pinpointado: Swap iter1 travava em FUN_14289cb60 CopyPendingTexturesToArray (pending-count loops). Guard swap_copypending_guard integrado, MAS so funciona removendo o defsym alias em renderer_defsyms.txt:114 (defsym desviava a chamada p/ corpo real apesar do guard linkado). Apos remocao: Eden eager PASS 13/13 (antes FAIL 11/13) + modo normal PASS.
- ABI Scaleform FUN_142112ef0/f00 (forward x1 GetInfo) integrado como repl f4blk_142110000_2_o2.sfheapabi.o; fake heap mantido (vf1->HeapPT ainda trava na variante).
- NSP atual p/ proximo HW: /tmp/opencode/fo4_integ3.nsp sha256 (ver commit) — instalar + flag vk_init_eager. Esperado no HW: eager init OK, InitTES, M5 iter1 com pool dedicado + CopyPending guard -> frame apresentado pode passar; proximo bloqueio pode ser menu (CreateMovie/dispatcher).
- ATENCAO integracoes futuras: qualquer variante que dependa do defsym FUN_14289cb60 (menu_swf3 precisou readicionar alias p/ trampoline no seu defsyms proprio) conflita com o guard live — reconciliar na integracao (guard live prevalece).
- Rodando: menu_swf3 (cadeia String/ResourceLib, runs ate H), dispatch (iter3 Eden), jobthr.

## 27/12 noite4 — HW BOOT COMPLETO LIMPO (integ17/18)
- Sequencia HW de guards (cada uma Eden PASS antes): bfdec_guard (FUN_141b10bf0 null+0x1c68 em ReplicateDirTo) -> crash integ3 era sdir real; RegisterMenu scatter kernel crash no 2o insert -> delegate do RegisterMenu DESLIGADO no wrapper (buckets estaticos mantidos); AddMessage real crash (queue hdr) -> delegate so com cap@+214 sao; ProcessMessages real crash (EventQueueState null) -> guards nos 2 caminhos (alias 1400fb360 + simbolo real via objcopy rename em _2_f4_mbstarray + wrapper em ui_swap_guard); AdvanceMenus corpo real crash (Ptr<IMenu>) -> corpo pulado no wrapper.
- RESULTADO integ17 (sha ef6b9603) no HW com vk_init_eager + job_threads_coop: boot completo M0-M6 LIMPO — InitTES EXIT, M5 loop done (100), frame=1 OK (submit+present r=0), M6 canonical return 0, retorno limpo pra HOME (screenshot sw-fo-integ17.jpg). Antes: hang/crash em todos os pontos acima.
- Loop: f4_boot_loop_limit agora le sdmc:/switch/f4data/f4boot_loop_n (default 100). Com 100000 o loop real roda por muito tempo (CPU 100%, WiFi/sys-botbase cai — screenshot remoto impossivel durante; precisa HOME fisico p/ fechar).
- O que falta pro MENU visivel: (1) layouts unificados scatter-kernel/queue (cap@+4=0, queue cap@+214=0) p/ PM Find/AddMessage reais funcionarem; (2) CreateMovie nao-null (menu_swf3: ResourceSlot ctor KeyInterface vtable slots unresolved + opener=0); (3) AdvanceMenus corpo real (layout view@+0x120/timer); (4) form loading ESM deferido religar_pos-frame1. Boot (cadeia completa + Vulkan + 1o frame apresentado) esta funcional no HW.
- Proximos subagentes uteis: unificar structs scatter/queue recompilando unidades kernel+queue com headers consistentes; continuar menu_swf3 (ResourceSlot) ate MovieDef.

## 27/12 noite5 — AdvanceMenus real integrado; menu_swf3 perto do OpenFile
- advbody integrado live: mirror canonico stack/timer p/ view do corpo + fix copy-ctor scrap (publica dst+24=src count; era a causa raiz do crash Ptr no HW e do hang Eden2/3). Eden PASS com corpo real retornando (log [advbody]). NSP pronta: /tmp/opencode/fo4_integ19.nsp sha256 36e656a1... (teste HW pendente: Switch sem rede no momento).
- menu_swf3 (subagente, variante): KeyInterface+ResourceSlot corrigidos, OpenFile do BA2 sucede; agora DetectFileFormat=Unknown (Read=0, File fields dump em andamento). Integracao live pendente do resultado final.
- Layout scatter/queue: variante em link/Eden (subagente).
--loop_n=100000 travou o Switch (rede caiu ate reboot do usuario); flag removida via FTP (renomeada .disabled) e loop curto (300) configurado — screenshot do frame apresentado ainda nao capturado (janela curta + sys-botbase timeout durante IGDT). Boot HW limpo repetido apos reboot (retorno HOME ~20s).

## 27/12 noite6 — integ19 HW: AdvanceMenus real OK; loop_n removido
- integ18 (loop_n file) + integ19 (advbody) testados no HW pos-reboot do usuario: boot completo limpo nas duas (HOME em ~20s/loop100; loop300 iter=300/300 logado). [advbody] no log HW: mirror + scrap fix + real body returned. frame=1 OK submit/present r=0.
- Flags SD atuais: vk_init_eager + job_threads_coop (essenciais p/ boot limpo). f4boot_loop_n removido (renomeado .disabled2) — NAO usar valores altos (100k travou o Switch; usuario precisou reiniciar).
- Screenshot do frame apresentado nao capturado: janela entre IGDT (~16s tela preta) e exit limpo (~20s) e curta demais p/ latencia do screenshot; prova pelo boot.log (frame=1 OK idx=0 draws=2 ok=2).
- Pendente: menu_swf3 (OpenFile BA2 ok, DetectFileFormat/FileData), layout scatter/queue (variante Eden).

## 27/12 noite7 — sfrend tail + formload staged integrados (Eden PASS)
- sfrend integrado: ui_sfrend_guard (manager storage + mirror +0x10/+0x18, heap fake plain, HAL real C1 buffer plain, R2D/renderer manual, bInitialized=1) + predicates apertados (HAL InitHAL devSub) + tail FUN_142043af0 REAL religado via rename (SFRTAIL_ENABLE=1). Eden PASS live (tail retorna todo Swap; BeginScene/EndScene probes OK na variante).
- formload staged integrado: bridge FUN_140132020=SetChecked real + parse TES4/HEDR (FUN_140130e60); Fallout4.esm carrega no InitTES (recordCount=1741622), 6 DLCs deferidos p/ depois do frame1 (hook M5 iter1 no _6_o2). Toggle rollback: flag f4formload_defer_all. Eden PASS live com linhas [formload]. Objetos data_work9 _6/_7 recompilados das sources staged (backups em /tmp/opencode/bak_preformload).
- sfheap2 rh0 (vf1 chain fixes) provado na variante mas INTEGRACAO ADIADA: sem o forcing de InitializeStaticServices (variante-only), vf1 nao executa na live; aplicar os 10 patches + defsym quando o forcing for integrado junto. rh1 (root heap real) trava no mapper — nao usar.
- menu_swf3: OpenFile BA2 ok, DetectFileFormat=SWF, MovieDataDef/LoadTaskData construidos (placement-new global restaurado — provavel bug latente main-wide), bloqueado em SpriteDef heap field (+0x38..+0x50). Continuacao lancada.
- NSP pronta: /tmp/opencode/fo4_integ20.nsp sha256 ab0a13f889be6cf80edf3878482598e0e502a85107f48aa75509ef25e50146ad. HW pendente (Switch sem rede no momento; usuario usando). Teste: instalar + flags vk_init_eager/job_threads_coop (sem f4formload_defer_all) -> esperar linhas [formload] PARSED + frame=1 OK + PROCESS-DEFERRED ok=6/6 + HOME limpo.

## 28/12 madrugada — integ22 HW: formload staged (bridge-only) OK
- ABORDAGEM NOVA sem recompilar _6/_7: bridge intercepta FUN_140130e60 (parse header, objcopy rename em bsfile_tes.o) registrando cada .esm parseado; renderer chama f4_formload_process_deferred apos frame1. Eden: 7 plugins deferidos+parseados.
- HW (integ22 sha 73f6d81b): boot limpo HOME ~60s; log: [formload] Fallout4.esm PARSED recordCount=1741622 apos frame1 (pending=1 no HW — so o base passa por FUN_140130e60 via SetChecked path aqui), frame=1 OK, [advbody] real body returned, M6 rc=0.
- LICAO: recompilar _6/_7 das sources de boot/link/data_work9/src QUEBRA o HW (crash em SortAndLoadPlugins no TES ctor) mesmo com flags identicas e Eden PASS — sources divergem das que geraram os objetos prebuilt (build_variant data9 usava /tmp/opencode/data_work9/src_*). NAO integrar patches que recompilam _7 (inittes_work) ate recuperar as sources exatas ou descobrir a divergencia. Objetos _6/_7 originais restaurados e HW-limpos (integ21b/22).
- inittes (subagente): Furniture REAL, FUN_1401ef280 split REAL, RegisterDatabase REAL c/ init-fix; PlayerCharacter/CompileFiles bloqueados (diagnosticos no report). Integracao pendente da questao _7 acima.
